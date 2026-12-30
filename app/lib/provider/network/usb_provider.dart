import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:localsend_isolates/util/network_interfaces.dart';
import 'package:logging/logging.dart';
import 'package:refena_flutter/refena_flutter.dart';

final usbProvider = StateProvider<List<UsbLink>>((ref) => const []);

/// Rebind multicast after hotplug, including on the receiving PC. Comparing the
/// address list first avoids opening the USB hubs on every timer tick.
class UsbMonitor {
  final Ref ref;
  Timer? _timer;
  String? _signature;
  DateTime? _lastProbe;
  bool _busy = false;
  bool _disposed = false;

  UsbMonitor(this.ref);

  void start() {
    _timer?.cancel();
    _disposed = false;
    _signature = null;
    unawaited(refresh());
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => unawaited(refresh()));
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }

  Future<void> refresh({bool force = false}) async {
    if (_busy || _disposed) return;
    _busy = true;
    try {
      final interfaces = await NetworkInterface.list(includeLinkLocal: true, type: InternetAddressType.IPv4);
      if (_disposed) return;
      final settings = ref.read(settingsProvider);
      final keys = [
        for (final adapter in interfaces)
          for (final ip in adapter.addresses) (adapter.index, ip.address).toString(),
      ]..sort();
      final signature = (keys, settings.networkWhitelist, settings.networkBlacklist).toString();
      // Switching tethering does not necessarily change Android's default
      // network, so Connectivity alone misses RNDIS and hotspot changes.
      if (Platform.isAndroid) {
        final changed = _signature != null && _signature != signature;
        _signature = signature;
        if (changed || force) {
          await ref.redux(localIpProvider).dispatchAsync(FetchLocalIpAction());
          if (!_disposed) ref.redux(parentIsolateProvider).dispatch(IsolateDiscoveryRestartAction());
        }
        return;
      }
      // A renegotiation or a short disconnect can leave the IP unchanged.
      final now = DateTime.now();
      if (!force && signature == _signature && _lastProbe != null && now.difference(_lastProbe!) < const Duration(seconds: 30)) return;
      _lastProbe = now;
      final links = (await readUsbLinks())
          .where(
            (link) => !isNetworkIgnoredRaw(
              networkWhitelist: settings.networkWhitelist,
              networkBlacklist: settings.networkBlacklist,
              interface: [link.local],
            ),
          )
          .toList();
      if (_disposed) return;
      final previous = ref.read(usbProvider);
      _signature = signature;
      if (!listEquals(previous, links)) {
        ref.notifier(usbProvider).setState((_) => links);
        await ref.redux(localIpProvider).dispatchAsync(FetchLocalIpAction());
        if (!_disposed) ref.redux(parentIsolateProvider).dispatch(IsolateDiscoveryRestartAction());
      } else if (force) {
        ref.redux(parentIsolateProvider).dispatch(IsolateDiscoveryAnnouncementAction());
      }
    } catch (error, stack) {
      if (!_disposed) {
        _signature = null;
        Logger('USB').warning('Failed to refresh USB adapters', error, stack);
      }
    } finally {
      _busy = false;
    }
  }
}

final usbMonitorProvider = Provider((ref) => UsbMonitor(ref));
