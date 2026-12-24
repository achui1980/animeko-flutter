import 'package:animeko_flutter/data/settings/media_source_preferences_storage.dart';
import 'package:animeko_flutter/platform/platform_info.dart';
import 'package:animeko_flutter/ui/settings/media_source_management_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('toggles sources, pings and restores defaults', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: MediaSourceManagementSheet(
              pingSource: (id) async => id == 'anime1' ? 123 : null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Switch>(find.byKey(const Key('source_switch_anime1')))
          .value,
      isTrue,
    );
    await tester.tap(find.byKey(const Key('source_switch_anime1')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Switch>(find.byKey(const Key('source_switch_anime1')))
          .value,
      isFalse,
    );
    await tester.tap(find.byKey(const Key('ping_all_sources_button')));
    await tester.pumpAndSettle();
    expect(find.text('123 ms'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reset_sources_button')));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<Switch>(find.byKey(const Key('source_switch_anime1')))
          .value,
      isTrue,
    );
  });

  testWidgets('hides mikan source tile on Android', (tester) async {
    final pinged = <String>[];
    SharedPreferences.setMockInitialValues({
      'media_sources.order': ['mikan', 'anime1', 'xifan'],
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          platformInfoProvider.overrideWithValue(
            const PlatformInfo(os: 'android', arch: 'arm64'),
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MediaSourceManagementSheet(
              pingSource: (id) async {
                pinged.add(id);
                return 50;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('source_switch_anime1')), findsOneWidget);
    expect(find.byKey(const Key('source_switch_mikan')), findsNothing);

    await tester.tap(find.byKey(const Key('ping_all_sources_button')));
    await tester.pumpAndSettle();
    expect(pinged, isNot(contains('mikan')));
    expect(pinged, hasLength(6));

    final listView = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    listView.onReorder(0, 2);
    await tester.pumpAndSettle();

    final saved = MediaSourcePreferencesStorage(
      await SharedPreferences.getInstance(),
    ).load();
    expect(saved.orderedSourceIds.take(3), ['mikan', 'xifan', 'anime1']);
  });
}
