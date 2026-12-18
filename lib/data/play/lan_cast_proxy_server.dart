import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../domain/download/local_file_playback_source.dart';
import '../../domain/media/media_source.dart';

part 'lan_cast_proxy_server.g.dart';

/// A session-scoped, LAN-accessible bridge to local files and HTTP streams.
class LanCastProxyServer {
  LanCastProxyServer({Future<String?> Function()? resolveLanIp})
    : _resolveLanIp = resolveLanIp ?? _findLanIp;

  final Future<String?> Function() _resolveLanIp;
  final _sessions = <String, _Session>{};
  HttpClient _client = _newClient();
  static HttpClient _newClient() => HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..autoUncompress = false;
  HttpServer? _server;
  Future<HttpServer>? _starting;
  final _random = Random.secure();

  Future<String?> registerSource(MediaPlaybackSource source) async {
    final ip = await _resolveLanIp();
    if (ip == null) return null;
    final server = _server ?? await (_starting ??= _start());
    final token = base64Url
        .encode(List.generate(24, (_) => _random.nextInt(256)))
        .replaceAll('=', '');
    if (source is LocalFilePlaybackSource) {
      var file = File(source.localPath);
      if (await FileSystemEntity.isDirectory(source.localPath)) {
        file = File(
          '${source.localPath}${Platform.pathSeparator}playlist.m3u8',
        );
      }
      final path = await file.resolveSymbolicLinks();
      final root = await file.parent.resolveSymbolicLinks();
      final basename = path.substring(
        path.lastIndexOf(Platform.pathSeparator) + 1,
      );
      _sessions[token] = _Session(
        source,
        root: root,
        singleFile: path.toLowerCase().endsWith('.m3u8') ? null : basename,
      );
      final name = Uri.encodeComponent(basename);
      return 'http://$ip:${server.port}/session/$token/file/$name';
    }
    final uri = Uri.tryParse(await source.prepare());
    if (uri == null || !['http', 'https'].contains(uri.scheme)) return null;
    final session = _Session(source)..allowed.add(uri.toString());
    _sessions[token] = session;
    return 'http://$ip:${server.port}${_proxyPath(token, uri)}';
  }

  Future<HttpServer> _start() async {
    final server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    _server = server;
    server.listen((request) {
      unawaited(_handle(request));
    });
    return server;
  }

  Future<void> stop() async {
    final starting = _starting;
    if (starting != null) await starting;
    await _server?.close(force: true);
    _server = null;
    _starting = null;
    _sessions.clear();
    _client.close(force: true);
    _client = _newClient();
  }

  Future<void> _handle(HttpRequest request) async {
    try {
      final parts = request.uri.pathSegments;
      if ((request.method != 'GET' && request.method != 'HEAD') ||
          parts.length < 3 ||
          parts[0] != 'session') {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        final token = parts[1];
        final session = _sessions[token];
        if (session == null) {
          request.response.statusCode = HttpStatus.notFound;
        } else if (parts[2] == 'file' && session.root != null) {
          await _local(request, session, token, parts.skip(3).toList());
        } else if (parts[2] == 'proxy' && session.root == null) {
          await _upstream(request, session, token);
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
      }
    } catch (_) {
      try {
        request.response.statusCode = HttpStatus.badGateway;
      } catch (_) {}
    } finally {
      try {
        await request.response.close();
      } catch (_) {}
    }
  }

  Future<void> _local(
    HttpRequest request,
    _Session session,
    String token,
    List<String> parts,
  ) async {
    if (parts.isEmpty ||
        parts.any(
          (p) =>
              p.isEmpty ||
              p == '.' ||
              p == '..' ||
              p.contains('/') ||
              p.contains('\\'),
        )) {
      request.response.statusCode = HttpStatus.forbidden;
      return;
    }
    if (session.singleFile != null &&
        (parts.length != 1 || parts.first != session.singleFile)) {
      request.response.statusCode = HttpStatus.forbidden;
      return;
    }
    final root = session.root!;
    final file = File(
      '$root${Platform.pathSeparator}${parts.join(Platform.pathSeparator)}',
    );
    if (!await file.exists()) {
      request.response.statusCode = HttpStatus.notFound;
      return;
    }
    final resolved = await file.resolveSymbolicLinks();
    if (!resolved.startsWith('$root${Platform.pathSeparator}')) {
      request.response.statusCode = HttpStatus.forbidden;
      return;
    }
    final response = request.response;
    if (file.path.toLowerCase().endsWith('.m3u8')) {
      final playlist = await file.readAsString();
      final base = Uri(path: '/${parts.map(Uri.encodeComponent).join('/')}');
      final text = _rewrite(playlist, (value) {
        final target = base.resolve(value);
        if (target.hasScheme ||
            target.hasAuthority ||
            target.pathSegments.any((s) => s == '..')) {
          return value;
        }
        return '/session/$token/file/${target.pathSegments.map(Uri.encodeComponent).join('/')}';
      });
      final bytes = utf8.encode(text);
      response.headers.set('content-type', 'application/vnd.apple.mpegurl');
      response.contentLength = bytes.length;
      if (request.method == 'GET') response.add(bytes);
      return;
    }
    final length = await file.length();
    response.headers.set('accept-ranges', 'bytes');
    final lower = file.path.toLowerCase();
    response.headers.set(
      'content-type',
      lower.endsWith('.ts')
          ? 'video/mp2t'
          : lower.endsWith('.mkv')
          ? 'video/x-matroska'
          : lower.endsWith('.mp4')
          ? 'video/mp4'
          : 'application/octet-stream',
    );
    var start = 0;
    var end = length - 1;
    final range = request.headers.value('range');
    if (range != null) {
      final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
      if (match == null ||
          (match[1]!.isEmpty && match[2]!.isEmpty) ||
          length == 0) {
        response.statusCode = 416;
        response.headers.set('content-range', 'bytes */$length');
        return;
      }
      if (match[1]!.isEmpty) {
        final suffix = int.parse(match[2]!);
        start = (length - suffix).clamp(0, length);
      } else {
        start = int.parse(match[1]!);
        if (match[2]!.isNotEmpty) {
          end = int.parse(match[2]!).clamp(0, length - 1);
        }
      }
      if (start >= length || end < start) {
        response.statusCode = 416;
        response.headers.set('content-range', 'bytes */$length');
        return;
      }
      response.statusCode = 206;
      response.headers.set('content-range', 'bytes $start-$end/$length');
    }
    response.contentLength = length == 0 ? 0 : end - start + 1;
    if (request.method == 'GET' && length > 0) {
      await response.addStream(file.openRead(start, end + 1));
    }
  }

  Future<void> _upstream(
    HttpRequest request,
    _Session session,
    String token,
  ) async {
    final encoded = request.uri.queryParameters['u'];
    if (encoded == null) {
      request.response.statusCode = 400;
      return;
    }
    final uri = Uri.parse(
      utf8.decode(base64Url.decode(base64Url.normalize(encoded))),
    );
    if (!session.allowed.contains(uri.toString()) ||
        !['http', 'https'].contains(uri.scheme)) {
      request.response.statusCode = 403;
      return;
    }
    final upstreamRequest = await _client.openUrl(request.method, uri);
    upstreamRequest.headers.set('accept-encoding', 'identity');
    session.source.headers.forEach(upstreamRequest.headers.set);
    final range = request.headers.value('range');
    if (range != null) upstreamRequest.headers.set('range', range);
    final upstream = await upstreamRequest.close();
    final effectiveUri = upstream.redirects.fold<Uri>(
      uri,
      (previous, redirect) => previous.resolveUri(redirect.location),
    );
    final response = request.response;
    response.statusCode = upstream.statusCode;
    final contentType = upstream.headers.value('content-type') ?? '';
    final playlist =
        uri.path.toLowerCase().endsWith('.m3u8') ||
        contentType.toLowerCase().contains('mpegurl');
    if (playlist && request.method == 'GET' && upstream.statusCode == 200) {
      final text = await utf8.decoder.bind(upstream).join();
      final rewritten = _rewrite(text, (value) {
        final target = effectiveUri.resolve(value);
        if (!['http', 'https'].contains(target.scheme)) return value;
        session.allowed.add(target.toString());
        return _proxyPath(token, target);
      });
      final bytes = utf8.encode(rewritten);
      response.headers.set('content-type', 'application/vnd.apple.mpegurl');
      response.contentLength = bytes.length;
      response.add(bytes);
    } else {
      for (final name in [
        'content-type',
        'content-length',
        'content-range',
        'accept-ranges',
      ]) {
        final value = upstream.headers.value(name);
        if (value != null) response.headers.set(name, value);
      }
      if (request.method == 'GET') {
        await response.addStream(upstream);
      } else {
        await upstream.drain<void>();
      }
    }
  }

  static String _proxyPath(String token, Uri uri) =>
      '/session/$token/proxy?u=${base64Url.encode(utf8.encode(uri.toString())).replaceAll('=', '')}';

  static String _rewrite(String playlist, String Function(String) convert) =>
      playlist
          .split('\n')
          .map((line) {
            if (line.startsWith('#')) {
              return line.replaceAllMapped(
                RegExp(r'URI="([^"]+)"'),
                (m) => 'URI="${convert(m[1]!)}"',
              );
            }
            final value = line.trim();
            return value.isEmpty ? line : convert(value);
          })
          .join('\n');

  static Future<String?> _findLanIp() async {
    final interfaces = await NetworkInterface.list(
      type: InternetAddressType.IPv4,
    );
    interfaces.sort((a, b) => _priority(a.name).compareTo(_priority(b.name)));
    for (final interface in interfaces) {
      final name = interface.name.toLowerCase();
      if (name.startsWith('utun') || name.startsWith('lo')) continue;
      for (final address in interface.addresses) {
        final parts = address.address.split('.').map(int.parse).toList();
        if (parts[0] == 10 ||
            (parts[0] == 192 && parts[1] == 168) ||
            (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31)) {
          return address.address;
        }
      }
    }
    return null;
  }

  static int _priority(String name) =>
      ['en0', 'eth0', 'wlan0'].contains(name.toLowerCase()) ? 0 : 1;
}

class _Session {
  _Session(this.source, {this.root, this.singleFile});
  final MediaPlaybackSource source;
  final String? root;
  final String? singleFile;
  final allowed = <String>{};
}

@Riverpod(keepAlive: true)
LanCastProxyServer lanCastProxyServer(Ref ref) {
  final server = LanCastProxyServer();
  ref.onDispose(() {
    unawaited(server.stop());
  });
  return server;
}
