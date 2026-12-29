import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/mtp_page.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:refena_flutter/refena_flutter.dart';

void main() {
  for (final locale in AppLocale.values) {
    testWidgets('MTP navigates phone and storage and clears selections in ${locale.name}', (tester) async {
      await tester.runAsync(() => LocaleSettings.setLocale(locale));
      await tester.binding.setSurfaceSize(const Size(380, 540));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Future<List<MtpObject>> list(String device, String parent) async {
        return switch ((device, parent)) {
          ('', '') => [(id: 'p', name: 'Phone', kind: 3, size: 480)],
          ('p', '') => [(id: 's', name: 'Internal', kind: 2, size: 0)],
          ('p', 's') => [(id: 'd', name: 'DCIM', kind: 1, size: 0)],
          ('p', 'd') => [
            (id: '1', name: '一.png', kind: 0, size: 800),
            (id: '2', name: '二.png', kind: 0, size: 1000),
          ],
          _ => throw StateError('Unexpected MTP object'),
        };
      }

      await tester.pumpWidget(
        RefenaScope(
          child: MaterialApp(home: MtpPage(listObjects: list)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('USB 480 Mb/s'), findsOneWidget);
      expect(find.text(t.up.mtpPick), findsNothing);
      for (final item in ['Phone', 'Internal', 'DCIM', '一.png', '二.png']) {
        await tester.tap(find.text(item));
        await tester.pumpAndSettle();
      }
      expect(find.text(t.up.mtpPick), findsOneWidget);
      expect(find.text('${t.up.fromPhone} (2)'), findsOneWidget);
      await tester.tap(find.byTooltip(t.up.back));
      await tester.pumpAndSettle();
      expect(find.text('DCIM'), findsOneWidget);
      expect(find.textContaining(t.up.fromPhone), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
