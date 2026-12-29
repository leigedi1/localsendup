import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/mtp_page.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:refena_flutter/refena_flutter.dart';

class UsbTransferPanel extends StatelessWidget {
  final Future<void> Function(UsbLink) onConnect;
  const UsbTransferPanel({required this.onConnect});

  String _speeds(UsbLink link) {
    final rates = [
      if (link.usbMbps > 0) 'USB ${link.usbMbps >= 5000 ? '≥' : ''}${link.usbMbps} Mb/s',
      if (link.networkMbps > 0) '${t.usb.network} ${link.networkMbps} Mb/s',
    ];
    return rates.isEmpty ? t.usb.unknown : rates.join('   ·   ');
  }

  @override
  Widget build(BuildContext context) {
    final links = context.watch(usbProvider);
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: colors.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant.withValues(alpha: .55)),
      ),
      margin: const EdgeInsets.symmetric(horizontal: 15, vertical: 6),
      child: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
              child: const Icon(Icons.phone_android_rounded),
            ),
            title: Text(t.up.mtp, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('MTP  ·  USB'),
            trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16),
            onTap: () async => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MtpPage())),
          ),
          const Divider(height: 1, indent: 16, endIndent: 16),
          ExpansionTile(
            shape: const Border(),
            collapsedShape: const Border(),
            leading: CircleAvatar(
              backgroundColor: colors.secondaryContainer,
              foregroundColor: colors.onSecondaryContainer,
              child: const Icon(Icons.cable_rounded),
            ),
            title: Text(t.usb.title),
            subtitle: Text(links.isEmpty ? t.usb.offline : links.map(_speeds).join('\n')),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            children: [
              for (final link in links)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: SelectableText(
                    '${switch (link.kind) {
                      1 => t.usb.direct,
                      2 => t.usb.phone,
                      _ => t.usb.adapter,
                    }}  ${link.local}',
                  ),
                  subtitle: Text(_speeds(link)),
                  trailing: IconButton.filledTonal(
                    tooltip: t.usb.manual,
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: () async => onConnect(link),
                  ),
                ),
              Text(t.up.more, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              Text(t.usb.guide, style: Theme.of(context).textTheme.bodyMedium),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async => context.ref.read(usbMonitorProvider).refresh(force: true),
                  icon: const Icon(Icons.refresh),
                  label: Text(t.usb.refresh),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
