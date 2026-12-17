import 'package:animeko_flutter/ui/common/app_action_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('buildStandardActions returns a single collection icon button', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) =>
              Scaffold(appBar: AppBar(actions: buildStandardActions(context))),
        ),
      ),
    );

    expect(find.byIcon(Icons.bookmark), findsOneWidget);
    expect(find.byType(IconButton), findsOneWidget);
  });

  testWidgets(
    'buildStandardActions hides redundant collection icon on /collection and switches route via go on other routes',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => Scaffold(
              appBar: AppBar(actions: buildStandardActions(context)),
              body: const Text('Home'),
            ),
          ),
          GoRoute(
            path: '/collection',
            builder: (context, state) => Scaffold(
              appBar: AppBar(actions: buildStandardActions(context)),
              body: const Text('Collection'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.bookmark), findsOneWidget);

      await tester.tap(find.byIcon(Icons.bookmark));
      await tester.pumpAndSettle();

      expect(find.text('Collection'), findsOneWidget);
      expect(find.byIcon(Icons.bookmark), findsNothing);
    },
  );
}
