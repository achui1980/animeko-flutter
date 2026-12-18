import 'dart:convert';
import 'dart:io';

import 'package:animeko_flutter/data/anime1/anime1_models.dart';
import 'package:animeko_flutter/data/play/lan_cast_proxy_server.dart';
import 'package:animeko_flutter/domain/download/local_file_playback_source.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:flutter_test/flutter_test.dart';

class _UnpreparedSource extends MediaPlaybackSource {
  _UnpreparedSource(this.preparedUrl);
  final String preparedUrl;
  bool prepared = false;
  @override
  Map<String, String> get headers => {};
  @override
  String get url {
    if (!prepared) throw StateError('unprepared');
    return preparedUrl;
  }

  @override
  Future<String> prepare() async {
    prepared = true;
    return preparedUrl;
  }
}

void main() {
  late Directory dir;
  late LanCastProxyServer proxy;
  late HttpClient client;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('lan_cast_test_');
    proxy = LanCastProxyServer(resolveLanIp: () async => '127.0.0.1');
    client = HttpClient();
  });
  tearDown(() async {
    client.close(force: true);
    await proxy.stop();
    await dir.delete(recursive: true);
  });

  test('serves HEAD and RFC range requests for local files', () async {
    final file = File('${dir.path}/video.mp4');
    await file.writeAsBytes(List.generate(10, (i) => i));
    final url = Uri.parse(
      (await proxy.registerSource(LocalFilePlaybackSource(file.path)))!,
    );
    final head = await (await client.openUrl('HEAD', url)).close();
    expect(head.statusCode, 200);
    expect(head.headers.contentLength, 10);
    await head.drain<void>();
    final request = await client.getUrl(url);
    request.headers.set('Range', 'bytes=2-5');
    final response = await request.close();
    expect(response.statusCode, 206);
    expect(response.headers.value('content-range'), 'bytes 2-5/10');
    expect(response.headers.value('accept-ranges'), 'bytes');
    expect(await response.expand((x) => x).toList(), [2, 3, 4, 5]);
  });

  test('rewrites local HLS key and segment and blocks traversal', () async {
    await File('${dir.path}/playlist.m3u8').writeAsString(
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\nsegment.ts\n',
    );
    await File('${dir.path}/key.bin').writeAsString('key');
    await File('${dir.path}/segment.ts').writeAsString('segment');
    final url = Uri.parse(
      (await proxy.registerSource(LocalFilePlaybackSource(dir.path)))!,
    );
    final response = await (await client.getUrl(url)).close();
    final manifest = await utf8.decoder.bind(response).join();
    expect(manifest, contains('/file/key.bin'));
    expect(manifest, contains('/file/segment.ts'));
    final keyPath = RegExp(r'URI="([^"]+)"').firstMatch(manifest)!.group(1)!;
    final key = await (await client.getUrl(url.resolve(keyPath))).close();
    expect(await utf8.decoder.bind(key).join(), 'key');
    final traversal = url.replace(
      path:
          '${url.path.substring(0, url.path.indexOf('/file/'))}/file/%2e%2e%2fsecret',
    );
    final forbidden = await (await client.getUrl(traversal)).close();
    expect(forbidden.statusCode, isNot(200));
    await forbidden.drain<void>();
  });

  test('proxies HLS resources with headers and forwards range', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    final observed = <String>[];
    upstream.listen((request) async {
      observed.add(
        '${request.uri.path}|${request.headers.value('cookie')}|${request.headers.value('range')}',
      );
      if (request.uri.path == '/index.m3u8') {
        request.response.headers.contentType = ContentType(
          'application',
          'vnd.apple.mpegurl',
        );
        request.response.write(
          '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.bin"\nsegment.ts\n',
        );
      } else {
        request.response.statusCode = request.headers.value('range') == null
            ? 200
            : 206;
        request.response.write('data');
      }
      await request.response.close();
    });
    final url = Uri.parse(
      (await proxy.registerSource(
        Anime1PlaybackSource(
          url: 'http://127.0.0.1:${upstream.port}/index.m3u8',
          headers: const {'Cookie': 'secret'},
        ),
      ))!,
    );
    final manifest = await utf8.decoder
        .bind(await (await client.getUrl(url)).close())
        .join();
    final keyPath = RegExp(r'URI="([^"]+)"').firstMatch(manifest)!.group(1)!;
    final segmentPath = manifest
        .split('\n')
        .firstWhere((line) => line.startsWith('/session/'));
    expect(
      await utf8.decoder
          .bind(await (await client.getUrl(url.resolve(keyPath))).close())
          .join(),
      'data',
    );
    final req = await client.getUrl(url.resolve(segmentPath));
    req.headers.set('Range', 'bytes=0-3');
    final segment = await req.close();
    expect(segment.statusCode, 206);
    await segment.drain<void>();
    expect(observed, contains('/key.bin|secret|null'));
    expect(observed, contains('/segment.ts|secret|bytes=0-3'));
  });

  test('does not start without a LAN address', () async {
    final unavailable = LanCastProxyServer(resolveLanIp: () async => null);
    addTearDown(unavailable.stop);
    expect(
      await unavailable.registerSource(const LocalFilePlaybackSource('/tmp/a')),
      isNull,
    );
  });

  test('prepares an HTTP source before registering it', () async {
    final source = _UnpreparedSource('http://127.0.0.1:1234/video');
    expect(await proxy.registerSource(source), isNotNull);
    expect(source.prepared, isTrue);
  });

  test('rejects invalid ranges and serves suffix ranges', () async {
    final file = File('${dir.path}/video.mp4');
    await file.writeAsString('0123456789');
    final url = Uri.parse(
      (await proxy.registerSource(LocalFilePlaybackSource(file.path)))!,
    );
    final suffix = await client.getUrl(url);
    suffix.headers.set('range', 'bytes=-3');
    final partial = await suffix.close();
    expect(partial.statusCode, 206);
    expect(await utf8.decoder.bind(partial).join(), '789');
    final invalid = await client.getUrl(url);
    invalid.headers.set('range', 'bytes=20-30');
    final response = await invalid.close();
    expect(response.statusCode, 416);
    expect(response.headers.value('content-range'), 'bytes */10');
    await response.drain<void>();
  });

  test('a single video session cannot read sibling files', () async {
    final file = File('${dir.path}/video.mp4');
    await file.writeAsString('video');
    await File('${dir.path}/secret.txt').writeAsString('secret');
    final url = Uri.parse(
      (await proxy.registerSource(LocalFilePlaybackSource(file.path)))!,
    );
    final sibling = await (await client.getUrl(
      url.resolve('secret.txt'),
    )).close();
    expect(sibling.statusCode, isNot(200));
    await sibling.drain<void>();
  });

  test('can serve a new upstream session after stopping', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((r) async {
      r.response.write('ok');
      await r.response.close();
    });
    final source = Anime1PlaybackSource(
      url: 'http://127.0.0.1:${upstream.port}/file',
      headers: const {},
    );
    await proxy.registerSource(source);
    await proxy.stop();
    final url = Uri.parse((await proxy.registerSource(source))!);
    final result = await (await client.getUrl(url)).close();
    expect(result.statusCode, 200);
    expect(await utf8.decoder.bind(result).join(), 'ok');
  });

  test('resolves HLS resources relative to redirected playlist', () async {
    final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => upstream.close(force: true));
    upstream.listen((r) async {
      if (r.uri.path == '/index.m3u8') {
        r.response.redirect(Uri.parse('/nested/playlist.m3u8'));
      } else if (r.uri.path == '/nested/playlist.m3u8') {
        r.response.headers.set('content-type', 'application/vnd.apple.mpegurl');
        r.response.write('#EXTM3U\nsegment.ts\n');
        await r.response.close();
      } else {
        r.response.write(r.uri.path);
        await r.response.close();
      }
    });
    final source = Anime1PlaybackSource(
      url: 'http://127.0.0.1:${upstream.port}/index.m3u8',
      headers: const {},
    );
    final url = Uri.parse((await proxy.registerSource(source))!);
    final manifest = await utf8.decoder
        .bind(await (await client.getUrl(url)).close())
        .join();
    final segment = manifest
        .split('\n')
        .firstWhere((line) => line.startsWith('/session/'));
    final result = await (await client.getUrl(url.resolve(segment))).close();
    expect(await utf8.decoder.bind(result).join(), '/nested/segment.ts');
  });
}
