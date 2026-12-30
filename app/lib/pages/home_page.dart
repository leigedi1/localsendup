import 'dart:io';
import 'dart:ui' show lerpDouble;

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/material.dart';
import 'package:localsend_app/config/brand.dart';
import 'package:localsend_app/config/init.dart';
import 'package:localsend_app/gen/strings.g.dart';
import 'package:localsend_app/pages/home_page_controller.dart';
import 'package:localsend_app/pages/tabs/receive_tab.dart';
import 'package:localsend_app/pages/tabs/send_tab.dart';
import 'package:localsend_app/pages/tabs/settings_tab.dart';
import 'package:localsend_app/provider/animation_provider.dart';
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
        final prefs = await SharedPreferences.getInstance();
        if (!mounted) return;
        setState(() => _collapsed ??= prefs.getBool('up_collapsed'));
        final monitor = ref.read(usbMonitorProvider);
        monitor.start();
        _monitor = monitor;
        await restoreOnline(ref, prefs);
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
          final android = Theme.of(context).platform == TargetPlatform.android;
          final isTv = context.watch(tvProvider);
          final width = MediaQuery.sizeOf(context).width;
          final isTablet = android && !isTv && sizingInformation.isTablet;
          final useSmoothRail = windows || isTablet;
          final mobile = !useSmoothRail && sizingInformation.isMobile;
          final expanded = windows
              ? !(_collapsed ?? width < 700) && width >= 480
              : isTablet
              ? !(_collapsed ?? width < 900) && width >= 720
              : sizingInformation.isDesktop;
          return Scaffold(
            body: TvSideMenuFocus(
              selectedIndex: vm.currentTab.index,
              menu: mobile
                  ? null
                  : useSmoothRail
                  ? RepaintBoundary(
                      child: _CollapsibleSideRail(
                        expanded: expanded,
                        selectedTab: vm.currentTab,
                        onSelect: vm.changeTab,
                        onToggle: (windows ? width >= 480 : width >= 720) ? () => _toggleRail(expanded) : null,
                      ),
                    )
                  : NavigationRail(
                      selectedIndex: vm.currentTab.index,
                      onDestinationSelected: (index) => vm.changeTab(HomeTab.values[index]),
                      extended: expanded,
                      minWidth: 64,
                      minExtendedWidth: 158,
                      scrollable: true,
                      groupAlignment: -1,
                      backgroundColor: Theme.of(context).colorScheme.surfaceContainerLow,
                      leading: const SizedBox(height: 16),
                      destinations: HomeTab.values.map((tab) {
                        return NavigationRailDestination(
                          // The initial tab, not the current one: the tab is only set after the first frame.
                          icon: _RailIcon(icon: tab.icon, autofocus: tab == widget.initialTab),
                          label: Text(tab.label),
                        );
                      }).toList(),
                    ),
              page: SafeArea(
                left: mobile,
                child: RepaintBoundary(
                  child: Stack(
                    children: [
                      PageView(
                        controller: vm.controller,
                        physics: const NeverScrollableScrollPhysics(),
                        children: [
                          ReceiveTab(brandedRail: useSmoothRail),
                          const SendTab(),
                          const SettingsTab(),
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

/// Smoothly animated collapsible side rail for Windows and Android Tablets.
/// Keeps icon positions anchored and clips/fades labels on a single curved controller.
class _CollapsibleSideRail extends StatefulWidget {
  final bool expanded;
  final HomeTab selectedTab;
  final ValueChanged<HomeTab> onSelect;
  final VoidCallback? onToggle;

  const _CollapsibleSideRail({
    required this.expanded,
    required this.selectedTab,
    required this.onSelect,
    required this.onToggle,
  });

  @override
  State<_CollapsibleSideRail> createState() => _CollapsibleSideRailState();
}

class _CollapsibleSideRailState extends State<_CollapsibleSideRail> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.expanded ? 1.0 : 0.0,
    duration: const Duration(milliseconds: 220),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
    reverseCurve: Curves.easeInCubic,
  );

  @override
  void didUpdateWidget(_CollapsibleSideRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.expanded != oldWidget.expanded) {
      final animate = context.ref.read(animationProvider);
      if (!animate) {
        _controller.value = widget.expanded ? 1.0 : 0.0;
      } else if (widget.expanded) {
        _controller.forward(); // ignore: discarded_futures
      } else {
        _controller.reverse(); // ignore: discarded_futures
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildItem(BuildContext context, HomeTab tab, double t) {
    final colors = Theme.of(context).colorScheme;
    final selected = widget.selectedTab == tab;
    final labelOpacity = ((t - 0.3) / 0.7).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Tooltip(
        message: widget.expanded ? '' : tab.label,
        child: Material(
          color: selected ? colors.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => widget.onSelect(tab),
            child: SizedBox(
              height: 46,
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    child: Center(
                      child: Icon(
                        tab.icon,
                        size: 22,
                        color: selected ? colors.onSecondaryContainer : colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (t > 0.02)
                    Expanded(
                      child: ClipRect(
                        child: Opacity(
                          opacity: labelOpacity,
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: Text(
                              tab.label,
                              maxLines: 1,
                              softWrap: false,
                              overflow: TextOverflow.clip,
                              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                color: selected ? colors.onSecondaryContainer : colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: _curve,
      builder: (context, _) {
        final t = _curve.value;
        final width = lerpDouble(68, 168, t)!;
        return Container(
          width: width,
          color: colors.surfaceContainerLow,
          child: SafeArea(
            right: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: RailBrand(expanded: widget.expanded, progress: t, onTap: widget.onToggle),
                ),
                _buildItem(context, HomeTab.receive, t),
                _buildItem(context, HomeTab.send, t),
                const Spacer(),
                _buildItem(context, HomeTab.settings, t),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    );
  }
}

class RailBrand extends StatelessWidget {
  final bool expanded;
  final double progress;
  final VoidCallback? onTap;
  const RailBrand({required this.expanded, this.progress = -1, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final anim = progress < 0 ? (expanded ? 1.0 : 0.0) : progress;
    final width = lerpDouble(44, 144, anim)!;
    final label = expanded ? t.up.collapse : t.up.expand;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Tooltip(
        message: label,
        child: Material(
          color: colors.onSurface,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 42,
              width: width,
              child: Center(
                child: anim > 0.45
                    ? Opacity(
                        opacity: ((anim - 0.45) / 0.55).clamp(0.0, 1.0),
                        child: Text(
                          appDisplayName,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.clip,
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -.6, color: colors.surface),
                        ),
                      )
                    : Opacity(
                        opacity: ((0.45 - anim) / 0.45).clamp(0.0, 1.0),
                        child: Text(
                          'up',
                          maxLines: 1,
                          style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.7, color: colors.surface),
                        ),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
