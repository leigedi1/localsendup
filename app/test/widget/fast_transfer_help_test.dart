import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/widget/fast_transfer_help.dart';

void main() {
  testWidgets('small Android screen shows setup guidance without toggling radios', (tester) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: FastTransferHelp())));
    await tester.tap(find.text(t.up.fastTitle));
    await tester.pumpAndSettle();
    expect(find.text(t.up.usbSetup), findsOneWidget);
    expect(find.text(t.up.wifiSetup), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
