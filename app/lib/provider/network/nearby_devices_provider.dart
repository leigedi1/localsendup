import 'dart:async';

import 'package:collection/collection.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/state/nearby_devices_state.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/discovery_event.dart';
import 'package:refena_flutter/refena_flutter.dart';

/// This provider is responsible for:
/// - Scanning the network for other LocalSend instances
/// - Keeping track of all found devices (they are only stored in RAM)
///
/// Use [scanProvider] to have a high-level API to perform discovery operations.
final nearbyDevicesProvider = ReduxProvider<NearbyDevicesService, NearbyDevicesState>((ref) {
  return NearbyDevicesService(
    isolateController: ref.notifier(parentIsolateProvider),
    favoriteService: ref.notifier(favoritesProvider),
    discoveryLogs: ref.notifier(discoveryLoggerProvider),
  );
});

class NearbyDevicesService extends ReduxNotifier<NearbyDevicesState> {
  final IsolateController _isolateController;
  final FavoritesService _favoriteService;
  final DiscoveryLogger _discoveryLogger;

  NearbyDevicesService({
    required IsolateController isolateController,
    required FavoritesService favoriteService,
    required DiscoveryLogger discoveryLogs,
  }) : _discoveryLogger = discoveryLogs,
       _isolateController = isolateController,
       _favoriteService = favoriteService;

  @override
  NearbyDevicesState init() => const NearbyDevicesState(
    runningFavoriteScan: false,
    runningIps: {},
    devices: {},
    signalingDevices: {},
  );
}

/// Starts the discovery (which binds the UDP port) and registers every
/// confirmed device: answered announcements, scan results and devices fed in
/// via [IsolateDiscoveryObserveInboundAction] all arrive on this one stream.
///
/// A device that was only heard announcing itself and did not answer is not
/// registered: nothing about it is verified, so it only shows up in the
/// discovery logs.
///
/// This should run forever as long as the app is running.
class StartDiscoveryListener extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  @override
  Future<NearbyDevicesState> reduce() async {
    final stream = external(notifier._isolateController).dispatchTakeResult(IsolateDiscoveryListenAction());
    await for (final event in stream) {
      switch (event) {
        case DiscoveryDeviceEvent(:final device):
          await dispatchAsync(RegisterDeviceAction(device));
          notifier._discoveryLogger.addLog('[DISCOVER] ${device.alias} (${device.ip}, model: ${device.deviceModel})');
        case DiscoveryUnreachableEvent(:final device, :final error):
          notifier._discoveryLogger.addLog('[UNREACHABLE] ${device.alias} (${device.ip}:${device.port}): $error');
      }
    }
    return state;
  }
}

/// Removes all found devices from the state.
class ClearFoundDevicesAction extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  @override
  NearbyDevicesState reduce() {
    return state.copyWith(
      devices: {},
    );
  }
}

/// Registers a device in the state.
/// It will override any existing device with the same fingerprint: the
/// incoming device is the merged store state, so it already carries every
/// address the device was confirmed on.
class RegisterDeviceAction extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final Device device;

  RegisterDeviceAction(this.device);

  @override
  bool get trackOrigin => false;

  @override
  Future<NearbyDevicesState> reduce() async {
    assert(device.ip?.isNotEmpty ?? false, 'IP must not be empty');

    final favoriteDevice = notifier._favoriteService.state.firstWhereOrNull((e) => e.fingerprint == device.fingerprint);
    if (favoriteDevice != null && !favoriteDevice.customAlias && favoriteDevice.alias != device.alias) {
      // Update existing favorite with new alias
      await external(notifier._favoriteService).dispatchAsync(UpdateFavoriteAction(favoriteDevice.copyWith(alias: device.alias)));
    } else {
      await Future.microtask(() {});
    }
    return state.copyWith(
      devices: {...state.devices, device.fingerprint: device},
    );
  }
}

/// Registers a new device found via signaling.
class RegisterSignalingDeviceAction extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final Device device;

  RegisterSignalingDeviceAction(this.device);

  @override
  NearbyDevicesState reduce() {
    final peers = state.signalingDevices[device.fingerprint] ?? const <Device>{};
    return state.copyWith(
      signalingDevices: {
        ...state.signalingDevices,
        device.fingerprint: {
          for (final peer in peers)
            if (peer.signalingId != device.signalingId) peer,
          device,
        },
      },
    );
  }
}

class UnregisterSignalingDeviceAction extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final String signalingId;

  UnregisterSignalingDeviceAction(this.signalingId);

  @override
  NearbyDevicesState reduce() {
    // Keep unrelated sets shared and discard empty buckets when peers leave.
    Map<String, Set<Device>>? updated;
    for (final entry in state.signalingDevices.entries) {
      final peer = entry.value.firstWhereOrNull((e) => e.signalingId == signalingId);
      if (peer == null) continue;
      updated ??= {...state.signalingDevices};
      if (entry.value.length == 1) {
        updated.remove(entry.key);
      } else {
        updated[entry.key] = {...entry.value}..remove(peer);
      }
    }
    return updated == null ? state : state.copyWith(signalingDevices: updated);
  }
}

/// It does not really "scan".
/// It just sends an announcement which will cause a response on every other LocalSend member of the network.
class StartMulticastScan extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  @override
  NearbyDevicesState reduce() {
    external(notifier._isolateController).dispatch(IsolateDiscoveryAnnouncementAction());
    return state;
  }
}

/// Scans one particular subnet with traditional HTTP/TCP discovery.
/// This method awaits until the scan is finished.
class StartLegacyScan extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final int port;
  final String localIp;
  final bool https;

  StartLegacyScan({
    required this.port,
    required this.localIp,
    required this.https,
  });

  @override
  Future<NearbyDevicesState> reduce() async {
    if (state.runningIps.contains(localIp)) {
      // already running for the same localIp
      await Future.microtask(() {});
      return state;
    }

    dispatch(_SetSubnetScanning(localIp, true));
    try {
      final scan = IsolateDiscoverySubnetScanAction(networkInterface: localIp, port: port, https: https);
      await external(notifier._isolateController).dispatchTakeResult(scan).drain<void>();
    } finally {
      dispatch(_SetSubnetScanning(localIp, false));
    }
    return state;
  }
}

/// Discovers devices in stages, cheapest first: multicast announcement and
/// favorite probes right away, a subnet scan of [interfaces] only when
/// nothing was confirmed within the grace period.
/// This method awaits until every stage is finished.
class StartStagedScan extends AsyncReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final List<FavoriteDevice> favorites;
  final List<String> interfaces;
  final int port;
  final bool https;
  final Duration grace;

  StartStagedScan({
    required this.favorites,
    required this.interfaces,
    required this.port,
    required this.https,
    required this.grace,
  });

  @override
  Future<NearbyDevicesState> reduce() async {
    if (state.runningFavoriteScan) {
      // Read the latest state after yielding, as for duplicate subnet scans.
      await Future.microtask(() {});
      return state;
    }
    dispatch(_SetRunningFavoriteScanAction(true));
    try {
      final scan = IsolateDiscoveryStagedScanAction(
        favorites: favorites.map((e) => (e.ip, e.port)).toList(),
        networkInterfaces: interfaces,
        port: port,
        https: https,
        grace: grace,
      );
      await external(notifier._isolateController).dispatchTakeResult(scan).drain<void>();
    } finally {
      dispatch(_SetRunningFavoriteScanAction(false));
    }
    return state;
  }
}

class _SetSubnetScanning extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final String ip;
  final bool running;

  _SetSubnetScanning(this.ip, this.running);

  @override
  NearbyDevicesState reduce() {
    final ips = {...state.runningIps};
    if (running) {
      ips.add(ip);
    } else {
      ips.remove(ip);
    }
    return state.copyWith(runningIps: ips);
  }
}

class _SetRunningFavoriteScanAction extends ReduxAction<NearbyDevicesService, NearbyDevicesState> {
  final bool running;

  _SetRunningFavoriteScanAction(this.running);

  @override
  NearbyDevicesState reduce() {
    return state.copyWith(
      runningFavoriteScan: running,
    );
  }
}
