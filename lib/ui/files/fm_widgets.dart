import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/ops.dart';
import '../layout.dart';
import '../../files/trash.dart';
import 'fm_theme.dart';

/// Ctrl (Cmd on macOS) copies instead of moving; Shift forces a move.
bool get ctrlDown {
  final k = HardwareKeyboard.instance;
  return k.isControlPressed || k.isMetaPressed;
}

bool get shiftDown => HardwareKeyboard.instance.isShiftPressed;
bool get altDown => HardwareKeyboard.instance.isAltPressed;

/// Tells the buttons inside that they share one round group.
class _InGroup extends InheritedWidget {
  const _InGroup({required super.child});
  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<_InGroup>() != null;
  @override
  bool updateShouldNotify(_InGroup old) => false;
}

/// How tall a group of toolbar buttons is, and the search box next to it.
double groupHeight(BuildContext context) {
  final fit = context.fit;
  return context.tall(fit.compact ? 46 : fit.short ? 34 : 40);
}

/// Toolbar buttons that belong together, in one round shape.
class TbGroup extends StatelessWidget {
  final List<Widget> children;
  const TbGroup(this.children, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.fm, h = groupHeight(context);
    return Container(
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: c.group,
        borderRadius: BorderRadius.circular(h / 2),
        border: Border.all(color: c.groupLine),
        boxShadow: c.light ? const [BoxShadow(color: Color(0x0F000000), blurRadius: 3, offset: Offset(0, 1))] : null,
      ),
      child: _InGroup(child: Row(mainAxisSize: MainAxisSize.min, children: children)),
    );
  }
}

/// A toolbar button: an icon, and a label when there's room.
class TbButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool pressed;
  final bool primary;
  final bool menu;

  /// Narrower: the arrow next to buttons it belongs to.
  final bool slim;

  /// Drawn the other way round, like the panel at the left.
  final bool mirror;
  final double? height; // by default 36, and a finger's width in the phone layout
  final Key? buttonKey;
  const TbButton({super.key, required this.icon, this.label, required this.tooltip, this.onTap, this.pressed = false, this.primary = false, this.menu = false, this.slim = false, this.mirror = false, this.height, this.buttonKey});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final on = onTap != null;
    final fit = context.fit;
    final grouped = _InGroup.of(context);
    final height = grouped ? groupHeight(context) - 6 : context.tall(fit.compact ? math.max(42, this.height ?? 42) : math.min(this.height ?? 36, fit.short ? 30 : 40));
    final width = slim ? context.tall(26) : grouped ? context.tall(fit.compact ? 44 : fit.short ? 34 : 40) : height;
    final fg = primary ? c.onAcc : c.ink, round = BorderRadius.circular(height / 2);
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Transform.flip(flipX: mirror, child: Icon(icon, size: fit.short && !fit.compact ? 20 : 22, color: fg)),
        if (label != null) ...[const SizedBox(width: 7), Flexible(child: Text(label!, maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: fg, height: 1.1)))],
        if (menu) Icon(Icons.expand_more_rounded, size: 18, color: fg.withValues(alpha: .7)),
      ],
    );
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: on,
        label: label ?? tooltip,
        child: Opacity(
          opacity: on ? 1 : .35,
          child: Material(
            key: buttonKey,
            color: primary ? c.acc : (pressed ? c.here : Colors.transparent),
            borderRadius: round,
            child: InkWell(
              onTap: onTap,
              borderRadius: round,
              hoverColor: primary ? Colors.white.withValues(alpha: .08) : c.hover,
              splashFactory: NoSplash.splashFactory,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: width, minHeight: height, maxHeight: height),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: label == null ? (slim ? 2 : 4) : 12),
                  child: Center(widthFactor: 1, child: child),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class VSep extends StatelessWidget {
  const VSep({super.key});
  @override
  Widget build(BuildContext context) => Container(width: 1, height: 20, margin: const EdgeInsets.symmetric(horizontal: 6), color: context.fm.line);
}

/// What menus and panels float on: round, a little see-through, with what's behind it blurred.
class FloatBox extends StatelessWidget {
  final double radius;
  final Widget child;
  const FloatBox({super.key, this.radius = 14, required this.child});
  @override
  Widget build(BuildContext context) {
    final c = context.fm, r = BorderRadius.circular(radius);
    return DecoratedBox(
      decoration: BoxDecoration(borderRadius: r, boxShadow: c.shadow),
      child: ClipRRect(
        borderRadius: r,
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
          child: Container(
            decoration: BoxDecoration(color: c.float.withValues(alpha: .9), borderRadius: r, border: Border.all(color: c.line)),
            child: Material(type: MaterialType.transparency, child: child),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ menus

/// One row of a context menu or a toolbar menu.
class MenuSpec {
  final String label;
  final IconData? icon;
  final String? shortcut;
  final VoidCallback? onTap;
  final bool checked;
  final bool danger;
  final List<MenuSpec>? sub;
  final bool divider;

  /// A colour dot instead of an icon.
  final Color? dot;
  const MenuSpec(this.label, {this.icon, this.shortcut, this.onTap, this.checked = false, this.danger = false, this.sub, this.dot}) : divider = false;
  const MenuSpec.divider() : label = '', icon = null, shortcut = null, onTap = null, checked = false, danger = false, sub = null, dot = null, divider = true;
}

/// The row of round buttons at the top of a context menu (cut, copy, rename, delete).
class QuickSpec {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const QuickSpec(this.icon, this.label, this.onTap);

  /// The label under the icon: one word.
  String get short => label.split(' ').first == 'Move' ? (trashName == 'Trash' ? trashName : 'Delete') : label.split(' ').first;
}

/// Shows a compact menu at [at] (global position). In the phone layout it slides up from the
/// bottom instead, and submenus open in the same sheet. [title] names whose menu it is.
Future<void> showFmMenu(BuildContext context, Offset at, List<MenuSpec> items, {List<QuickSpec> quick = const [], String? title}) {
  final c = context.fm;
  final nav = Navigator.of(context, rootNavigator: true);
  // The menu is drawn in the window's own coordinates, which the interface size scales.
  final area = nav.overlay?.context.findRenderObject();
  if (area is RenderBox && area.hasSize) at = area.globalToLocal(at);
  return nav.push(_MenuRoute(at: at, items: items, quick: quick, title: title, colors: c, theme: Theme.of(context)));
}

/// Shows a menu under a button.
Future<void> showMenuUnder(BuildContext context, GlobalKey anchor, List<MenuSpec> items) {
  final box = anchor.currentContext?.findRenderObject() as RenderBox?;
  final at = box == null ? Offset.zero : box.localToGlobal(Offset(0, box.size.height + 4));
  return showFmMenu(context, at, items);
}

class _MenuRoute extends PopupRoute<void> {
  final Offset at;
  final List<MenuSpec> items;
  final List<QuickSpec> quick;
  final String? title;
  final FmColors colors;
  final ThemeData theme;
  _MenuRoute({required this.at, required this.items, required this.quick, required this.title, required this.colors, required this.theme});

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'Close menu';
  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) => FmTheme(
    c: colors,
    child: Theme(
      data: theme,
      child: Builder(
        builder: (context) => context.fit.compact
            ? _MenuSheet(items: items, quick: quick, title: title)
            : GestureDetector(
                behavior: HitTestBehavior.translucent,
                onSecondaryTap: () => Navigator.of(context).pop(),
                child: Stack(
                  children: [_MenuPanel(at: at, items: items, quick: quick, title: title, screen: MediaQuery.sizeOf(context))],
                ),
              ),
      ),
    ),
  );

  @override
  Widget buildTransitions(BuildContext context, Animation<double> a, Animation<double> b, Widget child) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final curved = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
    if (context.fit.compact) return FadeTransition(opacity: curved, child: child);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(curved), alignment: Alignment.topLeft, child: child),
    );
  }
}

/// A small panel whose top right corner is at [at] (global position); a sheet in the phone
/// layout. Used by the transfers button.
Future<void> showFmPopover(BuildContext context, Offset at, Widget Function(BuildContext) build, {double width = 320}) {
  final c = context.fm;
  final theme = Theme.of(context);
  final nav = Navigator.of(context, rootNavigator: true);
  final area = nav.overlay?.context.findRenderObject();
  if (area is RenderBox && area.hasSize) at = area.globalToLocal(at);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.transparent,
    transitionDuration: MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : const Duration(milliseconds: 150),
    pageBuilder: (ctx, _, _) => FmTheme(
      c: c,
      child: Theme(
        data: theme,
        child: Builder(
          builder: (ctx) {
            final fit = ctx.fit;
            if (fit.compact) return FmSheet(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 12), child: build(ctx)));
            final w = math.min(ctx.tall(width), fit.w - 16);
            return Stack(
              children: [
                Positioned(
                  left: (at.dx - w).clamp(8.0, math.max(8.0, fit.w - w - 8)),
                  top: math.min(at.dy, fit.h * .6),
                  width: w,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: math.max(120, fit.h - math.min(at.dy, fit.h * .6) - 10)),
                    child: FloatBox(radius: 16, child: SingleChildScrollView(padding: const EdgeInsets.all(8), child: build(ctx))),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// A surface that slides up from the bottom in the phone layout: menus, dialogs and Details.
class FmSheet extends StatelessWidget {
  final Widget child;
  final double maxFraction;
  const FmSheet({super.key, required this.child, this.maxFraction = .84});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final mq = MediaQuery.of(context);
    final room = mq.size.height - mq.viewInsets.bottom - mq.padding.top;
    return Align(
      alignment: Alignment.bottomCenter,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: context.layoutAnim,
        curve: Curves.easeOutCubic,
        builder: (_, v, w) => Transform.translate(offset: Offset(0, 40 * v), child: w),
        child: Padding(
          padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: math.max(120, room * maxFraction), maxWidth: 640),
            child: Material(
              color: c.float,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
                side: BorderSide(color: c.line),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 5,
                        margin: const EdgeInsets.only(top: 8, bottom: 4),
                        decoration: BoxDecoration(color: c.faint.withValues(alpha: .5), borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    Flexible(child: child),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The phone form of a menu.
class _MenuSheet extends StatefulWidget {
  final List<MenuSpec> items;
  final List<QuickSpec> quick;
  final String? title;
  const _MenuSheet({required this.items, required this.quick, this.title});
  @override
  State<_MenuSheet> createState() => _MenuSheetState();
}

class _MenuSheetState extends State<_MenuSheet> {
  final _open = <MenuSpec>[];

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final items = _open.isEmpty ? widget.items : _open.last.sub!;
    return Semantics(
      key: const ValueKey('fm-menu'),
      container: true,
      child: FmSheet(
        child: ListView(
          key: ValueKey(_open.length),
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 12),
          children: [
            if (_open.isNotEmpty)
              _MenuRow(
                spec: MenuSpec(_open.last.label, icon: Icons.arrow_back_rounded, onTap: () {}),
                open: false,
                big: true,
                onHover: () {},
                onTap: () => setState(_open.removeLast),
              )
            else ...[
              if (widget.title != null) _MenuTitle(widget.title!),
              if (widget.quick.isNotEmpty) _QuickRow(widget.quick, big: true),
            ],
            for (final m in items)
              if (m.divider)
                Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 5, horizontal: 8), color: c.line)
              else
                _MenuRow(spec: m, open: false, big: true, onHover: () {}, onTap: m.sub != null ? () => setState(() => _open.add(m)) : null),
          ],
        ),
      ),
    );
  }
}

class _MenuTitle extends StatelessWidget {
  final String text;
  const _MenuTitle(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 3, 8, 5),
    child: Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12.5, color: context.fm.faint),
    ),
  );
}

/// Cut, copy, rename, share and delete as a row of buttons.
class _QuickRow extends StatelessWidget {
  final List<QuickSpec> quick;
  final bool big;
  const _QuickRow(this.quick, {this.big = false});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          for (final q in quick)
            Expanded(
              child: Tooltip(
                message: q.label,
                child: Opacity(
                  opacity: q.onTap == null ? .35 : 1,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: q.onTap == null
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            q.onTap!();
                          },
                    child: Container(
                      height: context.tall(big ? 64 : 58),
                      margin: const EdgeInsets.symmetric(horizontal: 2),
                      decoration: BoxDecoration(color: c.hover, borderRadius: BorderRadius.circular(10)),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(q.icon, size: big ? 24 : 21, color: c.ink),
                          const SizedBox(height: 4),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 2),
                            child: Text(q.short, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.mut)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

double _menuHeight(List<MenuSpec> items, double head, double rowH) => 12 + head + items.fold<double>(0, (a, m) => a + (m.divider ? 9 : rowH));

class _MenuPanel extends StatefulWidget {
  final Offset at;
  final List<MenuSpec> items;
  final List<QuickSpec> quick;
  final String? title;
  final Size screen;
  final bool isSub;
  const _MenuPanel({required this.at, required this.items, this.quick = const [], this.title, required this.screen, this.isSub = false});
  @override
  State<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends State<_MenuPanel> {
  int? _open;
  Offset? _subAt;
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final rowH = context.tall(32), titleH = widget.title == null ? 0.0 : context.tall(28);
    // Wider with larger text, never wider than the window.
    final menuW = math.min(context.tall(widget.quick.isEmpty ? 262 : 290), widget.screen.width - 16);
    final head = titleH + (widget.quick.isNotEmpty ? context.tall(58) + 6 : 0);
    final h = math.min(_menuHeight(widget.items, head, rowH), widget.screen.height - 16);
    var x = widget.at.dx, y = widget.at.dy;
    if (x + menuW > widget.screen.width - 8) x = widget.isSub ? widget.at.dx - menuW * 2 + 8 : widget.screen.width - menuW - 8;
    if (y + h > widget.screen.height - 8) y = math.max(8, widget.screen.height - h - 8);
    x = math.max(8, x);
    final rows = <Widget>[];
    var top = 6.0 + head;
    for (final (i, m) in widget.items.indexed) {
      if (m.divider) {
        rows.add(Container(height: 1, margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 8), color: c.line));
        top += 9;
        continue;
      }
      final rowTop = top;
      rows.add(
        _MenuRow(
          spec: m,
          open: _open == i,
          onHover: () => setState(() {
            _open = m.sub != null ? i : null;
            _subAt = m.sub != null ? Offset(x + menuW - 6, y + rowTop - 6 - (_scroll.hasClients ? _scroll.offset : 0)) : null;
          }),
        ),
      );
      top += rowH;
    }
    final panel = Positioned(
      left: x,
      top: y,
      child: Container(
        key: widget.isSub ? null : const ValueKey('fm-menu'),
        width: menuW,
        constraints: BoxConstraints(maxHeight: widget.screen.height - 16),
        child: FloatBox(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(5),
            controller: _scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.title != null) SizedBox(height: titleH, child: _MenuTitle(widget.title!)),
                if (widget.quick.isNotEmpty) _QuickRow(widget.quick),
                ...rows,
              ],
            ),
          ),
        ),
      ),
    );
    final sub = _open == null ? null : widget.items[_open!].sub;
    return Stack(
      children: [
        panel,
        if (sub != null && _subAt != null)
          Positioned.fill(
            child: _MenuPanel(at: _subAt!, items: sub, screen: widget.screen, isSub: true),
          ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  final MenuSpec spec;
  final bool open;
  final VoidCallback onHover;

  /// The phone form: taller, and [onTap] opens submenus in place.
  final bool big;
  final VoidCallback? onTap;
  const _MenuRow({required this.spec, required this.open, required this.onHover, this.big = false, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final enabled = spec.onTap != null || spec.sub != null;
    final fg = spec.danger ? c.err : c.ink;
    return MouseRegion(
      onEnter: (_) => onHover(),
      child: Opacity(
        opacity: enabled ? 1 : .4,
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          hoverColor: c.hover,
          splashFactory: NoSplash.splashFactory,
          onTap: !enabled
              ? null
              : onTap ??
                    (spec.sub != null
              ? onHover
              : () {
                  Navigator.of(context).pop();
                  spec.onTap!();
                }),
          child: Builder(
            builder: (context) {
              final hovered = open;
              return Container(
                height: context.tall(big ? 48 : 32),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(color: hovered ? c.here : null, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  children: [
                    SizedBox(
                      width: big ? 26 : 22,
                      child: spec.checked
                          ? Icon(Icons.check_rounded, size: 18, color: fg)
                          : spec.dot != null
                          ? Center(
                              child: Container(
                                width: 11,
                                height: 11,
                                decoration: BoxDecoration(color: spec.dot, shape: BoxShape.circle),
                              ),
                            )
                          : (spec.icon == null ? null : Icon(spec.icon, size: big ? 22 : 18, color: spec.danger ? c.err : c.mut)),
                    ),
                    SizedBox(width: big ? 12 : 8),
                    Expanded(
                      child: Text(
                        spec.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: big ? 16.5 : 14.5, color: fg),
                      ),
                    ),
                    if (spec.shortcut != null && !big) Text(spec.shortcut!, style: TextStyle(fontSize: 13, color: c.faint)),
                    if (spec.sub != null) Icon(Icons.chevron_right_rounded, size: 18, color: c.mut),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ dialogs

/// A dialog in the file manager's colours: a card in the middle, or a sheet from the bottom in
/// the phone layout. It scrolls when the window is too short, and keeps what's typed in it
/// when the window changes shape.
Future<T?> showFmDialog<T>(BuildContext context, Widget Function(BuildContext) build, {bool dismissible = true, double width = 520}) {
  final c = context.fm;
  final theme = Theme.of(context);
  final keep = GlobalKey();
  final calm = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: c.light ? .25 : .45),
    transitionDuration: calm ? Duration.zero : const Duration(milliseconds: 180),
    transitionBuilder: (ctx, a, _, child) => FadeTransition(
      opacity: a,
      child: ctx.fit.compact
          ? child
          : ScaleTransition(
              scale: Tween(begin: .95, end: 1.0).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
              child: child,
            ),
    ),
    pageBuilder: (ctx, _, _) => FmTheme(
      c: c,
      child: Theme(
        data: theme,
        child: Builder(
          builder: (ctx) {
            final body = KeyedSubtree(
              key: keep,
              child: Builder(builder: build),
            );
            if (ctx.fit.compact) {
              return FmSheet(
                maxFraction: .92,
                child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 20), child: body),
              );
            }
            final mq = MediaQuery.of(ctx);
            final edge = ctx.fit.short ? 6.0 : 18.0;
            return Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, edge, 16, edge + mq.viewInsets.bottom),
                child: Material(
                  color: c.float,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(22),
                    side: BorderSide(color: c.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: width * 1.1),
                    child: SingleChildScrollView(padding: EdgeInsets.all(ctx.fit.short ? 14 : 24), child: body),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );
}

/// A dialog's title.
class FmTitle extends StatelessWidget {
  final String text;
  final IconData? icon;
  const FmTitle(this.text, {super.key, this.icon});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        if (icon != null) ...[Icon(icon, size: 22, color: context.fm.mut), const SizedBox(width: 8)],
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: context.fm.ink),
          ),
        ),
      ],
    ),
  );
}

/// The buttons at the bottom of a dialog: side by side, or wrapped when they don't fit.
class FmButtons extends StatelessWidget {
  final List<Widget> children;
  final Widget? lead;
  const FmButtons(this.children, {super.key, this.lead});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: lead == null ? WrapAlignment.end : WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          ?lead,
          Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.end, children: children),
        ],
      ),
    ),
  );
}

/// A one-line text field in the file manager's colours.
class FmField extends StatelessWidget {
  final TextEditingController controller;
  final String? hint;
  final bool autofocus, obscure, enabled;
  final int maxLines;
  final ValueChanged<String>? onSubmitted, onChanged;
  final String? label;
  const FmField(this.controller, {super.key, this.hint, this.autofocus = false, this.obscure = false, this.enabled = true, this.maxLines = 1, this.onSubmitted, this.onChanged, this.label});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    OutlineInputBorder edge(Color x) => OutlineInputBorder(
      borderSide: BorderSide(color: x),
      borderRadius: BorderRadius.circular(9),
    );
    return Semantics(
      label: label,
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        obscureText: obscure,
        enabled: enabled,
        minLines: maxLines == 1 ? null : 2,
        maxLines: maxLines,
        onSubmitted: onSubmitted,
        onChanged: onChanged,
        cursorColor: c.acc,
        style: TextStyle(fontSize: 15, color: c.ink),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c.s1,
          hintText: hint,
          hintStyle: TextStyle(fontSize: 15, color: c.faint),
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          enabledBorder: edge(c.line),
          disabledBorder: edge(c.line),
          focusedBorder: edge(c.acc),
        ),
      ),
    );
  }
}

/// A rounded choice that's on or off.
class FmChip extends StatelessWidget {
  final String label;
  final bool on;
  final VoidCallback? onTap;
  final IconData? icon;
  const FmChip(this.label, {super.key, this.on = false, this.onTap, this.icon});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Semantics(
      button: onTap != null,
      selected: on,
      child: Material(
        color: on ? c.sel : c.s1,
        shape: StadiumBorder(side: BorderSide(color: on ? c.selBorder : c.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: context.fit.compact ? 11 : 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 17, color: c.folder), const SizedBox(width: 5)],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: on ? c.ink : c.mut),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A tick box with its text; the whole line can be tapped.
class FmCheck extends StatelessWidget {
  final String label;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  const FmCheck(this.label, this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Opacity(
      opacity: onChanged == null ? .5 : 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(6),
        onTap: onChanged == null ? null : () => onChanged!(value != true),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: context.fit.compact ? Breakpoints.finger : 34),
          child: Row(
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(value: value, tristate: value == null, onChanged: onChanged == null ? null : (_) => onChanged!(value != true)),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(label, style: TextStyle(fontSize: 15, color: c.ink)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FmBtn extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final bool primary;
  final bool danger;
  final IconData? icon;
  const FmBtn(this.label, {super.key, this.onTap, this.primary = false, this.danger = false, this.icon});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final bg = primary ? (danger ? c.err : c.acc) : c.s2;
    final fg = primary ? Colors.white : (danger ? c.err : c.ink);
    return Opacity(
      opacity: onTap == null ? .4 : 1,
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(24),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 18, vertical: context.fit.compact ? 12 : 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 6)],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "2 items have the same name in Documents": Skip, Keep both or Replace, with a side-by-side look.
class ConflictDialog extends StatefulWidget {
  final Conflict conflict;
  final int remaining;
  final Widget Function(FsItem it, double size) icon;
  const ConflictDialog({super.key, required this.conflict, required this.remaining, required this.icon});
  @override
  State<ConflictDialog> createState() => _ConflictDialogState();
}

class _ConflictDialogState extends State<ConflictDialog> {
  bool all = false;

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final k = widget.conflict;
    Widget side(String title, FsItem it) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            Text(title, style: TextStyle(fontSize: 13, color: c.faint)),
            const SizedBox(height: 8),
            widget.icon(it, 56),
            const SizedBox(height: 8),
            Text(
              it.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: c.ink, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 2),
            Text('${it.isDir ? 'Folder' : fileSize(it.size)} · ${fileDate(it.modified)}', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mut)),
            if (!it.isDir && it.modified.isAfter((it == k.existing ? k.incoming : k.existing).modified)) Text('Newer', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ok)),
          ],
        ),
      ),
    );
    void answer(ConflictChoice ch) => Navigator.of(context).pop(ConflictAnswer(ch, forAll: all));
    final folder = k.destDir.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty).lastOrNull ?? k.destDir;
    return SizedBox(
      width: 460,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.remaining > 1 ? '${widget.remaining} items have the same name in $folder' : '“${k.incoming.name}” is already in $folder',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700, color: c.ink),
          ),
          const SizedBox(height: 6),
          Text(k.folders ? 'Merge puts the files of both in one folder. Replace moves the old folder to the $trashName.' : 'Replace it, keep both (the new one gets a number), or skip it?', style: TextStyle(fontSize: 14, color: c.mut)),
          const SizedBox(height: 14),
          IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [side('Already there', k.existing), const SizedBox(width: 10), side('New', k.incoming)])),
          if (widget.remaining > 1) Padding(padding: const EdgeInsets.only(top: 10), child: FmCheck('Do this for the other ${widget.remaining - 1}', all, (v) => setState(() => all = v))),
          FmButtons(lead: FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), [
            FmBtn('Skip', onTap: () => answer(ConflictChoice.skip)),
            FmBtn('Keep both', onTap: () => answer(ConflictChoice.keepBoth)),
            FmBtn('Replace', primary: !k.folders, onTap: () => answer(ConflictChoice.replace)),
            if (k.folders) FmBtn('Merge', primary: true, onTap: () => answer(ConflictChoice.merge)),
          ]),
        ],
      ),
    );
  }
}

/// One file of a copy failed: try again, skip it, or stop.
class TroubleDialog extends StatefulWidget {
  final String name, message;

  /// Who has the file open, where that can be why.
  final Widget? users;
  const TroubleDialog({super.key, required this.name, required this.message, this.users});
  @override
  State<TroubleDialog> createState() => _TroubleDialogState();
}

class _TroubleDialogState extends State<TroubleDialog> {
  bool all = false;
  @override
  Widget build(BuildContext context) {
    void answer(TroubleChoice t) => Navigator.of(context).pop(t);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('“${widget.name}” couldn’t be copied', icon: Icons.error_outline_rounded),
        Text(widget.message, style: TextStyle(fontSize: 14, color: context.fm.mut)),
        ?widget.users,
        const SizedBox(height: 8),
        FmCheck('Skip every other file that fails', all, (v) => setState(() => all = v)),
        FmButtons(lead: FmBtn('Stop', onTap: () => answer(TroubleChoice.stop)), [
          FmBtn('Skip', onTap: () => answer(all ? TroubleChoice.skipAll : TroubleChoice.skip)),
          FmBtn('Try again', primary: true, onTap: () => answer(TroubleChoice.retry)),
        ]),
      ],
    );
  }
}
