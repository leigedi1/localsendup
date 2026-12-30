import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/brand.dart';
import 'package:localsend_app/config/init.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/pages/tabs/settings_tab.dart';
import 'package:localsend_app/provider/network/aoa_provider.dart';
import 'package:localsend_app/provider/network/usb_provider.dart';
import 'package:localsend_app/provider/selection/selected_sending_files_provider.dart';
import 'package:localsend_app/provider/tv_provider.dart';
import 'package:localsend_app/util/native/cross_file_converters.dart';
import 'package:localsend_app/widget/online_panel.dart';
import 'package:localsend_app/widget/responsive_builder.dart';
import 'package:localsend_app/widget/tv_focus_ring.dart';
import 'package:localsend_app/widget/tv_side_menu_focus.dart';
import 'package:refena_flutter/refena_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum HomeTab {
  receive(Icons.wifi),
  send(Icons.send),
  settings(Icons.settings)
  ;

  const HomeTab(this.icon);

  final IconData icon;

  String get label {
    switch (this) {
      case HomeTab.receive:
        return t.receiveTab.title;
      case HomeTab.send:
        return t.sendTab.title;
      case HomeTab.settings:
        return t.settingsTab.title;
    }
  }
}

class HomePage extends StatefulWidget {
  final HomeTab initialTab;

  /// It is important for the initializing step
  /// because the first init clears the cache
  final bool appStart;

  const HomePage({
    required this.initialTab,
    required this.appStart,
    super.key,
  });

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with Refena {
  UsbMonitor? _monitor;
  AoaMonitor? _accessory;

  @override
  void dispose() {
    _monitor?.dispose();
    _accessory?.dispose();
    super.dispose();
  }

  bool? _collapsed;

  Future<void> _toggleRail(bool expanded) async {
    setState(() => _collapsed = expanded);
    await (await SharedPreferences.getInstance()).setBool('up_collapsed', expanded);
  }

  bool _dragAndDropIndicator = false;

  @override
  void initState() {
    super.initState();

    ensureRef((ref) async {
      ref.redux(homePageControllerProvider).dispatch(ChangeTabAction(widget.initialTab));
      await postInit(context, ref, widget.appStart);
      if (mounted && (Platform.isWindows || Platform.isAndroid)) {
        final accessory = ref.read(aoaMonitorProvider);
        accessory.start();
        _accessory = accessory;
      }
      if (mounted && Platform.isAndroid) {
        final monitor = ref.read(usbMonitorProvider);
        monitor.start();
        _monitor = monitor;
      }
      if (mounted && Platform.isWindows) {
        final prefs = await SharedPreferences.getInstance();
        if (!mounted) return;
        setState(() => _collapsed ??= prefs.getBool('up_collapsed'));
        final monitor = ref.read(usbMonitorProvider);
        monitor.start();
        _monitor = monitor;
        await restoreOnline(ref, prefs);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    Translations.of(context); // rebuild on locale change
    final vm = context.watch(homePageControllerProvider);

    return DropTarget(
      enable: ModalRoute.isCurrentOf(context) ?? true,
      onDragEntered: (_) {
        setState(() {
          _dragAndDropIndicator = true;
        });
      },
      onDragExited: (_) {
        setState(() {
          _dragAndDropIndicator = false;
        });
      },
      onDragDone: (event) async {
        // the drop may contain a mix of files and directories
        final droppedDirectories = event.files.where((file) => Directory(file.path).existsSync()).toList();
        final droppedFiles = event.files.where((file) => !Directory(file.path).existsSync()).toList();

        for (final directory in droppedDirectories) {
          await ref.redux(selectedSendingFilesProvider).dispatchAsync(AddDirectoryAction(directory.path));
        }

        if (droppedFiles.isNotEmpty) {
          await ref
              .redux(selectedSendingFilesProvider)
              .dispatchAsync(
                AddFilesAction(
                  files: droppedFiles,
                  converter: CrossFileConverters.convertXFile,
                ),
              );
        }
        vm.changeTab(HomeTab.send);
      },
      child: ResponsiveBuilder(
        builder: (sizingInformation) {
          final windows = Theme.of(context).platform == TargetPlatform.windows;
          final width = MediaQuery.sizeOf(context).width;
          final mobile = !windows && sizingInformation.isMobile;
          final expanded = windows ? !(_collapsed ?? width < 700) && width >= 480 : sizingInformation.isDesktop;
          return Scaffold(
            body: TvSideMenuFocus(
              selectedIndex: vm.currentTab.index,
              menu: mobile
                  ? null
                  : NavigationRail(
                      selectedIndex: windows && vm.currentTab == HomeTab.settings ? null : vm.currentTab.index,
                      onDestinationSelected: (index) => vm.changeTab(HomeTab.values[index]),
                      extended: expanded,
                      minWidth: 64,
                      minExtendedWidth: 158,
                      scrollable: true,
                      groupAlignment: -1,
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
                      leading: windows
                          ? RailBrand(expanded: expanded, onTap: width < 480 ? null : () => _toggleRail(expanded))
                          : const SizedBox(height: 16),
                      trailingAtBottom: true,
                      trailing: windows
                          ? Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: Tooltip(
                                message: HomeTab.settings.label,
                                child: Material(
                                  color: vm.currentTab == HomeTab.settings ? Theme.of(context).colorScheme.secondaryContainer : Colors.transparent,
                                  borderRadius: BorderRadius.circular(24),
                                  clipBehavior: Clip.antiAlias,
                                  child: InkWell(
                                    onTap: () => vm.changeTab(HomeTab.settings),
                                    child: SizedBox(
                                      height: 48,
                                      width: expanded ? 134 : 48,
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          const Icon(Icons.settings_outlined),
                                          if (expanded) ...[const SizedBox(width: 12), Text(HomeTab.settings.label)],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : null,
                      destinations: HomeTab.values.where((tab) => !windows || tab != HomeTab.settings).map((tab) {
                        return NavigationRailDestination(
                          // The initial tab, not the current one: the tab is only set after the first frame.
                          icon: _RailIcon(icon: tab.icon, autofocus: tab == widget.initialTab),
                          label: Text(tab.label),
                        );
                      }).toList(),
                    ),
              page: SafeArea(
                left: mobile,
                child: Stack(
                  children: [
                    PageView(
                      controller: vm.controller,
                      physics: const NeverScrollableScrollPhysics(),
                      children: const [
                        ReceiveTab(),
                        SendTab(),
                        SettingsTab(),
                      ],
                    ),
                    if (_dragAndDropIndicator)
                      Container(
                        width: double.infinity,
                        decoration: BoxDecoration(
                          color: Theme.of(context).scaffoldBackgroundColor,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(Icons.file_download, size: 128),
                            const SizedBox(height: 30),
                            Text(t.sendTab.placeItems, style: Theme.of(context).textTheme.titleLarge),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            bottomNavigationBar: mobile
                ? NavigationBar(
                    selectedIndex: vm.currentTab.index,
                    onDestinationSelected: (index) => vm.changeTab(HomeTab.values[index]),
                    destinations: HomeTab.values.map((tab) {
                      return NavigationDestination(icon: Icon(tab.icon), label: tab.label);
                    }).toList(),
                  )
                : null,
          );
        },
      ),
    );
  }
}

/// [NavigationRail] has no focus style, so on TV the icon draws the ring around the indicator it is centered in.
class _RailIcon extends StatefulWidget {
  final IconData icon;

  /// On TV, focuses this item when the page opens with nothing focused, so that the first key press starts from the menu.
  /// Otherwise the first Down goes to the topmost control, such as the History button of the Receive tab.
  final bool autofocus;

  const _RailIcon({required this.icon, required this.autofocus});

  @override
  State<_RailIcon> createState() => _RailIconState();
}

class _RailIconState extends State<_RailIcon> {
  bool _didAutofocus = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.autofocus && !_didAutofocus && context.ref.read(tvProvider)) {
      _didAutofocus = true;
      // The destination's ink well owns the focus node; like Focus.autofocus, this only applies if nothing else has focus.
      FocusScope.of(context).autofocus(Focus.of(context));
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      // The size of the Material 3 rail indicator, which is laid out the same size around the icon anyway.
      width: 56,
      height: 32,
      child: TvFocusRing(
        shape: const StadiumBorder(),
        child: Center(child: Icon(widget.icon)),
      ),
    );
  }
}

class RailBrand extends StatelessWidget {
  final bool expanded;
  final VoidCallback? onTap;
  const RailBrand({required this.expanded, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 22),
      child: Tooltip(
        message: expanded ? t.up.collapse : t.up.expand,
        child: Material(
          color: colors.onSurface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 42,
              width: expanded ? 134 : 44,
              child: Center(
                child: Text(
                  expanded ? appDisplayName : 'up',
                  style: TextStyle(fontSize: expanded ? 18 : 22, fontWeight: FontWeight.w800, letterSpacing: -.7, color: colors.surface),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
