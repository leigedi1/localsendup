import 'dart:async';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/pages/device_details_page.dart';
import 'package:localsend_app/pages/selected_files_page.dart';
import 'package:localsend_app/pages/tabs/send_tab_vm.dart';
import 'package:localsend_app/pages/troubleshoot_page.dart';
import 'package:localsend_app/provider/animation_provider.dart';
import 'package:localsend_app/provider/file_transfer_provider.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/favorites.dart';
import 'package:localsend_app/util/native/file_picker.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/widget/custom_icon_button.dart';
import 'package:localsend_app/widget/dialogs/add_file_dialog.dart';
import 'package:localsend_app/widget/dialogs/send_mode_help_dialog.dart';
import 'package:localsend_app/widget/fast_transfer_help.dart';
import 'package:localsend_app/widget/list_tile/device_list_tile.dart';
import 'package:localsend_app/widget/online_panel.dart';
import 'package:localsend_app/widget/rotating_widget.dart';
import 'package:localsend_app/widget/tv_focus_ring.dart';
import 'package:localsend_app/widget/usb_transfer_panel.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:localsend_isolates/util/file_size_helper.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

final pickerOptions = FilePickerOption.getOptionsForPlatform();

class SendTab extends StatelessWidget {
  const SendTab();

  @override
  Widget build(BuildContext context) => ViewModelBuilder(
    provider: (ref) => sendTabVmProvider,
    init: (context) async => context.global.dispatchAsync(SendTabInitAction(context)), // ignore: discarded_futures
    builder: (context, vm) => SendLayout(
      vm: vm,
      tools: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ScanButton(
            ips: vm.localIps,
          ),
          Tooltip(
            message: t.sendTab.manualSending,
            child: CustomIconButton(
              onPressed: () async => vm.onTapAddress(context),
              child: const Icon(Icons.add_location_alt_outlined),
            ),
          ),
          Tooltip(
            message: t.dialogs.favoriteDialog.title,
            child: CustomIconButton(
              onPressed: () async => await vm.onTapFavorite(context),
              child: const Icon(Icons.favorite_border_rounded),
            ),
          ),
          _SendModeButton(
            onSelect: (mode) async => vm.onTapSendMode(context, mode),
          ),
        ],
      ),
    ),
  );
}

class SendLayout extends StatelessWidget {
  final SendTabVm vm;
  final Widget tools;
  const SendLayout({required this.vm, required this.tools});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final windows = checkPlatform([TargetPlatform.windows]);
    final android = checkPlatform([TargetPlatform.android]);
    final devices = vm.nearbyDevices;
    final native = Platform.isWindows || Platform.isAndroid ? context.watch(aoaProvider).peer : null;
    final files = vm.selectedFiles;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1120),
        child: LayoutBuilder(
          builder: (context, size) {
            final small = size.maxWidth < 450;
            final short = size.maxHeight < 540;
            final showRadar = !short && (size.maxWidth >= 570 || size.maxHeight >= 620);
            final empty = devices.isEmpty
                ? Padding(
                    padding: EdgeInsets.symmetric(vertical: showRadar ? 14 : 4, horizontal: 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (showRadar) ...[
                          DecoratedBox(
                            decoration: BoxDecoration(color: colors.primary.withValues(alpha: .07), shape: BoxShape.circle),
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Icon(Icons.radar_rounded, color: colors.primary, size: 28),
                            ),
                          ),
                          const SizedBox(height: 9),
                        ],
                        Text(t.up.scanning, textAlign: TextAlign.center, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 4),
                        Text(
                          t.sendTab.help,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        ),
                        if (checkPlatformCanReceiveShareIntent())
                          Text(t.sendTab.shareIntentInfo, textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                      ],
                    ),
                  )
                : null;
            final gap = short ? 10.0 : 16.0;
            final pad = small ? 12.0 : 28.0;
            final tabletSplit = android && size.maxWidth >= 820;
            final selectionWidth = tabletSplit ? 340.0 : size.maxWidth;
            final columns = pickerOptions.length > 4 && selectionWidth < 550 ? 3 : pickerOptions.length;
            final buttonHeight = short ? 60.0 : 78.0;
            final compact = size.maxHeight < 360;
            final selectionSection = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!compact) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(t.sendTab.selection.title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                      if (!small && checkPlatformIsDesktop())
                        Text(t.up.drop, style: theme.textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant)),
                    ],
                  ),
                  const SizedBox(height: 10),
                ],
                if (files.isEmpty)
                  for (int i = 0; i < pickerOptions.length; i += columns)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : 8),
                      child: SizedBox(
                        height: compact ? 42 : buttonHeight,
                        child: Row(
                          children: [
                            for (final option in pickerOptions.skip(i).take(columns)) ...[
                              if (option != pickerOptions[i]) SizedBox(width: small ? 6 : 10),
                              Expanded(
                                child: Material(
                                  color: colors.primary.withValues(alpha: .075),
                                  borderRadius: BorderRadius.circular(14),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () async => context.global.dispatchAsync(PickFileAction(option: option, context: context)),
                                    child: Tooltip(
                                      message: option.label,
                                      child: Center(
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 3),
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(option.icon, size: short ? 21 : 25, color: colors.primary),
                                                if (!compact) ...[const SizedBox(height: 6), Text(option.label, style: theme.textTheme.labelLarge)],
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    )
                else
                  Material(
                    color: colors.primary.withValues(alpha: .075),
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      height: buttonHeight,
                      child: Row(
                        children: [
                          const SizedBox(width: 14),
                          if (!small) ...[Icon(Icons.file_copy_outlined, color: colors.primary), const SizedBox(width: 12)],
                          Expanded(
                            child: InkWell(
                              onTap: () async => context.push(() => const SelectedFilesPage()),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    files.length == 1 ? files.first.name : t.sendTab.selection.files(files: files.length),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  Text(files.fold<int>(0, (sum, file) => sum + file.size).asReadableFileSize, style: theme.textTheme.bodySmall),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: t.general.add,
                            onPressed: () async => AddFileDialog.open(context: context, options: pickerOptions),
                            icon: const Icon(Icons.add_rounded),
                          ),
                          IconButton(
                            tooltip: t.general.edit,
                            onPressed: () async => context.push(() => const SelectedFilesPage()),
                            icon: const Icon(Icons.edit_outlined, size: 19),
                          ),
                          IconButton(
                            tooltip: t.general.close,
                            onPressed: () => context.ref.redux(selectedSendingFilesProvider).dispatch(ClearSelectionAction()),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                    ),
                  ),
              ],
            );

            final nearbyHeader = SizedBox(
              height: short ? 48 : 58,
              child: Row(
                children: [
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(t.sendTab.nearbyDevices, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                  tools,
                ],
              ),
            );

            final devicesList = ListView.builder(
              padding: EdgeInsets.zero,
              primary: false,
              physics: const ClampingScrollPhysics(),
              itemCount: devices.length + 1,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return (windows || android)
                      ? OnlineDevices(
                          empty: empty,
                          onDevice: (device, authorized) => vm.onTapDevice(context, device, authorized: authorized),
                        )
                      : empty ?? const SizedBox.shrink();
                }
                final device = devices[index - 1];
                final favoriteEntry = vm.favoriteDevices.findDevice(device);
                final name = vm.wiredPeers.contains(device.fingerprint)
                    ? '${favoriteEntry?.alias ?? device.alias}  ·  ${transferEndpoints(device, native).length > 1
                          ? t.up.fastTitle
                          : native?.fingerprint == device.fingerprint
                          ? t.up.nativeUsb
                          : 'USB'}'
                    : favoriteEntry?.alias;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Hero(
                    tag: 'device-${device.ip}',
                    child: vm.sendMode == SendMode.multiple
                        ? _MultiSendDeviceListTile(
                            device: device,
                            isFavorite: favoriteEntry != null,
                            nameOverride: name,
                            vm: vm,
                          )
                        : DeviceListTile(
                            device: device,
                            isFavorite: favoriteEntry != null,
                            nameOverride: name,
                            onDetailsTap: () async => await context.push(() => DeviceDetailsPage(device: device)),
                            onTap: () async => await vm.onTapDevice(context, device),
                          ),
                  ),
                );
              },
            );

            final troubleshootButton = Center(
              child: TextButton.icon(
                onPressed: () async => context.push(() => const TroubleshootPage()),
                icon: const Icon(Icons.help_outline_rounded, size: 16),
                label: Text(t.troubleshootPage.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
            );

            if (tabletSplit) {
              return Padding(
                padding: const EdgeInsets.all(24),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(
                      width: 340,
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            selectionSection,
                            SizedBox(height: gap),
                            const OnlinePanel(),
                            const SizedBox(height: 10),
                            const FastTransferHelp(),
                            SizedBox(height: gap),
                            troubleshootButton,
                          ],
                        ),
                      ),
                    ),
                    const VerticalDivider(width: 32),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          nearbyHeader,
                          Expanded(child: devicesList),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }

            return Padding(
              padding: EdgeInsets.symmetric(horizontal: pad, vertical: short ? 10 : 22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  selectionSection,
                  if (android && !compact) ...[
                    SizedBox(height: gap),
                    SizedBox(
                      height: short || small ? 50 : 58,
                      child: Row(
                        children: [
                          const Expanded(child: OnlinePanel()),
                          SizedBox(width: small ? 8 : 12),
                          const Expanded(child: FastTransferHelp()),
                        ],
                      ),
                    ),
                  ],
                  if (windows) ...[
                    SizedBox(height: gap),
                    SizedBox(
                      height: short || small ? 48 : 62,
                      child: Row(
                        children: [
                          const Expanded(child: OnlinePanel()),
                          SizedBox(width: small ? 8 : 12),
                          Expanded(
                            child: UsbTransferPanel(onConnect: (link) => vm.onTapAddress(context, usbLink: link)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  SizedBox(height: gap),
                  Divider(height: 1, color: colors.outlineVariant.withValues(alpha: .6)),
                  nearbyHeader,
                  Expanded(child: devicesList),
                  troubleshootButton,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// A button that opens a popup menu to select [T].
/// This is used for the scan button and the send mode button.
class _CircularPopupButton<T> extends StatelessWidget {
  final String tooltip;
  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final Widget child;

  const _CircularPopupButton({
    required this.tooltip,
    required this.onSelected,
    required this.itemBuilder,
    required this.child,
    super.key,
  });

  @override
  Widget build(BuildContext context) {
    return TvFocusRing.around(
      shape: const StadiumBorder(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(9999),
        child: Material(
          type: MaterialType.transparency,
          child: DividerTheme(
            data: DividerThemeData(
              color: Theme.of(context).colorScheme.secondaryContainer,
            ),
            child: PopupMenuButton(
              offset: const Offset(0, 40),
              onSelected: onSelected,
              tooltip: tooltip,
              itemBuilder: itemBuilder,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// The scan button that uses [_CircularPopupButton].
class _ScanButton extends StatelessWidget {
  final List<String> ips;

  const _ScanButton({
    required this.ips,
  });

  @override
  Widget build(BuildContext context) {
    final (scanningFavorites, scanningIps) = context.ref.watch(nearbyDevicesProvider.select((s) => (s.runningFavoriteScan, s.runningIps)));
    final animations = context.ref.watch(animationProvider);

    void refreshDevices() {
      if (checkPlatform([TargetPlatform.windows, TargetPlatform.android])) unawaited(context.ref.read(onlineSessionProvider).refresh());
      context.redux(nearbyDevicesProvider).dispatch(ClearFoundDevicesAction());
    }

    final spinning = (scanningFavorites || scanningIps.isNotEmpty) && animations;
    final iconColor = !animations && scanningIps.isNotEmpty ? Theme.of(context).colorScheme.warning : null;

    if (ips.length <= StartSmartScan.maxInterfaces) {
      return Tooltip(
        message: t.sendTab.scan,
        child: RotatingWidget(
          duration: const Duration(seconds: 2),
          spinning: spinning,
          reverse: true,
          child: CustomIconButton(
            onPressed: () async {
              refreshDevices();
              await context.global.dispatchAsync(StartSmartScan());
            },
            child: Icon(Icons.sync, color: iconColor),
          ),
        ),
      );
    }

    return _CircularPopupButton(
      tooltip: t.sendTab.scan,
      onSelected: (ip) async {
        refreshDevices();
        await context.global.dispatchAsync(StartLegacySubnetScan(subnets: [ip]));
      },
      itemBuilder: (_) {
        return [
          ...ips.map(
            (ip) => PopupMenuItem(
              value: ip,
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _RotatingSyncIcon(ip),
                  const SizedBox(width: 10),
                  Text(ip),
                ],
              ),
            ),
          ),
        ];
      },
      child: RotatingWidget(
        duration: const Duration(seconds: 2),
        spinning: spinning,
        reverse: true,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Icon(Icons.sync, color: iconColor),
        ),
      ),
    );
  }
}

/// A separate widget, so it gets the latest data from provider.
class _RotatingSyncIcon extends StatelessWidget {
  final String ip;

  const _RotatingSyncIcon(this.ip);

  @override
  Widget build(BuildContext context) {
    final scanningIps = context.ref.watch(nearbyDevicesProvider.select((s) => s.runningIps));
    return RotatingWidget(
      duration: const Duration(seconds: 2),
      spinning: scanningIps.contains(ip),
      reverse: true,
      child: const Icon(Icons.sync),
    );
  }
}

class _SendModeButton extends StatelessWidget {
  final void Function(SendMode mode) onSelect;

  const _SendModeButton({required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return _CircularPopupButton<int>(
      tooltip: t.sendTab.sendMode,
      onSelected: (mode) async {
        switch (mode) {
          case 0:
            onSelect(SendMode.single);
            break;
          case 1:
            onSelect(SendMode.multiple);
            break;
          case 2:
            onSelect(SendMode.link);
            break;
          case -1:
            await showDialog(context: context, builder: (_) => const SendModeHelpDialog());
            break;
        }
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Consumer(
                builder: (context, ref) {
                  final sendMode = ref.watch(settingsProvider.select((s) => s.sendMode));
                  return Visibility(
                    visible: sendMode == SendMode.single,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: const Icon(Icons.check_circle),
                  );
                },
              ),
              const SizedBox(width: 10),
              Text(t.sendTab.sendModes.single),
            ],
          ),
        ),
        PopupMenuItem(
          value: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Consumer(
                builder: (context, ref) {
                  final sendMode = ref.watch(settingsProvider.select((s) => s.sendMode));
                  return Visibility(
                    visible: sendMode == SendMode.multiple,
                    maintainSize: true,
                    maintainAnimation: true,
                    maintainState: true,
                    child: const Icon(Icons.check_circle),
                  );
                },
              ),
              const SizedBox(width: 10),
              Text(t.sendTab.sendModes.multiple),
            ],
          ),
        ),
        PopupMenuItem(
          value: 2,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Icon(Icons.check_circle),
              ),
              const SizedBox(width: 10),
              Text(t.sendTab.sendModes.link),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: -1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Directionality(
                textDirection: TextDirection.ltr,
                child: Icon(Icons.help),
              ),
              const SizedBox(width: 10),
              Text(t.sendTab.sendModeHelp),
            ],
          ),
        ),
      ],
      child: const Padding(
        padding: EdgeInsets.all(8),
        child: Icon(Icons.tune_rounded),
      ),
    );
  }
}

/// An advanced list tile which shows the progress of the file transfer.
class _MultiSendDeviceListTile extends StatelessWidget {
  final Device device;
  final bool isFavorite;
  final String? nameOverride;
  final SendTabVm vm;

  const _MultiSendDeviceListTile({
    required this.device,
    required this.isFavorite,
    required this.nameOverride,
    required this.vm,
  });

  @override
  Widget build(BuildContext context) {
    final ref = context.ref;
    final session = ref.watch(sendProvider).values.firstWhereOrNull((s) => s.target.fingerprint == device.fingerprint);
    final String? info;
    final double? progress;
    if (session != null) {
      final files = session.files.values.where((f) => f.token != null);
      final transferNotifier = ref.watch(fileTransferProvider);
      final currBytes = files.fold<int>(
        0,
        (prev, curr) => prev + ((transferNotifier.getProgress(sessionId: session.sessionId, fileId: curr.file.id) * curr.file.size).round()),
      );
      final totalBytes = files.fold<int>(0, (prev, curr) => prev + curr.file.size);
      progress = totalBytes == 0 ? 0 : currBytes / totalBytes;
      info = session.hashedFileCount < session.files.length
          ? t.sendPage.calculatingChecksum(curr: session.hashedFileCount, n: session.files.length)
          : session.status.humanString;
    } else {
      progress = null;
      info = null;
    }
    return DeviceListTile(
      device: device,
      info: info,
      progress: progress,
      isFavorite: isFavorite,
      nameOverride: nameOverride,
      onDetailsTap: () async => await context.push(() => DeviceDetailsPage(device: device)),
      onTap: () async => await vm.onTapDeviceMultiSend(context, device),
    );
  }
}

extension on SessionStatus {
  String? get humanString {
    switch (this) {
      case SessionStatus.waiting:
        return t.sendPage.waiting;
      case SessionStatus.recipientBusy:
        return t.sendPage.busy;
      case SessionStatus.declined:
        return t.sendPage.rejected;
      case SessionStatus.tooManyAttempts:
        return t.sendPage.tooManyAttempts;
      case SessionStatus.sending:
        return null;
      case SessionStatus.finished:
        return t.general.finished;
      case SessionStatus.finishedWithErrors:
        return t.progressPage.total.title.finishedError;
      case SessionStatus.canceledBySender:
        return t.progressPage.total.title.canceledSender;
      case SessionStatus.canceledByReceiver:
        return t.progressPage.total.title.canceledReceiver;
    }
  }
}
