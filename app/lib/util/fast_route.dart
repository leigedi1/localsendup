import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/stored_security_context.dart';

typedef FastEndpoint = ({String host, int port});
typedef RouteSample = ({FastEndpoint endpoint, double mbps, bool usb});

/// Do not search adjacent addresses or merge devices by alias. Only consider
/// addresses confirmed for the selected fingerprint. Never probe a relay.
List<FastEndpoint> directEndpoints(Device device) {
  if (!device.https || device.ip == null) return [];
  final endpoints = <FastEndpoint>{
    (host: device.ip!, port: device.port),
    for (final c in device.channels.whereType<HttpChannel>())
      if (c.https && c.outbound == ChannelOutbound.reachable) (host: c.host, port: c.port),
  };
  return endpoints
      .where((e) {
        final ip = InternetAddress.tryParse(e.host);
        return ip != null &&
            !ip.isLoopback &&
            !ip.isMulticast &&
            !(ip.type == InternetAddressType.IPv6 && ip.isLinkLocal) &&
            ip.rawAddress.any((b) => b != 0) &&
            e.port > 0 &&
            e.port <= 65535;
      })
      .take(4)
      .toList();
}

RouteSample? fastestRoute(Iterable<RouteSample?> samples) {
  RouteSample? best;
  for (final sample in samples) {
    if (sample == null || !sample.mbps.isFinite || sample.mbps <= 0) continue;
    if (best == null || sample.mbps > best.mbps) best = sample;
  }
  return best;
}

/// One isolate for all candidates. A warm-up checks support before sending
/// 512 KiB of synthetic data. TLS setup is excluded from the timed interval.
Future<RouteSample?> measureRoutes(List<FastEndpoint> routes, String peer, StoredSecurityContext identity) => Isolate.run(() async {
  final tls = SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(utf8.encode(identity.certificate))
    ..usePrivateKeyBytes(utf8.encode(identity.privateKey));
  return fastestRoute(await Future.wait(routes.map((route) => probeDirectRoute(route, peer, tls))));
});

Future<RouteSample?> probeDirectRoute(FastEndpoint endpoint, String peer, SecurityContext tls) async {
  SecureSocket? connection;
  try {
    final socket = connection = await SecureSocket.connect(
      endpoint.host,
      endpoint.port,
      context: tls,
      onBadCertificate: (cert) => sha256.convert(cert.der).toString().toUpperCase() == peer.toUpperCase(),
      timeout: const Duration(milliseconds: 1500),
    );
    final cert = socket.peerCertificate;
    if (cert == null || sha256.convert(cert.der).toString().toUpperCase() != peer.toUpperCase()) return null;
    socket.setOption(SocketOption.tcpNoDelay, true);
    // A peer can return arbitrary response headers. Bound the total before
    // LineSplitter allocates an unterminated line.
    var remaining = 16 * 1024;
    final bounded = socket.map<List<int>>((bytes) {
      remaining -= bytes.length;
      if (remaining < 0) throw const FormatException('Oversized probe response');
      return bytes;
    });
    final lines = StreamIterator(bounded.transform(ascii.decoder).transform(const LineSplitter()));
    final host = endpoint.host.contains(':') ? '[${endpoint.host}]' : endpoint.host;
    Future<bool> exchange(int length) async {
      socket.add(ascii.encode('POST /api/localsend/v2/measure HTTP/1.1\r\nHost: $host:${endpoint.port}\r\nContent-Length: $length\r\n\r\n'));
      if (length > 0) socket.add(Uint8List(length));
      await socket.flush();
      if (!await lines.moveNext() || !lines.current.startsWith('HTTP/1.1 204 ')) return false;
      for (int i = 0; i < 32 && await lines.moveNext(); i++) {
        if (lines.current.isEmpty) return true;
      }
      return false;
    }

    if (!await exchange(0).timeout(const Duration(seconds: 1))) return null;
    const length = 512 * 1024;
    final watch = Stopwatch()..start();
    if (!await exchange(length).timeout(const Duration(seconds: 2))) return null;
    watch.stop();
    final usb =
        Platform.isAndroid &&
        (await NetworkInterface.list()).any(
          (nic) =>
              RegExp(r'^(usb|rndis|ncm)', caseSensitive: false).hasMatch(nic.name) && nic.addresses.any((a) => a.address == socket.address.address),
        );
    return (endpoint: endpoint, mbps: length * 8 / watch.elapsedMicroseconds, usb: usb);
  } on Exception {
    return null;
  } finally {
    connection?.destroy();
  }
}
