import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/pages/home_page.dart';
import 'package:localsend_app/pages/tabs/settings_tab.dart';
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
                const SizedBox(height: 64, child: OnlinePanel()),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.account_circle_outlined), findsNothing);
    await tester.tap(find.text(t.up.online));
    await tester.pumpAndSettle();
    expect(find.text(t.up.register), findsOneWidget);
    expect(find.text(t.up.login), findsOneWidget);
  });

  testWidgets('Rail brand toggles and settings categories fit the desktop', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      var expanded = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, set) => Row(
                children: [
                  RailBrand(expanded: expanded, onTap: () => set(() => expanded = !expanded)),
                  const Expanded(child: SettingsTab()),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.text('localsendup'), findsOneWidget);
      await tester.tap(find.text('localsendup'));
      await tester.pumpAndSettle();
      expect(find.text('up'), findsOneWidget);
      for (final title in [
        t.settingsTab.general.title,
        t.up.desktop,
        t.settingsTab.receive.title,
        t.settingsTab.send.title,
        t.settingsTab.network.title,
        t.up.moreNetwork,
        t.aboutPage.title,
      ]) {
        expect(find.text(title).hitTestable(), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
  test('Monochrome follows brightness', () {
    for (final brightness in Brightness.values) {
      final theme = getTheme(ColorMode.localsend, Colors.blue, brightness, null, isTv: false);
      expect(theme.colorScheme.primary, brightness == Brightness.dark ? Colors.white : Colors.black);
      expect(theme.colorScheme.onPrimary, brightness == Brightness.dark ? Colors.black : Colors.white);
    }
  });
}
