import 'dart:io';

import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/util/native/channel/android_channel.dart';
import 'package:localsend_app/widget/transport_tile.dart';
import 'package:localsend_app/widget/usb_transfer_panel.dart';
import 'package:refena_flutter/refena_flutter.dart';

class FastTransferHelp extends StatelessWidget {
  const FastTransferHelp();

  Future<void> _show(BuildContext context) async {
    final usb = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.up.fastTitle, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 10),
              Text(t.up.fastHelp),
              const SizedBox(height: 12),
              if (Platform.isAndroid) const _AndroidAccessory() else Text(t.up.nativeHint),
              const SizedBox(height: 8),
              ListTile(
                leading: const Icon(Icons.cable),
                title: Text(t.up.usbNetwork),
                subtitle: Text(t.up.usbSetup),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, true),
              ),
              ListTile(
                leading: const Icon(Icons.wifi_rounded),
                title: const Text('Wi-Fi'),
                subtitle: Text(t.up.wifiSetup),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(ctx, false),
              ),
            ],
          ),
        ),
      ),
    );
    if (usb == null || !context.mounted) return;
    final opened = await openTransferSettings(usb: usb);
    if (!opened && context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(usb ? t.up.usbSetup : t.up.wifiSetup)));
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 54,
    child: TransportTile(
      title: t.up.fastTitle,
      detail: Platform.isAndroid ? context.watch(aoaProvider).peer?.alias ?? t.up.fastDetail : t.up.fastDetail,
      icon: Icons.speed_rounded,
      onTap: () => _show(context),
      trailing: const Icon(Icons.chevron_right),
    ),
  );
}

class _AndroidAccessory extends StatelessWidget {
  const _AndroidAccessory();
  @override
  Widget build(BuildContext context) => NativeUsbCard(usb: context.watch(aoaProvider));
}
