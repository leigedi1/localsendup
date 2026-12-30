import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/util/fast_route.dart';
import 'package:localsend_isolates/model/device.dart';

void main() {
  const wired = HttpChannel(host: '169.254.10.7', port: 53318, https: true, outbound: ChannelOutbound.reachable);
  const wifi = (host: '192.168.1.15', port: 53317);
  const usb = (host: '169.254.10.7', port: 53318);
  final peer = Device.empty.copyWith(
    ip: wifi.host,
    port: wifi.port,
    fingerprint: 'peer',
    https: true,
    channels: [
      wired,
      wired,
      wired.copyWith(host: '10.2.3.4', https: false),
      wired.copyWith(host: '10.2.3.5', outbound: ChannelOutbound.failed),
      wired.copyWith(host: '10.2.3.6', outbound: ChannelOutbound.untested),
      wired.copyWith(host: '127.0.0.1'),
      wired.copyWith(host: '::'),
      wired.copyWith(host: '239.1.2.3'),
      wired.copyWith(host: 'example.invalid'),
      wired.copyWith(port: 65536),
    ],
  );
  test('probe only direct HTTPS addresses and retain USB link-local IPv4', () {
    expect(directEndpoints(peer), [wifi, usb]);
    expect(directEndpoints(peer.copyWith(https: false)), isEmpty);
    expect(directEndpoints(peer.copyWith(ip: null)), isEmpty);
  });
  test('accessory discovery always uses TLS through the local bridge', () {
    expect(accessoryInfoUri(48100).toString(), 'https://127.0.0.1:48100/api/localsend/v2/info');
  });
  test('only the local accessory with the same certificate can join the Wi-Fi routes', () {
    final accessory = peer.copyWith(ip: '127.0.0.1', port: 48100, channels: []);
    expect(transferEndpoints(peer, accessory), [(host: '127.0.0.1', port: 48100), wifi, usb]);
    expect(transferEndpoints(peer, accessory.copyWith(fingerprint: 'other')), [wifi, usb]);
    expect(transferEndpoints(peer, accessory.copyWith(https: false)), [wifi, usb]);
    expect(transferEndpoints(accessory, null), isEmpty);
    expect(transferEndpoints(accessory, accessory), [(host: '127.0.0.1', port: 48100)]);
  });
  test('measured speed wins in either direction, ties preserve the primary route', () {
    const wireless = (endpoint: wifi, mbps: 355.0, usb: false);
    for (final speed in [100.0, 355.0, 931.0]) {
      final cable = (endpoint: usb, mbps: speed, usb: true);
      expect(fastestRoute([null, wireless, cable]), speed > 355 ? cable : wireless);
    }
  });
  test('failed and invalid samples leave selection to the existing client', () {
    expect(
      fastestRoute([
        null,
        for (final speed in [double.infinity, double.nan, 0.0, -1.0]) (endpoint: usb, mbps: speed, usb: true),
      ]),
      isNull,
    );
  });
}
