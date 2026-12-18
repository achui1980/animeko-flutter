import 'dart:io';

import 'package:dio/dio.dart';

/// Best-effort normalization of VOD playlists. Never treats a plain URL as HLS.
class HlsPlaylistSanitizer {
  HlsPlaylistSanitizer(this.dio);
  final Dio dio;
  static Future<HttpServer>? _server;
  static final _playlists = <String, String>{};
  static int _nextId = 0;

  static Future<HttpServer> _startServer() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) {
      final body = _playlists[request.uri.path];
      if (request.method != 'GET' || body == null) {
        request.response.statusCode = HttpStatus.notFound;
      } else {
        request.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
          charset: 'utf-8',
        );
        request.response.write(body);
      }
      request.response.close();
    });
    return server;
  }

  /// Stops the shared server and clears its playlists, primarily for tests.
  static Future<void> shutdown() async {
    final running = _server;
    _server = null;
    if (running != null) {
      try {
        await (await running).close(force: true);
      } catch (_) {
        // A failed bind has nothing to close.
      }
    }
    _playlists.clear();
  }

  Future<String> prepare(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.path.toLowerCase().endsWith('.m3u8')) return url;
    try {
      var current = uri;
      final visited = <Uri>{};
      for (var depth = 0; depth < 5; depth++) {
        if (!visited.add(current)) return url;
        final response = await dio.get<String>(
          current.toString(),
          options: Options(
            responseType: ResponseType.plain,
            headers: const {'Referer': 'https://dilidili.io/'},
          ),
        );
        final body = response.data ?? '';
        if (!body.trimLeft().startsWith('#EXTM3U')) return url;
        final base = response.realUri.hasScheme ? response.realUri : current;
        final lines = body.split('\n');
        if (lines.any((line) => line.trim().startsWith('#EXT-X-STREAM-INF:'))) {
          final variant = _selectVariant(lines);
          if (variant == null) return url;
          current = base.resolve(variant);
          continue;
        }
        late final HttpServer server;
        try {
          server = await (_server ??= _startServer());
        } catch (_) {
          _server = null;
          rethrow;
        }
        final path = '/hls/${_nextId++}.m3u8';
        _playlists[path] = sanitize(body, base);
        return 'http://127.0.0.1:${server.port}$path';
      }
    } catch (_) {
      // Playlist fetch and cache failures must not hide a playable original.
    }
    return url;
  }

  static String? _selectVariant(List<String> lines) {
    String? first;
    String? best;
    int? bestBandwidth;
    for (var i = 0; i < lines.length; i++) {
      final tag = lines[i].trim();
      if (!tag.startsWith('#EXT-X-STREAM-INF:')) continue;
      final bandwidth = int.tryParse(
        RegExp(r'(?:[:,])\s*BANDWIDTH=(\d+)').firstMatch(tag)?.group(1) ?? '',
      );
      for (var j = i + 1; j < lines.length; j++) {
        final line = lines[j].trim();
        if (line.startsWith('#EXT-X-STREAM-INF:')) break;
        if (line.isEmpty || line.startsWith('#')) continue;
        first ??= line;
        if (bandwidth != null &&
            (bestBandwidth == null || bandwidth > bestBandwidth)) {
          best = line;
          bestBandwidth = bandwidth;
        }
        break;
      }
    }
    return best ?? first;
  }

  static String sanitize(String playlist, Uri baseUri) {
    final lines = playlist.replaceAll('\r\n', '\n').split('\n');
    if (lines.any((l) => l.startsWith('#EXT-X-STREAM-INF:'))) {
      return lines.map((line) => _resolveLine(line, baseUri)).join('\n');
    }
    final blocks = <List<String>>[[]];
    for (final line in lines) {
      if (line.trim() == '#EXT-X-DISCONTINUITY') {
        blocks.add([]);
      } else {
        blocks.last.add(line);
      }
    }
    String group(String line) {
      final uri = baseUri.resolve(line.trim());
      final path = uri.pathSegments.where((p) => p.isNotEmpty).toList();
      return '${uri.host}/${path.length > 1 ? path.first : ''}';
    }

    bool segment(String line) =>
        line.trim().isNotEmpty && !line.trim().startsWith('#');
    final counts = <String, int>{};
    for (final line in lines.where(segment)) {
      final key = group(line);
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final dominant = sorted.isEmpty ? null : sorted.first;
    final total = counts.values.fold<int>(0, (a, b) => a + b);
    final out = <String>[];
    var keptBlocks = 0;
    String? pendingKey;
    String? pendingMap;
    String? activeKey;
    var sequence = BigInt.zero;
    for (final line in lines) {
      if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        sequence =
            BigInt.tryParse(
              line.substring('#EXT-X-MEDIA-SEQUENCE:'.length).trim(),
            ) ??
            BigInt.zero;
        break;
      }
    }
    var removedSegments = false;
    for (final block in blocks) {
      final segments = block.where(segment).toList();
      final remove =
          blocks.length > 1 &&
          dominant != null &&
          dominant.value * 2 > total &&
          segments.isNotEmpty &&
          segments.every((line) => group(line) != dominant.key);
      if (remove) {
        for (final line in block) {
          if (line.startsWith('#EXT-X-KEY:')) {
            pendingKey = _resolveLine(line, baseUri);
            activeKey = pendingKey;
          }
          if (line.startsWith('#EXT-X-MAP:')) {
            pendingMap = _resolveLine(line, baseUri);
          }
        }
        sequence += BigInt.from(segments.length);
        removedSegments = true;
        // Keep global playlist headers even when the first block is an ad.
        if (keptBlocks == 0) {
          out.addAll(
            block.where(
              (line) =>
                  line.startsWith('#EXTM3U') ||
                  line.startsWith('#EXT-X-VERSION:') ||
                  line.startsWith('#EXT-X-TARGETDURATION:') ||
                  line.startsWith('#EXT-X-MEDIA-SEQUENCE:') ||
                  line.startsWith('#EXT-X-PLAYLIST-TYPE:'),
            ),
          );
        }
        continue;
      }
      if (keptBlocks > 0) out.add('#EXT-X-DISCONTINUITY');
      if (pendingKey != null) out.add(pendingKey);
      if (pendingMap != null) out.add(pendingMap);
      pendingKey = null;
      pendingMap = null;
      for (final line in block) {
        final resolved = _resolveLine(line, baseUri);
        if (line.startsWith('#EXT-X-KEY:')) activeKey = resolved;
        if (segment(line)) {
          final key = activeKey;
          if (removedSegments &&
              key != null &&
              key.contains('METHOD=AES-128') &&
              !RegExp(r'(?:^|,)\s*IV=').hasMatch(key)) {
            out.add('$key,IV=0x${sequence.toRadixString(16).padLeft(32, '0')}');
          }
          sequence += BigInt.one;
        }
        out.add(resolved);
      }
      keptBlocks++;
    }
    if (lines.any((line) => line.trim() == '#EXT-X-ENDLIST') &&
        !out.any((line) => line.trim() == '#EXT-X-ENDLIST')) {
      out.add('#EXT-X-ENDLIST');
    }
    return out.join('\n');
  }

  static String _resolveLine(String line, Uri base) {
    final trimmed = line.trim();
    if (trimmed.startsWith('#EXT-X-KEY:') ||
        trimmed.startsWith('#EXT-X-MAP:')) {
      return line.replaceAllMapped(
        RegExp(r'URI="([^"]*)"'),
        (m) => 'URI="${base.resolve(m[1]!)}"',
      );
    }
    if (trimmed.isNotEmpty && !trimmed.startsWith('#')) {
      return base.resolve(trimmed).toString();
    }
    return line;
  }
}
