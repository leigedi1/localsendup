import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/config/brand.dart';
import 'package:localsend_app/widget/local_send_logo.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('Logo stays untinted on a $brightness surface', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: brightness, colorSchemeSeed: Colors.purple),
          home: const Scaffold(body: Center(child: LocalSendLogo(withText: true))),
        ),
      );
      await tester.pumpAndSettle();

      final logo = find.byType(LocalSendLogo);
      expect(find.text(appDisplayName), findsOneWidget);
      expect(find.descendant(of: logo, matching: find.byType(ColorFiltered)), findsNothing);
      final image = tester.widget<Image>(find.descendant(of: logo, matching: find.byType(Image)));
      expect(image.color, isNull);
      final box = tester.widget<DecoratedBox>(find.descendant(of: logo, matching: find.byType(DecoratedBox)));
      expect((box.decoration as BoxDecoration).color, brightness == Brightness.dark ? Colors.white : null);
    });
  }
}
