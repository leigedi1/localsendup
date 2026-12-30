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
  Completer<void>? _active;
  int _generation = 0;
  bool _usingMtp = false;
  final Future<(int, int)> Function(int) _windowsScan;
  final bool _windows;
  final DateTime Function() _now;
  int _tries = 0;
  DateTime? _retryAt;
  bool _disposed = false;
  int _attempted = 0;
  int _pending = 0;
  int _failures = 0;
  int _probingPort = 0;
  DateTime? _switched;
  static const _saved = 'aoa_auto_device_v1';
  AoaMonitor(this.ref, {Future<(int, int)> Function(int)? windowsScan, DateTime Function() now = DateTime.now})
    : _windows = windowsScan != null || Platform.isWindows,
      _windowsScan = windowsScan ?? _scanWindows,
      _now = now;

  void _resetAttempts() {
    _attempted = 0;
    _tries = 0;
    _retryAt = null;
    _switched = null;
    _pending = 0;
  }

  // An explicit MTP choice owns the connection until the browser closes.
  void setUsingMtp(bool value) {
    _usingMtp = value;
    if (value) {
      _retryAt = null;
      _tries = 4;
    }
  }

  void _invalidate() {
    _generation++;
    _failures = 0;
    _probingPort = 0;
    _resetAttempts();
    _stopNative();
  }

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
          _invalidate();
          _publish(0, 0);
        }
        unawaited(refresh(event: true));
      });
    }
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(refresh()));
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (Platform.isAndroid) setUsbAccessoryEventHandler(null);
    _invalidate();
  }

  void _publish(int status, int key, [Device? peer]) {
    if (_disposed) return;
    final prev = ref.read(aoaProvider);
    if (prev.status == status && prev.peer == peer && prev.candidate == key) return;
    ref.notifier(aoaProvider).setState((_) => (status: status, peer: peer, candidate: key));
  }

  Future<void> refresh({bool approve = false, bool retrySaved = false, bool event = false}) async {
    if (_disposed) return;
    // Coalesce timer ticks. Wait for a real scan to finish on explicit actions
    // instead of silently dropping the tap after 1.5s during a TLS probe.
    final requestedKey = approve ? ref.read(aoaProvider).candidate : 0;
    final generation = _generation;
    bool stale() => _disposed || generation != _generation;
    while (_active != null) {
      if (!approve && !retrySaved && !event) return;
      await _active!.future;
      if (stale()) return;
    }
    final active = _active = Completer<void>();
    try {
      final prev = ref.read(aoaProvider);
      var (status, key) = _windows ? await _windowsScan(0) : _scan(-1, 0);
      if (stale()) return;
      if (Platform.isAndroid) {
        if (status > 0) {
          final attached = await isUsbAccessoryAttached();
          if (stale()) return;
          if (!attached) {
            _stopNative();
            status = 0;
          }
        }
        if (status == 0) {
          final fd = await openUsbAccessory(ask: approve);
          if (fd >= 0) {
            // Pass ownership to Rust even when detach raced the channel reply.
            (status, key) = _scan(fd, 0);
            if (stale()) _stopNative();
          } else if (fd != -1) {
            status = fd;
          }
        }
      }
      if (stale()) return;
      if (_windows) {
        if (prev.peer != null && status <= 0) _resetAttempts();
        final now = _now();
        // Switching normally removes the old interface for a few seconds.
        // Never send a second switch request while that one is in flight.
        if (_switched != null && now.difference(_switched!) < const Duration(seconds: 12) && (status == 0 || (status == -1 && key == _attempted))) {
          _publish(-4, 0);
          return;
        }
        _switched = null;
        if (status == -1 && key > 0) {
          if (_attempted != key) _resetAttempts();
          final prefs = await SharedPreferences.getInstance();
          if (stale()) return;
          final remembered = prefs.getInt(_saved) == key;
          final manual = approve && requestedKey == key;
          final retry = _tries < 4 && (_retryAt == null || !now.isBefore(_retryAt!));
          if (!_usingMtp && (manual || (remembered && (retrySaved || retry)))) {
            if (manual || retrySaved) _tries = 0;
            _attempted = key;
            _tries++;
            _pending = key;
            // Disable the MTP choice as soon as switching starts. WinUSB may
            // already have disconnected that interface by the time it returns.
            _publish(-4, 0);
            (status, key) = await _windowsScan(key);
            if (stale()) return;
            _retryAt = _now().add(Duration(seconds: 1 << _tries));
            if (status == -4) {
              _switched = _now();
            } else if (status <= 0) {
              _pending = 0;
            }
          } else if (_attempted == key && prev.candidate == key && (prev.status == -2 || prev.status == -3)) {
            status = prev.status;
          }
        }
        if (status == 0 || status == -5 || status == -6 || status == -7) _resetAttempts();
      }
      if (status <= 0) {
        _failures = 0;
        _probingPort = 0;
        _publish(status, status == -4 ? 0 : key);
        return;
      }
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
      if (stale()) return;
      if (device == null) {
        if (++_failures >= 15) _publish(-3, 0);
        return;
      }
      _publish(status, 0, device);
      if (_windows && _pending > 0) {
        final prefs = await SharedPreferences.getInstance();
        if (!stale() && _pending > 0) await prefs.setInt(_saved, _pending);
        if (!stale()) _resetAttempts();
      }
    } catch (_) {
      if (!stale()) _publish(-3, _attempted);
    } finally {
      _active = null;
      active.complete();
    }
  }

  Future<void> forget() async {
    await (await SharedPreferences.getInstance()).remove(_saved);
    _pending = 0;
  }
}
