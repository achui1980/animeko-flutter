import 'package:animeko_flutter/data/dilidili/hls_playlist_sanitizer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('resolves key, map and segment references', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key.key"\n'
      '#EXT-X-MAP:URI="init.mp4"\n#EXTINF:4,\npart.ts\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(result, contains('URI="https://vod.example/path/key.key"'));
    expect(result, contains('URI="https://vod.example/path/init.mp4"'));
    expect(result, contains('https://vod.example/path/part.ts'));
  });

  test('removes a minority discontinuity block but keeps content', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXTINF:2,\nhttps://ad.example/ad.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n'
      '#EXTINF:4,\nc.ts\n#EXT-X-ENDLIST\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(result, isNot(contains('ad.example')));
    expect(result, contains('https://vod.example/path/a.ts'));
    expect(result, contains('#EXT-X-ENDLIST'));
  });

  test(
    'preserves active encryption and initialization after removing an ad',
    () {
      final result = HlsPlaylistSanitizer.sanitize(
        '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="key",IV=0x1\n'
        '#EXT-X-MAP:URI="init.mp4"\n#EXTINF:2,\nhttps://ad.example/ad.ts\n'
        '#EXT-X-DISCONTINUITY\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n',
        Uri.parse('https://vod.example/path/index.m3u8'),
      );
      expect(result, contains('URI="https://vod.example/path/key"'));
      expect(result, contains('URI="https://vod.example/path/init.mp4"'));
      expect(result, isNot(contains('ad.example')));
    },
  );
  test('strips leading ad and preserves original implicit IV sequence', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:42\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="key"\n#EXTINF:2,\nhttps://ad.example/ad.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(result, isNot(contains('https://ad.example/ad.ts')));
    expect(result, contains('#EXT-X-MEDIA-SEQUENCE:42'));
    expect(result, contains('IV=0x0000000000000000000000000000002b'));
    expect(result, contains('IV=0x0000000000000000000000000000002c'));
  });

  test('preserves implicit IV after middle ad and rotates keys', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXT-X-KEY:METHOD=AES-128,URI="first.key"\n'
      '#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:2,\nhttps://ad.example/ad.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXT-X-KEY:METHOD=AES-128,URI="second.key"\n'
      '#EXTINF:4,\nc.ts\n#EXTINF:4,\nd.ts\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(result, isNot(contains('ad.example')));
    expect(
      result,
      contains(
        'URI="https://vod.example/path/second.key",IV=0x00000000000000000000000000000003',
      ),
    );
    expect(
      result,
      contains(
        'URI="https://vod.example/path/second.key",IV=0x00000000000000000000000000000004',
      ),
    );
    expect(
      result,
      isNot(contains('URI="https://vod.example/path/first.key",IV=')),
    );
  });

  test('tracks implicit, clear and explicit encryption after an ad', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:9\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="first.key"\n'
      '#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:2,\nhttps://ad.example/ad.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:4,\nc.ts\n'
      '#EXT-X-KEY:METHOD=NONE\n#EXTINF:4,\nd.ts\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="last.key",IV=0x9\n#EXTINF:4,\ne.ts\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(
      result,
      contains('first.key",IV=0x0000000000000000000000000000000c'),
    );
    expect(
      result,
      contains(
        '#EXT-X-KEY:METHOD=NONE\n#EXTINF:4,\nhttps://vod.example/path/d.ts',
      ),
    );
    expect(
      result,
      contains('last.key",IV=0x9\n#EXTINF:4,\nhttps://vod.example/path/e.ts'),
    );
  });

  test('preserves end marker when the final block is an ad', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:2,\nhttps://ad.example/ad.ts\n#EXT-X-ENDLIST\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(result, isNot(contains('ad.example')));
    expect(result, contains('#EXT-X-ENDLIST'));
  });
}
