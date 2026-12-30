import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_app/widget/online_panel.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

final desktop = Device.empty.copyWith(alias: 'Desktop', port: 53317, https: true, fingerprint: 'A' * 64);
String key(int id) => sha256.convert(utf8.encode('localsendup-$id')).toString();
AirhandReply reply(String status, {int account = 7, int pid = 12, String? own, List<Object> peers = const []}) {
  return decodeAirhandReply(
    utf8.encode(
      jsonEncode({
        'v': 1,
        'status': status,
        'account': account,
        'username': account == 0 ? '' : 'test_user',
        'peers': peers,
      }),
    ),
    pid,
    own ?? desktop.fingerprint,
  )!;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('Cold restore waits for account verification and keeps the online heartbeat active', () async {
    final actions = <String>[];
    final session = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, data) async {
        expect(validAirhandRequest(data), isTrue);
        actions.add(data['action']! as String);
        if (actions.length <= 2) return reply('login', account: 0);
        if (actions.length == 3) return reply('ready');
        expect(data['account'], 7);
        return reply('online');
      },
    );
    addTearDown(session.dispose);
    await session.start('status', 'test', expected: key(7));
    expect(session.connecting, isTrue);
    await session.refresh();
    await session.refresh();
    await session.refresh();
    expect(actions, ['status', 'status', 'status', 'online', 'online']);
    expect(session.enabled, isTrue);
    expect(session.error, isNull);
  });

  test('Busy pipes and timeouts do not invalidate a remembered account', () async {
    var count = 0;
    final session = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, command) async {
        count++;
        if (count == 1) throw BridgeFailure.busy;
        if (count == 2) throw BridgeFailure.timeout;
        return reply(command['action'] == 'status' ? 'ready' : 'online');
      },
    );
    addTearDown(session.dispose);
    await session.start('status', 'test', expected: key(7));
    expect(session.error, t.up.bridgeSlow);
    await session.refresh();
    expect(session.error, t.up.bridgeSlow);
    await session.refresh();
    expect(session.enabled, isTrue);
    expect(session.error, isNull);
  });

  test('Switching accounts never publishes as a different user', () async {
    final actions = <String>[];
    final session = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, data) async {
        actions.add(data['action']! as String);
        return reply('ready', account: 8);
      },
    );
    addTearDown(session.dispose);
    await session.start('status', 'test', expected: key(7));
    await session.refresh();
    expect(actions, ['status']);
    expect(session.enabled, isFalse);
    expect(session.user, isNull);
    expect(session.error, t.up.accountChanged);
  });

  for (final intent in ['login', 'register']) {
    test('Retry $intent only when the pipe failed before the write', () async {
      final actions = <Object?>[];
      final s = OnlineSession(
        secure: () => true,
        device: () => desktop,
        running: (_, _) => true,
        request: (_, data) async {
          actions.add(data['action']);
          if (actions.length == 2) throw BridgeFailure.busy;
          if (actions.length == 3) throw BridgeFailure.unavailable;
          return reply('login', account: 0);
        },
      );
      addTearDown(s.dispose);
      await s.start(intent, 'test');
      for (int i = 0; i < 5; i++) {
        await s.refresh();
      }
      expect(actions, ['status', intent, intent, intent, 'status', 'status']);
    });
  }

  test('Registration is pending until publication is acknowledged', () async {
    var published = false;
    final s = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, data) async => reply(published ? 'online' : 'ready'),
    );
    addTearDown(s.dispose);
    await s.start('login', 'test');
    await Future<void>.delayed(Duration.zero);
    expect(s.connecting, isTrue);
    expect(s.enabled, isFalse);
    expect((await SharedPreferences.getInstance()).containsKey('up_online_resume'), isFalse);
    published = true;
    await s.refresh();
    expect(s.enabled, isTrue);
  });

  test('Pause during HTTPS restart and recover only the original account', () async {
    var secure = true;
    var account = 7;
    final actions = <Object?>[];
    final s = OnlineSession(
      secure: () => secure,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, data) async {
        actions.add(data['action']);
        return reply(data['action'] == 'online' ? 'online' : 'ready', account: account);
      },
    );
    addTearDown(s.dispose);
    await s.start('login', 'test');
    await Future<void>.delayed(Duration.zero);
    secure = false;
    await s.refresh();
    await s.refresh();
    expect(s.enabled, isFalse);
    expect((await SharedPreferences.getInstance()).getString('up_online_resume'), key(7));
    secure = true;
    await s.refresh();
    expect(s.enabled, isTrue);
    secure = false;
    await s.refresh();
    account = 8;
    secure = true;
    await s.refresh();
    expect(s.enabled, isFalse);
    expect(s.error, t.up.accountChanged);
    expect(actions, ['status', 'online', 'stop', 'status', 'online', 'stop', 'status']);
  });

  test('Reverse cancellation and retries follow the live peer port and refuse account changes', () async {
    var port = 53201;
    var account = 7;
    var owned = true;
    final fp = 'B' * 64;
    final s = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      owns: (_, pid, p) => owned && pid == 12 && p == port,
      request: (_, data) async => data['action'] == 'online'
          ? reply(
              'online',
              account: account,
              peers: [
                {'name': 'PC', 'fingerprint': fp, 'state': 'direct', 'port': port},
                {'name': 'PC', 'fingerprint': fp, 'state': 'failed', 'port': 0},
              ],
            )
          : reply('ready', account: account),
    );
    addTearDown(s.dispose);
    await s.start('login', 'test');
    final route = s.bindPeer(fp);
    expect(route()?.port, 53201);
    expect(s.bindPeer('C' * 64)(), isNull);
    port = 53202;
    expect(route(), isNull);
    await s.refresh();
    expect(route()?.port, 53202);
    owned = false;
    expect(route(), isNull);
    owned = true;
    account = 8;
    await s.refresh();
    expect(route(), isNull);
    await s.start('login', 'test');
    expect(s.enabled, isTrue);
    expect(route(), isNull);
  });

  test('A slow or lost login reply never reopens the companion window', () async {
    final actions = <String>[];
    final session = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, data) async {
        actions.add(data['action']! as String);
        if (data['action'] == 'login') throw BridgeFailure.timeout;
        if (actions.length < 5) return reply('login', account: 0);
        return reply(data['action'] == 'status' ? 'ready' : 'online');
      },
    );
    addTearDown(session.dispose);
    await session.start('login', 'test');
    for (int i = 0; i < 4; i++) {
      await session.refresh();
    }
    expect(actions, ['status', 'login', 'status', 'status', 'status', 'online']);
    expect(session.enabled, isTrue);
    expect(session.signingIn, isFalse);
  });

  testWidgets('A pending login dialog closes on successful background authentication', (tester) async {
    var signedIn = false;
    final session = OnlineSession(
      secure: () => true,
      device: () => desktop,
      running: (_, _) => true,
      request: (_, data) async => signedIn ? reply(data['action'] == 'online' ? 'online' : 'ready') : reply('login', account: 0),
    );
    try {
      await session.start('login', 'test');
      await tester.pumpWidget(
        RefenaScope(
          overrides: [onlineSessionProvider.overrideWithValue(session)],
          child: const MaterialApp(
            home: Scaffold(body: SizedBox(height: 64, child: OnlinePanel())),
          ),
        ),
      );
      await tester.tap(find.text(t.up.online));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      signedIn = true;
      await session.refresh();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(session.enabled, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      session.dispose();
    }
  });

  test('A cancelled login ignores a late account reply', () async {
    final pending = Completer<AirhandReply>();
    final session = OnlineSession(secure: () => true, device: () => desktop, running: (_, _) => true, request: (_, data) => pending.future);
    addTearDown(session.dispose);
    final started = session.start('login', 'test');
    session.cancel(true);
    pending.complete(reply('ready'));
    await started;
    expect(session.enabled, isFalse);
    expect(session.user, isNull);
  });

  testWidgets('Two sessions discover one another, require a live direct tunnel and recover after restart', (tester) async {
    final registrations = <String, Map<String, Object>>{};
    var running = true;
    var direct = false;
    var failed = false;
    var delivered = 0;
    var process = 12;
    OnlineSession create(String name, String fp) => OnlineSession(
      secure: () => true,
      device: () => desktop.copyWith(alias: name, fingerprint: fp),
      running: (_, pid) => running && (pid == 0 || pid == process),
      owns: (_, pid, port) => running && pid == process && port == 42311,
      request: (_, data) async {
        if (!running) throw BridgeFailure.unavailable;
        if (data['action'] == 'status') return reply('ready', pid: process);
        expect(data['action'], 'online');
        expect(data['account'], 7);
        registrations[fp] = data;
        return reply(
          failed ? 'error' : 'online',
          pid: process,
          own: fp,
          peers: [
            for (final peer in registrations.values)
              if (peer['fingerprint'] != fp)
                {'name': peer['name'], 'fingerprint': peer['fingerprint'], 'state': direct ? 'direct' : 'punching', 'port': direct ? 42311 : 0},
          ],
        );
      },
    );
    final a = create('Laptop', 'A' * 64);
    final b = create('Workstation', 'B' * 64);
    try {
      await tester.pumpWidget(
        RefenaScope(
          overrides: [onlineSessionProvider.overrideWithValue(a)],
          child: MaterialApp(
            home: Scaffold(
              body: OnlineDevices(
                onDevice: (device, validate) async {
                  expect(validate(), isNull);
                  expect(device.ip, '127.0.0.1');
                  expect(device.port, 42311);
                  delivered++;
                },
              ),
            ),
          ),
        ),
      );
      await a.start('login', 'test');
      await b.start('login', 'test');
      await a.refresh();
      await tester.pump();
      expect(b.peers.single.device.alias, 'Laptop');
      expect(find.text('Workstation'), findsOneWidget);
      expect(find.text(t.up.punching), findsOneWidget);
      direct = true;
      await a.refresh();
      await tester.pump();
      expect(find.text(t.up.direct), findsOneWidget);
      await tester.tap(find.text('Workstation'));
      expect(delivered, 1);
      failed = true;
      await a.refresh();
      expect(a.peers, isEmpty);
      expect(a.error, t.up.onlineFileService);
      failed = false;
      await a.refresh();
      await tester.pump();
      running = false;
      await tester.tap(find.text('Workstation'));
      await tester.pump();
      expect(find.text(t.up.notRunning), findsOneWidget);
      expect(delivered, 1);
      expect(a.peers, isEmpty);
      process++;
      running = true;
      await a.refresh();
      await tester.pump();
      expect(find.text('Workstation'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      a.dispose();
      b.dispose();
    }
  });
}
