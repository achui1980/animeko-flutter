import 'package:animeko_flutter/data/agedm/agedm_models.dart';
import 'package:animeko_flutter/data/anime1/anime1_models.dart';
import 'package:animeko_flutter/data/dilidili/dilidili_models.dart';
import 'package:animeko_flutter/data/omofun/omofun_models.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:animeko_flutter/data/yinghua/yinghua_models.dart';
import 'package:animeko_flutter/domain/download/local_file_playback_source.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/play/cast_eligibility.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeUnknownSource extends MediaPlaybackSource {
  const _FakeUnknownSource();
  @override
  String get url => 'https://example.com/unknown.m3u8';
  @override
  Map<String, String> get headers => const {};
}

void main() {
  group('isCastable', () {
    test('returns true for xifan', () {
      expect(
        isCastable(
          const XifanPlaybackSource(url: 'https://example.com/a.m3u8'),
        ),
        isTrue,
      );
    });

    test('returns true for agedm', () {
      expect(
        isCastable(
          const AgedmPlaybackSource(
            url: 'https://example.com/a.m3u8',
            label: null,
          ),
        ),
        isTrue,
      );
    });

    test('returns true for omofun', () {
      expect(
        isCastable(
          const OmofunPlaybackSource(
            url: 'https://example.com/a.m3u8',
            label: null,
          ),
        ),
        isTrue,
      );
    });

    test('returns true for yinghua', () {
      expect(
        isCastable(
          const YinghuaPlaybackSource(url: 'https://example.com/a.m3u8'),
        ),
        isTrue,
      );
    });

    test('returns true for dilidili', () {
      expect(
        isCastable(
          const DilidiliPlaybackSource(url: 'https://example.com/a.m3u8'),
        ),
        isTrue,
      );
    });

    test('loopback sanitized dilidili playlist routes via LAN proxy', () {
      const loopbackDilidili = DilidiliPlaybackSource(
        url: 'http://127.0.0.1:54321/hls/abc.m3u8',
      );
      expect(isDirectCastable(loopbackDilidili), isFalse);
      expect(isLanProxyCastable(loopbackDilidili), isTrue);
      expect(isCastable(loopbackDilidili, isMacOS: () => true), isTrue);
      expect(
        isCastable(
          loopbackDilidili,
          isMacOS: () => true,
          lanProxyAvailable: false,
        ),
        isFalse,
      );
    });

    test('anime1 requires an available LAN proxy', () {
      expect(
        isCastable(
          const Anime1PlaybackSource(url: 'https://example.com/a.mp4'),
        ),
        isTrue,
      );
      expect(
        isCastable(
          const Anime1PlaybackSource(url: 'https://example.com/a.mp4'),
          isMacOS: () => true,
          lanProxyAvailable: false,
        ),
        isFalse,
      );
    });

    test('local files require an available LAN proxy', () {
      expect(
        isCastable(
          const LocalFilePlaybackSource('/tmp/a.mp4'),
          isMacOS: () => true,
        ),
        isTrue,
      );
      expect(
        isCastable(
          const LocalFilePlaybackSource('/tmp/a.mp4'),
          isMacOS: () => true,
          lanProxyAvailable: false,
        ),
        isFalse,
      );
    });

    test('returns false for any other/unknown source type', () {
      expect(isCastable(const _FakeUnknownSource()), isFalse);
    });

    test(
      'returns false for an otherwise-castable source when not on macOS',
      () {
        expect(
          isCastable(
            const XifanPlaybackSource(url: 'https://example.com/a.m3u8'),
            isMacOS: () => false,
          ),
          isFalse,
        );
      },
    );

    test('returns true for a castable source when on macOS', () {
      expect(
        isCastable(
          const XifanPlaybackSource(url: 'https://example.com/a.m3u8'),
          isMacOS: () => true,
        ),
        isTrue,
      );
    });
  });

  group('selectCastableSource', () {
    test('prefers direct candidates then preferred proxy candidates', () {
      const local = LocalFilePlaybackSource('/tmp/a.mp4');
      const anime1 = Anime1PlaybackSource(url: 'https://example.com/a.mp4');
      const remote = XifanPlaybackSource(url: 'https://example.com/a.mp4');
      expect(
        selectCastableSource(
          const [local, anime1],
          preferredIndex: 1,
          isMacOS: () => true,
        ),
        same(anime1),
      );
      expect(
        selectCastableSource(
          const [local, anime1, remote],
          preferredIndex: 1,
          isMacOS: () => true,
        ),
        same(remote),
      );
      expect(isDirectCastable(const _FakeUnknownSource()), isFalse);
      expect(isLanProxyCastable(const _FakeUnknownSource()), isFalse);
      expect(isCastable(local, isMacOS: () => false), isFalse);
    });
    test('returns preferred candidate when it is castable', () {
      const first = XifanPlaybackSource(url: 'https://example.com/line1.m3u8');
      const second = XifanPlaybackSource(url: 'https://example.com/line2.m3u8');
      expect(
        selectCastableSource(
          const [first, second],
          preferredIndex: 1,
          isMacOS: () => true,
        ),
        same(second),
      );
    });

    test(
      'falls back to first castable network candidate when preferred candidate is a local downloaded file',
      () {
        const local = LocalFilePlaybackSource('/tmp/downloaded.mp4');
        const remote = XifanPlaybackSource(url: 'https://example.com/ep1.m3u8');
        expect(
          selectCastableSource(
            const [local, remote],
            preferredIndex: 0,
            isMacOS: () => true,
          ),
          same(remote),
        );
      },
    );

    test('returns null when no candidate is castable or not on macOS', () {
      const local = LocalFilePlaybackSource('/tmp/downloaded.mp4');
      const anime1 = Anime1PlaybackSource(url: 'https://example.com/ep1.mp4');
      expect(
        selectCastableSource(
          const [local, anime1],
          preferredIndex: 0,
          isMacOS: () => true,
          lanProxyAvailable: false,
        ),
        isNull,
      );
      expect(
        selectCastableSource(
          const [XifanPlaybackSource(url: 'https://example.com/ep1.m3u8')],
          preferredIndex: 0,
          isMacOS: () => false,
        ),
        isNull,
      );
    });
  });
}
