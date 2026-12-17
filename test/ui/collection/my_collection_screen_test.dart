import 'package:animeko_flutter/data/play/watch_history_storage.dart';
import 'package:animeko_flutter/data/subject/collection_type.dart';
import 'package:animeko_flutter/data/subject/subject_api.dart';
import 'package:animeko_flutter/data/subject/subject_models.dart';
import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/subject/my_collections_controller.dart';
import 'package:animeko_flutter/ui/collection/my_collection_screen.dart';
import 'package:animeko_flutter/ui/collection/watch_history_view.dart';
import 'package:animeko_flutter/ui/common/anime_cover_card.dart';
import 'package:animeko_flutter/ui/common/anime_list_item.dart';
import 'package:animeko_flutter/ui/common/empty_view.dart';
import 'package:animeko_flutter/ui/common/login_prompt_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MockSubjectApi extends Mock implements SubjectApi {}

class _FakeMyCollectionsController extends MyCollectionsController {
  _FakeMyCollectionsController(this._page);

  final MyCollectionsPage _page;

  @override
  Future<MyCollectionsPage> build({required CollectionType? type}) async =>
      _page;
}

/// This screen's guest-vs-logged-in split is covered separately below;
/// the collection-list-rendering tests all assume an already-logged-in
/// user, matching their original intent before that split existed.
class _FakeAuthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthAuthenticated('user-1');
}

class _FakeUnauthenticatedController extends AuthController {
  @override
  AuthState build() => const AuthUnauthenticated();
}

Widget _wrap(MyCollectionsPage page, {SubjectApi? subjectApi}) {
  return ProviderScope(
    overrides: [
      authControllerProvider.overrideWith(() => _FakeAuthenticatedController()),
      myCollectionsControllerProvider.overrideWith2(
        (type) => _FakeMyCollectionsController(page),
      ),
      if (subjectApi != null) subjectApiProvider.overrideWithValue(subjectApi),
    ],
    child: const MaterialApp(home: MyCollectionScreen()),
  );
}

void main() {
  group('MyCollectionScreen', () {
    testWidgets('shows collection items as AnimeListItem', (tester) async {
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
          MyCollectionSubject(subjectId: 2, name: 'Bar', nameCn: 'Bar CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page));
      await tester.pump();

      expect(find.byType(AnimeListItem), findsNWidgets(2));
      expect(find.text('Foo CN'), findsOneWidget);
      expect(find.text('Bar CN'), findsOneWidget);
    });

    testWidgets('shows EmptyView when there are no items', (tester) async {
      const page = MyCollectionsPage(items: [], hasMore: false);

      await tester.pumpWidget(_wrap(page));
      await tester.pump();

      expect(find.byType(EmptyView), findsOneWidget);
    });

    testWidgets('tapping the edit icon shows a status menu on each item', (
      tester,
    ) async {
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page));
      await tester.pump();

      expect(find.byType(PopupMenuButton<String>), findsNothing);

      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();

      expect(find.byType(PopupMenuButton<String>), findsOneWidget);
    });

    testWidgets('selecting a new status in edit mode calls updateCollection', (
      tester,
    ) async {
      final api = MockSubjectApi();
      when(
        () => api.updateCollection(
          any(),
          collectionType: any(named: 'collectionType'),
        ),
      ).thenAnswer((_) async {});
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page, subjectApi: api));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('看过').last);
      await tester.pumpAndSettle();

      verify(
        () => api.updateCollection(1, collectionType: CollectionType.done),
      ).called(1);
    });

    testWidgets('selecting 移除收藏 in edit mode calls deleteCollection', (
      tester,
    ) async {
      final api = MockSubjectApi();
      when(() => api.deleteCollection(any())).thenAnswer((_) async {});
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page, subjectApi: api));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      final removeItem = find.text('移除收藏', skipOffstage: false);
      await tester.ensureVisible(removeItem);
      await tester.pump();
      await tester.tap(removeItem);
      await tester.pumpAndSettle();

      verify(() => api.deleteCollection(1)).called(1);
    });

    testWidgets(
      'guest (unauthenticated) sees a login prompt instead of the list',
      (tester) async {
        const page = MyCollectionsPage(
          items: [
            MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
          ],
          hasMore: false,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeUnauthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2(
                (type) => _FakeMyCollectionsController(page),
              ),
            ],
            child: const MaterialApp(home: MyCollectionScreen()),
          ),
        );
        await tester.pump();

        expect(find.byType(LoginPromptView), findsOneWidget);
        // The route itself is still reachable -- no collection items or
        // edit affordance are rendered, but nothing crashes either.
        expect(find.byType(AnimeListItem), findsNothing);
        expect(find.byIcon(Icons.edit), findsNothing);
      },
    );

    testWidgets(
      'defaults to CollectionType.doing and supports initialType override',
      (tester) async {
        CollectionType? requestedType;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2((type) {
                requestedType = type;
                return _FakeMyCollectionsController(
                  const MyCollectionsPage(items: [], hasMore: false),
                );
              }),
            ],
            child: const MaterialApp(home: MyCollectionScreen()),
          ),
        );
        await tester.pump();
        expect(requestedType, CollectionType.doing);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authControllerProvider.overrideWith(
                () => _FakeAuthenticatedController(),
              ),
              myCollectionsControllerProvider.overrideWith2((type) {
                requestedType = type;
                return _FakeMyCollectionsController(
                  const MyCollectionsPage(items: [], hasMore: false),
                );
              }),
            ],
            child: const MaterialApp(
              home: MyCollectionScreen(initialType: CollectionType.wish),
            ),
          ),
        );
        await tester.pump();
        expect(requestedType, CollectionType.wish);
      },
    );

    testWidgets('shows Chinese SnackBar when status update fails', (
      tester,
    ) async {
      final api = MockSubjectApi();
      when(
        () => api.updateCollection(
          any(),
          collectionType: any(named: 'collectionType'),
        ),
      ).thenThrow(Exception('boom'));
      const page = MyCollectionsPage(
        items: [
          MyCollectionSubject(subjectId: 1, name: 'Foo', nameCn: 'Foo CN'),
        ],
        hasMore: false,
      );

      await tester.pumpWidget(_wrap(page, subjectApi: api));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.edit));
      await tester.pump();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('看过').last);
      await tester.pumpAndSettle();

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.textContaining('失败'), findsOneWidget);
    });

    testWidgets(
      'filters items by keyword in real time and toggles between list and poster grid views',
      (tester) async {
        const page = MyCollectionsPage(
          items: [
            MyCollectionSubject(
              subjectId: 1,
              name: 'Sousou no Frieren',
              nameCn: '葬送的芙莉莲',
            ),
            MyCollectionSubject(
              subjectId: 2,
              name: 'Dungeon Meshi',
              nameCn: '迷宫饭',
            ),
          ],
          hasMore: false,
        );

        await tester.pumpWidget(_wrap(page));
        await tester.pump();

        expect(find.byType(AnimeListItem), findsNWidgets(2));
        expect(find.byType(AnimeCoverCard), findsNothing);

        // Filter by keyword
        await tester.enterText(
          find.byKey(const Key('collection_search_field')),
          '芙莉莲',
        );
        await tester.pump();
        expect(find.byType(AnimeListItem), findsOneWidget);
        expect(find.text('葬送的芙莉莲'), findsOneWidget);
        expect(find.text('迷宫饭'), findsNothing);

        // Clear search
        await tester.enterText(
          find.byKey(const Key('collection_search_field')),
          '',
        );
        await tester.pump();
        expect(find.byType(AnimeListItem), findsNWidgets(2));

        // Toggle to poster grid view
        await tester.tap(find.byKey(const Key('collection_view_toggle')));
        await tester.pump();
        expect(find.byType(AnimeCoverCard), findsNWidgets(2));
        expect(find.byType(AnimeListItem), findsNothing);
      },
    );

    testWidgets('tapping 历史 tab displays WatchHistoryView', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final storage = WatchHistoryStorage(prefs);
      await storage.upsert(
        WatchHistoryEntry(
          subjectId: 88,
          subjectName: '孤独摇滚',
          episodeTitle: '第08话',
          sourceId: 'mikan',
          positionMs: 600000,
          durationMs: 1200000,
          updatedAtMillis: DateTime.now().millisecondsSinceEpoch,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(
              () => _FakeAuthenticatedController(),
            ),
            myCollectionsControllerProvider.overrideWith2(
              (type) => _FakeMyCollectionsController(
                const MyCollectionsPage(items: [], hasMore: false),
              ),
            ),
            watchHistoryStorageProvider.overrideWith((ref) async => storage),
          ],
          child: const MaterialApp(home: MyCollectionScreen()),
        ),
      );
      await tester.pump();

      await tester.tap(find.text('历史'));
      await tester.pumpAndSettle();

      expect(find.byType(WatchHistoryView), findsOneWidget);
      expect(find.text('孤独摇滚'), findsOneWidget);
      expect(find.textContaining('50%'), findsOneWidget);
    });
  });
}
