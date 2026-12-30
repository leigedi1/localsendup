import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/mtp_page.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_app/widget/transport_tile.dart';
import 'package:path/path.dart' as p;
import 'package:refena_flutter/refena_flutter.dart';

typedef UsbTargets = ({List<MtpObject> phones, List<UsbLink> links});

Future<UsbTargets> _probe(Ref ref) async {
  // Resolve the native interface before choosing a sole MTP target. The
  // periodic monitor may have run before Windows finished loading WinUSB.
  await ref.read(aoaMonitorProvider).refresh(retrySaved: true);
  final refresh = ref.read(usbMonitorProvider).refresh(force: true);
  List<MtpObject> phones;
  try {
    // A Windows portable-device listing can include iPhones in camera mode.
    // They use the network path, not Android MTP storage.
    phones = (await mtpList()).where((d) => d.kind == 3 && !d.id.toLowerCase().contains('vid_05ac')).toList();
  } on MtpError {
    phones = [];
  }
  await refresh;
  return (phones: phones, links: ref.read(usbProvider));
}

String _speed(UsbLink link) {
  final rate = link.effectiveMbps;
  return rate == 0 ? t.usb.unknown : '${rate >= 5000 && rate == link.usbMbps ? '≥' : ''}$rate Mb/s';
}

class UsbTransferPanel extends StatelessWidget {
  final Future<void> Function(UsbLink) onConnect;
  final Future<UsbTargets> Function(Ref) probe;
  const UsbTransferPanel({required this.onConnect, this.probe = _probe});

  Future<void> _open(BuildContext context) async {
    final ref = context.ref;
    final target = await showDialog<Object>(
      context: context,
      builder: (_) => _UsbChooser(probe: () => probe(ref)),
    );
    if (!context.mounted) return;
    if (target is MtpObject) {
      final monitor = ref.read(aoaMonitorProvider);
      monitor.setUsingMtp(true);
      try {
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MtpPage(device: target)));
      } finally {
        monitor.setUsingMtp(false);
      }
    } else if (target is UsbLink) {
      await onConnect(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final links = context.watch(usbProvider);
    final usb = context.watch(aoaProvider);
    return TransportTile(
      title: t.usb.title,
      detail:
          usb.peer?.alias ??
          (usb.status == -4
              ? t.up.nativeWaiting
              : usb.status < 0
              ? t.up.nativeUsb
              : links.isEmpty
              ? t.up.connectUsb
              : links.map(_speed).join('  ·  ')),
      icon: Icons.usb_rounded,
      trailing: Tooltip(
        message: t.usb.guide,
        waitDuration: const Duration(milliseconds: 250),
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.all(14),
        child: IconButton(
          iconSize: 17,
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.help_outline_rounded),
          onPressed: () => showDialog<void>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(t.usb.title),
              scrollable: true,
              content: Text(t.usb.guide),
              actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(t.general.close))],
            ),
          ),
        ),
      ),
      onTap: () => _open(context),
    );
  }
}

class _UsbChooser extends StatefulWidget {
  final Future<UsbTargets> Function() probe;
  const _UsbChooser({required this.probe});
  @override
  State<_UsbChooser> createState() => _UsbChooserState();
}

class _UsbChooserState extends State<_UsbChooser> {
  Timer? _retry;
  UsbTargets? _targets;
  bool _busy = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_scan());
    });
  }

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  Future<void> _scan() async {
    if (_busy) return;
    _retry?.cancel();
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      final result = await widget.probe();
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      final count = result.phones.length + result.links.length;
      if (count == 1 && context.ref.read(aoaProvider).status == 0) {
        Navigator.pop<Object>(context, result.phones.isNotEmpty ? result.phones.single : result.links.single);
        return;
      }
      _targets = result;
      if (count == 0 && context.ref.read(aoaProvider).status == 0) _retry = Timer(const Duration(seconds: 3), _scan);
    } catch (_) {
      _failed = true;
      _targets = null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final usb = context.watch(aoaProvider);
    final targets = _targets;
    final empty = targets == null || targets.links.isEmpty && targets.phones.isEmpty;
    return AlertDialog(
      title: Text(empty ? t.usb.title : t.up.pickUsb),
      scrollable: true,
      content: SizedBox(
        width: 350,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (usb.status != 0) ...[
              NativeUsbCard(usb: usb),
              const SizedBox(height: 10),
            ],
            if (_busy && targets == null)
              const LinearProgressIndicator()
            else if (empty)
              if (usb.status == 0) ...[
                Text(_failed ? t.usb.disconnected : t.up.plugIn),
                const SizedBox(height: 12),
                Text(t.up.nativeFallback, style: Theme.of(context).textTheme.bodySmall),
              ] else
                const SizedBox.shrink()
            else ...[
              if (usb.peer == null && usb.status != -4 && usb.status != -5)
                for (final phone in targets.phones)
                  ListTile(
                    leading: const Icon(Icons.phone_android),
                    title: Text(phone.name),
                    subtitle: Text(t.up.mtp),
                    onTap: _busy ? null : () => Navigator.pop(context, phone),
                  ),
              for (final link in targets.links)
                ListTile(
                  leading: const Icon(Icons.cable),
                  title: Text(switch (link.kind) {
                    1 => t.usb.direct,
                    2 => t.usb.phone,
                    _ => t.usb.adapter,
                  }),
                  subtitle: Text('${link.local}  ·  ${_speed(link)}'),
                  onTap: _busy ? null : () => Navigator.pop(context, link),
                ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t.general.cancel)),
        TextButton(onPressed: _busy ? null : _scan, child: Text(t.usb.refresh)),
      ],
    );
  }
}

class NativeUsbCard extends StatelessWidget {
  final AoaState usb;
  const NativeUsbCard({required this.usb});
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final connected = usb.peer != null;
    final hint = switch (usb.status) {
      -1 => t.up.nativeSwitch,
      -2 => t.up.nativeBusy,
      -3 => t.up.nativeUnsupported,
      -4 => t.up.nativeWaiting,
      -5 => t.up.nativeDriver,
      -6 => t.up.nativeOne,
      -7 => t.up.nativeHttps,
      -8 => t.up.nativeAllow,
      _ => connected ? t.up.nativeReady : t.up.nativeHint,
    };
    final connect = (usb.candidate > 0 && usb.status != -4) || usb.status == -8;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: connected ? colors.secondaryContainer : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(connected ? Icons.verified_user_outlined : Icons.usb_rounded, size: 22),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    usb.peer?.alias ?? t.up.nativeUsb,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                if (usb.status == -4) const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
              ],
            ),
            const SizedBox(height: 8),
            Text(hint, style: theme.textTheme.bodyMedium),
            if (usb.status == -5 && theme.platform == TargetPlatform.windows) ...[
              const SizedBox(height: 10),
              const _InstallDriverButton(),
            ],
            if (connect || connected && theme.platform == TargetPlatform.windows) ...[
              const SizedBox(height: 10),
              if (connect)
                FilledButton.icon(
                  icon: const Icon(Icons.cable, size: 18),
                  label: Text(t.up.nativeConnect),
                  onPressed: () async {
                    await context.ref.read(aoaMonitorProvider).refresh(approve: true);
                  },
                )
              else
                TextButton(
                  onPressed: () async {
                    await context.ref.read(aoaMonitorProvider).forget();
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t.up.nativeSaved)));
                  },
                  child: Text(t.up.nativeForget),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InstallDriverButton extends StatefulWidget {
  const _InstallDriverButton();

  @override
  State<_InstallDriverButton> createState() => _InstallDriverButtonState();
}

class _InstallDriverButtonState extends State<_InstallDriverButton> {
  bool _installing = false;

  Future<void> _install() async {
    if (_installing) return;
    final exeDir = p.dirname(Platform.resolvedExecutable);
    final helper = p.join(exeDir, 'driver', 'lsu_aoa_driver.exe');
    final inf = p.join(exeDir, 'driver', 'localsendup_aoa.inf');
    if (!File(helper).existsSync() || !File(inf).existsSync()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('未找到驱动安装组件，请重新运行安装包')));
      }
      return;
    }
    setState(() => _installing = true);
    try {
      final escaped = helper.replaceAll("'", "''");
      final res = await Process.run('powershell.exe', [
        '-NoProfile',
        '-Command',
        "try { \$p = Start-Process -FilePath '$escaped' -ArgumentList '--install' -Verb RunAs -Wait -PassThru; exit \$p.ExitCode } catch { exit 1223 }",
      ]);
      if (!mounted) return;
      if (res.exitCode == 0) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('USB 直传驱动安装成功，正在重新连接...')));
        await context.ref.read(aoaMonitorProvider).refresh(approve: false);
      } else if (res.exitCode == 1223) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已取消管理员授权，驱动未安装')));
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('驱动安装失败（错误码 ${res.exitCode}），详情见 C:\\ProgramData\\localsendup_aoa_driver.log')));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('驱动安装未完成或已取消授权')));
      }
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.icon(
      icon: _installing
          ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
          : const Icon(Icons.build_circle_outlined, size: 18),
      label: Text(_installing ? '正在安装驱动...' : '安装 USB 直传驱动'),
      onPressed: _installing ? null : _install,
    );
  }
}
