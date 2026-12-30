import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_app/widget/usb_transfer_panel.dart';
import 'package:refena_flutter/refena_flutter.dart';

void main() {
  const UsbLink link = (index: 5, local: '169.254.5.3', prefix: 16, gateway: null, networkMbps: 10000, usbMbps: 5000, kind: 1);
  const phone = (id: 'android', name: 'Phone', kind: 3, size: 480);
  for (final locale in AppLocale.values) {
    testWidgets('USB shortcut handles hotplug and resolves the transport in ${locale.name}', (tester) async {
      await tester.runAsync(() => LocaleSettings.setLocale(locale));
      UsbLink? chosen;
      UsbTargets targets = (links: [], phones: []);
      await tester.pumpWidget(
        RefenaScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 255,
                height: 62,
                child: UsbTransferPanel(
                  probe: (_) async => targets,
                  onConnect: (link) async => chosen = link,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(ExpansionTile), findsNothing);
      expect(find.byTooltip(t.usb.guide), findsOneWidget);
      expect(find.text(t.up.connectUsb), findsOneWidget);
      final context = tester.element(find.byType(UsbTransferPanel));
      await tester.tap(find.text(t.usb.title));
      await tester.pumpAndSettle();
      expect(find.text(t.up.plugIn), findsOneWidget);
      context.ref.notifier(usbProvider).setState((_) => [link]);
      targets = (links: [link], phones: []);
      await tester.pump(const Duration(seconds: 3));
      await tester.pumpAndSettle();
      expect(chosen, link);
      expect(find.textContaining('≥5000 Mb/s'), findsOneWidget);
      chosen = null;
      targets = (links: [link], phones: [phone]);
      await tester.tap(find.text(t.usb.title));
      await tester.pumpAndSettle();
      expect(find.text(phone.name), findsOneWidget);
      expect(chosen, isNull);
      await tester.tap(find.textContaining(link.local));
      await tester.pumpAndSettle();
      expect(chosen, link);
      targets = (links: [], phones: [phone]);
      context.ref.notifier(aoaProvider).setState((_) => (status: -1, peer: null, candidate: 321));
      await tester.pumpAndSettle();
      await tester.tap(find.text(t.usb.title));
      await tester.pumpAndSettle();
      expect(find.text(t.up.nativeConnect), findsOneWidget);
      expect(find.text(phone.name), findsOneWidget);
      context.ref.notifier(aoaProvider).setState((_) => (status: -4, peer: null, candidate: 321));
      await tester.pump();
      expect(find.text(t.up.nativeWaiting), findsWidgets);
      expect(find.text(t.up.nativeConnect), findsNothing);
      context.ref.notifier(aoaProvider).setState((_) => (status: -5, peer: null, candidate: 0));
      await tester.pumpAndSettle();
      expect(find.text(t.up.nativeDriver), findsOneWidget);
      expect(find.text(phone.name), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
