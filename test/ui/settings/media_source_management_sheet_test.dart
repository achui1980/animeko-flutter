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
}
