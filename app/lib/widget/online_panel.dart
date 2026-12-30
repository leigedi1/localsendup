import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_app/widget/transport_tile.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart' hide ChangeNotifier;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

final _provider = Provider((ref) => _Online(ref));

const _resumeKey = 'up_online_resume';
String _accountKey(int account) => sha256.convert(utf8.encode('localsendup-$account')).toString();

Future<void> restoreOnline(Ref ref, SharedPreferences prefs) async {
  final expected = prefs.getString(_resumeKey);
  if (expected == null) return;
  final service = ref.read(_provider);
  if (service.busy || service._generation != 0) return;
  final path = findAirhand();
  if (path == null) return;
  service._resume = expected;
  await service.start('status', path, connectAfterLogin: true);
}

class _Online extends ChangeNotifier {
  String? _resume;
  Future<void> _remember(int? account) async {
    final prefs = await SharedPreferences.getInstance();
    if (account == null) {
      await prefs.remove(_resumeKey);
    } else if (enabled && _account == account) {
      await prefs.setString(_resumeKey, _accountKey(account));
    }
  }

  _Online(this.ref);
  final Ref ref;
  String? exe;
  String? user;
  int? _account;
  int? _pid;

  String? sendError(OnlinePeer selected, int generation) {
    final path = exe;
    final pid = _pid;
    if (path == null || !airhandRunning(path, pid ?? 0)) return t.up.notRunning;
    return enabled &&
            generation == _generation &&
            secure &&
            pid != null &&
            peers.any((p) => p.ready && p.device.port == selected.device.port && p.device.fingerprint == selected.device.fingerprint) &&
            ownsTunnel(path, pid, selected.device.port)
        ? null
        : t.up.peerGone;
  }

  bool enabled = false;
  bool _connectAfterLogin = false;
  bool busy = false;
  String? error;
  String? _pending;
  Timer? _timer;
  Timer? _loginTimeout;
  bool get signingIn => _loginTimeout?.isActive == true;
  List<OnlinePeer> peers = [];
  bool get secure {
    final server = ref.read(serverProvider);
    return server != null && server.https && server.web == null;
  }

  void stop({bool logout = false}) {
    enabled = false;
    _connectAfterLogin = false;
    _loginTimeout?.cancel();
    peers = [];
    _pending = null;
    error = null;
    if (logout) {
      _timer?.cancel();
      user = null;
      _account = null;
      _pid = null;
    }
    notifyListeners();
  }

  Future<void> disconnect(bool logout) async {
    stop(logout: logout);
    if (exe != null) {
      try {
        await airhandRequest(exe!, {'action': logout ? 'disconnect' : 'stop'});
      } catch (_) {}
    }
  }

  int _misses = 0;
  int _generation = 0;
  Future<void> start(String action, String path, {required bool connectAfterLogin}) async {
    if (busy) return;
    final generation = ++_generation;
    _connectAfterLogin = connectAfterLogin;
    busy = true;
    error = null;
    notifyListeners();
    exe = path;
    _timer?.cancel();
    _loginTimeout?.cancel();
    if (action == 'login' || action == 'register') {
      // Never activate a forgotten request when the user signs in much later.
      _loginTimeout = Timer(const Duration(minutes: 3), () => cancel(true));
    }
    _loginShown = false;
    _loginAction = action;
    if (action != 'status') _resume = null;
    _pending = action == 'login' || action == 'register' ? 'status' : action;
    _misses = 0;
    try {
      if (action != 'status' && !airhandRunning(path)) {
        await Process.start(path, [], workingDirectory: p.dirname(path), mode: ProcessStartMode.detached);
      }
      if (generation != _generation) return;
      enabled = action == 'online';
      if (enabled && _account != null) unawaited(_remember(_account));
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => unawaited(_poll()));
    } catch (_) {
      stop(logout: true);
      error = t.up.update;
    } finally {
      busy = false;
      notifyListeners();
    }
    if (_timer?.isActive == true) await _poll();
  }

  void cancel(bool logout) {
    _generation++;
    _resume = null;
    unawaited(_remember(null));
    unawaited(disconnect(logout));
  }

  bool _loginShown = false;
  String _loginAction = 'login';
  // Keep the account binding for a silent, same-account reconnect. Do not
  // send a disconnect request to a replacement process.
  void _lostProcess() {
    _generation++;
    _pid = null;
    peers = [];
    _connectAfterLogin = enabled;
    enabled = false;
    _pending = 'status';
    error = t.up.notRunning;
    notifyListeners();
  }

  bool _polling = false;
  Future<void> _poll() async {
    if (_polling || busy || exe == null) return;
    _polling = true;
    final generation = _generation;
    try {
      if (enabled && !secure) {
        cancel(false);
        error = t.up.requiresTls;
        notifyListeners();
        return;
      }
      if (_pid != null && !airhandRunning(exe!, _pid!)) {
        _lostProcess();
        return;
      }
      final me = ref.read(deviceFullInfoProvider);
      final action = _pending ?? (enabled ? 'online' : 'status');
      // UI actions are one-shot. A lost response must never reopen a login window.
      if (action == 'login' || action == 'register') _pending = null;
      final reply = await airhandRequest(exe!, {
        'action': action,
        if (enabled) ...{'port': me.port, 'name': me.alias, 'fingerprint': me.fingerprint.toUpperCase(), 'account': _account ?? 0},
      });
      if (generation != _generation) return;
      if (reply == null) throw StateError('unavailable');
      _pending = null;
      _misses = 0;
      error = null;
      final id = reply.account;
      final name = reply.username;
      if (_pid != null && _pid != reply.pid) {
        _lostProcess();
        return;
      }
      _pid = reply.pid;
      if (_resume != null) {
        if (id <= 0 || _resume != _accountKey(id)) {
          stop(logout: true);
          unawaited(_remember(null));
          _resume = null;
          return;
        }
        _resume = null;
      }
      if (id > 0) {
        if (_account != null && _account != id) {
          _generation++;
          stop(logout: true);
          unawaited(_remember(null));
          return;
        }
        _loginTimeout?.cancel();
        _account = id;
        user = name;
        if (_connectAfterLogin && (reply.status == 'ready' || reply.status == 'online')) {
          _connectAfterLogin = false;
          if (secure) {
            enabled = true;
            unawaited(_remember(id));
          } else {
            error = t.up.requiresTls;
          }
        }
      } else if (signingIn && action == 'status' && reply.status == 'login' && !_loginShown) {
        _loginShown = true;
        _pending = _loginAction;
      } else if (_account != null && reply.status == 'login') {
        _generation++;
        stop(logout: true);
        unawaited(_remember(null));
        error = t.up.auth;
      }
      if (reply.status == 'error') error = t.up.failedAuth;
      peers = enabled && id == _account && user != null ? reply.peers : [];
      notifyListeners();
    } catch (_) {
      if (generation != _generation) return;
      peers = [];
      _misses++;
      if (_misses >= 3 && (_misses == 3 || _misses % 5 == 0)) {
        error = airhandRunning(exe!) ? t.up.update : t.up.notRunning;
        if (!signingIn && _account == null && _resume == null) _timer?.cancel();
      }
      notifyListeners();
    } finally {
      _polling = false;
    }
  }
}

Future<void> _launch(BuildContext context, _Online service, String action, {bool connectAfterLogin = false}) async {
  if (action == 'online' && !service.secure) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.requiresTls)));
    return;
  }
  String? path = service.exe ?? findAirhand();
  if (path == null || !isLocalCompanion(path)) {
    final locate = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.up.download),
        content: Text(t.up.install),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.general.cancel)),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(t.up.selectApp)),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(t.up.download)),
        ],
      ),
    );
    if (locate == null) return;
    if (!locate) {
      await launchUrl(Uri.https('air.wole110.me'), mode: LaunchMode.externalApplication);
      return;
    }
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(label: 'Airhandup', extensions: ['exe']),
      ],
    );
    if (file == null || p.basename(file.path).toLowerCase() != 'airhand.exe') return;
    path = file.path;
  }
  if (!context.mounted) return;
  if (!isLocalCompanion(path)) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.update)));
    return;
  }
  if (action == 'online' || connectAfterLogin) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.background)));
  await service.start(action, path, connectAfterLogin: connectAfterLogin);
}

Future<void> _accountDialog(BuildContext context, _Online service) async {
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: service,
      builder: (_, child) => AlertDialog(
        icon: const Icon(Icons.account_circle_outlined, size: 36),
        title: Text(service.user ?? t.up.account),
        content: Text(
          service.error ?? (service.user != null ? t.up.background : '${t.up.auth}\n\n${t.up.background}'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.general.close)),
          if (service.signingIn) TextButton(onPressed: () => Navigator.pop(ctx, 'disconnect'), child: Text(t.general.cancel)),
          if (service.user != null) TextButton(onPressed: () => Navigator.pop(ctx, 'disconnect'), child: Text(t.up.signout)),
          if (service.user == null) TextButton(onPressed: () => Navigator.pop(ctx, 'register'), child: Text(t.up.register)),
          FilledButton(
            onPressed: () => Navigator.pop(
              ctx,
              service.user == null
                  ? 'login'
                  : service.enabled
                  ? 'stop'
                  : 'online',
            ),
            child: Text(
              service.user == null
                  ? t.up.login
                  : service.enabled
                  ? t.up.stop
                  : t.up.connect,
            ),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted || action == null) return;
  if (action == 'disconnect' || action == 'stop') {
    service.cancel(action == 'disconnect');
    return;
  }
  await _launch(context, service, action, connectAfterLogin: action != 'online');
}

class OnlinePanel extends StatelessWidget {
  const OnlinePanel();
  @override
  Widget build(BuildContext context) {
    final service = context.ref.read(_provider);
    return ListenableBuilder(
      listenable: service,
      builder: (_, child) {
        final detail =
            service.error ??
            (service.signingIn
                ? t.up.auth
                : service.enabled
                ? (service.peers.isEmpty ? t.up.waiting : service.user ?? t.up.background)
                : 'Airhandup  ·  ${service.user ?? t.up.login}');
        return TransportTile(
          icon: service.error != null ? Icons.error_outline : Icons.public_rounded,
          title: t.up.online,
          detail: detail,
          trailing: service.busy
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : service.signingIn || service.enabled
              ? IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  tooltip: service.signingIn ? t.general.cancel : t.up.stop,
                  onPressed: () => service.cancel(service.signingIn),
                  icon: const Icon(Icons.stop_circle_outlined),
                )
              : null,
          onTap: service.busy || service.signingIn
              ? null
              : () => service.user == null || service.enabled ? _accountDialog(context, service) : _launch(context, service, 'online'),
        );
      },
    );
  }
}

class OnlineDevices extends StatelessWidget {
  final Future<void> Function(Device, String? Function()) onDevice;
  final Widget? empty;
  const OnlineDevices({required this.onDevice, this.empty});
  @override
  Widget build(BuildContext context) {
    final service = context.ref.read(_provider);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: service,
      builder: (_, child) {
        if (service.peers.isEmpty) return empty ?? const SizedBox.shrink();
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final peer in service.peers)
              ListTile(
                leading: Icon(Icons.computer_rounded, color: peer.ready ? colors.primary : colors.outline),
                title: Text(peer.device.alias, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  peer.ready
                      ? t.up.direct
                      : peer.state == 'failed'
                      ? t.up.unreachable
                      : t.up.punching,
                ),
                trailing: peer.ready ? const Icon(Icons.send_rounded) : null,
                onTap: () {
                  final generation = service._generation;
                  String? validate() => service.sendError(peer, generation);
                  final error = validate();
                  if (error != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(!peer.ready && error == t.up.peerGone ? (peer.state == 'failed' ? t.up.unreachable : t.up.punching) : error),
                      ),
                    );
                    unawaited(service._poll());
                    return;
                  }
                  unawaited(onDevice(peer.device, validate));
                },
              ),
          ],
        );
      },
    );
  }
}
