import 'dart:async';

import 'package:animeko_flutter/data/schedule/schedule_api.dart';
import 'package:animeko_flutter/data/schedule/season_models.dart';
import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:animeko_flutter/data/subject/collection_type.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/schedule/schedule_controller.dart';
import 'package:animeko_flutter/domain/schedule/schedule_subject_score.dart';
import 'package:animeko_flutter/domain/schedule/season_guide_controller.dart';
import 'package:animeko_flutter/domain/subject/my_collections_controller.dart';
import 'package:animeko_flutter/domain/subject_card.dart';
import 'package:animeko_flutter/ui/common/anime_cover_card.dart';
import 'package:animeko_flutter/ui/common/tag_chip.dart';
import 'package:animeko_flutter/ui/schedule/schedule_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _MockSubjectApi extends Mock implements SubjectApi {}

class _MockScheduleApi extends Mock implements ScheduleApi {}

class _MockSearchApi extends Mock implements SearchApi {}

class _FakeScheduleController extends ScheduleController {
  _FakeScheduleController(this._days);

  final List<ScheduleDay> _days;

  @override
  Future<List<ScheduleDay>> build() async => _days;
}

class _FailingScheduleController extends ScheduleController {
  @override
  Future<List<ScheduleDay>> build() => Future.error(Exception('boom'));
}

class _FakeAuthController extends AuthController {
  _FakeAuthController(this._initial);

  final AuthState _initial;

  @override
  AuthState build() => _initial;
}

class _FakeDoingCollectionsController extends MyCollectionsController {
  _FakeDoingCollectionsController(this._page);

  final MyCollectionsPage _page;

  @override
  Future<MyCollectionsPage> build({required CollectionType? type}) async =>
      _page;
}

class _SequenceScheduleController extends ScheduleController {
  _SequenceScheduleController(this._onBuild);

  final Future<List<ScheduleDay>> Function() _onBuild;

  @override
  Future<List<ScheduleDay>> build() => _onBuild();
}

class _SequenceDoingCollectionsController extends MyCollectionsController {
  _SequenceDoingCollectionsController(this._onBuild);

  final Future<MyCollectionsPage> Function() _onBuild;

  @override
  Future<MyCollectionsPage> build({required CollectionType? type}) =>
      _onBuild();
}

Widget _wrap(
  List<ScheduleDay> days, {
  List<Override> overrides = const [],
  Override? scoreProviderOverride,
}) {
  return ProviderScope(
    overrides: [
      scheduleControllerProvider.overrideWith(
        () => _FakeScheduleController(days),
      ),
      scoreProviderOverride ??
          scheduleSubjectScoreProvider.overrideWith(
            (ref, subjectId) => Future.value(null),
          ),
      ...overrides,
    ],
    child: const MaterialApp(home: ScheduleScreen()),
  );
}

void main() {
  test('formats an episode number and local airing time', () {
    final airingTime = DateTime(2026, 8, 28, 22, 5).toUtc().toIso8601String();

    expect(
      formatScheduleEpisodeMetadata(episodeSort: '1', airingTime: airingTime),
      '第1话 · 22:05',
    );
  });

  test('keeps a fractional episode number in airing metadata', () {
    final airingTime = DateTime(2026, 8, 28, 22).toUtc().toIso8601String();

    expect(
      formatScheduleEpisodeMetadata(episodeSort: '3.5', airingTime: airingTime),
      '第3.5话 · 22:00',
    );
  });

  test('omits malformed or incomplete airing metadata', () {
    expect(
      formatScheduleEpisodeMetadata(
        episodeSort: null,
        airingTime: '2026-08-28T22:00:00Z',
      ),
      isNull,
    );
    expect(
      formatScheduleEpisodeMetadata(episodeSort: '1', airingTime: 'not-a-time'),
      isNull,
    );
    expect(
      formatScheduleEpisodeMetadata(episodeSort: '1', airingTime: '2026-08-28'),
      isNull,
    );
    expect(
      formatScheduleEpisodeMetadata(
        episodeSort: '1',
        airingTime: '2026-08-28T22:00:00',
      ),
      isNull,
    );
    expect(
      formatScheduleEpisodeMetadata(
        episodeSort: 'NaN',
        airingTime: '2026-08-28T22:00:00Z',
      ),
      isNull,
    );
  });

  testWidgets(
    'shows each day\'s subjects directly in a horizontal row, with no expand/collapse interaction',
    (tester) async {
      await tester.pumpWidget(
        _wrap(
          [
            ScheduleDay(
              date: '2024-01-01',
              subjects: [
                SubjectCard(
                  id: 1,
                  name: 'Foo',
                  imageUrl: 'https://example.com/1.png',
                  episodeSort: '1',
                  airingTime: DateTime(
                    2024,
                    1,
                    1,
                    22,
                  ).toUtc().toIso8601String(),
                ),
              ],
            ),
          ],
          scoreProviderOverride: scheduleSubjectScoreProvider(
            1,
          ).overrideWith((ref) async => '7.8'),
        ),
      );
      await tester.pumpAndSettle();

      // The item is already visible -- no tap/expand needed, and there must
      // be no ExpansionTile left in the tree at all.
      expect(find.byType(AnimeCoverCard), findsOneWidget);
      expect(find.text('Foo'), findsOneWidget);
      expect(find.text('第1话 · 22:00'), findsOneWidget);
      expect(find.bySemanticsLabel('评分 7.8'), findsOneWidget);
      expect(find.byType(ExpansionTile), findsNothing);
      expect(
        tester.widget<ListView>(find.byType(ListView).last).scrollDirection,
        Axis.horizontal,
      );
    },
  );

  testWidgets('does not show a score badge for a subject without an id', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(
        const [
          ScheduleDay(
            date: '2024-01-01',
            subjects: [SubjectCard(id: null, name: 'Unidentified')],
          ),
        ],
        scoreProviderOverride: scheduleSubjectScoreProvider.overrideWith((
          ref,
          subjectId,
        ) {
          throw StateError('A null-ID subject must not read its score');
        }),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel(RegExp(r'^评分 ')), findsNothing);
  });

  testWidgets('omits a previous score badge while its refreshed score loads', (
    tester,
  ) async {
    final refreshedScore = Completer<String?>();
    var requestCount = 0;
    await tester.pumpWidget(
      _wrap(
        const [
          ScheduleDay(
            date: '2024-01-01',
            subjects: [SubjectCard(id: 1, name: 'Foo')],
          ),
        ],
        scoreProviderOverride: scheduleSubjectScoreProvider(1).overrideWith((
          ref,
        ) {
          requestCount++;
          return requestCount == 1
              ? Future.value('7.8')
              : refreshedScore.future;
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('评分 7.8'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ScheduleScreen)),
    );
    container.invalidate(scheduleSubjectScoreProvider(1));
    container.read(scheduleSubjectScoreProvider(1));
    await tester.pump();

    expect(find.text('Foo'), findsOneWidget);
    expect(find.bySemanticsLabel('评分 7.8'), findsNothing);
  });

  testWidgets('omits a previous score badge when its refreshed score errors', (
    tester,
  ) async {
    var requestCount = 0;
    await tester.pumpWidget(
      _wrap(
        const [
          ScheduleDay(
            date: '2024-01-01',
            subjects: [SubjectCard(id: 1, name: 'Foo')],
          ),
        ],
        scoreProviderOverride: scheduleSubjectScoreProvider(1).overrideWith((
          ref,
        ) {
          requestCount++;
          return requestCount == 1
              ? Future.value('7.8')
              : Future<String?>.error(StateError('score unavailable'));
        }),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('评分 7.8'), findsOneWidget);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(ScheduleScreen)),
    );
    container.invalidate(scheduleSubjectScoreProvider(1));
    container.read(scheduleSubjectScoreProvider(1));
    await tester.pump();
    await tester.pump();

    expect(find.text('Foo'), findsOneWidget);
    expect(find.bySemanticsLabel('评分 7.8'), findsNothing);
  });

  testWidgets('formats the date header in a readable Chinese format', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrap(const [
        // 2024-01-01 was a Monday.
        ScheduleDay(
          date: '2024-01-01',
          subjects: [SubjectCard(id: 1, name: 'Foo')],
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('1月1日 星期一'), findsOneWidget);
  });

  testWidgets('marks today\'s date with a 今天 tag', (tester) async {
    final today = todayDateString(DateTime.now());
    await tester.pumpWidget(
      _wrap([
        ScheduleDay(
          date: today,
          subjects: const [SubjectCard(id: 1, name: 'Foo')],
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('今天'), findsOneWidget);
    expect(find.byType(TagChip), findsOneWidget);
  });

  testWidgets('does not mark a non-today date with a 今天 tag', (tester) async {
    await tester.pumpWidget(
      _wrap(const [
        ScheduleDay(
          date: '2000-01-01',
          subjects: [SubjectCard(id: 1, name: 'Foo')],
        ),
      ]),
    );
    await tester.pumpAndSettle();

    expect(find.text('今天'), findsNothing);
    expect(find.byType(TagChip), findsNothing);
  });

  testWidgets('AppBar shows the collection action', (tester) async {
    await tester.pumpWidget(_wrap(const []));
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.history), findsOneWidget);
  });

  testWidgets('AppBar title is 追番日历', (tester) async {
    await tester.pumpWidget(_wrap(const []));
    await tester.pumpAndSettle();

    expect(find.text('追番日历'), findsOneWidget);
  });

  testWidgets('shows localized Chinese error message when schedule fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleControllerProvider.overrideWith(
            _FailingScheduleController.new,
          ),
        ],
        child: const MaterialApp(home: ScheduleScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('加载新番时间表失败：'), findsOneWidget);
  });

  testWidgets(
    'positions on today by default, shows 回到今天 after switching weekday, and jumps back to today',
    (tester) async {
      final now = DateTime.now();
      final days = [
        for (var i = -1; i <= 5; i++)
          ScheduleDay(
            date: todayDateString(now.add(Duration(days: i))),
            subjects: [SubjectCard(id: i + 10, name: 'Anime day $i')],
          ),
      ];
      final todayStr = todayDateString(now);
      final targetDate = todayDateString(now.add(const Duration(days: 4)));
      final todayLabel = formatScheduleShortWeekday(todayStr);
      final targetLabel = formatScheduleShortWeekday(targetDate);

      await tester.pumpWidget(_wrap(days));
      await tester.pumpAndSettle();

      final todayChip = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, todayLabel),
      );
      expect(todayChip.selected, isTrue);
      expect(find.text('回到今天'), findsNothing);

      final outerScrollable = tester.state<ScrollableState>(
        find.byType(Scrollable).first,
      );
      // wait: find the vertical ListView's Scrollable specifically:
      final verticalList = tester.widget<ListView>(
        find.byKey(const Key('schedule_day_list')),
      );
      expect(verticalList.controller!.offset, greaterThan(0));
      final todayOffset = verticalList.controller!.offset;

      await tester.tap(find.widgetWithText(ChoiceChip, targetLabel));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, targetLabel))
            .selected,
        isTrue,
      );
      expect(find.text('回到今天'), findsOneWidget);
      expect(verticalList.controller!.offset, greaterThan(todayOffset));

      await tester.tap(find.text('回到今天'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, todayLabel))
            .selected,
        isTrue,
      );
      expect(find.text('回到今天'), findsNothing);
      expect(verticalList.controller!.offset, closeTo(todayOffset, 1.0));
      expect(outerScrollable, isNotNull);
    },
  );

  testWidgets(
    'prompts unauthenticated user to log in when tapping 只看在追 FilterChip',
    (tester) async {
      await tester.pumpWidget(
        _wrap(const [
          ScheduleDay(
            date: '2026-04-01',
            subjects: [SubjectCard(id: 1, name: 'Foo')],
          ),
        ]),
      );
      await tester.pumpAndSettle();

      final chipFinder = find.widgetWithText(FilterChip, '只看在追');
      expect(chipFinder, findsOneWidget);
      expect(tester.widget<FilterChip>(chipFinder).selected, isFalse);

      await tester.tap(chipFinder);
      await tester.pump();

      expect(tester.widget<FilterChip>(chipFinder).selected, isFalse);
      expect(find.textContaining('请先登录'), findsOneWidget);
      expect(find.text('Foo'), findsOneWidget);
    },
  );

  testWidgets(
    'filters schedule subjects by CollectionType.doing when authenticated user enables 只看在追',
    (tester) async {
      const doingPage = MyCollectionsPage(
        items: [
          MyCollectionSubject(
            subjectId: 10,
            name: 'Frieren',
            nameCn: '在追番剧',
            collectionType: CollectionType.doing,
          ),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(
        _wrap(
          const [
            ScheduleDay(
              date: '2026-04-01',
              subjects: [
                SubjectCard(id: 10, name: 'Frieren', nameCn: '在追番剧'),
                SubjectCard(id: 20, name: 'Other', nameCn: '路人番剧'),
              ],
            ),
          ],
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(const AuthAuthenticated('u1')),
            ),
            myCollectionsControllerProvider(
              type: CollectionType.doing,
            ).overrideWith(() => _FakeDoingCollectionsController(doingPage)),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('在追番剧'), findsOneWidget);
      expect(find.text('路人番剧'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilterChip, '只看在追'));
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<FilterChip>(find.widgetWithText(FilterChip, '只看在追'))
            .selected,
        isTrue,
      );
      expect(find.text('在追番剧'), findsOneWidget);
      expect(find.text('路人番剧'), findsNothing);

      await tester.tap(find.widgetWithText(FilterChip, '只看在追'));
      await tester.pumpAndSettle();

      expect(find.text('在追番剧'), findsOneWidget);
      expect(find.text('路人番剧'), findsOneWidget);
    },
  );

  testWidgets(
    'AppBar 刷新 button re-fetches schedule days and clears score cache to reload badges',
    (tester) async {
      final api = _MockSubjectApi();
      var scheduleLoads = 0;
      var scoreLoads = 0;

      when(() => api.getSubject(1)).thenAnswer((_) async {
        scoreLoads++;
        return SubjectDetail(
          id: 1,
          name: 'Show',
          nameCn: 'Show',
          summary: '',
          airDate: '2026-04-01',
          tags: const [],
          score: scoreLoads == 1 ? '7.5' : '8.4',
          selfRating: const SelfRating(score: 0, tags: [], isPrivate: false),
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            subjectApiProvider.overrideWithValue(api),
            scheduleControllerProvider.overrideWith(
              () => _SequenceScheduleController(() async {
                scheduleLoads++;
                return scheduleLoads == 1
                    ? const [
                        ScheduleDay(
                          date: '2026-04-01',
                          subjects: [SubjectCard(id: 1, name: 'Old Show')],
                        ),
                      ]
                    : const [
                        ScheduleDay(
                          date: '2026-04-01',
                          subjects: [SubjectCard(id: 1, name: 'Updated Show')],
                        ),
                      ];
              }),
            ),
          ],
          child: const MaterialApp(home: ScheduleScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Old Show'), findsOneWidget);
      expect(find.bySemanticsLabel('评分 7.5'), findsOneWidget);

      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();

      expect(scheduleLoads, 2);
      expect(scoreLoads, 2);
      expect(find.text('Old Show'), findsNothing);
      expect(find.text('Updated Show'), findsOneWidget);
      expect(find.bySemanticsLabel('评分 8.4'), findsOneWidget);
    },
  );

  testWidgets('pull-to-refresh on schedule day list reloads schedule data', (
    tester,
  ) async {
    var scheduleLoads = 0;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          scheduleControllerProvider.overrideWith(
            () => _SequenceScheduleController(() async {
              scheduleLoads++;
              return [
                ScheduleDay(
                  date: '2026-04-01',
                  subjects: [
                    SubjectCard(
                      id: 1,
                      name: scheduleLoads == 1 ? 'Before Pull' : 'After Pull',
                    ),
                  ],
                ),
              ];
            }),
          ),
          scheduleSubjectScoreProvider.overrideWith(
            (ref, subjectId) => Future.value(null),
          ),
        ],
        child: const MaterialApp(home: ScheduleScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Before Pull'), findsOneWidget);

    await tester.fling(
      find.byKey(const Key('schedule_day_list')),
      const Offset(0, 300),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(scheduleLoads, 2);
    expect(find.text('Before Pull'), findsNothing);
    expect(find.text('After Pull'), findsOneWidget);
  });

  testWidgets(
    'refreshing while 只看在追 is active also reloads doing collections',
    (tester) async {
      var doingLoads = 0;

      await tester.pumpWidget(
        _wrap(
          const [
            ScheduleDay(
              date: '2026-04-01',
              subjects: [
                SubjectCard(id: 10, name: 'Old Follow', nameCn: '旧追番剧'),
                SubjectCard(id: 20, name: 'New Follow', nameCn: '新追番剧'),
              ],
            ),
          ],
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthController(const AuthAuthenticated('u1')),
            ),
            myCollectionsControllerProvider(
              type: CollectionType.doing,
            ).overrideWith(
              () => _SequenceDoingCollectionsController(() async {
                doingLoads++;
                return MyCollectionsPage(
                  items: [
                    const MyCollectionSubject(
                      subjectId: 10,
                      name: 'Old Follow',
                      nameCn: '旧追番剧',
                      collectionType: CollectionType.doing,
                    ),
                    if (doingLoads >= 2)
                      const MyCollectionSubject(
                        subjectId: 20,
                        name: 'New Follow',
                        nameCn: '新追番剧',
                        collectionType: CollectionType.doing,
                      ),
                  ],
                  hasMore: false,
                );
              }),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilterChip, '只看在追'));
      await tester.pumpAndSettle();

      expect(find.text('旧追番剧'), findsOneWidget);
      expect(find.text('新追番剧'), findsNothing);

      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();

      expect(doingLoads, 2);
      expect(find.text('旧追番剧'), findsOneWidget);
      expect(find.text('新追番剧'), findsOneWidget);
    },
  );

  testWidgets(
    'disables AppBar 刷新 button and shows LinearProgressIndicator while refresh is in flight',
    (tester) async {
      final secondLoad = Completer<List<ScheduleDay>>();
      var loadCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            scheduleControllerProvider.overrideWith(
              () => _SequenceScheduleController(() {
                loadCount++;
                if (loadCount == 1) {
                  return Future.value(const [
                    ScheduleDay(
                      date: '2026-04-01',
                      subjects: [SubjectCard(id: 1, name: 'Initial Show')],
                    ),
                  ]);
                }
                return secondLoad.future;
              }),
            ),
            scheduleSubjectScoreProvider.overrideWith(
              (ref, subjectId) => Future.value(null),
            ),
          ],
          child: const MaterialApp(home: ScheduleScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('刷新'));
      await tester.pump();

      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      expect(find.text('Initial Show'), findsOneWidget);
      final refreshButton = tester.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.refresh),
          matching: find.byType(IconButton),
        ),
      );
      expect(refreshButton.onPressed, isNull);

      secondLoad.complete(const [
        ScheduleDay(
          date: '2026-04-01',
          subjects: [SubjectCard(id: 1, name: 'Refreshed Show')],
        ),
      ]);
      await tester.pumpAndSettle();

      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.text('Refreshed Show'), findsOneWidget);
    },
  );

  testWidgets(
    'AppBar 刷新 button recovers from error state and positions freshly mounted list on today',
    (tester) async {
      final now = DateTime.now();
      final days = [
        for (var i = -1; i <= 5; i++)
          ScheduleDay(
            date: todayDateString(now.add(Duration(days: i))),
            subjects: [SubjectCard(id: i + 10, name: 'Anime day $i')],
          ),
      ];
      var callCount = 0;

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            scheduleControllerProvider.overrideWith(
              () => _SequenceScheduleController(() {
                callCount++;
                if (callCount == 2) {
                  return Future<List<ScheduleDay>>.error(Exception('offline'));
                }
                return Future.value(days);
              }),
            ),
            scheduleSubjectScoreProvider.overrideWith(
              (ref, subjectId) => Future.value(null),
            ),
          ],
          child: const MaterialApp(home: ScheduleScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Anime day 0'), findsOneWidget);

      // Second load fails -> transitions to error screen (unmounting ListView).
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();
      expect(find.textContaining('加载新番时间表失败：'), findsOneWidget);

      // Third load via AppBar 刷新 recovers and re-positions ListView on today.
      await tester.tap(find.byTooltip('刷新'));
      await tester.pumpAndSettle();

      final verticalList = tester.widget<ListView>(
        find.byKey(const Key('schedule_day_list')),
      );
      expect(verticalList.controller!.offset, greaterThan(0));
    },
  );

  group('Season Guide mode & Rankings shortcut', () {
    setUpAll(() {
      registerFallbackValue(SearchSortBy.collectionDesc);
    });

    SubjectSearchResult seasonItem(
      int id,
      String nameCn, {
      String score = '8.6',
    }) {
      return SubjectSearchResult(
        id: id,
        name: 'Orig $id',
        nameCn: nameCn,
        imageLarge: 'https://example.com/season_$id.jpg',
        airDate: '2026-10-03',
        tags: const [SubjectTag(name: 'TV', count: 20)],
        score: score,
      );
    }

    testWidgets(
      'switches from 周播时间表 to 季度新番 via schedule-mode-switcher and renders seasonal cards',
      (tester) async {
        final scheduleApi = _MockScheduleApi();
        final searchApi = _MockSearchApi();

        when(() => scheduleApi.getSeasonList()).thenAnswer(
          (_) async => const [
            SeasonInfo(year: 2026, season: AnimeSeason.autumn, id: '2026q4'),
            SeasonInfo(year: 2026, season: AnimeSeason.summer, id: '2026q3'),
          ],
        );
        when(
          () => searchApi.search(
            keywords: any(named: 'keywords'),
            tags: any(named: 'tags'),
            airDates: any(named: 'airDates'),
            ranks: any(named: 'ranks'),
            ratings: any(named: 'ratings'),
            sortBy: any(named: 'sortBy'),
            offset: any(named: 'offset'),
            limit: any(named: 'limit'),
          ),
        ).thenAnswer(
          (_) async =>
              SearchResponse(items: [seasonItem(301, '胆大党 第二季', score: '8.7')]),
        );

        await tester.pumpWidget(
          _wrap(
            const [
              ScheduleDay(
                date: '2026-10-01',
                subjects: [SubjectCard(id: 1, name: 'Weekly Show')],
              ),
            ],
            overrides: [
              scheduleApiProvider.overrideWithValue(scheduleApi),
              searchApiProvider.overrideWithValue(searchApi),
              seasonNowClockProvider.overrideWithValue(
                () => DateTime(2026, 10, 15),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('schedule-mode-switcher')), findsOneWidget);
        expect(find.text('Weekly Show'), findsOneWidget);
        verifyNever(() => scheduleApi.getSeasonList());

        // Switch to 季度新番 tab.
        await tester.tap(find.text('季度新番'));
        await tester.pumpAndSettle();

        expect(find.text('2026年 · 10月秋番'), findsOneWidget);
        expect(find.text('2026年 · 7月夏番'), findsOneWidget);
        expect(find.text('热门追番'), findsOneWidget);
        expect(find.text('评分最高'), findsOneWidget);
        expect(find.text('最新开播'), findsOneWidget);
        expect(find.text('胆大党 第二季'), findsOneWidget);
        expect(find.bySemanticsLabel('评分 8.7'), findsOneWidget);
      },
    );

    testWidgets(
      'ScheduleScreen(initialTab: season) supports season/sort selection and AppBar 刷新',
      (tester) async {
        final scheduleApi = _MockScheduleApi();
        final searchApi = _MockSearchApi();

        when(() => scheduleApi.getSeasonList()).thenAnswer(
          (_) async => const [
            SeasonInfo(year: 2026, season: AnimeSeason.autumn, id: '2026q4'),
            SeasonInfo(year: 2026, season: AnimeSeason.summer, id: '2026q3'),
          ],
        );
        when(
          () => searchApi.search(
            keywords: any(named: 'keywords'),
            tags: any(named: 'tags'),
            airDates: any(named: 'airDates'),
            ranks: any(named: 'ranks'),
            ratings: any(named: 'ratings'),
            sortBy: any(named: 'sortBy'),
            offset: any(named: 'offset'),
            limit: any(named: 'limit'),
          ),
        ).thenAnswer(
          (_) async => SearchResponse(items: [seasonItem(302, '夏番作品')]),
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scheduleApiProvider.overrideWithValue(scheduleApi),
              searchApiProvider.overrideWithValue(searchApi),
              seasonNowClockProvider.overrideWithValue(
                () => DateTime(2026, 10, 15),
              ),
            ],
            child: const MaterialApp(
              home: ScheduleScreen(initialTab: ScheduleTopTab.season),
            ),
          ),
        );
        await tester.pumpAndSettle();
        clearInteractions(searchApi);

        // Select summer season.
        await tester.tap(find.text('2026年 · 7月夏番'));
        await tester.pumpAndSettle();

        verify(
          () => searchApi.search(
            keywords: '',
            airDates: const ['>=2026-07-01', '<2026-10-01'],
            sortBy: SearchSortBy.collectionDesc,
            offset: 0,
            limit: seasonGuidePageSize,
          ),
        ).called(1);

        // Select '评分最高'.
        await tester.tap(find.text('评分最高'));
        await tester.pumpAndSettle();

        verify(
          () => searchApi.search(
            keywords: '',
            airDates: const ['>=2026-07-01', '<2026-10-01'],
            sortBy: SearchSortBy.ratingDesc,
            offset: 0,
            limit: seasonGuidePageSize,
          ),
        ).called(1);

        // Tap AppBar '刷新' button while on season tab -> calls seasonGuideController.refresh().
        await tester.tap(find.byTooltip('刷新'));
        await tester.pumpAndSettle();

        verify(
          () => searchApi.search(
            keywords: '',
            airDates: const ['>=2026-07-01', '<2026-10-01'],
            sortBy: SearchSortBy.ratingDesc,
            offset: 0,
            limit: seasonGuidePageSize,
          ),
        ).called(1);
      },
    );

    testWidgets(
      'AppBar 动画排行榜 button pushes /rankings and tapping seasonal card pushes /subject/:id',
      (tester) async {
        final scheduleApi = _MockScheduleApi();
        final searchApi = _MockSearchApi();

        when(() => scheduleApi.getSeasonList()).thenAnswer(
          (_) async => const [
            SeasonInfo(year: 2026, season: AnimeSeason.autumn, id: '2026q4'),
          ],
        );
        when(
          () => searchApi.search(
            keywords: any(named: 'keywords'),
            tags: any(named: 'tags'),
            airDates: any(named: 'airDates'),
            ranks: any(named: 'ranks'),
            ratings: any(named: 'ratings'),
            sortBy: any(named: 'sortBy'),
            offset: any(named: 'offset'),
            limit: any(named: 'limit'),
          ),
        ).thenAnswer(
          (_) async => SearchResponse(items: [seasonItem(888, '新番代表作')]),
        );

        Object? capturedExtra;
        String? capturedSubjectId;
        final router = GoRouter(
          initialLocation: '/schedule',
          routes: [
            GoRoute(
              path: '/schedule',
              builder: (_, _) =>
                  const ScheduleScreen(initialTab: ScheduleTopTab.season),
            ),
            GoRoute(
              path: '/rankings',
              builder: (context, _) =>
                  Scaffold(appBar: AppBar(title: const Text('Rankings Stub'))),
            ),
            GoRoute(
              path: '/subject/:subjectId',
              builder: (_, state) {
                capturedSubjectId = state.pathParameters['subjectId'];
                capturedExtra = state.extra;
                return Scaffold(
                  appBar: AppBar(title: const Text('Subject Stub')),
                );
              },
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              scheduleApiProvider.overrideWithValue(scheduleApi),
              searchApiProvider.overrideWithValue(searchApi),
            ],
            child: MaterialApp.router(routerConfig: router),
          ),
        );
        await tester.pumpAndSettle();

        // Tap AppBar '动画排行榜' shortcut.
        await tester.tap(find.byTooltip('动画排行榜'));
        await tester.pumpAndSettle();
        expect(find.text('Rankings Stub'), findsOneWidget);

        router.pop();
        await tester.pumpAndSettle();

        // Tap seasonal AnimeCoverCard.
        await tester.tap(find.text('新番代表作'));
        await tester.pumpAndSettle();
        expect(find.text('Subject Stub'), findsOneWidget);
        expect(capturedSubjectId, '888');
        expect(capturedExtra, 'https://example.com/season_888.jpg');
      },
    );
  });
}
