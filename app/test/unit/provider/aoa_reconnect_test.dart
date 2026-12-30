import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const saved = 0x123456789abcde;
  late RefenaContainer ref;
  late AoaMonitor monitor;
  late DateTime now;
  late (int, int) attached;
  late int response;
  late List<int> switches;
  Completer<(int, int)>? blocked;

  setUp(() {
    SharedPreferences.setMockInitialValues({'aoa_auto_device_v1': saved});
    ref = RefenaContainer();
    switches = [];
    attached = (-1, saved);
    now = DateTime(2026);
    response = -2;
    blocked = null;
    monitor = AoaMonitor(
      ref,
      now: () => now,
      windowsScan: (key) async {
        if (key == 0) return blocked == null ? attached : await blocked!.future;
        expect(ref.read(aoaProvider).status, -4);
        switches.add(key);
        return (response, key);
      },
    );
  });
  tearDown(() => ref.disposeContainer());

  test('busy WinUSB retries even though the same device remains visible', () async {
    await monitor.refresh();
    expect(ref.read(aoaProvider).status, -2);
    await monitor.refresh();
    expect(switches, [saved]);
    now = now.add(const Duration(seconds: 2));
    response = -4;
    await monitor.refresh();
    expect(switches, [saved, saved]);
    expect(ref.read(aoaProvider).status, -4);
    attached = (0, 0);
    await monitor.refresh();
    expect(ref.read(aoaProvider).status, -4);
    attached = (-1, saved);
    await monitor.refresh(retrySaved: true);
    expect(switches.length, 2);
    now = now.add(const Duration(seconds: 13));
    await monitor.refresh();
    expect(switches.length, 3);
  });

  test('retries are bounded, opening the USB panel and replugging each re-arm discovery', () async {
    response = -3;
    for (int i = 0; i < 9; i++) {
      await monitor.refresh();
      now = now.add(const Duration(seconds: 10));
    }
    expect(switches.length, 4);
    await monitor.refresh(retrySaved: true);
    expect(switches.length, 5);
    attached = (0, 0);
    await monitor.refresh();
    expect(ref.read(aoaProvider), disconnectedAoa);
    attached = (-1, saved);
    await monitor.refresh();
    expect(switches.length, 6);
  });

  test('same device can return directly from a connected port without a disconnected poll', () async {
    ref.notifier(aoaProvider).setState((_) => (status: 54201, candidate: 0, peer: Device.empty.copyWith(port: 54201)));
    await monitor.refresh();
    expect(switches, [saved]);
    expect(ref.read(aoaProvider).peer, isNull);
  });

  test('pending connect applies only to the candidate displayed before the scan', () async {
    attached = (-1, 77);
    await monitor.refresh(retrySaved: true);
    expect(switches, isEmpty);
    blocked = Completer();
    final scan = monitor.refresh();
    final tap = monitor.refresh(approve: true);
    attached = (-1, 78);
    blocked!.complete(attached);
    blocked = null;
    await Future.wait([scan, tap]);
    expect(switches, isEmpty);
    await monitor.refresh(approve: true);
    expect(switches, [78]);
  });

  test('a user retry waits for the active scan, passive ticks do not schedule switches', () async {
    await monitor.refresh();
    blocked = Completer();
    final scan = monitor.refresh();
    final tap = monitor.refresh(retrySaved: true);
    await monitor.refresh();
    blocked!.complete(attached);
    blocked = null;
    await Future.wait([scan, tap]);
    expect(switches, [saved, saved]);
  });

  test('MTP browsing and forgotten devices do not trigger AOA', () async {
    await monitor.refresh();
    monitor.setUsingMtp(true);
    now = now.add(const Duration(seconds: 20));
    await monitor.refresh(retrySaved: true);
    expect(switches, [saved]);
    monitor.setUsingMtp(false);
    await monitor.forget();
    await monitor.refresh(retrySaved: true);
    expect(switches, [saved]);
  });
}
