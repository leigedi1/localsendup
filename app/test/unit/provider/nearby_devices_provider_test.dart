import 'dart:async';

import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/provider/logging/discovery_logs_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/discovery_event.dart';
import 'package:mockito/mockito.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:test/test.dart';

import '../../mocks.mocks.dart';

class _SyncState extends Fake implements SyncState {}

void main() {
  /// A container whose discovery emits the given [events] and then ends.
  RefenaContainer createContainer(
    List<DiscoveryEvent> events, {
    MockPersistenceService? persistence,
    Stream<void> Function()? scan,
  }) {
    return RefenaContainer(
      overrides: [
        persistenceProvider.overrideWithValue(persistence ?? MockPersistenceService()),
        parentIsolateProvider.overrideWithReducer(
          notifier: (_) => IsolateController(initialState: ParentIsolateState.initial(_SyncState())),
          reducer: {
            IsolateDiscoveryListenAction: (state) => (state, Stream<DiscoveryEvent>.fromIterable(events)),
            if (scan != null) IsolateDiscoverySubnetScanAction: (state) => (state, scan()),
            if (scan != null) IsolateDiscoveryStagedScanAction: (state) => (state, scan()),
          },
        ),
      ],
    );
  }

  test('Repeated discovery only persists a changed favorite alias once', () async {
    final persistence = MockPersistenceService();
    const favorite = FavoriteDevice(id: '1', fingerprint: '111', ip: '192.168.1.2', port: 53317, alias: 'Old');
    when(persistence.getFavorites()).thenReturn([favorite]);
    final event = DiscoveryDeviceEvent(
      device: _createDevice(fingerprint: '111', alias: 'New'),
    );
    final ref = createContainer([event, event], persistence: persistence);

    await ref.redux(nearbyDevicesProvider).dispatchAsync(StartDiscoveryListener());

    verify(persistence.setFavorites([favorite.copyWith(alias: 'New')])).called(1);
  });

  test('Discovery respects a custom favorite alias', () async {
    final persistence = MockPersistenceService();
    when(persistence.getFavorites()).thenReturn([
      const FavoriteDevice(id: '1', fingerprint: '111', ip: '192.168.1.2', port: 53317, alias: 'Custom', customAlias: true),
    ]);
    final ref = createContainer([DiscoveryDeviceEvent(device: _createDevice(fingerprint: '111'))], persistence: persistence);
    await ref.redux(nearbyDevicesProvider).dispatchAsync(StartDiscoveryListener());
    verifyNever(persistence.setFavorites(any));
  });

  test('A failed subnet scan releases only its own interface and permits retry', () async {
    final pending = StreamController<void>();
    var calls = 0;
    final ref = createContainer(
      [],
      scan: () => switch (++calls) {
        1 => pending.stream,
        2 => Stream<void>.error(StateError('scan failed')),
        _ => const Stream<void>.empty(),
      },
    );
    Future<void> scan(String ip) => ref.redux(nearbyDevicesProvider).dispatchAsync(StartLegacyScan(port: 53317, localIp: ip, https: true));
    final first = scan('192.168.1.1');
    await expectLater(scan('192.168.2.1'), throwsStateError);
    expect(ref.read(nearbyDevicesProvider).runningIps, {'192.168.1.1'});
    await scan('192.168.2.1');
    expect(calls, 3);
    await pending.close();
    await first;
    expect(ref.read(nearbyDevicesProvider).runningIps, isEmpty);
  });

  test('Concurrent staged scans share one running indicator', () async {
    final pending = StreamController<void>();
    var calls = 0;
    final ref = createContainer(
      [],
      scan: () {
        calls++;
        return pending.stream;
      },
    );
    Future<void> scan() => ref
        .redux(nearbyDevicesProvider)
        .dispatchAsync(
          StartStagedScan(favorites: [], interfaces: [], port: 53317, https: true, grace: Duration.zero),
        );
    final first = scan();
    await scan();
    expect(calls, 1);
    expect(ref.read(nearbyDevicesProvider).runningFavoriteScan, isTrue);
    await pending.close();
    await first;
    expect(ref.read(nearbyDevicesProvider).runningFavoriteScan, isFalse);
  });

  test('A failed staged scan can be retried', () async {
    var calls = 0;
    final ref = createContainer([], scan: () => ++calls == 1 ? Stream<void>.error(StateError('scan failed')) : const Stream<void>.empty());
    Future<void> scan() => ref
        .redux(nearbyDevicesProvider)
        .dispatchAsync(
          StartStagedScan(favorites: [], interfaces: [], port: 53317, https: true, grace: Duration.zero),
        );
    await expectLater(scan(), throwsStateError);
    expect(ref.read(nearbyDevicesProvider).runningFavoriteScan, isFalse);
    await scan();
    expect(calls, 2);
    expect(ref.read(nearbyDevicesProvider).runningFavoriteScan, isFalse);
  });

  test('Signaling updates only the matching peer and cleans up the last disconnect', () {
    final ref = createContainer([]);
    final service = ref.redux(nearbyDevicesProvider);
    final first = _createDevice(fingerprint: '111').copyWith(signalingId: 'a');
    final second = first.copyWith(signalingId: 'b');
    final unrelated = first.copyWith(fingerprint: '222', signalingId: 'c');
    for (final peer in [first, second, unrelated]) {
      service.dispatch(RegisterSignalingDeviceAction(peer));
    }
    final original = ref.read(nearbyDevicesProvider);
    final renamed = first.copyWith(alias: 'Renamed');
    service.dispatch(RegisterSignalingDeviceAction(renamed));
    expect(ref.read(nearbyDevicesProvider).signalingDevices['111'], {second, renamed});
    service.dispatch(UnregisterSignalingDeviceAction('a'));
    expect(ref.read(nearbyDevicesProvider).signalingDevices['111'], {second});
    service.dispatch(UnregisterSignalingDeviceAction('b'));
    final remaining = ref.read(nearbyDevicesProvider);
    expect(remaining.signalingDevices.keys, ['222']);
    expect(remaining.signalingDevices['222'], same(original.signalingDevices['222']));
    expect(original.signalingDevices['111'], {first, second});
    service.dispatch(UnregisterSignalingDeviceAction('unknown'));
    expect(ref.read(nearbyDevicesProvider), same(remaining));
  });

  test('Should register a confirmed device', () async {
    final device = _createDevice(fingerprint: '111', alias: 'Nice Banana');
    final ref = createContainer([DiscoveryDeviceEvent(device: device)]);

    await ref.redux(nearbyDevicesProvider).dispatchAsync(StartDiscoveryListener());

    expect(ref.read(nearbyDevicesProvider).devices, {'111': device});
    expect(ref.read(discoveryLoggerProvider).map((e) => e.log), ['[DISCOVER] Nice Banana (192.168.1.2, model: Pixel)']);
  });

  test('Should replace a device by its updated state', () async {
    final untested = _createDevice(fingerprint: '111', outbound: ChannelOutbound.untested);
    final failed = _createDevice(fingerprint: '111', outbound: ChannelOutbound.failed);
    final ref = createContainer([DiscoveryDeviceEvent(device: untested), DiscoveryDeviceEvent(device: failed)]);

    await ref.redux(nearbyDevicesProvider).dispatchAsync(StartDiscoveryListener());

    expect(ref.read(nearbyDevicesProvider).devices, {'111': failed});
  });

  test('Should only log an unreachable device', () async {
    final device = _createDevice(fingerprint: '222', alias: 'Shy Apple');
    final ref = createContainer([DiscoveryUnreachableEvent(device: device, error: 'connection refused')]);

    await ref.redux(nearbyDevicesProvider).dispatchAsync(StartDiscoveryListener());

    expect(ref.read(nearbyDevicesProvider).devices, isEmpty);
    expect(ref.read(nearbyDevicesProvider).allDevices, isEmpty);
    expect(ref.read(discoveryLoggerProvider).map((e) => e.log), ['[UNREACHABLE] Shy Apple (192.168.1.2:53317): connection refused']);
  });

  test('Should keep a confirmed device when it is reported unreachable afterwards', () async {
    final device = _createDevice(fingerprint: '111');
    final ref = createContainer([
      DiscoveryDeviceEvent(device: device),
      DiscoveryUnreachableEvent(
        device: _createDevice(fingerprint: '111', alias: 'Impostor'),
        error: 'timed out',
      ),
    ]);

    await ref.redux(nearbyDevicesProvider).dispatchAsync(StartDiscoveryListener());

    expect(ref.read(nearbyDevicesProvider).devices, {'111': device});
  });
}

Device _createDevice({
  required String fingerprint,
  String alias = 'Nice Banana',
  ChannelOutbound outbound = ChannelOutbound.reachable,
}) {
  return Device(
    signalingId: null,
    ip: '192.168.1.2',
    version: '2.1',
    port: 53317,
    https: true,
    fingerprint: fingerprint,
    alias: alias,
    deviceModel: 'Pixel',
    deviceType: DeviceType.mobile,
    download: false,
    channels: [HttpChannel(host: '192.168.1.2', port: 53317, https: true, outbound: outbound)],
  );
}
