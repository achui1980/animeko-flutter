// test/ui/settings/app_exit_lifecycle_test.dart
import 'dart:ui';

import 'package:animeko_flutter/app/main.dart';
import 'package:animeko_flutter/app/router.dart';
import 'package:animeko_flutter/data/torrent/rqbit_engine.dart';
import 'package:animeko_flutter/domain/settings/dynamic_color_controller.dart';
import 'package:animeko_flutter/domain/settings/seed_color_controller.dart';
import 'package:animeko_flutter/domain/settings/theme_mode_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';

class _MockRqbitEngine extends Mock implements RqbitEngine {}

class _FakeThemeModeController extends ThemeModeController {
  @override
  Future<ThemeMode> build() async => ThemeMode.dark;
}

class _FakeDynamicColorController extends DynamicColorController {
  @override
  Future<bool> build() async => false;
}

class _FakeSeedColorController extends SeedColorController {
  @override
  Future<Color> build() async => Colors.indigo;
}

void main() {
  testWidgets(
    'AnimekoFlutterApp shuts down RqbitEngine and cleans temp dirs on exit request',
    (tester) async {
      final mockEngine = _MockRqbitEngine();
      when(() => mockEngine.shutdown()).thenAnswer((_) async {});
      var tempCleanupCalls = 0;

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(body: Text('HOME')),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rqbitEngineProvider.overrideWithValue(mockEngine),
            appRouterProvider.overrideWithValue(router),
            themeModeControllerProvider.overrideWith(
              () => _FakeThemeModeController(),
            ),
            dynamicColorControllerProvider.overrideWith(
              () => _FakeDynamicColorController(),
            ),
            seedColorControllerProvider.overrideWith(
              () => _FakeSeedColorController(),
            ),
          ],
          child: AnimekoFlutterApp(
            cleanupTempDirs: () async {
              tempCleanupCalls++;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final response = await tester.binding.handleRequestAppExit();
      expect(response, AppExitResponse.exit);
      verify(() => mockEngine.shutdown()).called(1);
      expect(tempCleanupCalls, 1);
    },
  );
}
