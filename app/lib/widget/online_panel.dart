import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/device_info_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart' hide ChangeNotifier;
import 'package:url_launcher/url_launcher.dart';

final _provider = Provider((ref) => _Online(ref));

class _Online extends ChangeNotifier {
  _Online(this.ref);
  final Ref ref;
  String? exe;
  String? user;
  int? _account;
  int? _pid;

  bool canSend(OnlinePeer selected, int generation) {
    final path = exe;
    final pid = _pid;
    return enabled &&
        generation == _generation &&
        secure &&
        path != null &&
        pid != null &&
        peers.any((p) => p.ready && p.device.port == selected.device.port && p.device.fingerprint == selected.device.fingerprint) &&
        ownsTunnel(path, pid, selected.device.port);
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
    _pending = action;
    _misses = 0;
    try {
      await Process.start(path, [], workingDirectory: p.dirname(path), mode: ProcessStartMode.detached);
      if (generation != _generation) return;
      enabled = action == 'online';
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
    unawaited(disconnect(logout));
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
      final me = ref.read(deviceFullInfoProvider);
      final action = _pending ?? (enabled ? 'online' : 'status');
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
        cancel(true);
        return;
      }
      _pid = reply.pid;
      if (id > 0) {
        if (_account != null && _account != id) {
          cancel(true);
          return;
        }
        _loginTimeout?.cancel();
        _account = id;
        user = name;
        if (_connectAfterLogin && reply.status == 'ready') {
          _connectAfterLogin = false;
          if (secure) {
            enabled = true;
          } else {
            error = t.up.requiresTls;
          }
        }
      } else if (_account != null && reply.status == 'login') {
        cancel(true);
        error = t.up.auth;
      }
      if (reply.status == 'error') error = t.up.failedAuth;
      peers = enabled && id == _account && user != null ? reply.peers : [];
      notifyListeners();
    } catch (_) {
      if (generation != _generation) return;
      peers = [];
      if (++_misses >= 6) {
        stop(logout: true);
        error = t.up.update;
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

Future<void> _accountDialog(BuildContext context, _Online service, {bool online = false}) async {
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: service,
      builder: (_, child) => AlertDialog(
        icon: const Icon(Icons.account_circle_outlined, size: 36),
        title: Text(service.user ?? t.up.account),
        content: Text(
          service.error ??
              (service.user != null
                  ? t.up.background
                  : online
                  ? '${t.up.auth}\n\n${t.up.background}'
                  : t.up.auth),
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
  await _launch(context, service, action, connectAfterLogin: online && action != 'online');
}

class AccountButton extends StatelessWidget {
  final bool expanded;
  const AccountButton({required this.expanded});
  @override
  Widget build(BuildContext context) {
    final service = context.ref.read(_provider);
    return ListenableBuilder(
      listenable: service,
      builder: (_, child) {
        final label = service.user ?? t.up.login;
        final icon = Badge(
          isLabelVisible: service.enabled,
          backgroundColor: Theme.of(context).colorScheme.primary,
          child: const Icon(Icons.account_circle_outlined),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: Tooltip(
            message: service.error ?? label,
            child: expanded
                ? SizedBox(
                    width: 142,
                    child: TextButton.icon(
                      onPressed: () => _accountDialog(context, service),
                      icon: icon,
                      label: Text(label, overflow: TextOverflow.ellipsis),
                    ),
                  )
                : IconButton(onPressed: () => _accountDialog(context, service), icon: icon),
          ),
        );
      },
    );
  }
}

class OnlinePanel extends StatelessWidget {
  final Future<void> Function(Device, bool Function()) onDevice;
  const OnlinePanel({required this.onDevice});
  @override
  Widget build(BuildContext context) {
    final service = context.ref.read(_provider);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: service,
      builder: (_, child) => Card(
        margin: const EdgeInsets.fromLTRB(15, 6, 15, 6),
        elevation: 0,
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55)),
        ),
        child: Column(
          children: [
            ListTile(
              leading: CircleAvatar(
                backgroundColor: colors.tertiaryContainer,
                foregroundColor: colors.onTertiaryContainer,
                child: const Icon(Icons.hub_outlined),
              ),
              title: Text(t.up.online, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(
                service.error ??
                    (service.signingIn
                        ? t.up.auth
                        : service.enabled
                        ? (service.peers.isEmpty ? t.up.waiting : t.up.background)
                        : 'Airhandup  ·  ${service.user ?? t.up.login}'),
              ),
              trailing: service.busy
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : service.signingIn
                  ? IconButton(tooltip: t.general.cancel, onPressed: () => service.cancel(true), icon: const Icon(Icons.close))
                  : service.enabled
                  ? IconButton(tooltip: t.up.stop, onPressed: () => service.cancel(false), icon: const Icon(Icons.stop_circle_outlined))
                  : const Icon(Icons.arrow_forward_ios_rounded, size: 16),
              onTap: service.busy
                  ? null
                  : () => service.user == null || service.enabled
                        ? _accountDialog(context, service, online: true)
                        : _launch(context, service, 'online'),
            ),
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
                onTap: peer.ready
                    ? () {
                        final generation = service._generation;
                        unawaited(onDevice(peer.device, () => service.canSend(peer, generation)));
                      }
                    : null,
              ),
          ],
        ),
      ),
    );
  }
}
