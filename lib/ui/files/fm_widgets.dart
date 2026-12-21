import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/ops.dart';
import 'fm_theme.dart';

/// What's being dragged inside the file manager.
class FmDrag {
  final List<String> paths;
  const FmDrag(this.paths);
}

/// Ctrl (Cmd on macOS) copies instead of moving; Shift forces a move.
bool get ctrlDown {
  final k = HardwareKeyboard.instance;
  return k.isControlPressed || k.isMetaPressed;
}

bool get shiftDown => HardwareKeyboard.instance.isShiftPressed;
bool get altDown => HardwareKeyboard.instance.isAltPressed;

/// A toolbar or command bar button: an icon, and a label when there's room.
class TbButton extends StatelessWidget {
  final IconData icon;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool pressed;
  final bool primary;
  final bool menu;
  final double height;
  final Key? buttonKey;
  const TbButton({super.key, required this.icon, this.label, required this.tooltip, this.onTap, this.pressed = false, this.primary = false, this.menu = false, this.height = 32, this.buttonKey});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final on = onTap != null;
    final fg = primary ? c.onAcc : c.ink;
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18, color: fg),
        if (label != null) ...[const SizedBox(width: 6), Text(label!, style: TextStyle(fontSize: 12.5, color: fg, height: 1.1))],
        if (menu) Icon(Icons.arrow_drop_down_rounded, size: 18, color: fg.withValues(alpha: .7)),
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
            color: primary ? c.acc : (pressed ? c.s2 : Colors.transparent),
            borderRadius: BorderRadius.circular(6),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(6),
              hoverColor: primary ? Colors.white.withValues(alpha: .08) : c.hover,
              splashFactory: NoSplash.splashFactory,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: height, minHeight: height),
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: label == null && !menu ? 7 : (primary ? 11 : 9)),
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
  const MenuSpec(this.label, {this.icon, this.shortcut, this.onTap, this.checked = false, this.danger = false, this.sub}) : divider = false;
  const MenuSpec.divider() : label = '', icon = null, shortcut = null, onTap = null, checked = false, danger = false, sub = null, divider = true;
}

/// The row of round buttons at the top of a context menu (cut, copy, rename, delete).
class QuickSpec {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  const QuickSpec(this.icon, this.label, this.onTap);
}

/// Shows a compact menu at [at] (global position), like the mockup's context menu.
Future<void> showFmMenu(BuildContext context, Offset at, List<MenuSpec> items, {List<QuickSpec> quick = const []}) {
  final c = context.fm;
  return Navigator.of(context).push(_MenuRoute(at: at, items: items, quick: quick, colors: c, theme: Theme.of(context)));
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
  final FmColors colors;
  final ThemeData theme;
  _MenuRoute({required this.at, required this.items, required this.quick, required this.colors, required this.theme});

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String? get barrierLabel => 'Close menu';
  @override
  Duration get transitionDuration => const Duration(milliseconds: 130);

  @override
  Widget buildPage(BuildContext context, Animation<double> a, Animation<double> b) {
    return FmTheme(
      c: colors,
      child: Theme(
        data: theme,
        child: Builder(
          builder: (context) {
            final size = MediaQuery.sizeOf(context);
            return GestureDetector(
              behavior: HitTestBehavior.translucent,
              onSecondaryTap: () => Navigator.of(context).pop(),
              child: Stack(
                children: [_MenuPanel(at: at, items: items, quick: quick, screen: size)],
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(BuildContext context, Animation<double> a, Animation<double> b, Widget child) {
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return child;
    final curved = CurvedAnimation(parent: a, curve: Curves.easeOut);
    return FadeTransition(
      opacity: curved,
      child: ScaleTransition(scale: Tween(begin: .96, end: 1.0).animate(curved), alignment: Alignment.topLeft, child: child),
    );
  }
}

const _menuW = 232.0, _rowH = 30.0;

double _menuHeight(List<MenuSpec> items, bool quick) => 12 + (quick ? 46 : 0) + items.fold<double>(0, (a, m) => a + (m.divider ? 9 : _rowH));

class _MenuPanel extends StatefulWidget {
  final Offset at;
  final List<MenuSpec> items;
  final List<QuickSpec> quick;
  final Size screen;
  final bool isSub;
  const _MenuPanel({required this.at, required this.items, this.quick = const [], required this.screen, this.isSub = false});
  @override
  State<_MenuPanel> createState() => _MenuPanelState();
}

class _MenuPanelState extends State<_MenuPanel> {
  int? _open;
  Offset? _subAt;

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final h = math.min(_menuHeight(widget.items, widget.quick.isNotEmpty), widget.screen.height - 16);
    var x = widget.at.dx, y = widget.at.dy;
    if (x + _menuW > widget.screen.width - 8) x = widget.isSub ? widget.at.dx - _menuW * 2 + 8 : widget.screen.width - _menuW - 8;
    if (y + h > widget.screen.height - 8) y = math.max(8, widget.screen.height - h - 8);
    x = math.max(8, x);
    final rows = <Widget>[];
    var top = 6.0 + (widget.quick.isNotEmpty ? 46 : 0);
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
            _subAt = m.sub != null ? Offset(x + _menuW - 6, y + rowTop - 6) : null;
          }),
        ),
      );
      top += _rowH;
    }
    final panel = Positioned(
      left: x,
      top: y,
      child: Container(
        key: widget.isSub ? null : const ValueKey('fm-menu'),
        width: _menuW,
        constraints: BoxConstraints(maxHeight: widget.screen.height - 16),
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 5),
        decoration: BoxDecoration(
          color: c.light ? Colors.white : c.bar,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.line),
          boxShadow: c.shadow,
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.quick.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final q in widget.quick)
                          Tooltip(
                            message: q.label,
                            child: Opacity(
                              opacity: q.onTap == null ? .35 : 1,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: q.onTap == null
                                    ? null
                                    : () {
                                        Navigator.of(context).pop();
                                        q.onTap!();
                                      },
                                child: SizedBox(
                                  width: 40,
                                  height: 36,
                                  child: Icon(q.icon, size: 18, color: c.ink, semanticLabel: q.label),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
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
  const _MenuRow({required this.spec, required this.open, required this.onHover});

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
          borderRadius: BorderRadius.circular(6),
          hoverColor: c.acc,
          splashFactory: NoSplash.splashFactory,
          onTap: !enabled
              ? null
              : spec.sub != null
              ? onHover
              : () {
                  Navigator.of(context).pop();
                  spec.onTap!();
                },
          child: Builder(
            builder: (context) {
              final hovered = open;
              return Container(
                height: _rowH,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                decoration: BoxDecoration(color: hovered ? c.s2 : null, borderRadius: BorderRadius.circular(6)),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: spec.checked ? Icon(Icons.check_rounded, size: 16, color: fg) : (spec.icon == null ? null : Icon(spec.icon, size: 16, color: spec.danger ? c.err : c.mut)),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        spec.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: fg),
                      ),
                    ),
                    if (spec.shortcut != null) Text(spec.shortcut!, style: TextStyle(fontSize: 11.5, color: c.faint)),
                    if (spec.sub != null) Icon(Icons.chevron_right_rounded, size: 16, color: c.mut),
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

/// A small card dialog in the file manager's colours.
Future<T?> showFmDialog<T>(BuildContext context, Widget Function(BuildContext) build, {bool dismissible = true}) {
  final c = context.fm;
  final theme = Theme.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: dismissible,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: c.light ? .25 : .45),
    transitionDuration: MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : const Duration(milliseconds: 200),
    transitionBuilder: (ctx, a, _, child) {
      final cv = CurvedAnimation(parent: a, curve: Curves.easeOutBack);
      return FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: .94, end: 1.0).animate(cv), child: child),
      );
    },
    pageBuilder: (ctx, _, _) => FmTheme(
      c: c,
      child: Theme(
        data: theme,
        child: Center(
          child: Material(
            color: c.light ? Colors.white : c.bar,
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: c.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Builder(builder: build),
              ),
            ),
          ),
        ),
      ),
    ),
  );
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
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(7),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 16, color: fg), const SizedBox(width: 6)],
                Text(
                  label,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: fg),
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
            Text(title, style: TextStyle(fontSize: 11.5, color: c.faint)),
            const SizedBox(height: 8),
            widget.icon(it, 56),
            const SizedBox(height: 8),
            Text(
              it.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: c.ink, fontWeight: FontWeight.w500),
            ),
            const SizedBox(height: 2),
            Text('${it.isDir ? 'Folder' : fileSize(it.size)} · ${fileDate(it.modified)}', style: TextStyle(fontSize: 11.5, color: c.mut)),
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
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
          ),
          const SizedBox(height: 4),
          Text('Replace it, keep both (the new one gets a number), or skip it?', style: TextStyle(fontSize: 12.5, color: c.mut)),
          const SizedBox(height: 14),
          Row(children: [side('Already there', k.existing), const SizedBox(width: 10), side('New', k.incoming)]),
          if (widget.remaining > 1)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: InkWell(
                onTap: () => setState(() => all = !all),
                child: Row(
                  children: [
                    Checkbox(value: all, onChanged: (v) => setState(() => all = v ?? false)),
                    Text('Do this for the other ${widget.remaining - 1}', style: TextStyle(fontSize: 12.5, color: c.ink)),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
              const Spacer(),
              FmBtn('Skip', onTap: () => answer(ConflictChoice.skip)),
              const SizedBox(width: 8),
              FmBtn('Keep both', onTap: () => answer(ConflictChoice.keepBoth)),
              const SizedBox(width: 8),
              FmBtn('Replace', primary: true, onTap: () => answer(ConflictChoice.replace)),
            ],
          ),
        ],
      ),
    );
  }
}

/// A one-line explanation dialog for things that aren't built yet.
Future<void> showNotYet(BuildContext context, {required IconData icon, required String title, required String text}) => showFmDialog(context, (c) {
  final fm = c.fm;
  return SizedBox(
    width: 380,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: fm.acc),
        const SizedBox(height: 10),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fm.ink),
        ),
        const SizedBox(height: 6),
        Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: fm.mut),
        ),
        const SizedBox(height: 16),
        FmBtn('OK', primary: true, onTap: () => Navigator.of(c).pop()),
      ],
    ),
  );
});
