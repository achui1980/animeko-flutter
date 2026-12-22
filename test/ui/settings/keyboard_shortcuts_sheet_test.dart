// test/ui/settings/keyboard_shortcuts_sheet_test.dart
import 'package:animeko_flutter/ui/settings/keyboard_shortcuts_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('KeyboardShortcutsSheet displays all desktop player shortcuts', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () => showKeyboardShortcutsSheet(context),
              child: const Text('OPEN SHORTCUTS'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('OPEN SHORTCUTS'));
    await tester.pumpAndSettle();

    expect(find.text('键盘快捷键一览'), findsOneWidget);
    expect(
      kPlayerKeyboardShortcuts.any(
        (item) => item.keys.contains('P') && item.action == '切换小窗置顶',
      ),
      isTrue,
    );
    for (final entry in kPlayerKeyboardShortcuts) {
      await tester.ensureVisible(find.text(entry.action, skipOffstage: false));
      await tester.pump();
      expect(find.text(entry.action), findsOneWidget);
      for (final keyLabel in entry.keys) {
        expect(find.text(keyLabel), findsOneWidget);
      }
    }

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('键盘快捷键一览'), findsNothing);
  });
}
