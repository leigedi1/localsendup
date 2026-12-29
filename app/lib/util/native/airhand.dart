import 'dart:convert';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:localsend_isolates/constants.dart';
import 'package:localsend_isolates/model/device.dart';

typedef _ExchangeNative = Int32 Function(Pointer<Utf16>, Pointer<Utf8>, Uint32, Pointer<Uint8>, Uint32);
typedef _Exchange = int Function(Pointer<Utf16>, Pointer<Utf8>, int, Pointer<Uint8>, int);
final _lib = DynamicLibrary.executable();

String? findAirhand() => using((arena) {
  final getPath = _lib.lookupFunction<Int32 Function(Pointer<Utf16>, Int32), int Function(Pointer<Utf16>, int)>('LsuAirPath');
  final path = arena<Uint16>(32768).cast<Utf16>();
  return getPath(path, 32768) == 1 ? path.toDartString() : null;
});

Future<Map<String, dynamic>?> airhandRequest(String exe, Map<String, Object> data) => Isolate.run(
  () => using((arena) {
    final call = _lib.lookupFunction<_ExchangeNative, _Exchange>('LsuAirExchange');
    final request = jsonEncode(data).toNativeUtf8(allocator: arena);
    final buffer = arena<Uint8>(65536);
    final size = call(exe.toNativeUtf16(allocator: arena), request, request.length, buffer, 65536);
    if (size <= 0) return null;
    final result = jsonDecode(utf8.decode(buffer.asTypedList(size))) as Map<String, dynamic>;
    return result['v'] == 1 ? result : null;
  }),
);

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
        if (name.trim().isEmpty || name.length > 128 || !RegExp(r'^[A-F0-9]{64}$').hasMatch(fingerprint) || fingerprint == own.toUpperCase()) {
          continue;
        }
        if (!{'direct', 'punching', 'failed'}.contains(state) || (state == 'direct' && (port < 1024 || port > 65535))) continue;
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
