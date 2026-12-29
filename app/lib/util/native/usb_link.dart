import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/util/usb_upload_route.dart';

typedef UsbLink = ({int index, String local, int prefix, String? gateway, int networkMbps, int usbMbps, int kind});

String _address(int value) => [24, 16, 8, 0].map((shift) => (value >> shift) & 255).join('.');

int? ipv4Number(String text) {
  final bytes = InternetAddress.tryParse(text)?.rawAddress;
  if (bytes == null || bytes.length != 4) return null;
  return bytes.fold<int>(0, (v, byte) => (v << 8) | byte);
}

extension UsbLinkInfo on UsbLink {
  // Drivers can report a virtual Ethernet rate higher than the USB bus.
  int get effectiveMbps => usbMbps == 0 || networkMbps == 0 ? max(usbMbps, networkMbps) : min(usbMbps, networkMbps);

  bool includes(String ip) {
    final peer = ipv4Number(ip);
    final host = ipv4Number(local);
    if (peer == null || host == null || peer == host || prefix < 1 || prefix > 32) return false;
    final mask = (0xffffffff << (32 - prefix)) & 0xffffffff;
    if ((host & mask) != (peer & mask) || peer >= 0xe0000000 || peer >> 24 == 127) return false;
    return prefix >= 31 || (peer & ~mask) != 0 && (peer & ~mask) != (0xffffffff ^ mask);
  }

  bool routesTo(String ip) => includes(ip) && usesInterface(ipv4Number(ip)!, index);
}

Future<List<UsbLink>> readUsbLinks() => Isolate.run(_readLinks);

List<UsbLink> _readLinks() {
  const capacity = 64;
  const width = 7;
  final enumerate = DynamicLibrary.executable().lookupFunction<Int32 Function(Pointer<Uint32>, Int32), int Function(Pointer<Uint32>, int)>(
    'LsuUsbLinks',
  );
  final ptr = calloc<Uint32>(capacity * width);
  try {
    final count = enumerate(ptr, capacity);
    if (count < 0 || count > capacity) throw StateError('USB network enumeration failed');
    return List.generate(count, (i) {
      final row = ptr + i * width;
      return (
        index: row[0],
        local: _address(row[1]),
        prefix: row[2],
        gateway: row[3] == 0 ? null : _address(row[3]),
        networkMbps: row[4],
        usbMbps: row[5],
        kind: row[6],
      );
    });
  } finally {
    calloc.free(ptr);
  }
}

/// Select only confirmed channels belonging to the chosen peer. Never downgrade
/// HTTPS or substitute a different device merely because its alias matches.
(Device, UsbLink)? wiredTarget(Device device, List<UsbLink> links, {bool Function(UsbLink, String)? route}) {
  if (links.isEmpty) return null;
  (Device, UsbLink)? best;
  for (final channel in device.channels.whereType<HttpChannel>()) {
    if (channel.outbound == ChannelOutbound.failed || !channel.https && device.https) continue;
    if (channel.outbound != ChannelOutbound.reachable && channel.host != device.ip) continue;
    for (final link in links) {
      if (!(route?.call(link, channel.host) ?? link.routesTo(channel.host))) continue;
      if (best != null && best.$2.effectiveMbps >= link.effectiveMbps) continue;
      best = (device.copyWith(ip: channel.host, port: channel.port, https: channel.https), link);
    }
  }
  return best;
}
