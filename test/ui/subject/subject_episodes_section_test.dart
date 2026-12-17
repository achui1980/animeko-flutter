import 'package:animeko_flutter/data/auth/secure_token_storage.dart';
import 'package:animeko_flutter/data/subject/bangumi_episode_collection_api.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/media/media_registry.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/ui/subject/subject_episodes_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockSubjectApi extends Mock implements SubjectApi {}

class MockSecureTokenStorage extends Mock implements SecureTokenStorage {}

class MockBangumiEpisodeCollectionApi extends Mock
    implements BangumiEpisodeCollectionApi {}

const episodes = [
  SubjectEpisode(
    episodeId: 11,
    sort: 1,
    ep: '1',
    type: 'MAIN',
    name: 'One',
    nameCn: '第一话',
    airdate: '2026-07-12',
  ),
  SubjectEpisode(
    episodeId: 12,
    sort: 2,
    ep: '2',
    type: 'MAIN',
    name: 'Two',
    nameCn: '第二话',
    airdate: '2026-07-19',
  ),
  SubjectEpisode(
    episodeId: 13,
    sort: 3,
    ep: '3',
    type: 'MAIN',
    name: 'Three',
    nameCn: '第三话',
    airdate: '2099-01-01',
  ),
];

SubjectDetail detailWith(List<SubjectEpisode>? eps) => SubjectDetail(
  id: 1,
  name: 'A',
  nameCn: 'A-cn',
  summary: '',
  airDate: '2026-07-12',
  tags: const [],
  selfRating: const SelfRating(score: 0, tags: [], isPrivate: false),
  episodes: eps,
);

Widget wrap(Widget child, {required List<Override> overrides}) {
  return ProviderScope(
    overrides: overrides,
    child: MaterialApp(home: Scaffold(body: child)),
  );
}

void main() {
  late MockSubjectApi api;

  /// 覆盖 `mediaSourcesProvider` 为空列表：这样 `SubjectEpisodesController`
  /// 不会去打真实的爬虫源，网格会稳定落在「无源但可点」的状态。
  late List<Override> overrides;

  setUp(() {
    api = MockSubjectApi();
    overrides = [
      subjectApiProvider.overrideWithValue(api),
      mediaSourcesProvider.overrideWithValue(const <MediaSource>[]),
    ];
  });

  testWidgets('renders the 选集 header with the progress text', (tester) async {
    when(
      () => api.getSubject(1),
    ).thenAnswer((_) async => detailWith(episodes.toList()));

    await tester.pumpWidget(
      wrap(
        SubjectEpisodesSection(
          subjectId: 1,
          subjectName: 'A',
          now: DateTime(2026, 7, 20),
        ),
        overrides: overrides,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('选集'), findsOneWidget);
    expect(find.text('连载至 02 · 预定全 3 话'), findsOneWidget);
  });

  testWidgets('renders one button per episode', (tester) async {
    when(
      () => api.getSubject(1),
    ).thenAnswer((_) async => detailWith(episodes.toList()));

    await tester.pumpWidget(
      wrap(
        const SubjectEpisodesSection(subjectId: 1, subjectName: 'A'),
        overrides: overrides,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('01'), findsOneWidget);
    expect(find.text('02'), findsOneWidget);
    expect(find.text('03'), findsOneWidget);
  });

  testWidgets('hides itself when there are no main episodes', (tester) async {
    when(() => api.getSubject(1)).thenAnswer((_) async => detailWith(const []));

    await tester.pumpWidget(
      wrap(
        const SubjectEpisodesSection(subjectId: 1, subjectName: 'A'),
        overrides: overrides,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('选集'), findsNothing);
  });

  testWidgets('shows a retry view when the episode list fails', (tester) async {
    when(() => api.getSubject(1)).thenThrow(Exception('network error'));

    await tester.pumpWidget(
      wrap(
        const SubjectEpisodesSection(subjectId: 1, subjectName: 'A'),
        overrides: overrides,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('加载剧集列表失败'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
  });

  testWidgets('tapping an episode opens the playback sheet', (tester) async {
    when(
      () => api.getSubject(1),
    ).thenAnswer((_) async => detailWith(episodes.toList()));

    await tester.pumpWidget(
      wrap(
        const SubjectEpisodesSection(subjectId: 1, subjectName: 'A'),
        overrides: overrides,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('01'));
    await tester.pumpAndSettle();

    expect(find.text('暂无播放源'), findsOneWidget);
  });

  testWidgets('hides watched summary when X == 0, then shows 已看 X / Y 集 after '
      'marking episodes via quick menu', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tokenStorage = MockSecureTokenStorage();
    when(() => tokenStorage.readSession()).thenAnswer((_) async => null);
    final bgmApi = MockBangumiEpisodeCollectionApi();
    when(
      () => api.getSubject(1),
    ).thenAnswer((_) async => detailWith(episodes.toList()));

    await tester.pumpWidget(
      wrap(
        const SubjectEpisodesSection(subjectId: 1, subjectName: 'A'),
        overrides: [
          ...overrides,
          secureTokenStorageProvider.overrideWithValue(tokenStorage),
          bangumiEpisodeCollectionApiProvider.overrideWithValue(bgmApi),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('已看'), findsNothing);

    // Long-press 02 -> 看到本集（含之前集数）
    await tester.longPress(find.text('02'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('看到本集（含之前集数）'));
    await tester.pumpAndSettle();

    expect(find.text('已看 2 / 3 集'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('episode-watched-badge-11')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('episode-watched-badge-12')),
      findsOneWidget,
    );

    // Long-press 01 -> 撤销标记
    await tester.longPress(find.text('01'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('撤销标记'));
    await tester.pumpAndSettle();

    expect(find.text('已看 1 / 3 集'), findsOneWidget);
  });
}
