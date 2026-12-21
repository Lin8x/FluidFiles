import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'backup.dart';
import 'home.dart';
import 'layout.dart';
import 'settings.dart';
import 'theme.dart';

/// The three places in the app, reached from the navigation bar, rail or sidebar.
const shellDestinations = [
  (Icons.swap_horiz_rounded, Icons.swap_horiz_rounded, 'Home'),
  (Icons.cloud_done_outlined, Icons.cloud_done_rounded, 'Backup'),
  (Icons.settings_outlined, Icons.settings_rounded, 'Settings'),
];

/// The app's frame: navigation that follows the window shape, around one navigator per place.
///
/// Everything that must survive a layout change lives here, above the shape-specific chrome:
/// the selected place, each place's navigator (and so its open screens, scroll positions and
/// typed text) and the open settings page. The navigators sit under one [GlobalKey], so when
/// the window is resized from a bottom bar to a rail or a sidebar they are moved, not rebuilt.
class AppShell extends StatefulWidget {
  final int initialIndex;
  const AppShell({super.key, this.initialIndex = 0});
  @override
  State<AppShell> createState() => AppShellState();

  static AppShellState? maybeOf(BuildContext context) => context.findAncestorStateOfType<AppShellState>();
}

class AppShellState extends State<AppShell> {
  late int index = widget.initialIndex;
  final navKeys = List.generate(shellDestinations.length, (i) => GlobalKey<NavigatorState>(debugLabel: 'tab$i'));
  final _bodyKey = GlobalKey(debugLabel: 'shell-body');

  /// The settings page open next to (or on top of) the settings list, like 'look' or 'devices'.
  final settingsDetail = ValueNotifier<String?>(null);

  /// Keys that keep the settings list and each settings page alive as they move between panes.
  final settingsListKey = GlobalKey(debugLabel: 'settings-list');
  final _detailKeys = <String, GlobalKey>{};
  GlobalKey detailKey(String id) => _detailKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'settings-$id'));

  final _bucket = PageStorageBucket();

  @override
  void dispose() {
    settingsDetail.dispose();
    super.dispose();
  }

  /// Goes to a place. Tapping the place you're on goes back to its first screen.
  void select(int i) {
    if (i == index) {
      navKeys[i].currentState?.popUntil((r) => r.isFirst);
      if (i == 2) settingsDetail.value = null;
      return;
    }
    setState(() => index = i);
  }

  void _back() {
    final nav = navKeys[index].currentState;
    if (nav != null && nav.canPop()) {
      nav.pop();
    } else if (index == 2 && settingsDetail.value != null) {
      settingsDetail.value = null;
    } else if (index != 0) {
      setState(() => index = 0);
    } else {
      SystemNavigator.pop();
    }
  }

  Widget _tab(int i) {
    final root = switch (i) {
      0 => const HomeScreen(),
      1 => const BackupScreen(),
      _ => const SettingsScreen(),
    };
    return TickerMode(
      enabled: i == index,
      child: HeroControllerScope.none(
        child: Navigator(
          key: navKeys[i],
          onGenerateRoute: (s) => PageRouteBuilder(settings: s, pageBuilder: (_, _, _) => root, transitionDuration: Duration.zero),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shape = context.shape;
    final pal = context.pal;
    final body = KeyedSubtree(
      key: _bodyKey,
      child: PageStorage(
        bucket: _bucket,
        child: ShapeFade(
          shape: shape,
          child: IndexedStack(index: index, sizing: StackFit.expand, children: [for (var i = 0; i < shellDestinations.length; i++) _tab(i)]),
        ),
      ),
    );

    final Widget frame;
    if (shape.bottomNav) {
      frame = Scaffold(
        backgroundColor: pal.bg,
        resizeToAvoidBottomInset: false,
        body: body,
        bottomNavigationBar: NavigationBar(
          key: const ValueKey('nav-bar'),
          selectedIndex: index,
          onDestinationSelected: select,
          backgroundColor: pal.s1,
          indicatorColor: pal.pc,
          height: 72,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          animationDuration: context.layoutAnim,
          destinations: [
            for (final (i, (off, on, label)) in shellDestinations.indexed)
              NavigationDestination(icon: Icon(off, color: pal.mut), selectedIcon: Icon(on, color: pal.p), label: label, tooltip: i == index ? '' : label),
          ],
        ),
      );
    } else {
      final extended = shape.sidebar;
      final labels = shape == WindowShape.veryShort || extended ? NavigationRailLabelType.none : NavigationRailLabelType.all;
      final label = (Theme.of(context).textTheme.labelLarge ?? const TextStyle()).copyWith(fontSize: 14);
      final rail = NavigationRail(
        key: const ValueKey('nav-rail'),
        selectedIndex: index,
        onDestinationSelected: select,
        extended: extended,
        minWidth: shape == WindowShape.veryShort ? Breakpoints.compactRailWidth : Breakpoints.railWidth,
        minExtendedWidth: Breakpoints.sidebarWidth,
        labelType: labels,
        backgroundColor: pal.bg,
        indicatorColor: pal.pc,
        groupAlignment: shape.short ? 0 : -1,
        selectedIconTheme: IconThemeData(color: pal.p),
        unselectedIconTheme: IconThemeData(color: pal.mut),
        selectedLabelTextStyle: label.copyWith(color: pal.ink, fontWeight: FontWeight.w600),
        unselectedLabelTextStyle: label.copyWith(color: pal.mut),
        leading: shape.short ? null : const SizedBox(height: 8),
        destinations: [
          for (final (off, on, label) in shellDestinations) NavigationRailDestination(icon: Icon(off), selectedIcon: Icon(on), label: Text(label)),
        ],
      );
      // A rail never pushes anything off screen: on very short windows it scrolls.
      final minRail = labels == NavigationRailLabelType.all ? 3 * 72.0 + 24 : 3 * 56.0 + 16;
      frame = Scaffold(
        backgroundColor: pal.bg,
        resizeToAvoidBottomInset: false,
        body: Row(children: [
          SafeArea(
            right: false,
            child: LayoutBuilder(
              builder: (context, box) => SingleChildScrollView(
                child: SizedBox(height: math.max(box.maxHeight, minRail), child: rail),
              ),
            ),
          ),
          VerticalDivider(width: 1, thickness: 1, color: pal.line),
          Expanded(child: body),
        ]),
      );
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: frame,
    );
  }
}

/// Tells a page shown inside a pane how to go back (or that it can't, next to its list).
class PaneScope extends InheritedWidget {
  /// Goes back to the list; null when the list is beside this page.
  final VoidCallback? onBack;

  /// Closes the page, whichever pane it's in.
  final VoidCallback onClose;
  const PaneScope({super.key, required this.onBack, required this.onClose, required super.child});

  static PaneScope? maybeOf(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PaneScope>();

  @override
  bool updateShouldNotify(PaneScope old) => (old.onBack == null) != (onBack == null);
}
