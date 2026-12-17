import 'dart:async';

import 'package:animeko_flutter/data/subject/subject_episode_models.dart';
import 'package:animeko_flutter/domain/media/media_registry.dart';
import 'package:animeko_flutter/domain/media/media_source.dart';
import 'package:animeko_flutter/ui/subject/episode_playback_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _FakeCandidate implements MediaCandidate {
  const _FakeCandidate(this.sourceId, this.title, {this.id});
  @override
  final String sourceId;
  @override
  final String title;
  final String? id;
}

class _FakeEpisode implements MediaEpisode {
  const _FakeEpisode({required this.sourceId, required this.title});
  @override
  final String sourceId;
  @override
  final String title;
}

class MockMediaSource extends Mock implements MediaSource {}

void main() {
  setUpAll(() {
    registerFallbackValue(const _FakeCandidate('fallback', 'fallback'));
  });

  const episode = SubjectEpisode(
    episodeId: 1,
    sort: 1,
    ep: '1',
    type: 'MAIN',
    name: 'EN',
    nameCn: '第1集',
    airdate: '2023-09-29',
  );

  Widget wrap(Widget child, {required List<Override> overrides}) {
    return ProviderScope(
      overrides: overrides,
      child: MaterialApp(home: Scaffold(body: child)),
    );
  }

  testWidgets(
    'shows a loading indicator while the merged list is still loading',
    (tester) async {
      final source = MockMediaSource();
      when(() => source.id).thenReturn('anime1');
      when(() => source.displayName).thenReturn('anime1.me');
      // A never-completing Future, not `Future.delayed`: `flutter_test`
      // asserts no `Timer` is left pending when a test ends, and this
      // test intentionally never lets the search settle within it.
      when(
        () => source.search(any(), subjectId: any(named: 'subjectId')),
      ).thenAnswer((_) => Completer<List<MediaCandidate>>().future);

      await tester.pumpWidget(
        wrap(
          const EpisodePlaybackSheet(
            subjectId: 1,
            subjectName: '目标番剧',
            ordinalIndex: 0,
            episode: episode,
          ),
          overrides: [
            mediaSourcesProvider.overrideWithValue([source]),
          ],
        ),
      );

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    },
  );

  testWidgets('shows "暂无播放源" when no source has an episode at this position', (
    tester,
  ) async {
    final source = MockMediaSource();
    when(() => source.id).thenReturn('anime1');
    when(() => source.displayName).thenReturn('anime1.me');
    when(
      () => source.search(any(), subjectId: any(named: 'subjectId')),
    ).thenAnswer((_) async => const []);

    await tester.pumpWidget(
      wrap(
        const EpisodePlaybackSheet(
          subjectId: 1,
          subjectName: '目标番剧',
          ordinalIndex: 0,
          episode: episode,
        ),
        overrides: [
          mediaSourcesProvider.overrideWithValue([source]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('暂无播放源'), findsOneWidget);
  });

  testWidgets('shows one row with a 播放 button for a matched source', (
    tester,
  ) async {
    final source = MockMediaSource();
    when(() => source.id).thenReturn('anime1');
    when(() => source.displayName).thenReturn('anime1.me');
    when(
      () => source.search('目标番剧', subjectId: 1),
    ).thenAnswer((_) async => [const _FakeCandidate('anime1', '目标番剧')]);
    when(() => source.listEpisodes(any())).thenAnswer(
      (_) async => [const _FakeEpisode(sourceId: 'anime1', title: '第1集')],
    );

    await tester.pumpWidget(
      wrap(
        const EpisodePlaybackSheet(
          subjectId: 1,
          subjectName: '目标番剧',
          ordinalIndex: 0,
          episode: episode,
        ),
        overrides: [
          mediaSourcesProvider.overrideWithValue([source]),
        ],
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('anime1.me'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '播放'), findsOneWidget);
  });

  testWidgets(
    'aligns by parsed episode number and updates match live when adjusting offset (±1 / 重置)',
    (tester) async {
      final source = MockMediaSource();
      when(() => source.id).thenReturn('anime1');
      when(() => source.displayName).thenReturn('anime1.me');
      when(
        () => source.search('目标番剧', subjectId: 1),
      ).thenAnswer((_) async => [const _FakeCandidate('anime1', '目标番剧')]);
      // Source includes a leading 第00集 before 第01集 and 第02集.
      when(() => source.listEpisodes(any())).thenAnswer(
        (_) async => const [
          _FakeEpisode(sourceId: 'anime1', title: '第00集'),
          _FakeEpisode(sourceId: 'anime1', title: '第01集'),
          _FakeEpisode(sourceId: 'anime1', title: '第02集'),
        ],
      );

      await tester.pumpWidget(
        wrap(
          const EpisodePlaybackSheet(
            subjectId: 1,
            subjectName: '目标番剧',
            ordinalIndex: 0,
            episode: SubjectEpisode(
              episodeId: 10,
              sort: 1,
              ep: '1',
              type: 'MAIN',
              name: 'EP1',
              nameCn: '旅途的起点',
              airdate: '2023-09-29',
            ),
          ),
          overrides: [
            mediaSourcesProvider.overrideWithValue([source]),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Smart number matching selects 第01集 instead of index-0 第00集.
      expect(find.text('第01集'), findsOneWidget);
      expect(find.byIcon(Icons.tune_rounded), findsOneWidget);
      expect(find.text('片源校准'), findsOneWidget);

      // Open calibration dialog.
      await tester.tap(find.text('片源校准'));
      await tester.pumpAndSettle();

      expect(find.text('偏移: 0 集'), findsOneWidget);

      // Tap +1 -> offset becomes +1, sheet switches to 第02集.
      await tester.tap(find.text('+1'));
      await tester.pumpAndSettle();
      expect(find.text('偏移: +1 集'), findsOneWidget);
      expect(find.text('第02集'), findsOneWidget);

      // Tap -1 twice -> offset becomes -1, sheet switches to 第00集.
      await tester.tap(find.text('-1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('-1'));
      await tester.pumpAndSettle();
      expect(find.text('偏移: -1 集'), findsOneWidget);
      expect(find.text('第00集'), findsOneWidget);

      // Tap 重置(0) -> offset returns to 0, sheet switches back to 第01集.
      await tester.tap(find.text('重置(0)'));
      await tester.pumpAndSettle();
      expect(find.text('偏移: 0 集'), findsOneWidget);
      expect(find.text('第01集'), findsOneWidget);
    },
  );

  testWidgets(
    'supports manual keyword search, candidate rebinding, and restoring automatic matching',
    (tester) async {
      final source = MockMediaSource();
      when(() => source.id).thenReturn('agedm');
      when(() => source.displayName).thenReturn('AGE动漫');

      const manualCandidate = _FakeCandidate('agedm', '手动搜到的番剧', id: 'cand-99');
      when(
        () => source.search('找不到的译名', subjectId: 1),
      ).thenAnswer((_) async => const []);
      when(
        () => source.search('原名关键字', subjectId: 1),
      ).thenAnswer((_) async => const [manualCandidate]);
      when(() => source.listEpisodes(manualCandidate)).thenAnswer(
        (_) async => const [_FakeEpisode(sourceId: 'agedm', title: '手动源第01集')],
      );

      await tester.pumpWidget(
        wrap(
          const EpisodePlaybackSheet(
            subjectId: 1,
            subjectName: '找不到的译名',
            ordinalIndex: 0,
            episode: SubjectEpisode(
              episodeId: 1,
              sort: 1,
              ep: '1',
              type: 'MAIN',
              name: 'EP1',
              nameCn: '第一话标题',
              airdate: '2023-09-29',
            ),
          ),
          overrides: [
            mediaSourcesProvider.overrideWithValue([source]),
          ],
        ),
      );
      await tester.pumpAndSettle();

      // Initially no source matched, but 片源校准 entry is still available.
      expect(find.text('暂无播放源'), findsOneWidget);
      expect(find.text('片源校准'), findsOneWidget);

      await tester.tap(find.text('片源校准'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '原名关键字');
      await tester.tap(find.text('搜索'));
      await tester.pumpAndSettle();

      expect(find.text('手动搜到的番剧'), findsOneWidget);

      // Tap candidate to bind it.
      await tester.tap(find.text('手动搜到的番剧'));
      await tester.pumpAndSettle();

      expect(find.textContaining('手动搜到的番剧'), findsWidgets);
      expect(find.text('恢复自动匹配'), findsOneWidget);
      expect(find.text('手动源第01集'), findsOneWidget);

      // Restore automatic matching -> clears binding and goes back to 暂无播放源.
      await tester.tap(find.text('恢复自动匹配'));
      await tester.pumpAndSettle();

      expect(find.text('恢复自动匹配'), findsNothing);
      expect(find.text('暂无播放源'), findsOneWidget);
    },
  );
}
