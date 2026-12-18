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
  test('does not shift implicit AES segment IVs by removing an ad', () {
    final result = HlsPlaylistSanitizer.sanitize(
      '#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:42\n'
      '#EXT-X-KEY:METHOD=AES-128,URI="key"\n#EXTINF:2,\nhttps://ad.example/ad.ts\n'
      '#EXT-X-DISCONTINUITY\n#EXTINF:4,\na.ts\n#EXTINF:4,\nb.ts\n',
      Uri.parse('https://vod.example/path/index.m3u8'),
    );
    expect(result, contains('https://ad.example/ad.ts'));
    expect(result, contains('#EXT-X-MEDIA-SEQUENCE:42'));
  });
}
