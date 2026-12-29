import 'dart:ffi';

final _route = DynamicLibrary.executable().lookupFunction<Uint32 Function(Uint32), int Function(int)>('LsuRoute');

/// The Windows runner exports this lookup. Only IPv4 USB sessions use it.
bool usesInterface(int ipv4, int index) => index > 0 && _route(ipv4) == index;

/// Recheck before each file, including retries, in case a cable was removed
/// while earlier files were uploading.
class UsbUploadRoute {
  final int ipv4;
  final int index;
  final int linkMbps;
  final String disconnected;

  const UsbUploadRoute({required this.ipv4, required this.index, required this.linkMbps, required this.disconnected});

  void check() {
    if (!usesInterface(ipv4, index)) throw StateError(disconnected);
  }
}
