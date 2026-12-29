import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_app/widget/usb_transfer_panel.dart';
import 'package:refena_flutter/refena_flutter.dart';

void main() {
  for (final locale in AppLocale.values) {
    testWidgets('USB panel responds to hotplug and forwards the selected link in ${locale.name}', (tester) async {
      await tester.runAsync(() => LocaleSettings.setLocale(locale));
      const UsbLink link = (index: 5, local: '169.254.5.3', prefix: 16, gateway: null, networkMbps: 10000, usbMbps: 5000, kind: 1);
      UsbLink? chosen;
      await tester.pumpWidget(
        RefenaScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: ListView(
                  children: [
                    UsbTransferPanel(
                      onConnect: (selected) async {
                        chosen = selected;
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(t.usb.offline), findsOneWidget);
      final context = tester.element(find.byType(UsbTransferPanel));
      context.ref.notifier(usbProvider).setState((_) => [link]);
      await tester.pumpAndSettle();
      expect(find.textContaining('≥5000 Mb/s'), findsOneWidget);
      await tester.tap(find.text(t.usb.title));
      await tester.pumpAndSettle();
      expect(find.textContaining('169.254.5.3'), findsOneWidget);
      expect(chosen, isNull);
      await tester.tap(find.byTooltip(t.usb.manual));
      await tester.pumpAndSettle();
      expect(chosen, link);
      context.ref.notifier(usbProvider).setState((_) => []);
      await tester.pumpAndSettle();
      expect(find.byTooltip(t.usb.manual), findsNothing);
    });
  }
}
