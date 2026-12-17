import 'package:animeko_flutter/data/xifan/xifan_api.dart';
import 'package:animeko_flutter/data/xifan/xifan_models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:riverpod/riverpod.dart';

class MockDio extends Mock implements Dio {}

void main() {
  late MockDio dio;
  late MockDio supabaseDio;
  late XifanApi api;

  setUp(() {
    dio = MockDio();
    supabaseDio = MockDio();
    api = XifanApi(dio, supabaseDio);
  });

  Response<String> htmlResponse(String body) {
    return Response(
      data: body,
      requestOptions: RequestOptions(path: '/'),
      statusCode: 200,
    );
  }

  Response<List<dynamic>> supabaseSearchResponse(
    List<Map<String, dynamic>> rows,
  ) {
    return Response(
      data: rows,
      requestOptions: RequestOptions(path: '/'),
      statusCode: 200,
    );
  }

  Response<Map<String, dynamic>> supabasePlaybackResponse(
    Map<String, dynamic> body,
  ) {
    return Response(
      data: body,
      requestOptions: RequestOptions(path: '/'),
      statusCode: 200,
    );
  }

  void stubEmptyHtmlSearch() {
    when(
      () => dio.get<String>(
        any(),
        queryParameters: any(named: 'queryParameters'),
        options: any(named: 'options'),
      ),
    ).thenAnswer(
      (_) async => htmlResponse('<html><body>no results</body></html>'),
    );
  }

  group('search (Supabase primary)', () {
    test('returns Supabase results tagged backend=supabase, without touching '
        'dm1.xfdm.pro at all', () async {
      when(
        () => supabaseDio.post<List<dynamic>>(
          'https://api.xifanacg.com/rest/v1/rpc/search_animes',
          data: {'search_term': '穹庐下的魔女'},
        ),
      ).thenAnswer(
        (_) async => supabaseSearchResponse([
          {'id': 3384, 'title': '穹庐下的魔女'},
        ]),
      );

      final results = await api.search('穹庐下的魔女');

      expect(results, hasLength(1));
      expect(results.single.id, 3384);
      expect(results.single.title, '穹庐下的魔女');
      expect(results.single.backend, XifanBackend.supabase);
      verifyNever(
        () => dio.get<String>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      );
    });

    test('ignores rows missing a valid numeric id or string title', () async {
      when(
        () => supabaseDio.post<List<dynamic>>(any(), data: any(named: 'data')),
      ).thenAnswer(
        (_) async => supabaseSearchResponse([
          {'id': 'not-an-int', 'title': '坏数据'},
          {'id': 3384, 'title': '穹庐下的魔女'},
        ]),
      );

      final results = await api.search('x');

      expect(results, hasLength(1));
      expect(results.single.id, 3384);
    });
  });

  group('search (dm1.xfdm.pro fallback)', () {
    // Real dm1.xfdm.pro/anime.xifanacg.com search-result markup (captured
    // live, 2026-09-01): each result's title lives in a `.thumb-txt`
    // element and its detail-page link lives in a separate `.thumb-menu
    // > a` element, in matching order -- NOT nested inside one common
    // container (unverified assumption: index-pairing is used here
    // because no single enclosing element was confirmed live; adjust if
    // this proves wrong once manually re-verified against the real
    // site).
    const searchResultsHtml = '''
<html><body>
  <div class="thumb-content"><div class="thumb-txt cor4 hide">鬼灭之刃</div></div>
  <div class="thumb-menu"><a target="_self" href="/bangumi/1001.html" class="button cr3">播放正片</a></div>
  <div class="thumb-content"><div class="thumb-txt cor4 hide">鬼灭之刃 无限城篇</div></div>
  <div class="thumb-menu"><a target="_self" href="/bangumi/1050.html" class="button cr3">播放正片</a></div>
</body></html>
''';

    test('falls back to dm1.xfdm.pro when Supabase throws', () async {
      when(
        () => supabaseDio.post<List<dynamic>>(any(), data: any(named: 'data')),
      ).thenThrow(DioException(requestOptions: RequestOptions(path: '/rpc')));
      when(
        () => dio.get<String>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => htmlResponse(searchResultsHtml));

      final results = await api.search('鬼灭之刃');

      expect(results, hasLength(2));
      expect(results[0].id, 1001);
      expect(results[0].title, '鬼灭之刃');
      expect(results[0].backend, XifanBackend.htmlMirror);
      expect(results[1].id, 1050);
      expect(results[1].title, '鬼灭之刃 无限城篇');
    });

    test('falls back to dm1.xfdm.pro when Supabase returns nothing', () async {
      when(
        () => supabaseDio.post<List<dynamic>>(any(), data: any(named: 'data')),
      ).thenAnswer((_) async => supabaseSearchResponse(const []));
      when(
        () => dio.get<String>(
          'https://dm1.xfdm.pro/search.html',
          queryParameters: {'wd': '鬼灭之刃'},
          options: any(named: 'options'),
        ),
      ).thenAnswer((_) async => htmlResponse(searchResultsHtml));

      final results = await api.search('鬼灭之刃');

      expect(results, hasLength(2));
    });

    test('returns an empty list when both Supabase and dm1.xfdm.pro have '
        'nothing', () async {
      when(
        () => supabaseDio.post<List<dynamic>>(any(), data: any(named: 'data')),
      ).thenAnswer((_) async => supabaseSearchResponse(const []));
      stubEmptyHtmlSearch();

      final results = await api.search('nonexistent');

      expect(results, isEmpty);
    });

    test('skips a link whose href has no numeric bangumi ID', () async {
      when(
        () => supabaseDio.post<List<dynamic>>(any(), data: any(named: 'data')),
      ).thenAnswer((_) async => supabaseSearchResponse(const []));
      when(
        () => dio.get<String>(
          any(),
          queryParameters: any(named: 'queryParameters'),
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => htmlResponse('''
<html><body>
  <div class="thumb-content"><div class="thumb-txt cor4 hide">无效结果</div></div>
  <div class="thumb-menu"><a href="/some-other-page.html">无效</a></div>
</body></html>
'''),
      );

      final results = await api.search('anything');

      expect(results, isEmpty);
    });
  });

  group('listEpisodes (Supabase backend)', () {
    const bangumi = XifanBangumi(
      id: 3416,
      title: '恶女不才',
      backend: XifanBackend.supabase,
    );

    // Simplified real RSC payload shape (reverse-engineered 2026-09-10):
    // the code only regex-matches this literal field sequence, it never
    // parses the surrounding RSC stream as JSON. The same episode object
    // can legitimately appear more than once in the raw stream (React
    // Server Components re-serialize shared references), so results
    // must be de-duplicated by id.
    const rscBody =
        '{"id":122517,"kind":"main","title":"第01集","available_at":null,'
        '"release_date":null,"episode_number":1,"stale_update_eligible_at":null}'
        '{"id":123603,"kind":"main","title":"第02集","available_at":null,'
        '"release_date":null,"episode_number":2,"stale_update_eligible_at":null}'
        '{"id":122517,"kind":"main","title":"第01集","available_at":null,'
        '"release_date":null,"episode_number":1,"stale_update_eligible_at":null}';

    test(
      'sends an RSC request to next.xifanacg.com and parses+dedupes episodes',
      () async {
        when(
          () => supabaseDio.get<String>(
            'https://next.xifanacg.com/anime/3416',
            options: any(named: 'options'),
          ),
        ).thenAnswer((_) async => htmlResponse(rscBody));

        final episodes = await api.listEpisodes(bangumi);

        expect(episodes, hasLength(2));
        expect(episodes[0].title, '第01集');
        expect(episodes[0].backend, XifanBackend.supabase);
        expect(episodes[0].supabaseEpisodeId, 122517);
        expect(episodes[0].watchPageUrls, isEmpty);
        expect(episodes[1].title, '第02集');
        expect(episodes[1].supabaseEpisodeId, 123603);
      },
    );

    test('sends the RSC request header', () async {
      when(
        () => supabaseDio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer((_) async => htmlResponse(rscBody));

      await api.listEpisodes(bangumi);

      final captured = verify(
        () => supabaseDio.get<String>(
          any(),
          options: captureAny(named: 'options'),
        ),
      ).captured;
      final options = captured.single as Options;
      expect(options.headers?['RSC'], '1');
    });

    test('sorts episodes ascending by episode_number regardless of stream '
        'order', () async {
      const outOfOrderBody =
          '{"id":2,"kind":"main","title":"第02集","episode_number":2}'
          '{"id":1,"kind":"main","title":"第01集","episode_number":1}';
      when(
        () => supabaseDio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer((_) async => htmlResponse(outOfOrderBody));

      final episodes = await api.listEpisodes(bangumi);

      expect(episodes.map((e) => e.supabaseEpisodeId), [1, 2]);
    });

    test('returns an empty list when there is no episode data', () async {
      when(
        () => supabaseDio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer((_) async => htmlResponse('no episodes here'));

      final episodes = await api.listEpisodes(bangumi);

      expect(episodes, isEmpty);
    });
  });

  group('listEpisodes (dm1.xfdm.pro backend)', () {
    const bangumi = XifanBangumi(
      id: 1001,
      title: 'x',
      backend: XifanBackend.htmlMirror,
    );

    // Real bangumi detail-page markup (captured live, 2026-09-01): a
    // bangumi page can offer several lines (e.g. "稀饭新番主线-1"/"-2",
    // "稀饭备用-1"), each its own `<ul class="anthology-list-play">`
    // sibling under `.anthology-list-box`, with its own separate episode
    // list. Episodes with the same title across lines are merged into
    // one XifanEpisode with an ordered list of URLs (first-seen line
    // first); 第01集 and 第02集 both appear in line-1 and line-2, so both
    // merge to two URLs each.
    const detailPageHtml = '''
<html><body>
  <div class="anthology">
    <div class="anthology-tab"><a>稀饭新番主线-1</a><a>稀饭新番主线-2</a></div>
    <div class="anthology-list-box">
      <ul class="anthology-list-play">
        <li><a class="hide this-link" href="/watch/1001/1/1.html">第01集</a></li>
        <li><a class="hide this-link" href="/watch/1001/1/2.html">第02集</a></li>
      </ul>
      <ul class="anthology-list-play">
        <li><a class="hide this-link" href="/watch/1001/2/1.html">第01集</a></li>
        <li><a class="hide this-link" href="/watch/1001/2/2.html">第02集</a></li>
      </ul>
    </div>
  </div>
</body></html>
''';

    test('fetches https://dm1.xfdm.pro/bangumi/<id>.html', () async {
      when(
        () => dio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer((_) async => htmlResponse('<html><body></body></html>'));

      await api.listEpisodes(bangumi);

      verify(
        () => dio.get<String>(
          'https://dm1.xfdm.pro/bangumi/1001.html',
          options: any(named: 'options'),
        ),
      ).called(1);
    });

    test(
      'merges episodes with the same title across anthology-list-play lists',
      () async {
        when(
          () => dio.get<String>(any(), options: any(named: 'options')),
        ).thenAnswer((_) async => htmlResponse(detailPageHtml));

        final episodes = await api.listEpisodes(bangumi);

        expect(episodes, hasLength(2));

        // 第01集 exists in both line-1 and line-2: merged into one episode
        // with both URLs, first-seen line (line-1) first.
        expect(episodes[0].title, '第01集');
        expect(episodes[0].backend, XifanBackend.htmlMirror);
        expect(episodes[0].watchPageUrls, [
          'https://dm1.xfdm.pro/watch/1001/1/1.html',
          'https://dm1.xfdm.pro/watch/1001/2/1.html',
        ]);

        // 第02集 exists in both line-1 and line-2 too: same merge pattern.
        expect(episodes[1].title, '第02集');
        expect(episodes[1].watchPageUrls, [
          'https://dm1.xfdm.pro/watch/1001/1/2.html',
          'https://dm1.xfdm.pro/watch/1001/2/2.html',
        ]);
      },
    );

    test(
      'keeps an episode with a single-URL entry when it only exists in one list',
      () async {
        when(
          () => dio.get<String>(any(), options: any(named: 'options')),
        ).thenAnswer(
          (_) async => htmlResponse('''
<html><body>
  <div class="anthology-list-box">
    <ul class="anthology-list-play">
      <li><a class="hide this-link" href="/watch/1001/1/1.html">第01集</a></li>
      <li><a class="hide this-link" href="/watch/1001/1/3.html">第03集</a></li>
    </ul>
    <ul class="anthology-list-play">
      <li><a class="hide this-link" href="/watch/1001/2/1.html">第01集</a></li>
    </ul>
  </div>
</body></html>
'''),
        );

        final episodes = await api.listEpisodes(bangumi);

        expect(episodes, hasLength(2));
        expect(episodes[0].title, '第01集');
        expect(episodes[0].watchPageUrls, [
          'https://dm1.xfdm.pro/watch/1001/1/1.html',
          'https://dm1.xfdm.pro/watch/1001/2/1.html',
        ]);

        // 第03集 only exists in line-1: single-URL entry.
        expect(episodes[1].title, '第03集');
        expect(episodes[1].watchPageUrls, [
          'https://dm1.xfdm.pro/watch/1001/1/3.html',
        ]);
      },
    );

    test(
      'returns an empty list when the page has no anthology-list-play',
      () async {
        const emptyBangumi = XifanBangumi(
          id: 9999,
          title: 'x',
          backend: XifanBackend.htmlMirror,
        );
        when(
          () => dio.get<String>(any(), options: any(named: 'options')),
        ).thenAnswer(
          (_) async => htmlResponse('<html><body>no episodes</body></html>'),
        );

        final episodes = await api.listEpisodes(emptyBangumi);

        expect(episodes, isEmpty);
      },
    );
  });

  group('resolvePlaybackUrl (Supabase backend)', () {
    const episode = XifanEpisode(
      title: '第01集',
      backend: XifanBackend.supabase,
      supabaseEpisodeId: 122517,
    );

    test('POSTs {action: fallback, episode_id} and collects every '
        'candidates[].url', () async {
      when(
        () => supabaseDio.post<Map<String, dynamic>>(
          'https://api.xifanacg.com/functions/v1/issue-web-playback',
          data: {'action': 'fallback', 'episode_id': 122517},
        ),
      ).thenAnswer(
        (_) async => supabasePlaybackResponse({
          'ok': true,
          'url': 'https://apn.moedot.net/d/wo/2607/RE12.mp4',
          'candidates': [
            {
              'source_id': 4,
              'source_code': 'xfxf1',
              'url': 'https://apn.moedot.net/d/wo/2607/RE12.mp4',
            },
            {
              'source_id': 1,
              'source_code': 'AL',
              'url': 'https://play.xfvod.pro:8088/temp/2607/RE12.mp4',
            },
            {
              'source_id': 2,
              'source_code': 'CS',
              'url': 'https://dl.playxf.top/新番/2607/12/RE12.m3u8',
            },
          ],
        }),
      );

      final sources = await api.resolvePlaybackUrl(episode);

      expect(sources, hasLength(3));
      expect(sources[0].url, 'https://apn.moedot.net/d/wo/2607/RE12.mp4');
      expect(sources[1].url, 'https://play.xfvod.pro:8088/temp/2607/RE12.mp4');
      expect(sources[2].url, 'https://dl.playxf.top/新番/2607/12/RE12.m3u8');
      expect(sources.every((s) => s.headers.isEmpty), isTrue);
    });

    test('skips a candidate missing a url', () async {
      when(
        () => supabaseDio.post<Map<String, dynamic>>(
          any(),
          data: any(named: 'data'),
        ),
      ).thenAnswer(
        (_) async => supabasePlaybackResponse({
          'candidates': [
            {'source_id': 1},
            {'source_id': 2, 'url': 'https://example.com/ok.mp4'},
          ],
        }),
      );

      final sources = await api.resolvePlaybackUrl(episode);

      expect(sources, hasLength(1));
      expect(sources.single.url, 'https://example.com/ok.mp4');
    });

    test(
      'throws FormatException when there are no usable candidates',
      () async {
        when(
          () => supabaseDio.post<Map<String, dynamic>>(
            any(),
            data: any(named: 'data'),
          ),
        ).thenAnswer(
          (_) async => supabasePlaybackResponse({'candidates': <dynamic>[]}),
        );

        expect(() => api.resolvePlaybackUrl(episode), throwsFormatException);
      },
    );
  });

  group('resolvePlaybackUrl (dm1.xfdm.pro backend)', () {
    // Real watch-page script content (captured live, 2026-09-01),
    // simplified: `player_aaaa` is a JSON-like object containing a
    // *nested* `vod_data` object -- extraction must brace-balance, not
    // stop at the first `}`.
    String watchPageHtml(String encrypt, String url) =>
        '''
<html><body>
<script>
var player_aaaa={"flag":"play","encrypt":$encrypt,"trysee":0,"points":0,
"link":"/watch/1001/1/1.html","link_next":"/watch/1001/1/2.html","link_pre":"",
"vod_data":{"vod_name":"鬼灭之刃","vod_actor":"","vod_director":"","vod_class":""},
"url":"$url","url_next":"","from":"xfxf1","server":"no","note":"","id":"1001","sid":1,"nid":1}
</script>
</body></html>
''';

    XifanEpisode htmlEpisode(List<String> urls) => XifanEpisode(
      title: '第01集',
      backend: XifanBackend.htmlMirror,
      watchPageUrls: urls,
    );

    test('encrypt=0 (or "0"): uses the url as-is', () async {
      when(
        () => dio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer(
        (_) async => htmlResponse(
          watchPageHtml('0', 'https://apn.moedot.net/d/wo/1/a.mp4'),
        ),
      );

      final sources = await api.resolvePlaybackUrl(
        htmlEpisode(['https://dm1.xfdm.pro/watch/1001/1/1.html']),
      );

      expect(sources, hasLength(1));
      expect(sources.single.url, 'https://apn.moedot.net/d/wo/1/a.mp4');
      expect(sources.single.headers, isEmpty);
    });

    test('encrypt=1: percent-decodes the url', () async {
      when(
        () => dio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer(
        (_) async => htmlResponse(
          watchPageHtml('1', 'https%3A%2F%2Fexample.com%2Fvideo.mp4'),
        ),
      );

      final sources = await api.resolvePlaybackUrl(
        htmlEpisode(['https://dm1.xfdm.pro/watch/1001/1/1.html']),
      );

      expect(sources, hasLength(1));
      expect(sources.single.url, 'https://example.com/video.mp4');
    });

    test('encrypt=2: base64-decodes then percent-decodes the url', () async {
      when(
        () => dio.get<String>(any(), options: any(named: 'options')),
      ).thenAnswer(
        (_) async => htmlResponse(
          watchPageHtml('2', 'aHR0cHM6Ly9leGFtcGxlLmNvbS92aWRlby5tcDQ='),
        ),
      );

      final sources = await api.resolvePlaybackUrl(
        htmlEpisode(['https://dm1.xfdm.pro/watch/1001/1/1.html']),
      );

      expect(sources, hasLength(1));
      expect(sources.single.url, 'https://example.com/video.mp4');
    });

    test(
      'throws FormatException when there is no player_aaaa variable',
      () async {
        when(
          () => dio.get<String>(any(), options: any(named: 'options')),
        ).thenAnswer(
          (_) async => htmlResponse('<html><body>no player here</body></html>'),
        );

        expect(
          () => api.resolvePlaybackUrl(
            htmlEpisode(['https://dm1.xfdm.pro/watch/1001/1/1.html']),
          ),
          throwsFormatException,
        );
      },
    );

    test(
      'throws FormatException when player_aaaa has no "url" field',
      () async {
        when(
          () => dio.get<String>(any(), options: any(named: 'options')),
        ).thenAnswer(
          (_) async => htmlResponse('''
<html><body><script>
var player_aaaa={"flag":"play","encrypt":0,"vod_data":{"vod_name":"x"}}
</script></body></html>
'''),
        );

        expect(
          () => api.resolvePlaybackUrl(
            htmlEpisode(['https://dm1.xfdm.pro/watch/1001/1/1.html']),
          ),
          throwsFormatException,
        );
      },
    );

    const primaryUrl = 'https://dm1.xfdm.pro/watch/1001/1/1.html';
    const fallbackUrl = 'https://dm1.xfdm.pro/watch/1001/2/1.html';

    test(
      'skips a candidate that throws and returns the successful one',
      () async {
        when(
          () => dio.get<String>(primaryUrl, options: any(named: 'options')),
        ).thenThrow(
          DioException(requestOptions: RequestOptions(path: primaryUrl)),
        );
        when(
          () => dio.get<String>(fallbackUrl, options: any(named: 'options')),
        ).thenAnswer(
          (_) async => htmlResponse(
            watchPageHtml('1', 'https%3A%2F%2Fexample.com%2Ffallback.mp4'),
          ),
        );

        final sources = await api.resolvePlaybackUrl(
          htmlEpisode([primaryUrl, fallbackUrl]),
        );

        expect(sources, hasLength(1));
        expect(sources.single.url, 'https://example.com/fallback.mp4');
      },
    );

    test(
      'throws FormatException when every candidate fails to resolve',
      () async {
        when(
          () => dio.get<String>(primaryUrl, options: any(named: 'options')),
        ).thenAnswer(
          (_) async => htmlResponse('<html><body>no player here</body></html>'),
        );
        when(
          () => dio.get<String>(fallbackUrl, options: any(named: 'options')),
        ).thenThrow(
          DioException(requestOptions: RequestOptions(path: fallbackUrl)),
        );

        expect(
          () => api.resolvePlaybackUrl(htmlEpisode([primaryUrl, fallbackUrl])),
          throwsFormatException,
        );
      },
    );
  });

  test('xifanApiProvider builds a XifanApi backed by xifanDioProvider', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final api = container.read(xifanApiProvider);
    expect(api, isA<XifanApi>());
  });

  test('xifanDioProvider sets a non-empty User-Agent header', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final dio = container.read(xifanDioProvider);
    expect(dio.options.headers['User-Agent'], isNotEmpty);
  });

  test('xifanSupabaseDioProvider uses the current public apikey', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final dio = container.read(xifanSupabaseDioProvider);
    expect(
      dio.options.headers['apikey'],
      'sb_publishable_OBIVAWACIX6lPXrO98_z24_HcsmalkA',
    );
  });
}
