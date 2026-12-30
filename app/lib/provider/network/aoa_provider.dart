import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:localsend_app/provider/security_provider.dart';
import 'package:localsend_app/util/fast_route.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/stored_security_context.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef AoaState = ({int status, Device? peer, int candidate});
const disconnectedAoa = (status: 0, peer: null, candidate: 0);
final aoaProvider = StateProvider<AoaState>((ref) => disconnectedAoa);
final aoaMonitorProvider = Provider((ref) => AoaMonitor(ref));

DynamicLibrary _library() => DynamicLibrary.open(Platform.isAndroid ? 'librust_lib_localsend_app.so' : 'rust_lib_localsend_app.dll');

(int, int) _scan(int fd, int approved) {
  final library = _library();
  final poll = library.lookupFunction<Int32 Function(Int32, Int64), int Function(int, int)>('lsu_aoa_poll');
  final key = library.lookupFunction<Int64 Function(), int Function()>('lsu_aoa_candidate');
  return (poll(fd, approved), key());
}

// Pass only primitive values across the isolate boundary, never a timer or a provider.
Future<(int, int)> _scanWindows(int approved) => Isolate.run(() => _scan(-1, approved));

/// Only the temporary local socket opened by our native bridge can be a USB
/// candidate. Discovery data from the LAN cannot add loopback addresses.
List<FastEndpoint> transferEndpoints(Device target, Device? usb) {
  final candidates = directEndpoints(target);
  if (usb != null && usb.ip == '127.0.0.1' && usb.https && usb.port > 0 && target.fingerprint == usb.fingerprint && target.fingerprint.isNotEmpty) {
    return [(host: usb.ip!, port: usb.port), ...candidates.take(3)];
  }
  return candidates;
}

Uri accessoryInfoUri(int port) => Uri.https('127.0.0.1:$port', '/api/localsend/v2/info');

Future<Device?> identifyAccessory(int port, StoredSecurityContext identity) async {
  final tls = SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(utf8.encode(identity.certificate))
    ..usePrivateKeyBytes(utf8.encode(identity.privateKey));
  final client = HttpClient(context: tls)
    ..connectionTimeout = const Duration(seconds: 2)
    ..findProxy = (_) => 'DIRECT';
  client.badCertificateCallback = (_, host, p) => host == '127.0.0.1' && p == port;
  try {
    // Discovery only. Compare the claimed identity with the actual certificate.
    // All subsequent requests use the pinned client, including the speed test.
    final req = await client.getUrl(accessoryInfoUri(port)).timeout(const Duration(seconds: 3));
    req.followRedirects = false;
    final response = await req.close().timeout(const Duration(seconds: 3));
    final cert = response.certificate;
    if (response.statusCode != 200 || cert == null) return null;
    final fingerprint = sha256.convert(cert.der).toString().toUpperCase();
    if (fingerprint == identity.certificateHash.toUpperCase()) return null;
    final data = <int>[];
    await for (final chunk in response.timeout(const Duration(seconds: 2))) {
      if (data.length + chunk.length > 8192) return null;
      data.addAll(chunk);
    }
    final obj = jsonDecode(utf8.decode(data)) as Map<String, dynamic>;
    if ((obj['fingerprint'] as String).toUpperCase() != fingerprint) return null;
    final alias = (obj['alias'] as String).trim();
    if (alias.isEmpty || alias.length > 128) return null;
    return Device.empty.copyWith(
      ip: '127.0.0.1',
      port: port,
      https: true,
      alias: alias,
      version: obj['version'] as String,
      deviceModel: obj['deviceModel'] as String?,
      deviceType: Platform.isAndroid ? DeviceType.desktop : DeviceType.mobile,
      fingerprint: fingerprint,
      channels: [HttpChannel(host: '127.0.0.1', port: port, https: true, outbound: ChannelOutbound.reachable)],
    );
  } finally {
    client.close(force: true);
  }
}

class AoaMonitor {
  final Ref ref;
  Timer? _timer;
  bool _busy = false;
  bool _disposed = false;
  int _attempted = 0;
  int _pending = 0;
  int _failures = 0;
  int _probingPort = 0;
  DateTime? _switched;
  static const _saved = 'aoa_auto_device_v1';
  AoaMonitor(this.ref);
  void _stopNative() {
    try {
      _library().lookupFunction<Void Function(), void Function()>('lsu_aoa_stop')();
    } catch (_) {}
  }

  void start() {
    _disposed = false;
    _timer?.cancel();
    if (Platform.isAndroid) {
      setUsbAccessoryEventHandler((event) {
        if (_disposed) return;
        if (event == 'detached') {
          _stopNative();
          _failures = 0;
          _probingPort = 0;
          _publish(0, 0);
        }
        unawaited(refresh());
      });
    }
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(refresh()));
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (Platform.isAndroid) setUsbAccessoryEventHandler(null);
    _stopNative();
  }

  void _publish(int status, int key, [Device? peer]) {
    if (_disposed) return;
    final prev = ref.read(aoaProvider);
    if (prev.status == status && prev.peer == peer && prev.candidate == key) return;
    ref.notifier(aoaProvider).setState((_) => (status: status, peer: peer, candidate: key));
  }

  Future<void> refresh({bool approve = false}) async {
    if (approve && _busy) {
      // A tap while the two-second status check finishes must not be lost.
      for (int n = 0; n < 30 && _busy && !_disposed; n++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final prev = ref.read(aoaProvider);
      var (status, key) = Platform.isWindows ? await _scanWindows(0) : _scan(-1, 0);
      if (_disposed) return;
      if (Platform.isAndroid) {
        if (status > 0 && !await isUsbAccessoryAttached()) {
          _stopNative();
          status = 0;
        }
        if (status == 0) {
          final fd = await openUsbAccessory(ask: approve);
          if (fd >= 0) {
            (status, key) = _scan(fd, 0);
          } else if (fd != -1) {
            status = fd;
          }
        }
      }
      if (Platform.isWindows) {
        if (prev.peer != null && status <= 0) {
          _attempted = 0;
          _switched = null;
          _pending = 0;
        }
        if (approve) {
          _switched = null;
          _attempted = 0;
        }
      }
      if (Platform.isWindows && status == -1 && key > 0) {
        final prefs = await SharedPreferences.getInstance();
        if (_disposed) return;
        final switching = _switched != null && DateTime.now().difference(_switched!) < const Duration(seconds: 12);
        if (switching && prev.status == -4 && !approve) {
          _publish(-4, 0);
          return;
        }
        if (_switched != null && !switching) {
          _switched = null;
        }
        if (approve || (_attempted != key && prefs.getInt(_saved) == key)) {
          _attempted = key;
          _pending = key;
          (status, key) = await _scanWindows(key);
          if (status == -4) {
            _switched = DateTime.now();
          } else {
            _pending = 0;
          }
        } else if (_attempted == key && prev.candidate == key && prev.status < -1 && prev.status != -4) {
          status = prev.status;
        }
      }
      if (status == 0) {
        if (_switched != null && DateTime.now().difference(_switched!) < const Duration(seconds: 12)) {
          _publish(-4, 0);
          return;
        }
        _switched = null;
        _attempted = 0;
        _pending = 0;
      }
      if (status == -5 || status == -6) _pending = 0;
      if (status <= 0) {
        _failures = 0;
        _probingPort = 0;
        _publish(status, status == -4 ? 0 : key);
        return;
      }
      _switched = null;
      if (prev.peer?.port == status) return;
      if (_probingPort != status) {
        _probingPort = status;
        _failures = 0;
      }
      if (_failures < 15) _publish(-4, 0);
      Device? device;
      try {
        device = await identifyAccessory(status, ref.read(securityProvider));
      } catch (_) {}
      if (_disposed) return;
      if (device == null) {
        if (++_failures >= 15) _publish(-3, 0);
        return;
      }
      _publish(status, 0, device);
      if (Platform.isWindows && _pending > 0) {
        await (await SharedPreferences.getInstance()).setInt(_saved, _pending);
        _pending = 0;
      }
    } catch (_) {
      _publish(-3, 0);
    } finally {
      _busy = false;
    }
  }

  Future<void> forget() async {
    await (await SharedPreferences.getInstance()).remove(_saved);
    _pending = 0;
  }
}
