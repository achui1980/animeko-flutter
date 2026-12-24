// test/domain/media/media_registry_test.dart
import 'dart:io';

import 'package:animeko_flutter/data/agedm/agedm_api.dart';
import 'package:animeko_flutter/data/agedm/agedm_models.dart';
import 'package:animeko_flutter/data/anime1/anime1_api.dart';
import 'package:animeko_flutter/data/anime1/anime1_models.dart';
import 'package:animeko_flutter/data/dilidili/dilidili_api.dart';
import 'package:animeko_flutter/data/dilidili/dilidili_models.dart';
import 'package:animeko_flutter/data/local_database.dart';
import 'package:animeko_flutter/data/omofun/omofun_api.dart';
import 'package:animeko_flutter/data/omofun/omofun_models.dart';
import 'package:animeko_flutter/data/rss/mikan_subject_mapping_repository.dart';
import 'package:animeko_flutter/data/rss/rss_media_source.dart';
import 'package:animeko_flutter/data/settings/playback_preferences_storage.dart';
import 'package:animeko_flutter/data/torrent/torrent_playback_source.dart';
import 'package:animeko_flutter/data/xifan/xifan_api.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:animeko_flutter/data/yinghua/yinghua_api.dart';
import 'package:animeko_flutter/data/yinghua/yinghua_models.dart';
import 'package:animeko_flutter/domain/media/media_registry.dart';
import 'package:animeko_flutter/platform/platform_info.dart';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockAnime1Api extends Mock implements Anime1Api {}

class MockXifanApi extends Mock implements XifanApi {}

class MockYinghuaApi extends Mock implements YinghuaApi {}

class MockDilidiliApi extends Mock implements DilidiliApi {}

class MockAgedmApi extends Mock implements AgedmApi {}

class MockOmofunApi extends Mock implements OmofunApi {}

class MockDio extends Mock implements Dio {}

class MockMikanSubjectMappingRepository extends Mock
    implements MikanSubjectMappingRepository {}

void main() {
  group('Anime1MediaSource', () {
    late MockAnime1Api api;
    late Anime1MediaSource source;

    setUp(() {
      api = MockAnime1Api();
      source = Anime1MediaSource(api);
    });

    test('id and displayName', () {
      expect(source.id, 'anime1');
      expect(source.displayName, 'anime1.me');
    });

    test('search delegates to Anime1Api.searchCategories', () async {
      when(
        () => api.searchCategories('鬼灭之刃'),
      ).thenAnswer((_) async => [const Anime1Category(id: 1, title: '鬼灭之刃')]);
      final result = await source.search('鬼灭之刃');
      expect(result, hasLength(1));
      expect(result.single.title, '鬼灭之刃');
    });

    test(
      "listEpisodes delegates to fetchCategoryEpisodes using the candidate's id",
      () async {
        when(() => api.fetchCategoryEpisodes(87)).thenAnswer(
          (_) async => [
            const Anime1Episode(title: 'ep1', pageUrl: 'https://anime1.me/1'),
          ],
        );
        final result = await source.listEpisodes(
          const Anime1Category(id: 87, title: 'x'),
        );
        expect(result, hasLength(1));
      },
    );

    test(
      "resolvePlayback delegates to resolvePlaybackUrl using the episode's pageUrl",
      () async {
        when(() => api.resolvePlaybackUrl('https://anime1.me/1')).thenAnswer(
          (_) async => const Anime1PlaybackSource(
            url: 'https://video.example.com/a.mp4',
          ),
        );
        final result = await source.resolvePlayback(
          const Anime1Episode(title: 'ep1', pageUrl: 'https://anime1.me/1'),
        );
        expect(result, hasLength(1));
        expect(result.single.url, 'https://video.example.com/a.mp4');
      },
    );
  });

  group('XifanMediaSource', () {
    late MockXifanApi api;
    late XifanMediaSource source;

    setUp(() {
      api = MockXifanApi();
      source = XifanMediaSource(api);
    });

    test('id and displayName', () {
      expect(source.id, 'xifan');
      expect(source.displayName, '稀饭动漫');
    });

    test('search delegates to XifanApi.search', () async {
      when(() => api.search('鬼灭之刃')).thenAnswer(
        (_) async => [
          const XifanBangumi(
            id: 1001,
            title: '鬼灭之刃',
            backend: XifanBackend.htmlMirror,
          ),
        ],
      );
      final result = await source.search('鬼灭之刃');
      expect(result, hasLength(1));
    });

    test(
      'listEpisodes delegates to listEpisodes using the full candidate',
      () async {
        const bangumi = XifanBangumi(
          id: 1001,
          title: 'x',
          backend: XifanBackend.htmlMirror,
        );
        when(() => api.listEpisodes(bangumi)).thenAnswer(
          (_) async => [
            const XifanEpisode(
              title: '第01集',
              backend: XifanBackend.htmlMirror,
              watchPageUrls: ['https://dm1.xfdm.pro/watch/1001/1/1.html'],
            ),
          ],
        );
        final result = await source.listEpisodes(bangumi);
        expect(result, hasLength(1));
      },
    );

    test(
      "resolvePlayback delegates to resolvePlaybackUrl using the full episode",
      () async {
        const episode = XifanEpisode(
          title: '第01集',
          backend: XifanBackend.htmlMirror,
          watchPageUrls: ['https://dm1.xfdm.pro/watch/1001/1/1.html'],
        );
        when(() => api.resolvePlaybackUrl(episode)).thenAnswer(
          (_) async => const [
            XifanPlaybackSource(url: 'https://apn.moedot.net/d/wo/1/a.mp4'),
          ],
        );
        final result = await source.resolvePlayback(episode);
        expect(result, hasLength(1));
        expect(result.single.url, 'https://apn.moedot.net/d/wo/1/a.mp4');
      },
    );
  });

  group('YinghuaMediaSource', () {
    late MockYinghuaApi api;
    late YinghuaMediaSource source;

    setUp(() {
      api = MockYinghuaApi();
      source = YinghuaMediaSource(api);
    });

    test('id and displayName', () {
      expect(source.id, 'yinghua');
      expect(source.displayName, '樱花动漫');
    });

    test('search delegates to YinghuaApi.search', () async {
      when(() => api.search('鬼灭之刃')).thenAnswer(
        (_) async => [const YinghuaBangumi(id: 58802, title: '鬼灭之刃')],
      );
      final result = await source.search('鬼灭之刃');
      expect(result, hasLength(1));
    });

    test(
      "listEpisodes delegates to listEpisodes using the candidate's id",
      () async {
        when(() => api.listEpisodes(58802)).thenAnswer(
          (_) async => [
            const YinghuaEpisode(
              title: '第01集',
              playPageUrls: [
                'https://www.yinghua2.com/index.php/vod/play/id/58802/sid/1/nid/1.html',
              ],
            ),
          ],
        );
        final result = await source.listEpisodes(
          const YinghuaBangumi(id: 58802, title: 'x'),
        );
        expect(result, hasLength(1));
      },
    );

    test(
      "resolvePlayback delegates to resolvePlaybackUrl using the episode's playPageUrls",
      () async {
        when(
          () => api.resolvePlaybackUrl([
            'https://www.yinghua2.com/index.php/vod/play/id/58802/sid/1/nid/1.html',
          ]),
        ).thenAnswer(
          (_) async => const [
            YinghuaPlaybackSource(url: 'https://play.example.com/a.m3u8'),
          ],
        );
        final result = await source.resolvePlayback(
          const YinghuaEpisode(
            title: '第01集',
            playPageUrls: [
              'https://www.yinghua2.com/index.php/vod/play/id/58802/sid/1/nid/1.html',
            ],
          ),
        );
        expect(result, hasLength(1));
        expect(result.single.url, 'https://play.example.com/a.m3u8');
      },
    );
  });

  group('DilidiliMediaSource', () {
    late MockDilidiliApi api;
    late DilidiliMediaSource source;

    setUp(() {
      api = MockDilidiliApi();
      source = DilidiliMediaSource(api);
    });

    test('id and displayName', () {
      expect(source.id, 'dilidili');
      expect(source.displayName, '嘀哩嘀哩');
    });

    test('search delegates to DilidiliApi.search', () async {
      when(() => api.search('海贼王')).thenAnswer(
        (_) async => [const DilidiliAnime(slug: 'one-piece', title: '海贼王')],
      );
      final result = await source.search('海贼王');
      expect(result, hasLength(1));
    });

    test(
      "listEpisodes delegates to listEpisodes using the candidate's slug",
      () async {
        when(() => api.listEpisodes('one-piece')).thenAnswer(
          (_) async => [
            const DilidiliEpisode(
              title: '第1176集',
              watchPageUrl: 'https://dilidili.io/watch/one-piece-ep1176/',
            ),
          ],
        );
        final result = await source.listEpisodes(
          const DilidiliAnime(slug: 'one-piece', title: 'x'),
        );
        expect(result, hasLength(1));
      },
    );

    test(
      "resolvePlayback delegates to resolvePlaybackUrl using the episode's watchPageUrl",
      () async {
        when(
          () => api.resolvePlaybackUrl(
            'https://dilidili.io/watch/one-piece-ep1176/',
          ),
        ).thenAnswer(
          (_) async => const [
            DilidiliPlaybackSource(url: 'https://v.lzcdn31.com/index.m3u8'),
          ],
        );
        final result = await source.resolvePlayback(
          const DilidiliEpisode(
            title: '第1176集',
            watchPageUrl: 'https://dilidili.io/watch/one-piece-ep1176/',
          ),
        );
        expect(result, hasLength(1));
        expect(result.single.url, 'https://v.lzcdn31.com/index.m3u8');
      },
    );
  });

  group('AgedmMediaSource', () {
    late MockAgedmApi api;
    late AgedmMediaSource source;

    setUp(() {
      api = MockAgedmApi();
      source = AgedmMediaSource(api);
    });

    test('id and displayName', () {
      expect(source.id, 'agedm');
      expect(source.displayName, 'AGE动漫');
    });

    test('search delegates to AgedmApi.search', () async {
      when(
        () => api.search('海贼王'),
      ).thenAnswer((_) async => [const AgedmAnime(id: 20000001, title: '海贼王')]);

      final result = await source.search('海贼王');

      expect(result, hasLength(1));
    });

    test(
      "listEpisodes delegates to listEpisodes using the candidate's numeric id",
      () async {
        when(() => api.listEpisodes(20000001)).thenAnswer(
          (_) async => const [AgedmEpisode(title: '第01集', lines: [])],
        );

        final result = await source.listEpisodes(
          const AgedmAnime(id: 20000001, title: 'x'),
        );

        expect(result, hasLength(1));
      },
    );

    test('resolvePlayback delegates to resolvePlayback', () async {
      const episode = AgedmEpisode(
        title: '第01集',
        lines: [
          AgedmLine(
            key: 'hnm3u8',
            label: '红牛',
            playPageUrl: 'https://jx.wuzhoupai.com:8443/m3u8/?url=age_a',
          ),
        ],
      );
      when(() => api.resolvePlayback(episode)).thenAnswer(
        (_) async => const [
          AgedmPlaybackSource(
            url: 'https://hn.bfvvs.com/play/penZrB7e/index.m3u8',
            label: '红牛',
          ),
        ],
      );

      final result = await source.resolvePlayback(episode);

      expect(result, hasLength(1));
      expect(
        result.single.url,
        'https://hn.bfvvs.com/play/penZrB7e/index.m3u8',
      );
    });
  });

  group('OmofunMediaSource', () {
    late MockOmofunApi api;
    late OmofunMediaSource source;

    setUp(() {
      api = MockOmofunApi();
      source = OmofunMediaSource(api);
    });

    test('id and displayName', () {
      expect(source.id, 'omofun');
      expect(source.displayName, 'OmoFun');
    });

    test('search delegates to the api', () async {
      const hit = OmofunCandidate(vodId: '1', title: '葬送的芙莉莲');
      when(() => api.search('葬送的芙莉莲')).thenAnswer((_) async => [hit]);
      expect(await source.search('葬送的芙莉莲', subjectId: 1), [hit]);
    });

    test('listEpisodes passes the vodId', () async {
      const ep = OmofunEpisode(vodId: '1', ep: 1, title: '第01集');
      when(() => api.listEpisodes('1')).thenAnswer((_) async => [ep]);
      expect(
        await source.listEpisodes(
          const OmofunCandidate(vodId: '1', title: 'x'),
        ),
        [ep],
      );
    });

    test('resolvePlayback delegates the episode', () async {
      const ep = OmofunEpisode(vodId: '1', ep: 1, title: '第01集');
      const line = OmofunPlaybackSource(url: 'https://a/i.m3u8', label: 'gszy');
      when(() => api.resolvePlayback(ep)).thenAnswer((_) async => [line]);
      expect(await source.resolvePlayback(ep), [line]);
    });
  });

  test('mediaSourcesProvider returns the default enabled sources', () {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final sources = container.read(mediaSourcesProvider);
    expect(sources.map((s) => s.id), [
      'anime1',
      'xifan',
      'agedm',
      'omofun',
      'dilidili',
      'mikan',
    ]);
  });

  // Guards the *production wiring*, not RssMediaSource itself: dropping
  // either `locator:` or `mappingRepository:` from [mediaSources] leaves
  // `flutter analyze` clean and every other test green, while silently
  // reverting all Mikan searches to the lossy keyword search -- i.e. the
  // exact bug the per-bangumi feed exists to fix.
  test('the registered mikan source is wired with both subject-mapping '
      'collaborators, so it fetches the per-bangumi feed', () async {
    const subjectId = 545008;
    const bangumiId = 4012;
    final feedBody = File(
      'test/fixtures/mikan/rss_bangumi_4012.xml',
    ).readAsStringSync();

    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    final dio = MockDio();
    when(() => dio.get<String>(any())).thenAnswer(
      (_) async => Response<String>(
        data: feedBody,
        requestOptions: RequestOptions(path: '/'),
        statusCode: 200,
      ),
    );

    final mappings = MockMikanSubjectMappingRepository();
    when(
      () => mappings.lookup(subjectId),
    ).thenAnswer((_) async => const CachedMikanMapping(bangumiId));

    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        mikanRssDioProvider.overrideWithValue(dio),
        mikanSubjectMappingRepositoryProvider.overrideWithValue(mappings),
      ],
    );
    addTearDown(container.dispose);

    final mikan = container
        .read(mediaSourcesProvider)
        .firstWhere((s) => s.id == 'mikan');
    await mikan.search('恶女不才，请多关照', subjectId: subjectId);

    final urls = verify(
      () => dio.get<String>(captureAny()),
    ).captured.cast<String>();
    expect(urls, ['https://mikanani.me/RSS/Bangumi?bangumiId=$bangumiId']);
  });

  test(
    'the registered mikan source is wired with PlaybackPreferencesStorage '
    'so user-configured subtitle/resolution preferences take effect',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = PlaybackPreferencesStorage(prefs);
      await storage.setPreferredSubtitleLang('cht');

      const feedBody = '''<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0">
  <channel>
    <title>Mikan Project - 测试动画</title>
    <link>https://mikanani.me/RSS/Search?searchstr=%E6%B5%8B%E8%AF%95%E5%8A%A8%E7%94%BB</link>
    <description>Mikan Project - 测试动画</description>
    <item>
      <guid isPermaLink="false">[ANi] 测试动画 - 01 [1080P][Baha][WEB-DL][AAC AVC][CHS][MP4]</guid>
      <link>https://mikanani.me/Home/Episode/1111111111111111111111111111111111111111</link>
      <title>[ANi] 测试动画 - 01 [1080P][Baha][WEB-DL][AAC AVC][CHS][MP4]</title>
      <description>[ANi] 测试动画 - 01 [500 MB]</description>
      <torrent xmlns="https://mikanani.me/0.1/"><link>https://mikanani.me/Home/Episode/1111111111111111111111111111111111111111</link><contentLength>524288000</contentLength><pubDate>2026-07-05T22:00:00</pubDate></torrent>
      <enclosure url="https://mikanani.me/Download/chs.torrent" length="524288000" type="application/x-bittorrent" />
    </item>
    <item>
      <guid isPermaLink="false">[ANi] 测试动画 - 01 [1080P][Baha][WEB-DL][AAC AVC][CHT][MP4]</guid>
      <link>https://mikanani.me/Home/Episode/2222222222222222222222222222222222222222</link>
      <title>[ANi] 测试动画 - 01 [1080P][Baha][WEB-DL][AAC AVC][CHT][MP4]</title>
      <description>[ANi] 测试动画 - 01 [500 MB]</description>
      <torrent xmlns="https://mikanani.me/0.1/"><link>https://mikanani.me/Home/Episode/2222222222222222222222222222222222222222</link><contentLength>524288000</contentLength><pubDate>2026-07-05T22:05:00</pubDate></torrent>
      <enclosure url="https://mikanani.me/Download/cht.torrent" length="524288000" type="application/x-bittorrent" />
    </item>
  </channel>
</rss>''';

      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final dio = MockDio();
      when(() => dio.get<String>(any())).thenAnswer(
        (_) async => Response<String>(
          data: feedBody,
          requestOptions: RequestOptions(path: '/'),
          statusCode: 200,
        ),
      );

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          mikanRssDioProvider.overrideWithValue(dio),
          playbackPreferencesStorageProvider.overrideWith(
            (ref) async => storage,
          ),
        ],
      );
      addTearDown(container.dispose);

      final mikan = container
          .read(mediaSourcesProvider)
          .firstWhere((s) => s.id == 'mikan');
      final candidates = await mikan.search('测试动画');
      final episodes = await mikan.listEpisodes(candidates.single);
      final lines = await mikan.resolvePlayback(episodes.single);

      expect(
        (lines.first as TorrentPlaybackSource).release.item.title,
        contains('[CHT]'),
      );
    },
  );

  test(
    'mediaSourcesProvider omits mikan on Android where rqbit sidecar is unavailable',
    () {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          platformInfoProvider.overrideWithValue(
            const PlatformInfo(os: 'android', arch: 'arm64'),
          ),
        ],
      );
      addTearDown(container.dispose);

      final sources = container.read(mediaSourcesProvider);
      expect(sources.map((s) => s.id), [
        'anime1',
        'xifan',
        'agedm',
        'omofun',
        'dilidili',
      ]);
    },
  );
}
