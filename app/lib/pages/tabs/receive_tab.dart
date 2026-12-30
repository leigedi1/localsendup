import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/state/server/server_state.dart';
import 'package:localsend_app/pages/changelog_page.dart';
import 'package:localsend_app/pages/receive_history_page.dart';
import 'package:localsend_app/pages/web_share_page.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/whats_new_provider.dart';
import 'package:localsend_app/util/ip_helper.dart';
import 'package:localsend_app/widget/dialogs/whats_new_dialog.dart';
import 'package:localsend_app/widget/editable_device_name.dart';
import 'package:localsend_app/widget/local_send_logo.dart';
import 'package:localsend_isolates/isolate.dart';
import 'package:refena_flutter/addons.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class ReceiveTab extends StatelessWidget {
  const ReceiveTab();

  @override
  Widget build(BuildContext context) {
    final links = context.watch(usbProvider);
    final alias = context.watch(settingsProvider.select((s) => s.alias));
    final server = context.watch(serverProvider);
    final ips = context.watch(localIpProvider.select((s) => s.localIps));
    return ReceiveLayout(
      alias: alias,
      ready: server != null,
      ids: ips.map((ip) => '#${ip.visualId}').toSet().join('   '),
      usb: links.map((link) => link.local).join('  ·  '),
      banner: const _WhatsNewBanner(),
      history: () async => context.push(() => const ReceiveHistoryPage()),
      info: () async => showDialog<void>(
        context: context,
        builder: (_) => _InfoBox(serverState: server, localIps: ips),
      ),
      share: () async => context.push(() => const WebSharePage()),
      save: (name) async {
        final ref = context.ref;
        final current = ref.read(serverProvider);
        if (current?.session != null || current?.web != null) throw t.up.busy;
        await ref.notifier(settingsProvider).setAlias(name);
        if (current != null) {
          final latest = ref.read(serverProvider);
          if (latest != current) return;
          await ref.notifier(serverProvider).restartServer(alias: name, port: current.port, https: current.https);
          ref.redux(parentIsolateProvider).dispatch(IsolateDiscoveryRestartAction());
        }
      },
    );
  }
}

class ReceiveLayout extends StatelessWidget {
  final String alias, ids, usb;
  final bool ready;
  final VoidCallback history, info, share;
  final Future<void> Function(String) save;
  final Widget banner;
  const ReceiveLayout({
    required this.alias,
    required this.ready,
    required this.ids,
    required this.usb,
    required this.save,
    required this.history,
    required this.info,
    required this.share,
    required this.banner,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LayoutBuilder(
      builder: (context, size) {
        final short = size.maxHeight < 510;
        final tiny = size.maxHeight < 345;
        final logo = (size.maxHeight * .146).clamp(40.0, 100.0);
        return Padding(
          padding: EdgeInsets.symmetric(horizontal: size.maxWidth < 410 ? 12 : 26, vertical: short ? 6 : 16),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Align(alignment: Alignment.centerRight, child: banner),
                  ),
                  IconButton(tooltip: t.up.records, onPressed: history, icon: const Icon(Icons.history_rounded, size: 21)),
                  IconButton(
                    key: const ValueKey('info-btn'),
                    tooltip: t.up.deviceDetails,
                    onPressed: info,
                    icon: const Icon(Icons.info_outline_rounded, size: 21),
                  ),
                ],
              ),
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 500),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!tiny)
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: colors.primary.withValues(alpha: .065),
                                      border: Border.all(color: colors.primary.withValues(alpha: .12)),
                                    ),
                                    child: Padding(
                                      padding: EdgeInsets.all(logo * .23),
                                      child: LocalSendLogo(withText: false, size: logo),
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  if (theme.platform != TargetPlatform.windows)
                                    Text(t.appName, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -.8)),
                                  SizedBox(height: short ? 16 : 28),
                                ],
                              ),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(color: colors.primary.withValues(alpha: .08), borderRadius: BorderRadius.circular(20)),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.circle, size: 7, color: ready ? colors.primary : colors.outline),
                                const SizedBox(width: 7),
                                Text(ready ? t.up.ready : t.general.offline, style: theme.textTheme.labelMedium),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        EditableDeviceName(name: alias, save: save),
                        if (ready && ids.isNotEmpty)
                          Text(
                            ids,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(color: colors.onSurfaceVariant),
                          ),
                        if (ready && usb.isNotEmpty)
                          Text('USB  $usb', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ),
              ),
              if (size.maxHeight > 230)
                Padding(
                  padding: EdgeInsets.only(bottom: short ? 6 : 16),
                  child: OutlinedButton.icon(
                    onPressed: share,
                    icon: const Icon(Icons.language_rounded, size: 18),
                    label: Text(t.receiveTab.link, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// Announces the release the app was just updated to, see [whatsNewBannerProvider].
class _WhatsNewBanner extends StatelessWidget {
  const _WhatsNewBanner();

  @override
  Widget build(BuildContext context) {
    final release = context.watch(whatsNewBannerProvider);
    if (release == null) {
      return const SizedBox();
    }

    void dismiss() => context.ref.notifier(whatsNewBannerProvider).setState((_) => null);

    final colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(right: 8),
      clipBehavior: Clip.antiAlias,
      shape: const StadiumBorder(),
      color: colors.secondaryContainerIfDark,
      child: InkWell(
        onTap: () async {
          final ref = context.ref;
          final showChangelog = await WhatsNewDialog.open(context, release);
          // Dismissing removes this widget, so the context is no longer usable afterwards.
          ref.notifier(whatsNewBannerProvider).setState((_) => null);
          if (showChangelog) {
            await ref.global.dispatchAsync(NavigateAction.push(const ChangelogPage()));
          }
        },
        child: Padding(
          padding: const EdgeInsets.only(left: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.auto_awesome, size: 18, color: colors.primary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  t.whatsNewPage.title(version: release.version),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                onPressed: dismiss,
                tooltip: t.general.close,
                iconSize: 18,
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoBox extends StatelessWidget {
  final ServerState? serverState;
  final List<String> localIps;
  const _InfoBox({required this.serverState, required this.localIps});
  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(t.up.deviceDetails),
    scrollable: true,
    content: SizedBox(
      width: 320,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final pair in [
            (t.receiveTab.infoBox.alias, serverState?.alias ?? '-'),
            (t.receiveTab.infoBox.ip, localIps.isEmpty ? t.general.unknown : localIps.join('\n')),
            (t.receiveTab.infoBox.port, serverState?.port.toString() ?? '-'),
          ]) ...[
            Text(pair.$1, style: Theme.of(context).textTheme.labelMedium),
            SelectableText(pair.$2),
            const SizedBox(height: 12),
          ],
        ],
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(context), child: Text(t.general.close))],
  );
}
