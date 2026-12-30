import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/pages/tabs/send_tab_vm.dart';
import 'package:localsend_isolates/model/file_type.dart';
import 'package:refena_flutter/refena_flutter.dart';

SendTabVm fakeSend(bool selected) => SendTabVm(
  sendMode: SendMode.single,
  selectedFiles: selected
      ? [
          const CrossFile(
            name: 'A long test file from my desktop.pdf',
            fileType: FileType.other,
            size: 12345678,
            thumbnail: null,
            asset: null,
            path: null,
            bytes: null,
            lastModified: null,
            lastAccessed: null,
          ),
        ]
      : [],
  localIps: [],
  nearbyDevices: [],
  favoriteDevices: [],
  onTapAddress: (_, {usbLink}) async {},
  onTapFavorite: (_) async {},
  onTapSendMode: (_, _) async {},
  onTapDevice: (_, _, {authorized}) async {},
  onTapDeviceMultiSend: (_, _) async {},
);
void main() {
  testWidgets('Android shows the wordmark only without the branded rail', (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    for (final size in [const Size(390, 820), const Size(900, 410), const Size(700, 980), const Size(1100, 720)]) {
      await tester.binding.setSurfaceSize(size);
      final tablet = size.shortestSide >= 600;
      await tester.pumpWidget(
        RefenaScope(
          child: MaterialApp(
            theme: ThemeData(platform: TargetPlatform.android),
            home: Scaffold(
              body: ReceiveLayout(
                brandedRail: tablet,
                alias: 'Device',
                ready: true,
                ids: '',
                usb: '',
                save: (_) async {},
                history: () {},
                info: () {},
                share: () {},
                banner: const SizedBox(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(t.appName), tablet ? findsNothing : findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  for (final locale in AppLocale.values) {
    testWidgets('One screen at minimum and default Windows sizes, ${locale.name}', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      await tester.runAsync(() => LocaleSettings.setLocale(locale));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      try {
        for (final size in [const Size(320, 450), const Size(320, 510), const Size(450, 510), const Size(742, 560), const Size(1090, 730)]) {
          await tester.binding.setSurfaceSize(size);
          Future<void> show(Widget child) async {
            await tester.pumpWidget(
              RefenaScope(
                child: MaterialApp(home: Scaffold(body: child)),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }

          await show(
            ReceiveLayout(
              alias: 'Desktop',
              ready: true,
              ids: '#128   #012',
              usb: '192.168.1.1',
              save: (_) async {},
              history: () {},
              info: () {},
              share: () {},
              banner: const SizedBox(),
            ),
          );
          expect(find.byType(Scrollable), findsNothing);
          expect(find.text(t.receiveTab.link).hitTestable(), findsOneWidget);
          for (final selected in [false, true]) {
            await show(SendLayout(vm: fakeSend(selected), tools: const SizedBox(width: 160)));
            expect(find.text(t.usb.title).hitTestable(), findsOneWidget);
            expect(find.text(t.up.online).hitTestable(), findsOneWidget);
            expect(find.text(t.troubleshootPage.title).hitTestable(), findsOneWidget);
            final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
            expect(list.position.maxScrollExtent, 0);
          }
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }
  test('Font color follows the selected hue and maintains contrast', () {
    for (final brightness in Brightness.values) {
      final theme = ThemeData(brightness: brightness);
      for (final color in [Colors.white, Colors.black, Colors.purple, Colors.orange]) {
        final custom = withFontColor(theme, color);
        final bg = custom.colorScheme.surface.computeLuminance() + .05;
        final fg = custom.textTheme.bodyMedium!.color!.computeLuminance() + .05;
        expect(fg > bg ? fg / bg : bg / fg, greaterThanOrEqualTo(4.5));
        expect(custom.textTheme.titleMedium!.color, custom.colorScheme.onSurface);
      }
    }
  });
}
