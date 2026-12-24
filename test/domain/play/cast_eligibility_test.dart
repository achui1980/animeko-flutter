import 'package:animeko_flutter/data/agedm/agedm_models.dart';
import 'package:animeko_flutter/data/anime1/anime1_models.dart';
import 'package:animeko_flutter/data/dilidili/dilidili_models.dart';
import 'package:animeko_flutter/data/omofun/omofun_models.dart';
import 'package:animeko_flutter/data/rss/rss_media_source.dart';
import 'package:animeko_flutter/data/rss/rss_parser.dart';
import 'package:animeko_flutter/data/torrent/rqbit_engine.dart';
import 'package:animeko_flutter/data/torrent/torrent_playback_source.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:animeko_flutter/data/yinghua/yinghua_models.dart';
import 'package:animeko_flutter/domain/download/local_file_playback_source.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/domain/media/title_parser.dart';
import 'package:animeko_flutter/domain/play/cast_eligibility.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _FakeUnknownSource extends MediaPlaybackSource {
  const _FakeUnknownSource();
  @override
  String get url => 'https://example.com/unknown.m3u8';
  @override
  Map<String, String> get headers => const {};
}

class _MockRqbitEngine extends Mock implements RqbitEngine {}

TorrentPlaybackSource _makeTorrentSource() {
  final release = RssRelease(
    item: const RssItem(
      title: '[Group][Show][01][1080P]',
      torrentUrl: 'https://mikan.tangbai.cc/Download/x/x.torrent',
      contentLength: 1000,
    ),
    parsed: parseTitle('[Group][Show][01][1080P]'),
  );
  return TorrentPlaybackSource(release: release, engine: _MockRqbitEngine());
}

void main() {
  group('isCastable', () {
    test(
      'direct HTTP sources are castable across platforms regardless of lanProxyAvailable',
      () {
        const directSources = <MediaPlaybackSource>[
          XifanPlaybackSource(url: 'https://example.com/a.m3u8'),
          AgedmPlaybackSource(url: 'https://example.com/a.m3u8', label: null),
          OmofunPlaybackSource(url: 'https://example.com/a.m3u8', label: null),
          YinghuaPlaybackSource(url: 'https://example.com/a.m3u8'),
          DilidiliPlaybackSource(url: 'https://example.com/a.m3u8'),
        ];

        for (final source in directSources) {
          expect(
            isDirectCastable(source),
            isTrue,
            reason: '${source.runtimeType}',
          );
          expect(
            isLanProxyCastable(source),
            isFalse,
            reason: '${source.runtimeType}',
          );
          expect(isCastable(source), isTrue, reason: '${source.runtimeType}');
          expect(
            isCastable(source, lanProxyAvailable: true),
            isTrue,
            reason: '${source.runtimeType}',
          );
          expect(
            isCastable(source, lanProxyAvailable: false),
            isTrue,
            reason: '${source.runtimeType}',
          );
        }
      },
    );

    test('loopback HTTP sources route via LAN proxy when available', () {
      const loopbackSources = <MediaPlaybackSource>[
        DilidiliPlaybackSource(url: 'http://127.0.0.1:54321/hls/abc.m3u8'),
        XifanPlaybackSource(url: 'http://localhost:8080/stream.m3u8'),
        YinghuaPlaybackSource(url: 'http://[::1]:8080/stream.m3u8'),
      ];

      for (final source in loopbackSources) {
        expect(isDirectCastable(source), isFalse);
        expect(isLanProxyCastable(source), isTrue);
        expect(isCastable(source, lanProxyAvailable: true), isTrue);
        expect(isCastable(source, lanProxyAvailable: false), isFalse);
      }
    });

    test('anime1 requires an available LAN proxy', () {
      const anime1 = Anime1PlaybackSource(url: 'https://example.com/a.mp4');
      expect(isDirectCastable(anime1), isFalse);
      expect(isLanProxyCastable(anime1), isTrue);
      expect(isCastable(anime1), isTrue);
      expect(isCastable(anime1, lanProxyAvailable: true), isTrue);
      expect(isCastable(anime1, lanProxyAvailable: false), isFalse);
    });

    test('local files require an available LAN proxy', () {
      const local = LocalFilePlaybackSource('/tmp/a.mp4');
      expect(isDirectCastable(local), isFalse);
      expect(isLanProxyCastable(local), isTrue);
      expect(isCastable(local), isTrue);
      expect(isCastable(local, lanProxyAvailable: true), isTrue);
      expect(isCastable(local, lanProxyAvailable: false), isFalse);
    });

    test(
      'torrent sources require an available LAN proxy without reading unprepared url',
      () {
        final torrent = _makeTorrentSource();
        expect(isDirectCastable(torrent), isFalse);
        expect(isLanProxyCastable(torrent), isTrue);
        expect(isCastable(torrent), isTrue);
        expect(isCastable(torrent, lanProxyAvailable: true), isTrue);
        expect(isCastable(torrent, lanProxyAvailable: false), isFalse);
      },
    );

    test('returns false for unknown source types and non-HTTP URLs', () {
      expect(isDirectCastable(const _FakeUnknownSource()), isFalse);
      expect(isLanProxyCastable(const _FakeUnknownSource()), isFalse);
      expect(isCastable(const _FakeUnknownSource()), isFalse);

      const emptyXifan = XifanPlaybackSource(url: '');
      expect(isDirectCastable(emptyXifan), isFalse);
      expect(isLanProxyCastable(emptyXifan), isFalse);
      expect(isCastable(emptyXifan), isFalse);

      const fileAnime1 = Anime1PlaybackSource(url: 'file:///tmp/a.mp4');
      expect(isDirectCastable(fileAnime1), isFalse);
      expect(isLanProxyCastable(fileAnime1), isFalse);
      expect(isCastable(fileAnime1), isFalse);
    });
  });

  group('selectCastableSource', () {
    test('returns null for empty candidate list', () {
      expect(selectCastableSource(const []), isNull);
    });

    test('prefers active candidate at preferredIndex when direct-castable', () {
      const first = XifanPlaybackSource(url: 'https://example.com/line1.m3u8');
      const second = AgedmPlaybackSource(
        url: 'https://example.com/line2.m3u8',
        label: '线路2',
      );
      expect(
        selectCastableSource(
          const [first, second],
          preferredIndex: 1,
          lanProxyAvailable: false,
        ),
        same(second),
      );
    });

    test(
      'upgrades LAN-proxied active candidate (LocalFile / Torrent) to direct network sibling',
      () {
        const local = LocalFilePlaybackSource('/tmp/downloaded.mp4');
        final torrent = _makeTorrentSource();
        const xifan = XifanPlaybackSource(url: 'https://example.com/ep1.m3u8');
        const agedm = AgedmPlaybackSource(
          url: 'https://example.com/ep1-agedm.m3u8',
          label: null,
        );

        expect(
          selectCastableSource(const [local, xifan], preferredIndex: 0),
          same(xifan),
        );
        expect(
          selectCastableSource([torrent, agedm], preferredIndex: 0),
          same(agedm),
        );
      },
    );

    test(
      'falls back to LAN-proxied candidate when no direct candidate exists and lanProxyAvailable is true',
      () {
        const local = LocalFilePlaybackSource('/tmp/a.mp4');
        const anime1 = Anime1PlaybackSource(url: 'https://example.com/a.mp4');
        final torrent = _makeTorrentSource();

        expect(
          selectCastableSource(const [local, anime1], preferredIndex: 1),
          same(anime1),
        );
        expect(
          selectCastableSource([local, torrent], preferredIndex: 1),
          same(torrent),
        );
        expect(
          selectCastableSource(const [
            _FakeUnknownSource(),
            local,
          ], preferredIndex: 0),
          same(local),
        );
      },
    );

    test(
      'returns null when only LAN-proxied candidates exist and lanProxyAvailable is false',
      () {
        const local = LocalFilePlaybackSource('/tmp/downloaded.mp4');
        const anime1 = Anime1PlaybackSource(url: 'https://example.com/ep1.mp4');
        final torrent = _makeTorrentSource();

        expect(
          selectCastableSource(
            [local, anime1, torrent],
            preferredIndex: 0,
            lanProxyAvailable: false,
          ),
          isNull,
        );
      },
    );
  });
}
