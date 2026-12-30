import 'dart:async';

import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/mtp_page.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/util/native/mtp.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_app/widget/transport_tile.dart';
import 'package:refena_flutter/refena_flutter.dart';

typedef UsbTargets = ({List<MtpObject> phones, List<UsbLink> links});

Future<UsbTargets> _probe(Ref ref) async {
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
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MtpPage(device: target)));
    } else if (target is UsbLink) {
      await onConnect(target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final links = context.watch(usbProvider);
    return TransportTile(
      title: t.usb.title,
      detail: links.isEmpty ? t.up.connectUsb : links.map(_speed).join('  ·  '),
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
      if (count == 1) {
        Navigator.pop<Object>(context, result.phones.isNotEmpty ? result.phones.single : result.links.single);
        return;
      }
      _targets = result;
      if (count == 0) _retry = Timer(const Duration(seconds: 3), _scan);
    } catch (_) {
      _failed = true;
      _targets = null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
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
            if (_busy && targets == null)
              const LinearProgressIndicator()
            else if (empty)
              Text(_failed ? t.usb.disconnected : t.up.plugIn)
            else ...[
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
