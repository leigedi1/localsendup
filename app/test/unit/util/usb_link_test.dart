import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/file_transfer_provider.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/file_status.dart';
import 'package:localsend_isolates/util/upload_policy.dart';

class _CountingTransfers extends FileTransferNotifier {
  int changes = 0;

  @override
  void notifyListeners() => changes++;
}

void main() {
  const UsbLink pc = (index: 7, local: '169.254.5.6', prefix: 16, gateway: null, networkMbps: 20000, usbMbps: 0, kind: 1);
  const UsbLink phone = (index: 8, local: '192.168.43.2', prefix: 30, gateway: '192.168.43.1', networkMbps: 1000, usbMbps: 480, kind: 2);
  const desktop = HttpChannel(host: '169.254.202.8', port: 53317, https: true, outbound: ChannelOutbound.reachable);
  const mobile = HttpChannel(host: '192.168.43.1', port: 53318, https: true, outbound: ChannelOutbound.reachable);
  final peer = Device.empty.copyWith(ip: '10.0.0.1', fingerprint: 'peer', https: true, channels: [mobile, desktop]);

  test('Direct link includes APIPA peers outside the local /24', () {
    expect(pc.includes(desktop.host), isTrue);
    for (final invalid in ['::1', '0.0.0.0', '169.254.5.6', '169.254.255.255', '169.254.0.0', 'invalid', '192.168.1.1']) {
      expect(pc.includes(invalid), isFalse);
    }
    expect(phone.includes(phone.gateway!), isTrue);
    expect(phone.includes('192.168.43.3'), isFalse);
  });
  test('Fastest confirmed route preserves peer identity and port', () {
    final selected = wiredTarget(peer, [phone, pc], route: (link, ip) => link.includes(ip))!;
    expect(selected.$1.ip, desktop.host);
    expect(selected.$1.port, desktop.port);
    expect(selected.$1.fingerprint, peer.fingerprint);
    expect(selected.$2, pc);
    expect(wiredTarget(peer, [phone, pc], route: (link, ip) => false), isNull);
  });
  test('No downgrade to HTTP, unverified alternative or failed channel', () {
    for (final candidate in [
      desktop.copyWith(https: false),
      desktop.copyWith(outbound: ChannelOutbound.failed),
      desktop.copyWith(outbound: ChannelOutbound.untested),
    ]) {
      expect(wiredTarget(peer.copyWith(channels: [candidate]), [pc], route: (link, ip) => true), isNull);
    }
  });
  test('Bounded parallelism follows link and disk workload', () {
    const small = [500, 1000, 1500, 2000];
    expect(phone.effectiveMbps, 480);
    expect(uploadConcurrency(null, small), 2);
    expect(uploadConcurrency(0, small), 2);
    expect(uploadConcurrency(100, small), 1);
    expect(uploadConcurrency(phone.effectiveMbps, small), 2);
    expect(uploadConcurrency(1000, small), 3);
    expect(uploadConcurrency(pc.effectiveMbps, small), 4);
    expect(uploadConcurrency(pc.effectiveMbps, [1 << 30, 1 << 30]), 2);
  });
  test('Duplicate events do not redraw and late progress cannot undo completion', () {
    final state = _CountingTransfers();
    for (final p in [0.75, 0.75, double.nan]) {
      state.setProgress(sessionId: 's', fileId: 'a', progress: p);
    }
    state.setStatus(sessionId: 's', fileId: 'a', status: FileStatus.finished);
    state.setProgress(sessionId: 's', fileId: 'a', progress: 0.9);
    expect(state.getProgress(sessionId: 's', fileId: 'a'), 1);
    expect(state.changes, 2);
    state.setStatus(sessionId: 's', fileId: 'a', status: FileStatus.queue);
    expect(state.getProgress(sessionId: 's', fileId: 'a'), 0);
  });
}
