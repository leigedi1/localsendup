import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_app/util/native/android_online.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart' hide ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';

final onlineSessionProvider = Provider(
  (ref) => OnlineSession(
    secure: () {
      final server = ref.read(serverProvider);
      return server != null && server.https && server.web == null;
    },
    device: () => ref.read(deviceFullInfoProvider),
    localIps: () => ref.read(localIpProvider).localIps,
  ),
);

List<String> _noIps() => const [];

String sanitizeOnlineAlias(String raw) {
  final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
  if (cleaned.isEmpty) return 'Android';
  return String.fromCharCodes(cleaned.runes.take(64));
}

const _resumeKey = 'up_online_resume';
String _accountKey(int account) => sha256.convert(utf8.encode('localsendup-$account')).toString();

Future<void> restoreOnline(Ref ref, SharedPreferences prefs) async {
  final service = ref.read(onlineSessionProvider);
  if (Platform.isAndroid) {
    await service.androidRestore();
    return;
  }
  final expected = prefs.getString(_resumeKey);
  if (expected == null) return;
  if (service.busy || service._generation != 0) return;
  final path = findAirhand();
  if (path != null) await service.start('status', path, expected: expected);
}

String _failureMessage(BridgeFailure failure) => switch (failure) {
  BridgeFailure.unavailable => t.up.bridgePipe,
  BridgeFailure.denied => t.up.bridgeDenied,
  BridgeFailure.untrusted => t.up.bridgeIdentity,
  BridgeFailure.timeout || BridgeFailure.busy => t.up.bridgeSlow,
  BridgeFailure.rejected => t.up.bridgeRejected,
  BridgeFailure.invalidFrame => t.up.bridgeReply,
  BridgeFailure.invalidDevice => t.up.invalidDevice,
  BridgeFailure.internal => t.up.bridgeInternal,
};

/// Older companions stop an active tunnel on status checks. After login,
/// send only online heartbeats until the session or companion changes.
class OnlineSession extends ChangeNotifier {
  OnlineSession({
    required this.secure,
    required this.device,
    this.localIps = _noIps,
    this.request = airhandRequest,
    this.running = airhandRunning,
    this.owns = ownsTunnel,
  });
  final bool Function() secure;
  final Device Function() device;
  final List<String> Function() localIps;
  final Future<AirhandReply> Function(String, Map<String, Object>) request;
  final bool Function(String, int) running;
  final bool Function(String, int, int) owns;

  String? exe, user, error;
  String? _expected;
  int? _account, _pid;
  int _generation = 0;
  bool _polling = false;
  bool busy = false;
  bool enabled = false;
  bool _announcing = false;
  String? _intent;
  int _loginReplies = 0;
  Timer? _timer, _timeout;
  List<OnlinePeer> peers = [];
  int get generation => _generation;
  bool get unconfirmed => user == null && !signingIn && _expected == null && _timer != null;
  bool get publishing => connecting && user != null;
  bool get signingIn => _timeout?.isActive == true;
  bool get connecting => _timer != null && !enabled && error == null;

  Future<void> _remember(int? account) async {
    final generation = _generation;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (generation != _generation) return;
      if (account == null) {
        await prefs.remove(_resumeKey);
      } else if (enabled && _account == account) {
        await prefs.setString(_resumeKey, _accountKey(account));
      }
    } catch (_) {
      /* A preferences failure must not bring down a live session. */
    }
  }

  String? sendError(OnlinePeer selected, int generation) {
    if (Platform.isAndroid) {
      if (!secure()) return t.up.requiresTls;
      return enabled &&
              generation == _generation &&
              peers.any((p) => p.ready && p.device.port == selected.device.port && p.device.fingerprint == selected.device.fingerprint)
          ? null
          : t.up.peerGone;
    }
    final path = exe;
    final pid = _pid;
    if (path == null || !running(path, pid ?? 0)) return t.up.notRunning;
    if (!secure()) return t.up.requiresTls;
    return enabled &&
            generation == _generation &&
            pid != null &&
            peers.any((p) => p.ready && p.device.port == selected.device.port && p.device.fingerprint == selected.device.fingerprint) &&
            owns(path, pid, selected.device.port)
        ? null
        : t.up.peerGone;
  }

  void _reset({required bool logout}) {
    _generation++;
    _timer?.cancel();
    _timer = null;
    _timeout?.cancel();
    _intent = null;
    _expected = null;
    _loginReplies = 0;
    _pid = null;
    enabled = false;
    _announcing = false;
    busy = false;
    peers = [];
    error = null;
    if (logout) {
      _account = null;
      user = null;
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) rustOnlineStop();
    _reset(logout: true);
    super.dispose();
  }

  void cancel(bool logout) {
    if (Platform.isAndroid) {
      if (logout) {
        unawaited(androidLogout());
      } else {
        unawaited(androidSetOnline(false));
      }
      return;
    }
    final path = exe;
    final pid = _pid;
    _reset(logout: logout);
    unawaited(_remember(null));
    notifyListeners();
    if (path != null && pid != null && running(path, pid)) unawaited(_stopRemote(path, logout));
  }

  Future<void> _stopRemote(String path, bool logout) async {
    try {
      await request(path, {'action': logout ? 'disconnect' : 'stop'});
    } catch (_) {}
  }

  Future<void> start(String action, String path, {String? expected}) async {
    if (busy) return;
    final previous = _account;
    _reset(logout: true);
    final generation = _generation;
    _expected = expected ?? (action == 'online' && previous != null ? _accountKey(previous) : null);
    exe = path;
    busy = true;
    notifyListeners();
    try {
      if (action != 'status' && !running(path, 0)) {
        await Process.start(path, [], workingDirectory: p.dirname(path), mode: ProcessStartMode.detached);
      }
      if (generation != _generation) return;
      if (action == 'login' || action == 'register') {
        _intent = action;
        _timeout = Timer(const Duration(minutes: 3), () => cancel(true));
      }
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(refresh()));
    } catch (_) {
      if (generation == _generation) error = t.up.notRunning;
    } finally {
      if (generation == _generation) {
        busy = false;
        notifyListeners();
      }
    }
    if (generation == _generation) await refresh();
  }

  void _reauthenticate() {
    _generation++;
    if (_account != null) _expected = _accountKey(_account!);
    _account = null;
    user = null;
    enabled = false;
    _announcing = false;
    peers = [];
    _loginReplies = 0;
  }

  Future<void> _pauseUntilSecure(String path) async {
    final pid = _pid;
    _reauthenticate();
    _pid = null;
    if (pid != null && running(path, pid)) await _stopRemote(path, false);
  }

  // Bind a transfer to the authenticated account and certificate, not a
  // temporary proxy port. Re-resolve the verified listener on every retry.
  Device? Function() bindPeer(String fingerprint) {
    final account = _account;
    return () {
      if (account == null || account != _account || !enabled || !secure()) return null;
      for (final peer in peers) {
        if (peer.ready && peer.device.fingerprint == fingerprint && sendError(peer, _generation) == null) return peer.device;
      }
      return null;
    };
  }

  Map<String, Object> _command() {
    if (_announcing) {
      final me = device();
      return {'action': 'online', 'port': me.port, 'name': me.alias, 'fingerprint': me.fingerprint.toUpperCase(), 'account': _account!};
    }
    // A cold companion reports "login" before its account client replies.
    // Allow it to sync, and only prompt following an explicit user action.
    if (_intent != null && _loginReplies >= 1) {
      final action = _intent!;
      return {'action': action};
    }
    return {'action': 'status'};
  }

  // ───────────────────────────── Android Standalone Mode ─────────────────────────────

  String _androidHub = '';
  String _androidPin = '';
  bool _androidConfigured = false;
  int _androidPort = 0;
  String _androidAlias = '';
  String _androidFingerprint = '';
  String _androidIps = '';
  DateTime? _lastPublish;
  String? _lastOfferJson;
  bool _androidPublishing = false;

  Future<void> androidRestore() async {
    if (!Platform.isAndroid || busy) return;
    try {
      final st = await androidOnlineStatus();
      _androidConfigured = st.configured;
      _androidHub = st.hub;
      _androidPin = st.pin;
      if (st.loggedIn && st.account > 0) {
        _account = st.account;
        user = st.username;
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<String?> androidLogin(String account, String password) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final st = await androidOnlineLogin(account, password);
      _androidConfigured = st.configured;
      _androidHub = st.hub;
      _androidPin = st.pin;
      _account = st.account;
      user = st.username;
      return null;
    } on PlatformException catch (e) {
      final msg = e.message ?? t.up.failedAuth;
      error = msg;
      return msg;
    } catch (e) {
      final msg = e.toString();
      error = msg;
      return msg;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<String?> androidRegister(String username, String password, String email) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final st = await androidOnlineRegister(username, password, email);
      _androidConfigured = st.configured;
      _androidHub = st.hub;
      _androidPin = st.pin;
      _account = st.account;
      user = st.username;
      return null;
    } on PlatformException catch (e) {
      final msg = e.message ?? t.up.failedAuth;
      error = msg;
      return msg;
    } catch (e) {
      final msg = e.toString();
      error = msg;
      return msg;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<void> androidLogout() async {
    await androidSetOnline(false);
    _account = null;
    user = null;
    error = null;
    notifyListeners();
    try {
      await androidOnlineLogout();
    } catch (_) {}
  }

  Future<void> androidSetOnline(bool turnOn) async {
    if (!Platform.isAndroid) return;
    _timer?.cancel();
    _timer = null;
    _lastPublish = null;
    _lastOfferJson = null;
    _generation++;
    final generation = _generation;
    peers = [];
    enabled = false;
    error = null;
    if (!turnOn) {
      rustOnlineStop();
      notifyListeners();
      try {
        await androidOnlinePublish(null);
      } catch (_) {}
      return;
    }
    if (!secure()) {
      error = t.up.requiresTls;
      notifyListeners();
      return;
    }
    if (!_androidConfigured || _androidHub.isEmpty) {
      await androidRestore();
      if (generation != _generation) return;
    }
    if (user == null || _account == null) {
      error = t.up.auth;
      notifyListeners();
      return;
    }
    if (!_androidConfigured || _androidHub.isEmpty) {
      error = t.up.onlineFileService;
      notifyListeners();
      return;
    }
    final me = device();
    final safeAlias = sanitizeOnlineAlias(me.alias);
    final fp = me.fingerprint.toUpperCase();
    final rc = rustOnlineStart(
      hub: _androidHub,
      pin: _androidPin,
      name: safeAlias,
      fingerprint: fp,
      port: me.port,
    );
    if (rc != 0) {
      error = t.up.onlineFileService;
      notifyListeners();
      return;
    }
    _androidPort = me.port;
    _androidAlias = safeAlias;
    _androidFingerprint = fp;
    _androidIps = localIps().join(',');
    _timer = Timer.periodic(const Duration(milliseconds: 1500), (_) => unawaited(refresh()));
    notifyListeners();
    await refresh();
  }

  Future<void> _refreshAndroid() async {
    if (_polling || _timer == null) return;
    _polling = true;
    final generation = _generation;
    try {
      if (!secure()) {
        await androidSetOnline(false);
        error = t.up.requiresTls;
        notifyListeners();
        return;
      }
      final me = device();
      final safeAlias = sanitizeOnlineAlias(me.alias);
      final fp = me.fingerprint.toUpperCase();
      if (_androidPort != 0 && (me.port != _androidPort || safeAlias != _androidAlias || fp != _androidFingerprint)) {
        _polling = false;
        await androidSetOnline(true);
        return;
      }
      final ipsNow = localIps().join(',');
      if (ipsNow != _androidIps) {
        _androidIps = ipsNow;
        rustOnlineRefresh();
      }
      final snap = rustOnlineSnapshot(fp);
      if (generation != _generation) return;
      if (snap.state == 'error') {
        enabled = false;
        peers = [];
        error = t.up.onlineFileService;
        notifyListeners();
        return;
      }
      peers = snap.peers;
      final now = DateTime.now();
      if (snap.offer != null && !_androidPublishing) {
        final offerKey = jsonEncode(snap.offer);
        if (offerKey != _lastOfferJson || _lastPublish == null || now.difference(_lastPublish!) >= const Duration(seconds: 6)) {
          _androidPublishing = true;
          _lastPublish = now;
          try {
            final res = await androidOnlinePublish(snap.offer);
            if (generation == _generation) {
              _lastOfferJson = offerKey;
              rustOnlineSetPeers(res.peers);
              enabled = true;
              error = null;
            }
          } catch (e) {
            if (generation == _generation) {
              if (e.toString().contains('unauthorized:')) {
                await androidLogout();
                error = t.up.auth;
              } else {
                error = t.up.failedAuth;
              }
            }
          } finally {
            _androidPublishing = false;
          }
        }
      }
      notifyListeners();
    } finally {
      _polling = false;
    }
  }

  Future<void> refresh() async {
    if (Platform.isAndroid) {
      await _refreshAndroid();
      return;
    }
    final path = exe;
    if (_polling || busy || path == null || _timer == null) return;
    _polling = true;
    final generation = _generation;
    try {
      if (!secure()) {
        final pause = _announcing ? _pauseUntilSecure(path) : null;
        error = t.up.requiresTls;
        notifyListeners();
        await pause;
        return;
      }
      if (_pid != null && !running(path, _pid!)) {
        _reauthenticate();
        _pid = null;
        error = t.up.notRunning;
        notifyListeners();
        return;
      }
      // Publish immediately when authentication finishes, without waiting
      // another heartbeat. Never overlap requests to the companion.
      for (int step = 0; step < 2; step++) {
        final command = _command();
        final prompt = command['action'] == 'login' || command['action'] == 'register';
        if (prompt) _intent = null;
        late final AirhandReply reply;
        try {
          reply = await request(path, command);
        } on BridgeFailure catch (failure) {
          // Only these native errors guarantee that no request bytes were written.
          if (prompt && generation == _generation && (failure == BridgeFailure.busy || failure == BridgeFailure.unavailable)) {
            _intent = command['action'] as String;
          }
          rethrow;
        }
        if (generation != _generation) return;
        if (_pid != null && _pid != reply.pid) {
          _reauthenticate();
          _pid = null;
          error = t.up.syncAccount;
          break;
        }
        _pid = reply.pid;
        error = null;
        if (reply.account == 0) {
          if (_account != null) _reauthenticate();
          peers = [];
          if (reply.status == 'error') {
            error = t.up.failedAuth;
          } else if (++_loginReplies >= 2 && !signingIn) {
            error = t.up.auth;
          }
          break;
        }
        final id = reply.account;
        if ((_expected != null && _expected != _accountKey(id)) || (_account != null && id != _account)) {
          _reset(logout: true);
          unawaited(_remember(null));
          error = t.up.accountChanged;
          break;
        }
        _expected = null;
        _intent = null;
        _timeout?.cancel();
        _account = id;
        user = reply.username;
        if (reply.status == 'error') {
          peers = [];
          enabled = false;
          error = _announcing ? t.up.onlineFileService : t.up.failedAuth;
          break;
        }
        if (!secure()) {
          final pause = _pauseUntilSecure(path);
          error = t.up.requiresTls;
          notifyListeners();
          await pause;
          return;
        }
        if (command['action'] != 'online') {
          _announcing = true;
          continue;
        }
        if (reply.status == 'ready') {
          peers = [];
          enabled = false;
          break;
        }
        if (reply.status != 'online') {
          peers = [];
          enabled = false;
          error = t.up.onlineFileService;
          break;
        }
        final first = !enabled;
        enabled = true;
        peers = reply.peers;
        if (first) unawaited(_remember(id));
        break;
      }
      notifyListeners();
    } catch (e) {
      if (generation != _generation) return;
      peers = [];
      enabled = false;
      error = e is BridgeFailure ? _failureMessage(e) : t.up.bridgeInternal;
      if (e == BridgeFailure.unavailable && !running(path, 0)) error = t.up.notRunning;
      notifyListeners();
    } finally {
      _polling = false;
    }
  }
}
