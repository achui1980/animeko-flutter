// test/app/router_test.dart
import 'package:animeko_flutter/app/router.dart';
import 'package:animeko_flutter/data/user/user_models.dart';
import 'package:animeko_flutter/data/search/search_api.dart';
import 'package:animeko_flutter/data/search/search_models.dart';
import 'package:animeko_flutter/data/search/search_sort_by.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:animeko_flutter/domain/auth/auth_controller.dart';
import 'package:animeko_flutter/domain/auth/auth_state.dart';
import 'package:animeko_flutter/domain/home/home_recommendations_controller.dart';
import 'package:animeko_flutter/domain/home/trending_controller.dart';
import 'package:animeko_flutter/domain/settings/proxy_settings_controller.dart';
import 'package:animeko_flutter/domain/settings/theme_mode_controller.dart';
import 'package:animeko_flutter/domain/user/self_user_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

class _MockSearchApi extends Mock implements SearchApi {}

/// A minimal fake that lets the test drive [AuthController]'s state
/// directly, mirroring the `_FakeAuthController` pattern already used in
/// Plan 1a's `login_screen_test.dart`.
class _FakeAuthController extends AuthController {
  @override
  AuthState build() => const AuthUnauthenticated();
}

class _FakeThemeModeController extends ThemeModeController {
  @override
  Future<ThemeMode> build() async => ThemeMode.system;
}

class _FakeProxySettingsController extends ProxySettingsController {
  @override
  Future<String?> build() async => null;
}

/// The router's initial route is `/home`, so every test in this file
/// builds `HomeScreen` at least once. Without this, `trendingProvider`
/// (always watched) and, once a test transitions to authenticated,
/// `homeRecommendationsControllerProvider` would issue real un-mocked
/// network requests whose internal Dio timeout Timers can still be
/// pending when the test tears down, tripping flutter_test's
/// "A Timer is still pending" assertion.
class _FakeHomeRecommendationsController extends HomeRecommendationsController {
  @override
  Future<HomeRecommendationsPage> build() async =>
      const HomeRecommendationsPage(items: [], hasMore: false);
}

final _homeNetworkOverrides = [
  trendingProvider.overrideWith((ref) async => const []),
  homeRecommendationsControllerProvider.overrideWith(
    () => _FakeHomeRecommendationsController(),
  ),
];

void main() {
  testWidgets('history and tag query routes select requested content', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final api = _MockSearchApi();
    when(
      () => api.search(
        keywords: '',
        tags: ['奇幻'],
        sortBy: SearchSortBy.relevance,
        offset: 0,
        limit: 20,
      ),
    ).thenAnswer((_) async => SearchResponse(items: const []));
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => _FakeAuthController()),
        searchApiProvider.overrideWithValue(api),
        ..._homeNetworkOverrides,
      ],
    );
    addTearDown(container.dispose);
    final subscription = container.listen(appRouterProvider, (_, _) {});
    addTearDown(subscription.close);
    final router = container.read(appRouterProvider);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();
    router.go('/collection?tab=history');
    await tester.pumpAndSettle();
    expect(find.text('暂无观看记录'), findsOneWidget);
    router.go('/search?tag=${Uri.encodeQueryComponent('奇幻')}');
    await tester.pumpAndSettle();
    verify(
      () => api.search(
        keywords: '',
        tags: ['奇幻'],
        sortBy: SearchSortBy.relevance,
        offset: 0,
        limit: 20,
      ),
    ).called(1);
  });
  testWidgets(
    'guest (unauthenticated) user lands directly on Home -- no forced '
    'login wall',
    (tester) async {
      final fake = _FakeAuthController();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => fake),
          ..._homeNetworkOverrides,
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) =>
                MaterialApp.router(routerConfig: ref.watch(appRouterProvider)),
          ),
        ),
      );
      // Not pumpAndSettle(): TrendingCarousel's auto-advance Timer keeps
      // scheduling a new animation frame every simulated 5 seconds for as
      // long as it's mounted -- pumpAndSettle() never sees "no more frames
      // scheduled" and times out. A couple of bounded pumps is enough for
      // the initial route to render.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Guests land on /home directly; there is no global redirect to
      // /login anymore (see auth_gate.dart's requireLogin() for the
      // on-demand replacement).
      expect(find.text('AniMeow'), findsOneWidget);
      expect(find.text('Log in with Bangumi'), findsNothing);
    },
  );

  testWidgets('navigating to /login on demand shows the login button, and a '
      'successful login pops back to Home', (tester) async {
    final fake = _FakeAuthController();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => fake),
        ..._homeNetworkOverrides,
      ],
    );
    addTearDown(container.dispose);

    GoRouter? router;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            router = ref.watch(appRouterProvider);
            return MaterialApp.router(routerConfig: router!);
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    router!.push('/login');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in with Bangumi'), findsOneWidget);

    fake.state = const AuthAuthenticated('user-1');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Log in with Bangumi'), findsNothing);
    expect(find.text('AniMeow'), findsOneWidget);
  });

  testWidgets(
    'guest (unauthenticated) user can still reach /collection directly '
    '(the route itself is not gated)',
    (tester) async {
      final fake = _FakeAuthController();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => fake),
          ..._homeNetworkOverrides,
        ],
      );
      addTearDown(container.dispose);

      GoRouter? router;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              router = ref.watch(appRouterProvider);
              return MaterialApp.router(routerConfig: router!);
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      router!.push('/collection');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Not redirected to /login; MyCollectionScreen renders its own
      // LoginPromptView for the guest case.
      expect(find.text('Log in with Bangumi'), findsNothing);
      expect(find.text('我的收藏'), findsOneWidget);
    },
  );

  testWidgets(
    'play route without `extra` set renders a fallback instead of crashing',
    (tester) async {
      final fake = _FakeAuthController();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => fake),
          ..._homeNetworkOverrides,
        ],
      );
      addTearDown(container.dispose);

      GoRouter? router;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              router = ref.watch(appRouterProvider);
              return MaterialApp.router(routerConfig: router!);
            },
          ),
        ),
      );
      await tester.pump();

      fake.state = const AuthAuthenticated('user-1');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Navigate straight to the play route by URL, without ever pushing
      // through `SubjectDetailScreen` -- so `state.extra` is null, as it
      // would be after e.g. app restoration or a future deep link.
      router!.go('/subject/1/play');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Invalid navigation'), findsOneWidget);
      // No exception should have been thrown by the unguarded cast.
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('navigating to /settings/proxy renders ProxySettingsScreen', (
    tester,
  ) async {
    final fake = _FakeAuthController();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => fake),
        proxySettingsControllerProvider.overrideWith(
          () => _FakeProxySettingsController(),
        ),
        ..._homeNetworkOverrides,
      ],
    );
    addTearDown(container.dispose);

    GoRouter? router;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) {
            router = ref.watch(appRouterProvider);
            return MaterialApp.router(routerConfig: router!);
          },
        ),
      ),
    );
    await tester.pump();
    fake.state = const AuthAuthenticated('user-1');
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    router!.push('/settings/proxy');
    // Not pumpAndSettle(): same reason as above -- the previous /home
    // route's TrendingCarousel Timer keeps the widget tree scheduling
    // frames while it's mounted underneath.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('代理设置'), findsWidgets);
  });

  testWidgets(
    'the Settings tab is the 5th nav destination and /collection is the 2nd shell tab',
    (tester) async {
      final fake = _FakeAuthController();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => fake),
          themeModeControllerProvider.overrideWith(
            () => _FakeThemeModeController(),
          ),
          proxySettingsControllerProvider.overrideWith(
            () => _FakeProxySettingsController(),
          ),
          selfUserProvider.overrideWith(
            (ref) async => const SelfUser(
              id: 'u1',
              nickname: 'Alice',
              hasPassword: true,
              isBangumiSessionValid: true,
            ),
          ),
          ..._homeNetworkOverrides,
        ],
      );
      addTearDown(container.dispose);

      GoRouter? router;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: Consumer(
            builder: (context, ref, _) {
              router = ref.watch(appRouterProvider);
              return MaterialApp.router(routerConfig: router!);
            },
          ),
        ),
      );
      await tester.pump();
      fake.state = const AuthAuthenticated('user-1');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      // Navigate to the Settings tab by URL, same way the other shell
      // branches (/home, /collection, /search, /schedule) are reached.
      router!.go('/settings');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.byType(NavigationDestination), findsNWidgets(5));
      final navBar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(navBar.selectedIndex, 4);
      expect(find.text('Alice'), findsOneWidget);
    },
  );
}
