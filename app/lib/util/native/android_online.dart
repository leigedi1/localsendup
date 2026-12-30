import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_isolates/constants.dart';
import 'package:localsend_isolates/model/device.dart';

const _channel = MethodChannel('org.localsend.localsend_app/localsend');

typedef AndroidAccountStatus = ({
  bool loggedIn,
  int account,
  String username,
  String email,
});

AndroidAccountStatus _parseStatus(Map<dynamic, dynamic>? raw) {
  if (raw == null) {
    return (loggedIn: false, account: 0, username: '', email: '');
  }
  return (
    loggedIn: raw['loggedIn'] == true,
    account: (raw['account'] as num?)?.toInt() ?? 0,
    username: (raw['username'] as String?) ?? '',
    email: (raw['email'] as String?) ?? '',
  );
}

Future<({String hub, String pin})> androidOnlineRoute() async {
  final route = await _channel.invokeMapMethod<String, String>('onlineRoute');
  if (route == null) throw StateError('Missing route');
  return (hub: route['hub']!, pin: route['pin']!);
}

Future<AndroidAccountStatus> androidOnlineStatus() async {
  final raw = await _channel.invokeMapMethod<String, dynamic>('onlineStatus');
  return _parseStatus(raw);
}

Future<AndroidAccountStatus> androidOnlineLogin(String account, String password) async {
  final raw = await _channel.invokeMapMethod<String, dynamic>('onlineLogin', {
    'account': account,
    'password': password,
  });
  return _parseStatus(raw);
}

Future<AndroidAccountStatus> androidOnlineRegister(String username, String password, String email) async {
  final raw = await _channel.invokeMapMethod<String, dynamic>('onlineRegister', {
    'username': username,
    'password': password,
    'email': email,
  });
  return _parseStatus(raw);
}

Future<AndroidAccountStatus> androidOnlineLogout() async {
  final raw = await _channel.invokeMapMethod<String, dynamic>('onlineLogout');
  return _parseStatus(raw);
}

Future<({int account, List<dynamic> peers})> androidOnlinePublish(Map<String, dynamic>? offer) async {
  final text = await _channel.invokeMethod<String>('onlinePublish', {
    'offer': offer == null ? null : jsonEncode(offer),
  });
  if (text == null || text.isEmpty) {
    return (account: 0, peers: const []);
  }
  final decoded = jsonDecode(text) as Map<String, dynamic>;
  return (
    account: (decoded['account'] as num?)?.toInt() ?? 0,
    peers: (decoded['peers'] as List<dynamic>?) ?? const [],
  );
}

// ───────────────────────────── Rust QUIC P2P FFI ─────────────────────────────

DynamicLibrary? _cachedLib;
DynamicLibrary _rustLib() => _cachedLib ??= DynamicLibrary.open('librust_lib_localsend_app.so');

int rustOnlineStart({
  required String hub,
  required String pin,
  required String name,
  required String fingerprint,
  required int port,
}) {
  if (!Platform.isAndroid) return -1;
  return using((arena) {
    final fn = _rustLib().lookupFunction<Int32 Function(Pointer<Utf8>), int Function(Pointer<Utf8>)>('lsu_online_start');
    final cfg = jsonEncode({
      'hub': hub,
      'pin': pin,
      'name': name,
      'fingerprint': fingerprint.toUpperCase(),
      'port': port,
    });
    return fn(cfg.toNativeUtf8(allocator: arena));
  });
}

int rustOnlineSetPeers(List<dynamic> peers) {
  if (!Platform.isAndroid) return -1;
  return using((arena) {
    final fn = _rustLib().lookupFunction<Int32 Function(Pointer<Utf8>), int Function(Pointer<Utf8>)>('lsu_online_set_peers');
    final payload = jsonEncode(peers);
    return fn(payload.toNativeUtf8(allocator: arena));
  });
}

({String state, Map<String, dynamic>? offer, List<OnlinePeer> peers, String error}) rustOnlineSnapshot(String ownFingerprint) {
  if (!Platform.isAndroid) {
    return (state: 'idle', offer: null, peers: const [], error: '');
  }
  return using((arena) {
    final fn = _rustLib().lookupFunction<Int32 Function(Pointer<Uint8>, IntPtr), int Function(Pointer<Uint8>, int)>('lsu_online_snapshot');
    var cap = 65536;
    var buf = arena<Uint8>(cap);
    var n = fn(buf, cap);
    if (n == -3) {
      cap = 262144;
      buf = arena<Uint8>(cap);
      n = fn(buf, cap);
    }
    if (n <= 0) {
      return (state: 'idle', offer: null, peers: const [], error: '');
    }
    final json = jsonDecode(utf8.decode(buf.asTypedList(n))) as Map<String, dynamic>;
    final state = (json['state'] as String?) ?? 'idle';
    final offer = json['offer'] is Map<String, dynamic> ? json['offer'] as Map<String, dynamic> : null;
    final error = (json['error'] as String?) ?? '';
    final own = ownFingerprint.toUpperCase();
    final rows = <OnlinePeer>[];
    if (json['peers'] is List) {
      for (final item in (json['peers'] as List).take(16)) {
        if (item is Map<String, dynamic>) {
          final name = item['name'];
          final fp = item['fingerprint'];
          final st = item['state'];
          final port = item['port'];
          if (name is String && fp is String && st is String && port is int && fp != own) {
            rows.add(
              OnlinePeer(
                Device.empty.copyWith(
                  ip: '127.0.0.1',
                  version: protocolVersion,
                  https: true,
                  fingerprint: fp,
                  alias: name,
                  port: port,
                  channels: [HttpChannel(host: '127.0.0.1', port: port, https: true, outbound: ChannelOutbound.reachable)],
                ),
                st,
              ),
            );
          }
        }
      }
    }
    return (state: state, offer: offer, peers: rows, error: error);
  });
}

void rustOnlineRefresh() {
  if (!Platform.isAndroid) return;
  try {
    final fn = _rustLib().lookupFunction<Void Function(), void Function()>('lsu_online_refresh');
    fn();
  } catch (_) {}
}

void rustOnlineStop() {
  if (!Platform.isAndroid) return;
  try {
    final fn = _rustLib().lookupFunction<Void Function(), void Function()>('lsu_online_stop');
    fn();
  } catch (_) {}
}
