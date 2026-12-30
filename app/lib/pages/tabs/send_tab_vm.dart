import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/cross_file.dart';
import 'package:localsend_app/model/persistence/favorite_device.dart';
import 'package:localsend_app/model/send_mode.dart';
import 'package:localsend_app/pages/progress_page.dart';
import 'package:localsend_app/pages/send_page.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/pages/web_share_page.dart';
import 'package:localsend_app/provider/favorites_provider.dart';
import 'package:localsend_app/provider/local_ip_provider.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/provider/network/nearby_devices_provider.dart';
import 'package:localsend_app/provider/network/online_session.dart';
import 'package:localsend_app/provider/network/scan_facade.dart';
import 'package:localsend_app/provider/network/send_provider.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/util/native/usb_link.dart';
import 'package:localsend_app/widget/dialogs/add_file_dialog.dart';
import 'package:localsend_app/widget/dialogs/address_input_dialog.dart';
import 'package:localsend_app/widget/dialogs/favorite_dialog.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:localsend_isolates/model/session_status.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

class SendTabVm {
  final SendMode sendMode;
  final List<CrossFile> selectedFiles;
  final List<String> localIps;
  final List<Device> nearbyDevices;
  final Set<String> wiredPeers;
  final List<FavoriteDevice> favoriteDevices;
  final Future<void> Function(BuildContext context, {UsbLink? usbLink}) onTapAddress;
  final Future<void> Function(BuildContext context) onTapFavorite;
  final Future<void> Function(BuildContext context, SendMode mode) onTapSendMode;
  final Future<void> Function(BuildContext context, Device device, {String? Function()? authorized}) onTapDevice;
  final Future<void> Function(BuildContext context, Device device) onTapDeviceMultiSend;

  const SendTabVm({
    required this.sendMode,
    required this.selectedFiles,
    required this.localIps,
    required this.nearbyDevices,
    this.wiredPeers = const {},
    required this.favoriteDevices,
    required this.onTapAddress,
    required this.onTapFavorite,
    required this.onTapSendMode,
    required this.onTapDevice,
    required this.onTapDeviceMultiSend,
  });
}

final sendTabVmProvider = ViewProvider((ref) {
  final sendMode = ref.watch(settingsProvider.select((s) => s.sendMode));
  final selectedFiles = ref.watch(selectedSendingFilesProvider);
  final localIps = ref.watch(localIpProvider).localIps;
  final links = ref.watch(usbProvider);
  final nearbyDevices = ref.watch(nearbyDevicesProvider).allDevices.values.toList(growable: false);
  final native = ref.watch(aoaProvider).peer;
  final visible = [
    if (native != null && !nearbyDevices.any((d) => d.fingerprint == native.fingerprint)) native,
    ...nearbyDevices,
  ];
  final wiredPeers = {
    if (native != null) native.fingerprint,
    for (final device in nearbyDevices)
      if (wiredTarget(device, links) != null) device.fingerprint,
  };
  final favoriteDevices = ref.watch(favoritesProvider);

  Future<List<CrossFile>> filesForSend(BuildContext context) async {
    if (ref.read(selectedSendingFilesProvider).isEmpty) {
      await AddFileDialog.open(context: context, options: pickerOptions);
    }
    return context.mounted ? ref.read(selectedSendingFilesProvider) : const [];
  }

  Future<Device?> chooseTarget(BuildContext context, UsbLink? link) async {
    if (link != null) {
      // Select a discovered recipient on this adapter. Never auto-send to a
      // device solely because it happens to be the only visible one.
      final peers = [
        for (final device in ref.read(nearbyDevicesProvider).allDevices.values)
          if (wiredTarget(device, [link]) case (final peer, _)) peer,
      ];
      if (peers.isNotEmpty) {
        final choice = await showDialog<Object>(
          context: context,
          builder: (ctx) => SimpleDialog(
            title: Text(t.up.pickUsb),
            children: [
              for (final peer in peers)
                ListTile(
                  leading: const Icon(Icons.usb_rounded),
                  title: Text(peer.alias),
                  subtitle: Text(peer.ip ?? t.general.unknown),
                  onTap: () => Navigator.pop(ctx, peer),
                ),
              ListTile(leading: const Icon(Icons.keyboard_alt_outlined), title: Text(t.usb.manual), onTap: () => Navigator.pop(ctx, true)),
            ],
          ),
        );
        if (choice is Device) return choice;
        if (choice != true || !context.mounted) return null;
      }
    }
    return showDialog<Device>(
      context: context,
      builder: (_) => AddressInputDialog(usbLink: link),
    );
  }

  return SendTabVm(
    sendMode: sendMode,
    selectedFiles: selectedFiles,
    localIps: localIps,
    nearbyDevices: visible,
    wiredPeers: wiredPeers,
    favoriteDevices: favoriteDevices,
    onTapAddress: (context, {usbLink}) async {
      final files = await filesForSend(context);
      if (files.isEmpty || !context.mounted) return;
      final device = await chooseTarget(context, usbLink);
      if (device != null && context.mounted) {
        await ref
            .notifier(sendProvider)
            .startSession(
              target: device,
              usbLink: usbLink,
              files: files,
              background: false,
            );
      }
    },
    onTapFavorite: (context) async {
      final device = await showDialog<Device?>(
        context: context,
        builder: (_) => const FavoritesDialog(),
      );
      if (device != null && context.mounted) {
        final files = await filesForSend(context);
        if (files.isEmpty) {
          return;
        }

        await ref
            .notifier(sendProvider)
            .startSession(
              target: device,
              files: files,
              background: false,
            );
      }
    },
    onTapSendMode: (context, mode) async {
      if (mode == SendMode.link) {
        final files = await filesForSend(context);
        if (files.isEmpty || !context.mounted) {
          return;
        }
        await context.push(() => WebSharePage(files: files));
        return;
      }

      await ref.notifier(settingsProvider).setSendMode(mode);
      if (mode != SendMode.multiple) {
        ref.notifier(sendProvider).clearAllSessions();
      }
    },
    onTapDevice: (context, device, {authorized}) async {
      final files = await filesForSend(context);
      if (files.isEmpty || !context.mounted) return;
      // The account, process or listening port may change while picking files.
      if (authorized?.call() case final message?) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
        return;
      }

      await ref
          .notifier(sendProvider)
          .startSession(
            target: device,
            files: files,
            background: false,
            onlineRoute: authorized == null ? null : ref.read(onlineSessionProvider).bindPeer(device.fingerprint),
          );
    },
    onTapDeviceMultiSend: (context, device) async {
      final session = ref.read(sendProvider).values.firstWhereOrNull((s) => s.target.fingerprint == device.fingerprint);
      if (session != null) {
        if (session.status == SessionStatus.waiting) {
          ref.notifier(sendProvider).setBackground(session.sessionId, false);
          await context.push(
            () => SendPage(showAppBar: true, closeSessionOnClose: false, sessionId: session.sessionId),
            transition: RouterinoTransition.fade(),
          );
          // Only restore background mode if the user actually backed out.
          // When the receiver accepts, the provider replaces this page with the ProgressPage,
          // which also resolves this future; the ProgressPage then owns the background flag.
          if (ref.read(sendProvider)[session.sessionId]?.status == SessionStatus.waiting) {
            ref.notifier(sendProvider).setBackground(session.sessionId, true);
          }
          return;
        } else if (session.status == SessionStatus.sending || session.status == SessionStatus.finishedWithErrors) {
          ref.notifier(sendProvider).setBackground(session.sessionId, false);
          await context.push(() => ProgressPage(showAppBar: true, closeSessionOnClose: false, sessionId: session.sessionId));
          ref.notifier(sendProvider).setBackground(session.sessionId, true);
          return;
        }
      }

      final files = await filesForSend(context);
      if (files.isEmpty || !context.mounted) return;

      if (session != null) {
        // close old session
        ref.notifier(sendProvider).closeSession(session.sessionId);
      }

      await ref
          .notifier(sendProvider)
          .startSession(
            target: device,
            files: files,
            background: true,
          );
    },
  );
});

class SendTabInitAction extends AsyncGlobalAction {
  final BuildContext context;

  SendTabInitAction(this.context);

  @override
  Future<void> reduce() async {
    final devices = ref.read(nearbyDevicesProvider).devices;
    if (devices.isEmpty) {
      await dispatchAsync(StartSmartScan());
    }
  }
}
