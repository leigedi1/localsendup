import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/theme.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/model/persistence/color_mode.dart';
import 'package:localsend_app/pages/about/about_page.dart';
import 'package:localsend_app/pages/settings/network_interfaces_page.dart';
import 'package:localsend_app/pages/tabs/settings_tab_controller.dart';
import 'package:localsend_app/provider/network/online_session.dart';
import 'package:localsend_app/provider/network/server/server_provider.dart';
import 'package:localsend_app/provider/persistence_provider.dart';
import 'package:localsend_app/provider/settings_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/util/device_type_ext.dart';
import 'package:localsend_app/util/i18n.dart';
import 'package:localsend_app/util/native/macos_channel.dart';
import 'package:localsend_app/util/native/pick_directory_path.dart';
import 'package:localsend_app/util/native/platform_check.dart';
import 'package:localsend_app/widget/android_online_dialog.dart';
import 'package:localsend_app/widget/custom_dropdown_button.dart';
import 'package:localsend_app/widget/dialogs/custom_color_dialog.dart';
import 'package:localsend_app/widget/dialogs/encryption_disabled_notice.dart';
import 'package:localsend_app/widget/dialogs/pin_dialog.dart';
import 'package:localsend_app/widget/dialogs/quick_save_from_favorites_notice.dart';
import 'package:localsend_app/widget/dialogs/quick_save_notice.dart';
import 'package:localsend_app/widget/dialogs/text_field_tv.dart';
import 'package:localsend_app/widget/responsive_list_view.dart';
import 'package:localsend_app/widget/tv_focus_ring.dart';
import 'package:localsend_isolates/constants.dart';
import 'package:localsend_isolates/model/device.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:routerino/routerino.dart';

enum _Category {
  appearance(Icons.palette_outlined),
  desktop(Icons.desktop_windows_outlined),
  receive(Icons.south_west_rounded),
  send(Icons.north_east_rounded),
  network(Icons.lan_outlined),
  advanced(Icons.tune_rounded),
  about(Icons.info_outline_rounded)
  ;

  final IconData icon;
  const _Category(this.icon);
  String get title => switch (this) {
    appearance => t.settingsTab.general.title,
    desktop => t.up.desktop,
    receive => t.settingsTab.receive.title,
    send => t.settingsTab.send.title,
    network => t.settingsTab.network.title,
    advanced => t.up.moreNetwork,
    about => t.aboutPage.title,
  };
}

class SettingsTab extends StatefulWidget {
  const SettingsTab();
  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  _Category _selected = _Category.appearance;

  Widget _accountCard(BuildContext context) {
    final service = context.ref.read(onlineSessionProvider);
    final colors = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: service,
      builder: (ctx, _) => Material(
        color: colors.surfaceContainerLow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: colors.outlineVariant.withValues(alpha: .5)),
        ),
        child: InkWell(
          onTap: () => showAndroidAccountDialog(ctx, service),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: (service.enabled ? colors.primary : colors.outline).withValues(alpha: .12),
                  child: Icon(
                    Icons.account_circle_outlined,
                    color: service.enabled ? colors.primary : colors.onSurfaceVariant,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(service.user ?? t.up.login, style: Theme.of(ctx).textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      Text(
                        service.enabled
                            ? (service.peers.isEmpty ? t.up.waiting : '已发现 ${service.peers.length} 台设备')
                            : service.user != null
                            ? 'Airhandup · 点击开启在线传输'
                            : 'Airhandup 账户',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 19, color: colors.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final android = theme.platform == TargetPlatform.android;
    final categories = [
      for (final section in _Category.values)
        if (section != _Category.desktop || checkPlatformIsDesktop()) section,
    ];
    return LayoutBuilder(
      builder: (context, box) {
        if (android && box.maxWidth >= 820) {
          final current = categories.contains(_selected) ? _selected : _Category.appearance;
          return Row(
            children: [
              SizedBox(
                width: 280,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(t.settingsTab.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 16),
                    _accountCard(context),
                    const SizedBox(height: 14),
                    for (final section in categories)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          selected: section == current,
                          selectedTileColor: colors.secondaryContainer,
                          leading: Icon(section.icon, size: 20),
                          title: Text(section.title, style: theme.textTheme.titleSmall),
                          onTap: () => setState(() => _selected = section),
                        ),
                      ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: current == _Category.about ? const AboutPage(embedded: true) : _CategoryPage(current, embedded: true),
              ),
            ],
          );
        }

        return ResponsiveListView(
          maxWidth: 720,
          padding: const EdgeInsets.all(16),
          children: [
            Text(t.settingsTab.title, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 16),
            if (android) ...[
              _accountCard(context),
              const SizedBox(height: 14),
            ],
            LayoutBuilder(
              builder: (context, inner) {
                final double width = inner.maxWidth >= 460 ? (inner.maxWidth - 12) / 2 : inner.maxWidth;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    for (final section in categories)
                      SizedBox(
                        width: width,
                        child: Material(
                          color: colors.surfaceContainerLow,
                          clipBehavior: Clip.antiAlias,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(color: colors.outlineVariant.withValues(alpha: .5)),
                          ),
                          child: InkWell(
                            onTap: () => context.push(() => section == _Category.about ? const AboutPage() : _CategoryPage(section)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 18,
                                    backgroundColor: colors.primary.withValues(alpha: .08),
                                    child: Icon(section.icon, color: colors.primary, size: 20),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(child: Text(section.title, style: theme.textTheme.titleSmall)),
                                  Icon(Icons.chevron_right_rounded, size: 19, color: colors.onSurfaceVariant),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        );
      },
    );
  }
}

class _CategoryPage extends StatelessWidget {
  final _Category section;
  final bool embedded;
  const _CategoryPage(this.section, {this.embedded = false});
  @override
  Widget build(BuildContext context) {
    Translations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(section.title), automaticallyImplyLeading: !embedded),
      body: ViewModelBuilder(
        provider: (ref) => settingsTabControllerProvider,
        builder: (context, vm) {
          final ref = context.ref;
          return ResponsiveListView(
            padding: const EdgeInsets.all(18),
            children: switch (section) {
              _Category.appearance => [
                _SettingsEntry(
                  label: t.settingsTab.general.brightness,
                  child: CustomDropdownButton<ThemeMode>(
                    value: vm.settings.theme,
                    items: vm.themeModes.map((theme) {
                      return DropdownMenuItem(
                        value: theme,
                        alignment: Alignment.center,
                        child: Text(theme.humanName),
                      );
                    }).toList(),
                    onChanged: (theme) => vm.onChangeTheme(context, theme),
                  ),
                ),
                _SettingsEntry(
                  label: t.settingsTab.general.color,
                  child: CustomDropdownButton<ColorMode>(
                    value: vm.settings.colorMode,
                    items: vm.colorModes.map((colorMode) {
                      return DropdownMenuItem(
                        value: colorMode,
                        alignment: Alignment.center,
                        child: Text(colorMode.humanName, overflow: TextOverflow.ellipsis),
                      );
                    }).toList(),
                    onChanged: (colorMode) => vm.onChangeColorMode(context, colorMode),
                  ),
                ),
                const _FontColorEntry(),
                _ButtonEntry(
                  label: t.settingsTab.general.language,
                  buttonLabel: vm.settings.locale?.getLocaleName() ?? t.settingsTab.general.languageOptions.system,
                  onTap: () => vm.onTapLanguage(context),
                ),
                _BooleanEntry(
                  label: t.settingsTab.general.animations,
                  value: vm.settings.enableAnimations,
                  onChanged: (b) async {
                    await ref.notifier(settingsProvider).setEnableAnimations(b);
                  },
                ),
              ],
              _Category.desktop => [
                _BooleanEntry(
                  label: t.settingsTab.general.alwaysOnTop,
                  value: checkPlatformIsNotWaylandDesktop() && vm.settings.alwaysOnTop,
                  description: checkPlatformIsNotWaylandDesktop() ? null : t.settingsTab.general.alwaysOnTopUnavailable,
                  onChanged: checkPlatformIsNotWaylandDesktop()
                      ? (b) async {
                          await ref.notifier(settingsProvider).setAlwaysOnTop(b);
                        }
                      : null,
                ),

                /// Wayland does window position handling, so there's no need for it. See [https://github.com/localsend/localsend/issues/544]
                if (checkPlatformIsNotWaylandDesktop())
                  _BooleanEntry(
                    label: defaultTargetPlatform == TargetPlatform.windows
                        ? t.settingsTab.general.saveWindowPlacementWindows
                        : t.settingsTab.general.saveWindowPlacement,
                    value: vm.settings.saveWindowPlacement,
                    onChanged: (b) async {
                      await ref.notifier(settingsProvider).setSaveWindowPlacement(b);
                    },
                  ),
                if (checkPlatformHasTray()) ...[
                  _BooleanEntry(
                    label: t.settingsTab.general.minimizeToTray,
                    value: vm.settings.minimizeToTray,
                    onChanged: (b) async {
                      await ref.notifier(settingsProvider).setMinimizeToTray(b);
                    },
                  ),
                ],
                if (checkPlatformIsDesktop()) ...[
                  _BooleanEntry(
                    label: t.settingsTab.general.launchAtStartup,
                    value: vm.autoStart,
                    onChanged: (_) => vm.onToggleAutoStart(context),
                  ),
                  Visibility(
                    visible: vm.autoStart,
                    maintainAnimation: true,
                    maintainState: true,
                    child: AnimatedOpacity(
                      opacity: vm.autoStart ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 500),
                      child: _BooleanEntry(
                        label: t.settingsTab.general.launchMinimized,
                        value: vm.autoStartLaunchHidden,
                        onChanged: (_) => vm.onToggleAutoStartLaunchHidden(context),
                      ),
                    ),
                  ),
                ],
                if (checkPlatform([TargetPlatform.windows])) ...[
                  _BooleanEntry(
                    label: t.settingsTab.general.showInContextMenu,
                    value: vm.showInContextMenu,
                    onChanged: (_) => vm.onToggleShowInContextMenu(context),
                  ),
                ],
                if (checkPlatform([TargetPlatform.linux])) ...[
                  _BooleanEntry(
                    label: t.settingsTab.general.softwareRendering,
                    description: t.settingsTab.general.softwareRenderingDescription,
                    value: vm.softwareRendering,
                    onChanged: (_) => vm.onToggleSoftwareRendering(context),
                  ),
                ],
              ],
              _Category.receive => [
                _BooleanEntry(
                  label: t.settingsTab.receive.quickSave,
                  value: vm.settings.quickSave,
                  onChanged: (b) async {
                    final old = vm.settings.quickSave;
                    await ref.notifier(settingsProvider).setQuickSave(b);
                    if (b) {
                      await ref.notifier(settingsProvider).setQuickSaveFromFavorites(false);
                    }
                    if (!old && b && context.mounted) {
                      await QuickSaveNotice.open(context);
                    }
                  },
                ),
                _BooleanEntry(
                  label: t.settingsTab.receive.quickSaveFromFavorites,
                  value: vm.settings.quickSaveFromFavorites,
                  onChanged: (b) async {
                    final old = vm.settings.quickSaveFromFavorites;
                    await ref.notifier(settingsProvider).setQuickSaveFromFavorites(b);
                    if (b) {
                      await ref.notifier(settingsProvider).setQuickSave(false);
                    }
                    if (!old && b && context.mounted) {
                      await QuickSaveFromFavoritesNotice.open(context);
                    }
                  },
                ),
                _BooleanEntry(
                  label: t.settingsTab.receive.requirePin,
                  value: vm.settings.receivePin != null,
                  onChanged: (b) async {
                    final currentPIN = vm.settings.receivePin;
                    if (currentPIN != null) {
                      await ref.notifier(settingsProvider).setReceivePin(null);
                    } else {
                      final String? newPin = await showDialog<String>(
                        context: context,
                        builder: (_) => const PinDialog(
                          obscureText: false,
                          generateRandom: false,
                        ),
                      );

                      if (newPin != null && newPin.isNotEmpty) {
                        await ref.notifier(settingsProvider).setReceivePin(newPin);
                      }
                    }

                    // The pin is enforced by the Rust server, so it needs a restart.
                    if (ref.read(serverProvider) != null) {
                      await ref.notifier(serverProvider).restartServerFromSettings();
                    }
                  },
                ),
                if (checkPlatformWithFileSystem())
                  _SettingsEntry(
                    label: t.settingsTab.receive.destination,
                    child: TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: Theme.of(context).inputDecorationTheme.fillColor,
                        shape: RoundedRectangleBorder(borderRadius: Theme.of(context).inputDecorationTheme.borderRadius),
                        foregroundColor: Theme.of(context).colorScheme.onSurface,
                      ),
                      onPressed: () async {
                        if (vm.settings.destination != null) {
                          await ref.notifier(settingsProvider).setDestination(null);
                          if (defaultTargetPlatform == TargetPlatform.macOS) {
                            await removeExistingDestinationAccess();
                          }
                          return;
                        }

                        final directory = await pickDirectoryPath();
                        if (directory != null) {
                          if (defaultTargetPlatform == TargetPlatform.macOS) {
                            await persistDestinationFolderAccess(directory);
                          }
                          await ref.notifier(settingsProvider).setDestination(directory);
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Text(vm.settings.destination ?? t.settingsTab.receive.downloads, style: Theme.of(context).textTheme.titleMedium),
                      ),
                    ),
                  ),
                if (checkPlatformWithGallery())
                  _BooleanEntry(
                    label: t.settingsTab.receive.saveToGallery,
                    value: vm.settings.saveToGallery,
                    onChanged: (b) async {
                      await ref.notifier(settingsProvider).setSaveToGallery(b);
                    },
                  ),
                _BooleanEntry(
                  label: t.settingsTab.receive.autoFinish,
                  value: vm.settings.autoFinish,
                  onChanged: (b) async {
                    await ref.notifier(settingsProvider).setAutoFinish(b);
                  },
                ),
                _BooleanEntry(
                  label: t.settingsTab.receive.saveToHistory,
                  value: vm.settings.saveToHistory,
                  onChanged: (b) async {
                    await ref.notifier(settingsProvider).setSaveToHistory(b);
                  },
                ),

                _BooleanEntry(
                  label: t.settingsTab.receive.verifyChecksums,
                  value: vm.settings.verifyChecksums,
                  onChanged: (b) async {
                    await ref.notifier(settingsProvider).setVerifyChecksums(b);

                    // The checksums are verified by the Rust server, so it needs a restart.
                    if (ref.read(serverProvider) != null) {
                      await ref.notifier(serverProvider).restartServerFromSettings();
                    }
                  },
                ),
              ],
              _Category.send => [
                _BooleanEntry(
                  label: t.settingsTab.send.shareViaLinkAutoAccept,
                  value: vm.settings.shareViaLinkAutoAccept,
                  onChanged: (b) async {
                    await ref.notifier(settingsProvider).setShareViaLinkAutoAccept(b);
                  },
                ),
                _BooleanEntry(
                  label: t.settingsTab.send.createChecksums,
                  value: vm.settings.createChecksums,
                  onChanged: (b) async {
                    await ref.notifier(settingsProvider).setCreateChecksums(b);
                  },
                ),
              ],
              _Category.network => [
                AnimatedCrossFade(
                  crossFadeState:
                      vm.serverState != null &&
                          (vm.serverState!.alias != vm.settings.alias ||
                              vm.serverState!.port != vm.settings.port ||
                              vm.serverState!.https != vm.settings.https)
                      ? CrossFadeState.showSecond
                      : CrossFadeState.showFirst,
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topLeft,
                  firstChild: Container(),
                  secondChild: Padding(
                    padding: const EdgeInsets.only(bottom: 15),
                    child: Text(t.settingsTab.network.needRestart, style: TextStyle(color: Theme.of(context).colorScheme.warning)),
                  ),
                ),
                _SettingsEntry(
                  label: '${t.settingsTab.network.server}${vm.serverState == null ? ' (${t.general.offline})' : ''}',
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).inputDecorationTheme.fillColor,
                      borderRadius: Theme.of(context).inputDecorationTheme.borderRadius,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        if (vm.serverState == null)
                          Tooltip(
                            message: t.general.start,
                            child: TextButton(
                              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface, iconSize: 24),
                              onPressed: () => vm.onTapStartServer(context),
                              child: const Icon(Icons.play_arrow),
                            ),
                          )
                        else
                          Tooltip(
                            message: t.general.restart,
                            child: TextButton(
                              style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface, iconSize: 24),
                              onPressed: () => vm.onTapRestartServer(context),
                              child: const Icon(Icons.refresh),
                            ),
                          ),
                        Tooltip(
                          message: t.general.stop,
                          child: TextButton(
                            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.onSurface, iconSize: 24),
                            onPressed: vm.serverState == null ? null : vm.onTapStopServer,
                            child: const Icon(Icons.stop),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                _SettingsEntry(
                  label: t.settingsTab.network.deviceType,
                  child: CustomDropdownButton<DeviceType>(
                    value: vm.deviceInfo.deviceType,
                    items: DeviceType.values.map((type) {
                      return DropdownMenuItem(
                        value: type,
                        alignment: Alignment.center,
                        child: Icon(type.icon),
                      );
                    }).toList(),
                    onChanged: (type) async {
                      await ref.notifier(settingsProvider).setDeviceType(type);
                    },
                  ),
                ),

                _SettingsEntry(
                  label: t.settingsTab.network.deviceModel,
                  child: TextFieldTv(
                    name: t.settingsTab.network.deviceModel,
                    controller: vm.deviceModelController,
                    onChanged: (s) async {
                      await ref.notifier(settingsProvider).setDeviceModel(s);
                    },
                  ),
                ),
                _SettingsEntry(
                  label: t.settingsTab.network.port,
                  child: TextFieldTv(
                    name: t.settingsTab.network.port,
                    controller: vm.portController,
                    onChanged: (s) async {
                      final port = int.tryParse(s);
                      if (port != null) {
                        await ref.notifier(settingsProvider).setPort(port);
                      }
                    },
                  ),
                ),

                _BooleanEntry(
                  label: t.settingsTab.network.encryption,
                  value: vm.settings.https,
                  onChanged: (b) async {
                    final old = vm.settings.https;
                    await ref.notifier(settingsProvider).setHttps(b);
                    if (old && !b && context.mounted) {
                      await EncryptionDisabledNotice.open(context);
                    }
                  },
                ),

                AnimatedCrossFade(
                  crossFadeState: vm.settings.port != defaultPort ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topLeft,
                  firstChild: Container(),
                  secondChild: Padding(
                    padding: const EdgeInsets.only(bottom: 15),
                    child: Text(
                      t.settingsTab.network.portWarning(defaultPort: defaultPort),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
              ],
              _Category.advanced => [
                _ButtonEntry(
                  label: t.settingsTab.network.network,
                  buttonLabel: switch (vm.settings.networkWhitelist != null || vm.settings.networkBlacklist != null) {
                    true => t.settingsTab.network.networkOptions.filtered,
                    false => t.settingsTab.network.networkOptions.all,
                  },
                  onTap: () async {
                    await context.push(() => const NetworkInterfacesPage());
                  },
                ),

                _SettingsEntry(
                  label: t.settingsTab.network.discoveryTimeout,
                  child: TextFieldTv(
                    name: t.settingsTab.network.discoveryTimeout,
                    controller: vm.timeoutController,
                    onChanged: (s) async {
                      final timeout = int.tryParse(s);
                      if (timeout != null) {
                        await ref.notifier(settingsProvider).setDiscoveryTimeout(timeout);
                      }
                    },
                  ),
                ),

                _SettingsEntry(
                  label: t.settingsTab.network.multicastGroup,
                  child: TextFieldTv(
                    name: t.settingsTab.network.multicastGroup,
                    controller: vm.multicastController,
                    onChanged: (s) async {
                      await ref.notifier(settingsProvider).setMulticastGroup(s);
                    },
                  ),
                ),
                AnimatedCrossFade(
                  crossFadeState: vm.settings.multicastGroup != defaultMulticastGroup ? CrossFadeState.showSecond : CrossFadeState.showFirst,
                  duration: const Duration(milliseconds: 200),
                  alignment: Alignment.topLeft,
                  firstChild: Container(),
                  secondChild: Padding(
                    padding: const EdgeInsets.only(bottom: 15),
                    child: Text(
                      t.settingsTab.network.multicastGroupWarning(defaultMulticast: defaultMulticastGroup),
                      style: const TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
              ],
              _Category.about => const [],
            },
          );
        },
      ),
    );
  }
}

class _SettingsEntry extends StatelessWidget {
  final String label;
  final Widget child;
  final String? description;

  const _SettingsEntry({required this.label, required this.child, this.description});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 15),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label),
                if (description != null)
                  Text(
                    description!,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 150,
            child: child,
          ),
        ],
      ),
    );
  }
}

/// A specialized version of [_SettingsEntry].
class _BooleanEntry extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? description;

  const _BooleanEntry({
    required this.label,
    required this.value,
    required this.onChanged,
    this.description,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final borderRadius = theme.inputDecorationTheme.borderRadius;
    final toggle = Switch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: theme.colorScheme.primary,
      activeThumbColor: theme.colorScheme.onPrimary,
      inactiveThumbColor: theme.colorScheme.outline,
      inactiveTrackColor: theme.colorScheme.surface,
    );

    if (!context.watch(tvProvider)) {
      return _SettingsEntry(
        label: label,
        description: description,
        child: Stack(
          children: [
            Container(
              width: double.infinity,
              height: 50,
              decoration: BoxDecoration(
                color: theme.inputDecorationTheme.fillColor,
                borderRadius: borderRadius,
              ),
            ),
            Positioned.fill(
              child: Center(child: toggle),
            ),
          ],
        ),
      );
    }

    // On TV the whole box takes focus and OK toggles it, not the narrow switch:
    // directional focus measures from the focused control, and from the switch, buttons beside the box
    // (such as the Server row's Stop) counted as being to its right or closer than the side menu.
    return _SettingsEntry(
      label: label,
      description: description,
      child: InkWell(
        onTap: onChanged == null ? null : () => onChanged!(!value),
        borderRadius: borderRadius,
        child: TvFocusRing(
          shape: RoundedRectangleBorder(borderRadius: borderRadius),
          child: Ink(
            height: 50,
            decoration: BoxDecoration(
              color: theme.inputDecorationTheme.fillColor,
              borderRadius: borderRadius,
            ),
            child: Center(child: ExcludeFocus(child: toggle)),
          ),
        ),
      ),
    );
  }
}

/// A specialized version of [_SettingsEntry].
class _ButtonEntry extends StatelessWidget {
  final String label;
  final String buttonLabel;
  final void Function() onTap;

  const _ButtonEntry({
    required this.label,
    required this.buttonLabel,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return _SettingsEntry(
      label: label,
      child: TextButton(
        style: TextButton.styleFrom(
          backgroundColor: Theme.of(context).inputDecorationTheme.fillColor,
          shape: RoundedRectangleBorder(borderRadius: Theme.of(context).inputDecorationTheme.borderRadius),
          foregroundColor: Theme.of(context).colorScheme.onSurface,
        ),
        onPressed: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Text(
            buttonLabel,
            style: Theme.of(context).textTheme.titleMedium,
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}

extension on ThemeMode {
  String get humanName {
    switch (this) {
      case ThemeMode.system:
        return t.settingsTab.general.brightnessOptions.system;
      case ThemeMode.light:
        return t.settingsTab.general.brightnessOptions.light;
      case ThemeMode.dark:
        return t.settingsTab.general.brightnessOptions.dark;
    }
  }
}

extension on ColorMode {
  String get humanName {
    return switch (this) {
      ColorMode.system => t.settingsTab.general.colorOptions.system,
      ColorMode.localsend => t.appName,
      ColorMode.oled => t.settingsTab.general.colorOptions.oled,
      ColorMode.yaru => 'Yaru',
      ColorMode.custom => t.settingsTab.general.colorOptions.custom,
    };
  }
}

class _FontColorEntry extends StatelessWidget {
  const _FontColorEntry();
  @override
  Widget build(BuildContext context) {
    final ref = context.ref;
    final color = context.watch(fontColorProvider);
    final swatch = color ?? Theme.of(context).colorScheme.onSurface;
    Future<void> save(Color? next) async {
      await ref.read(persistenceProvider).setFontColor(next);
      ref.notifier(fontColorProvider).setState((_) => next);
    }

    return _SettingsEntry(
      label: t.up.fontColor,
      child: Row(
        children: [
          Expanded(
            child: TextButton.icon(
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 48),
                backgroundColor: Theme.of(context).colorScheme.surfaceContainerHigh,
              ),
              onPressed: () async {
                final chosen = await showDialog<Color>(
                  context: context,
                  builder: (_) => CustomColorDialog(initialColor: swatch),
                );
                if (chosen != null) await save(chosen);
              },
              icon: Container(
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: swatch,
                  border: Border.all(color: Theme.of(context).colorScheme.outline),
                ),
              ),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(color == null ? t.up.resetFont : '#${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}'),
              ),
            ),
          ),
          if (color != null) IconButton(tooltip: t.up.resetFont, onPressed: () => save(null), icon: const Icon(Icons.restart_alt_rounded)),
        ],
      ),
    );
  }
}
