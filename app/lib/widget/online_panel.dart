import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/online_session.dart';
import 'package:localsend_app/util/native/airhand.dart';
import 'package:localsend_app/widget/android_online_dialog.dart';
import 'package:localsend_app/widget/transport_tile.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart' hide ChangeNotifier;
import 'package:url_launcher/url_launcher.dart';

export 'package:localsend_app/provider/network/online_session.dart';

Future<void> _launch(BuildContext context, OnlineSession service, String action) async {
  if (!service.secure()) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.requiresTls)));
    return;
  }
  String? path = service.exe;
  if (path == null || !isLocalCompanion(path)) path = findAirhand();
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
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.bridgeIdentity)));
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.background)));
  await service.start(action, path);
}

Future<void> _accountDialog(BuildContext context, OnlineSession service) async {
  final waitingForAccount = service.user == null;
  final action = await showDialog<String>(
    context: context,
    builder: (ctx) => ListenableBuilder(
      listenable: service,
      builder: (_, child) {
        if (waitingForAccount && (service.enabled || service.publishing)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (ctx.mounted && (service.enabled || service.publishing) && ModalRoute.of(ctx)?.isCurrent == true) Navigator.pop(ctx);
          });
        }
        return AlertDialog(
          icon: const Icon(Icons.account_circle_outlined, size: 36),
          title: Text(service.user ?? t.up.account),
          content: Text(
            service.error ?? (service.user != null ? t.up.background : '${t.up.auth}\n\n${t.up.background}'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.general.close)),
            if (service.signingIn) TextButton(onPressed: () => Navigator.pop(ctx, 'disconnect'), child: Text(t.general.cancel)),
            if (service.user != null) TextButton(onPressed: () => Navigator.pop(ctx, 'disconnect'), child: Text(t.up.signout)),
            if (service.user == null && !service.signingIn) TextButton(onPressed: () => Navigator.pop(ctx, 'register'), child: Text(t.up.register)),
            if (!service.signingIn)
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
                      : service.error != null
                      ? t.up.retryOnline
                      : t.up.connect,
                ),
              ),
          ],
        );
      },
    ),
  );
  if (!context.mounted || action == null) return;
  if (action == 'disconnect' || action == 'stop') {
    service.cancel(action == 'disconnect');
    return;
  }
  await _launch(context, service, action);
}

Future<void> _openOnline(BuildContext context, OnlineSession service) async {
  if (Platform.isAndroid) {
    if (service.busy) return;
    if (service.user == null) {
      await service.androidRestore();
    }
    if (context.mounted) {
      await showAndroidAccountDialog(context, service);
    }
    return;
  }
  if (service.busy || (service.connecting && !service.signingIn)) return;
  if (service.enabled || service.signingIn || service.error != null) {
    await _accountDialog(context, service);
    return;
  }
  if (service.user != null) {
    await _launch(context, service, 'online');
    return;
  }
  try {
    if (Theme.of(context).platform == TargetPlatform.windows && Platform.isWindows) {
      final path = service.exe ?? findAirhand();
      if (path != null && isLocalCompanion(path) && service.running(path, 0)) {
        await service.start('status', path);
        if (!context.mounted || service.enabled || service.publishing) return;
        if (service.connecting) {
          await Future<void>.delayed(const Duration(milliseconds: 850));
          if (!context.mounted || !service.connecting || service.publishing) return;
          await service.refresh();
          if (!context.mounted || service.enabled || service.publishing) return;
        }
      }
    }
    if (context.mounted) await _accountDialog(context, service);
  } finally {
    // Leaving during the initial check must not enable a later unrelated login.
    if (service.unconfirmed) service.cancel(true);
  }
}

class OnlinePanel extends StatelessWidget {
  const OnlinePanel();
  @override
  Widget build(BuildContext context) {
    final service = context.ref.read(onlineSessionProvider);
    return ListenableBuilder(
      listenable: service,
      builder: (_, child) {
        final detail =
            service.error ??
            (service.enabled
                ? (service.peers.isEmpty ? t.up.waiting : service.user ?? t.up.background)
                : service.connecting
                ? (service.user == null ? t.up.syncAccount : t.up.onlineStarting)
                : 'Airhandup  ·  ${service.user ?? t.up.login}');
        return TransportTile(
          icon: service.error != null ? Icons.error_outline : Icons.public_rounded,
          title: t.up.online,
          detail: detail,
          trailing: service.busy
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : service.signingIn || service.enabled || service.connecting || service.error != null
              ? IconButton(
                  visualDensity: VisualDensity.compact,
                  iconSize: 18,
                  tooltip: service.signingIn ? t.general.cancel : t.up.stop,
                  onPressed: () => service.cancel(service.signingIn),
                  icon: const Icon(Icons.stop_circle_outlined),
                )
              : null,
          onTap: service.busy ? null : () => _openOnline(context, service),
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
    final service = context.ref.read(onlineSessionProvider);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: service,
      builder: (_, child) {
        if (service.peers.isEmpty) {
          if (empty == null) return const SizedBox.shrink();
          final message =
              service.error ??
              (service.enabled
                  ? t.up.waiting
                  : service.connecting
                  ? (service.publishing ? t.up.onlineStarting : t.up.syncAccount)
                  : null);
          if (message == null) return empty!;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(service.user == null ? t.up.online : '${t.up.online} · ${service.user}', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 6),
                Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(color: service.error == null ? colors.onSurfaceVariant : colors.error),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        }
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
                  final generation = service.generation;
                  String? validate() => service.sendError(peer, generation);
                  final error = validate();
                  if (error != null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(!peer.ready && error == t.up.peerGone ? (peer.state == 'failed' ? t.up.unreachable : t.up.punching) : error),
                      ),
                    );
                    unawaited(service.refresh());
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
