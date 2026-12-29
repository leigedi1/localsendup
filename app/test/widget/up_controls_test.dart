import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/widget/editable_device_name.dart';
import 'package:localsend_app/widget/online_panel.dart';
import 'package:refena_flutter/refena_flutter.dart';

void main() {
  testWidgets('Inline device name commits once and rejects blank or cancelled edits', (tester) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: EditableDeviceName(name: 'PC', save: (name) async => saved.add(name)),
        ),
      ),
    );
    for (final name in ['  My PC ', ' ', 'cancel']) {
      await tester.tap(find.text('PC'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      if (name == 'cancel') {
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      } else {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
      await tester.pumpAndSettle();
    }
    expect(saved, ['My PC']);
  });
  testWidgets('Account is opt-in and the online button prompts before launching anything', (tester) async {
    await tester.pumpWidget(
      RefenaScope(
        child: MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const AccountButton(expanded: false),
                OnlinePanel(onDevice: (_, _) async => fail('No device paired')),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.account_circle_outlined), findsOneWidget);
    await tester.tap(find.text(t.up.online));
    await tester.pumpAndSettle();
    expect(find.text(t.up.register), findsOneWidget);
    expect(find.text(t.up.login), findsOneWidget);
  });
}
