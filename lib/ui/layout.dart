import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The shape of the window the app is drawn in. Every screen picks its arrangement from this,
/// never from the kind of device: a phone in landscape, a small desktop window and a split-screen
/// tablet all get the layout that fits the space they have.
enum WindowShape {
  /// Phone-like: one pane, a bottom navigation bar, bottom sheets.
  narrowTall,

  /// Small tablets and half-screen windows: a navigation rail, list and detail side by side where they fit.
  medium,

  /// Laptops and full windows: a full sidebar, two or three panes, more columns.
  wide,

  /// Ultrawide and big monitors: more panes and columns, content kept to a readable width.
  veryWide,

  /// Landscape phones and short windows: navigation at the side, compact headers.
  shortWide,

  /// Very little height: secondary panels and decorations hide first; everything still scrolls.
  veryShort;

  /// Height is scarce: compact top bars, footer buttons scroll with the content.
  bool get short => this == shortWide || this == veryShort;

  /// Room for list and detail (or two columns) side by side.
  bool get twoPane => this != narrowTall && this != veryShort;

  /// Room for a third pane.
  bool get threePane => this == veryWide;

  /// Decorations such as the big devices picture are shown.
  bool get decorations => this != veryShort;

  /// Sheets slide up from the bottom; otherwise they show as a centred card.
  bool get bottomSheets => this == narrowTall;

  /// Pick the shape for a window of [size] logical pixels (dp).
  static WindowShape of(Size size) => Breakpoints.shapeOf(size.width, size.height);
}

/// Every size the layout switches at, in one place (Material 3 window size classes).
abstract final class Breakpoints {
  /// Below this width the window is [WindowShape.narrowTall].
  static const double medium = 600;

  /// From this width the window is [WindowShape.wide].
  static const double wide = 840;

  /// From this width the window is [WindowShape.veryWide].
  static const double veryWide = 1600;

  /// Below this height (and at least [medium] wide) the window is [WindowShape.shortWide].
  static const double short = 480;

  /// Below this height the window is [WindowShape.veryShort], whatever its width.
  static const double veryShort = 360;

  /// A window this tall for its width (9:16 or taller) stays [WindowShape.narrowTall] up to [wide].
  static const double tallAspect = 9 / 16;

  /// Readable content stops growing at these widths.
  static const double readable = 720;
  static const double readableWide = 1120;
  static const double readableVeryWide = 1440;

  /// Smallest touch target.
  static const double touch = 48;

  /// Below this width the Details pane opens over the files instead of beside them.
  static const double details = 980;

  /// Below this width the command bar's less important labels fold away.
  static const double labels = 1150;

  /// Below this width the search box is a button until it's used.
  static const double search = 760;

  /// Touch target in the phone layout, as in the mockup.
  static const double finger = 44;

  /// Sizes of the navigation chrome.
  static const double railWidth = 76;
  static const double sidebarWidth = 248;
  static const double sidebarWide = 280;
  static const double detailsNarrow = 270;
  static const double detailsWidth = 300;
  static const double detailsWide = 360;

  /// The sidebar floats this far from the window's edges.
  static const double sideGap = 9;

  /// From this width every way to view a folder has its own button.
  static const double viewButtons = 1080;

  /// A page inside the window (Settings, Backup) shows its list and content side by side from here.
  static const double pagePanes = 620;

  /// Width of the list next to a detail pane.
  static const double listPane = 360;

  /// Width of the third pane on very wide windows.
  static const double sidePane = 360;

  static WindowShape shapeOf(double w, double h) {
    if (h < veryShort) return WindowShape.veryShort;
    if (w < medium) return WindowShape.narrowTall;
    if (h < short) return WindowShape.shortWide;
    if (w < wide && h > 0 && w / h <= tallAspect) return WindowShape.narrowTall;
    if (w < wide) return WindowShape.medium;
    if (w < veryWide) return WindowShape.wide;
    return WindowShape.veryWide;
  }
}

/// Makes the window shape available to every screen as `context.shape`. It is worked out from
/// the size the app really has (minus the on-screen keyboard), and changes live as the window
/// is resized.
class AdaptiveLayout extends StatelessWidget {
  final Widget child;
  const AdaptiveLayout({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final size = Size(mq.size.width, (mq.size.height - mq.viewInsets.bottom).clamp(0, double.infinity));
    return ShapeScope(shape: WindowShape.of(size), size: size, child: child);
  }
}

class ShapeScope extends InheritedWidget {
  final WindowShape shape;
  final Size size;
  const ShapeScope({super.key, required this.shape, required this.size, required super.child});

  static WindowShape of(BuildContext context) {
    final s = context.dependOnInheritedWidgetOfExactType<ShapeScope>();
    if (s != null) return s.shape;
    final mq = MediaQuery.maybeSizeOf(context);
    return mq == null ? WindowShape.narrowTall : WindowShape.of(mq);
  }

  @override
  bool updateShouldNotify(ShapeScope old) => old.shape != shape || old.size != size;
}

/// What fits in this window: the one set of rules the file manager's bars and panes follow.
/// Width picks the navigation, height picks how tall the bars are, never the kind of device.
@immutable
class Fit {
  final double w, h;
  final WindowShape shape;
  const Fit(this.w, this.h, this.shape);

  /// The phone layout: bottom bar, one pane, menus and dialogs as bottom sheets, big targets.
  bool get compact => w < Breakpoints.medium || shape == WindowShape.narrowTall;

  /// An icon rail instead of the full sidebar.
  bool get rail => !compact && w < Breakpoints.wide;
  bool get large => w >= Breakpoints.veryWide;

  /// Smaller bars.
  bool get short => h < Breakpoints.short;

  /// Hardly any height: the status bar and labels go first.
  bool get tiny => h < Breakpoints.veryShort;

  bool get detailsBeside => w >= Breakpoints.details && !tiny && !compact;
  bool get statusBar => !compact && !tiny;
  bool get allLabels => w >= Breakpoints.labels && !tiny;
  bool get mainLabels => !compact && !tiny;
  double get detailsWidth => large ? Breakpoints.detailsWide : w < Breakpoints.labels ? Breakpoints.detailsNarrow : Breakpoints.detailsWidth;
  bool get searchFolds => w < Breakpoints.search;
}

extension ShapeX on BuildContext {
  WindowShape get shape => ShapeScope.of(this);

  Fit get fit {
    final size = dependOnInheritedWidgetOfExactType<ShapeScope>()?.size ?? MediaQuery.sizeOf(this);
    return Fit(size.width, size.height, WindowShape.of(size));
  }

  /// [px] for a row or bar that holds text: taller when the person uses larger text.
  double tall(double px) => px * math.max(1, MediaQuery.textScalerOf(this).scale(14) / 14);

  /// How long layout animations take: none when the system asks for less motion.
  Duration get layoutAnim => MediaQuery.maybeDisableAnimationsOf(this) ?? false ? Duration.zero : const Duration(milliseconds: 200);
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

/// Settles the content gently when the shape changes: the same widgets (and their state) stay
/// in place and fade up from slightly transparent, so nothing is built twice and nothing flickers.
/// Instant when the system asks for less motion.
class ShapeFade extends StatefulWidget {
  final WindowShape shape;
  final Widget child;
  const ShapeFade({super.key, required this.shape, required this.child});
  @override
  State<ShapeFade> createState() => _ShapeFadeState();
}

class _ShapeFadeState extends State<ShapeFade> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(ShapeFade old) {
    super.didUpdateWidget(old);
    final d = context.layoutAnim;
    if (old.shape != widget.shape && d > Duration.zero) {
      _c.duration = d;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _c.drive(Tween(begin: .55, end: 1.0).chain(CurveTween(curve: Curves.easeOut))), child: widget.child);
}
