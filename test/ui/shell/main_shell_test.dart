import 'package:animeko_flutter/ui/shell/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

GoRouter _buildTestRouter() {
  return GoRouter(
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/home',
                builder: (_, _) => const Center(child: Text('Home Body')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/collection',
                builder: (_, _) => const Center(child: Text('Collection Body')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/search',
                builder: (_, _) => const Center(child: Text('Search Body')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/schedule',
                builder: (_, _) => const Center(child: Text('Schedule Body')),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                builder: (_, _) => const Center(child: Text('Settings Body')),
              ),
            ],
          ),
        ],
      ),
    ],
  );
}

void main() {
  group('MainShell adaptive navigation', () {
    testWidgets(
      'renders bottom NavigationBar with 5 destinations when width < 840',
      (tester) async {
        tester.view.physicalSize = const Size(800, 600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final router = _buildTestRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationBar), findsOneWidget);
        expect(find.byType(NavigationRail), findsNothing);
        expect(find.byType(NavigationDestination), findsNWidgets(5));
        expect(find.text('首页'), findsOneWidget);
        expect(find.text('追番'), findsOneWidget);
        expect(find.text('搜索'), findsOneWidget);
        expect(find.text('日历'), findsOneWidget);
        expect(find.text('设置'), findsOneWidget);

        await tester.tap(find.text('追番'));
        await tester.pumpAndSettle();
        expect(find.text('Collection Body'), findsOneWidget);
      },
    );

    testWidgets(
      'renders left NavigationRail + VerticalDivider with 5 destinations when width >= 840',
      (tester) async {
        tester.view.physicalSize = const Size(1024, 768);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final router = _buildTestRouter();
        addTearDown(router.dispose);

        await tester.pumpWidget(MaterialApp.router(routerConfig: router));
        await tester.pumpAndSettle();

        expect(find.byType(NavigationRail), findsOneWidget);
        expect(find.byType(VerticalDivider), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);

        final rail = tester.widget<NavigationRail>(find.byType(NavigationRail));
        expect(rail.destinations, hasLength(5));
        expect(rail.selectedIndex, 0);

        await tester.tap(find.text('追番'));
        await tester.pumpAndSettle();

        expect(find.text('Collection Body'), findsOneWidget);
        final updatedRail = tester.widget<NavigationRail>(
          find.byType(NavigationRail),
        );
        expect(updatedRail.selectedIndex, 1);
      },
    );
  });
}
