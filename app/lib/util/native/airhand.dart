import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:localsend_isolates/constants.dart';
import 'package:localsend_isolates/model/device.dart';

typedef _ExchangeNative = Int32 Function(Pointer<Utf16>, Pointer<Utf8>, Uint32, Pointer<Uint8>, Uint32, Pointer<Uint32>);
typedef _Exchange = int Function(Pointer<Utf16>, Pointer<Utf8>, int, Pointer<Uint8>, int, Pointer<Uint32>);
final _lib = DynamicLibrary.executable();

String? findAirhand() => using((arena) {
  final getPath = _lib.lookupFunction<Int32 Function(Pointer<Utf16>, Int32), int Function(Pointer<Utf16>, int)>('LsuAirPath');
  final path = arena<Uint16>(32768).cast<Utf16>();
  return getPath(path, 32768) == 1 ? path.toDartString() : null;
});

bool isLocalCompanion(String exe) => using((arena) {
  if (exe.contains('\u0000')) return false;
  final check = _lib.lookupFunction<Int32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('LsuAirLocalPath');
  return check(exe.toNativeUtf16(allocator: arena)) == 1;
});

bool airhandRunning(String exe, [int pid = 0]) => using((arena) {
  final check = _lib.lookupFunction<Int32 Function(Pointer<Utf16>, Uint32), int Function(Pointer<Utf16>, int)>('LsuAirRunning');
  return check(exe.toNativeUtf16(allocator: arena), pid) != 0;
});

bool ownsTunnel(String exe, int pid, int port) => using((arena) {
  final check = _lib.lookupFunction<Int32 Function(Pointer<Utf16>, Uint32, Uint32), int Function(Pointer<Utf16>, int, int)>('LsuAirListener');
  return check(exe.toNativeUtf16(allocator: arena), pid, port) == 1;
});

final _fingerprint = RegExp(r'^[A-F0-9]{64}$');
final _control = RegExp(r'[\x00-\x1f\x7f-\x9f\u202a-\u202e\u2066-\u2069]');
bool _label(String name) => name.trim().isNotEmpty && name.runes.length <= 64 && !_control.hasMatch(name);

// Keep the v1 wire format closed. No forwarding of opaque options, server
// configuration, credentials or diagnostics between the companion and UI.
bool validAirhandRequest(Map<String, Object> data) {
  if (data.length == 1) return const {'login', 'register', 'status', 'stop', 'disconnect'}.contains(data['action']);
  if (data.length != 5) return false;
  if (data case {'action': 'online', 'port': int port, 'account': int account, 'fingerprint': String fp, 'name': String name}) {
    return account > 0 && port >= 1024 && port <= 65535 && _label(name) && _fingerprint.hasMatch(fp);
  }
  return false;
}

typedef AirhandReply = ({String status, int account, String username, int pid, List<OnlinePeer> peers});

AirhandReply? decodeAirhandReply(List<int> bytes, int pid, String own) {
  if (pid <= 0 || bytes.isEmpty || bytes.length > 65536) return null;
  try {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> || data.length != 5 || data['v'] != 1) return null;
    final id = data['account'];
    final user = data['username'];
    final status = data['status'];
    final rows = data['peers'];
    if (id is! int || id < 0 || user is! String || status is! String || rows is! List || rows.length > 16) return null;
    if (!const {'ready', 'login', 'online', 'error'}.contains(status)) return null;
    if (id == 0
        ? user.isNotEmpty || status == 'ready' || status == 'online'
        : status == 'login' || !RegExp(r'^[a-zA-Z0-9_.-]{1,32}$').hasMatch(user)) {
      return null;
    }
    // A failed refresh can include previous rows. Recognize the failure but
    // never expose a stale tunnel as a send target.
    if (status != 'online' && status != 'error' && rows.isNotEmpty) return null;
    for (final row in rows) {
      if (row is! Map || row.length != 4 || !row.keys.every(const {'name', 'fingerprint', 'state', 'port'}.contains)) return null;
    }
    return (status: status, account: id, username: user, pid: pid, peers: OnlinePeer.parse(data, own));
  } on FormatException {
    // A FormatException can contain the raw input. Do not log or rethrow it.
    return null;
  }
}

enum BridgeFailure implements Exception {
  unavailable,
  denied,
  untrusted,
  timeout,
  rejected,
  invalidFrame,
  busy,
  invalidDevice,
  internal
  ;

  static BridgeFailure native(int code) => switch (code) {
    -1 => unavailable,
    -2 => denied,
    -3 => untrusted,
    -4 => timeout,
    -5 => rejected,
    -6 => invalidFrame,
    -7 => busy,
    _ => internal,
  };
}

Future<AirhandReply> airhandRequest(String exe, Map<String, Object> data) async {
  if (!validAirhandRequest(data)) throw BridgeFailure.invalidDevice;
  return Isolate.run(
    () => using((arena) {
      final call = _lib.lookupFunction<_ExchangeNative, _Exchange>('LsuAirExchange');
      final request = jsonEncode(data).toNativeUtf8(allocator: arena);
      final buffer = arena<Uint8>(65536);
      final pid = arena<Uint32>();
      try {
        final size = call(exe.toNativeUtf16(allocator: arena), request, request.length, buffer, 65536, pid);
        if (size <= 0) throw BridgeFailure.native(size);
        if (size > 65536) throw BridgeFailure.invalidFrame;
        return decodeAirhandReply(buffer.asTypedList(size), pid.value, data['fingerprint'] as String? ?? '') ?? (throw BridgeFailure.invalidFrame);
      } finally {
        buffer.asTypedList(65536).fillRange(0, 65536, 0);
      }
    }),
  );
}

class OnlinePeer {
  final Device device;
  final String state;
  const OnlinePeer(this.device, this.state);
  bool get ready => state == 'direct';

  // Only the authenticated companion chooses the local tunnel. Ignore arbitrary
  // addresses and never accept an unpinned plain HTTP peer.
  static List<OnlinePeer> parse(Map<String, dynamic> reply, String own) {
    if (reply['v'] != 1 || reply['status'] != 'online' || reply['peers'] is! List) return [];
    final peers = <String, OnlinePeer>{};
    for (final item in (reply['peers'] as List).take(16)) {
      if (item case {'name': String name, 'fingerprint': String fingerprint, 'state': String state, 'port': int port}) {
        if (!_label(name) || !_fingerprint.hasMatch(fingerprint) || fingerprint == own.toUpperCase()) {
          continue;
        }
        if (!{'direct', 'punching', 'failed'}.contains(state) || (state == 'direct' ? port < 1024 || port > 65535 : port != 0)) continue;
        // Newest records come first. A stale duplicate must never replace a live tunnel.
        final previous = peers[fingerprint];
        if (previous != null && (previous.ready || state != 'direct' && (previous.state == 'punching' || state == 'failed'))) continue;
        peers[fingerprint] = OnlinePeer(
          Device.empty.copyWith(
            ip: '127.0.0.1',
            version: protocolVersion,
            https: true,
            fingerprint: fingerprint,
            alias: name,
            port: port,
            channels: [HttpChannel(host: '127.0.0.1', port: port, https: true, outbound: ChannelOutbound.reachable)],
          ),
          state,
        );
      }
    }
    return peers.values.toList();
  }
}
