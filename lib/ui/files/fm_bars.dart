import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/ops.dart';
import '../../files/search.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_drag.dart';
import 'fm_shelf.dart';
import 'fm_theme.dart';
import 'fm_views.dart' show FmFocus;
import 'fm_widgets.dart';
import 'fm_keys.dart';

IconData locIcon(Loc l) => switch (l.kind) {
  'recent' => Icons.schedule_rounded,
  'trash' => Icons.delete_outline_rounded,
  'arc' => l.inner.isEmpty ? Icons.folder_zip_rounded : Icons.folder_rounded,
  'app' => switch (l.app) {
    'nearby' => Icons.cell_tower_rounded,
    'activity' => Icons.swap_vert_rounded,
    'settings' => Icons.settings_rounded,
    'network' => Icons.lan_rounded,
    'pc' => Icons.computer_rounded,
    'space' => Icons.donut_large_rounded,
    'cloud' => Icons.cloud_rounded,
    _ => Icons.devices_other_rounded,
  },
  _ => Icons.folder_rounded,
};

// ------------------------------------------------------------------ tabs

class TabStrip extends StatefulWidget {
  final FmController ctl;
  final Future<void> Function(List<String> paths, String dir) onDrop;

  /// One below the other, in a column of their own.
  final bool side;
  const TabStrip({super.key, required this.ctl, required this.onDrop, this.side = false});
  @override
  State<TabStrip> createState() => _TabStripState();
}

class _TabStripState extends State<TabStrip> {
  Timer? _spring;

  @override
  void dispose() {
    _spring?.cancel();
    super.dispose();
  }

  void _menu(int i, Offset at) {
    final ctl = widget.ctl;
    showFmMenu(context, at, [
      MenuSpec('New tab', icon: Icons.add_rounded, shortcut: shownKeys('Ctrl+T'), onTap: () => ctl.newTab()),
      MenuSpec(ctl.tabs[i].pinned ? 'Unpin tab' : 'Pin tab', icon: Icons.push_pin_outlined, onTap: () => ctl.togglePinned(i)),
      MenuSpec('Duplicate tab', icon: Icons.content_copy_rounded, onTap: () => ctl.newTab(ctl.tabs[i].pane.loc)),
      const MenuSpec.divider(),
      MenuSpec('Close tab', icon: Icons.close_rounded, shortcut: shownKeys('Ctrl+W'), onTap: ctl.tabs.length > 1 ? () => ctl.closeTab(i) : null),
      MenuSpec('Close other tabs', onTap: ctl.tabs.length > 1 ? () => ctl.closeOtherTabs(i) : null),
      MenuSpec('Close tabs to the left', onTap: i > 0 ? () => ctl.closeTabs((x) => x < i) : null),
      MenuSpec('Close tabs to the right', onTap: i < ctl.tabs.length - 1 ? () => ctl.closeTabs((x) => x > i) : null),
      MenuSpec('Reopen closed tab', icon: Icons.restore_rounded, shortcut: shownKeys('Ctrl+Shift+T'), onTap: ctl.canReopenTab ? ctl.reopenTab : null),
      const MenuSpec.divider(),
      if (!context.fit.compact) MenuSpec('Tabs at the side', checked: ctl.sideTabs, onTap: ctl.toggleSideTabs),
      MenuSpec('Workspaces…', icon: Icons.workspaces_outline, onTap: () => showSpaces(context, ctl)),
    ]);
  }

  Widget _tab(int i, TabState t, double w) {
    final ctl = widget.ctl;
    return FmDropTarget(
      dir: t.pane.loc.isDir ? t.pane.loc.path : null,
      accepts: (d) {
        // Hovering a dragged file over a tab opens it.
        _spring?.cancel();
        _spring = Timer(const Duration(milliseconds: 600), () => ctl.selectTab(i));
        return t.pane.loc.isDir;
      },
      onLeave: () => _spring?.cancel(),
      onDrop: (d) {
        _spring?.cancel();
        widget.onDrop(d.paths, t.pane.loc.path!);
      },
      builder: (context, dropping) => _Tab(
        key: ValueKey('tab-$i'),
        width: w,
        icon: widget.side ? locIcon(t.pane.loc) : null,
        label: ctl.locName(t.pane.loc),
        pinned: t.pinned,
        current: i == ctl.tab,
        dropping: dropping,
        canClose: ctl.tabs.length > 1 && !t.pinned,
        onTap: () => ctl.selectTab(i),
        onClose: () => ctl.closeTab(i),
        onMenu: (at) => _menu(i, at),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.ctl;
    final fit = context.fit;
    final h = context.tall(34);
    if (widget.side) {
      return Container(
        width: 190,
        padding: const EdgeInsets.fromLTRB(8, 12, 0, 10),
        child: ListView(
          key: const PageStorageKey('fm-tabs'),
          children: [
            for (final (i, t) in ctl.tabs.indexed) Padding(padding: const EdgeInsets.only(bottom: 3), child: SizedBox(height: context.tall(38), child: _tab(i, t, 182))),
            Align(alignment: Alignment.centerLeft, child: TbButton(icon: Icons.add_rounded, tooltip: 'New tab (${shownKeys('Ctrl+T')})', onTap: () => ctl.newTab())),
          ],
        ),
      );
    }
    return Container(
      height: h + 8,
      padding: EdgeInsets.fromLTRB(16, 0, 14, fit.short ? 4 : 8),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: c.hover, borderRadius: BorderRadius.circular(h / 2)),
        child: LayoutBuilder(
          builder: (context, box) {
            // Even tabs that fill the strip; with many they get a smallest width and scroll.
            const plus = 38.0;
            final n = ctl.tabs.length, w = math.max(context.tall(fit.compact ? 108 : 130), (box.maxWidth - plus) / n);
            return Row(
              children: [
                Expanded(
                  child: ListView(
                    key: const PageStorageKey('fm-tabs'),
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (i, t) in ctl.tabs.indexed)
                        _tab(i, t, w),
                    ],
                  ),
                ),
                SizedBox(
                  width: plus,
                  child: Tooltip(
                    message: 'New tab (${shownKeys('Ctrl+T')})',
                    child: InkWell(
                      onTap: () => ctl.newTab(),
                      customBorder: const StadiumBorder(),
                      child: Center(child: Icon(Icons.add_rounded, size: 21, color: c.mut, semanticLabel: 'New tab')),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Tab extends StatefulWidget {
  final String label;
  final bool pinned, current, dropping, canClose;
  final VoidCallback onTap, onClose;
  final void Function(Offset at) onMenu;
  final double width;

  /// In the column at the side: an icon and the name from the left.
  final IconData? icon;
  const _Tab({super.key, this.icon, required this.width, required this.label, required this.pinned, required this.current, required this.dropping, required this.canClose, required this.onTap, required this.onClose, required this.onMenu});
  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final c = context.fm, w = widget;
    // Where there's no pointer to show it, the open tab keeps its close button.
    final close = w.canClose && (_over || w.current && context.fit.compact);
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: GestureDetector(
        onSecondaryTapDown: (d) => w.onMenu(d.globalPosition),
        onLongPressStart: (d) => w.onMenu(d.globalPosition),
        onTertiaryTapUp: w.canClose ? (_) => w.onClose() : null,
        child: Container(
          width: w.width,
          decoration: BoxDecoration(
            color: w.dropping ? c.drop : (w.current ? (c.light ? c.bg : c.here) : null),
            borderRadius: BorderRadius.circular(w.icon == null ? 40 : 10),
            boxShadow: w.current ? const [BoxShadow(color: Color(0x29000000), blurRadius: 3, offset: Offset(0, 1))] : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: w.onTap,
              customBorder: const StadiumBorder(),
              hoverColor: c.hover,
              child: Row(
                children: [
                  SizedBox(
                    width: 30,
                    child: w.pinned
                        ? Icon(Icons.push_pin_rounded, size: 16, color: c.mut, semanticLabel: 'Pinned')
                        : !close
                        ? null
                        : InkWell(
                            onTap: w.onClose,
                            customBorder: const CircleBorder(),
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Icon(Icons.close_rounded, size: 17, color: c.mut, semanticLabel: 'Close tab'),
                            ),
                          ),
                  ),
                  if (w.icon != null) ...[Icon(w.icon, size: 18, color: w.current ? c.acc : c.mut), const SizedBox(width: 8)],
                  Expanded(
                    child: Text(
                      w.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: w.icon == null ? TextAlign.center : null,
                      style: TextStyle(fontSize: 14, fontWeight: w.current ? FontWeight.w600 : FontWeight.w400, color: w.current ? c.ink : c.mut),
                    ),
                  ),
                  SizedBox(width: w.icon == null ? 30 : 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ path and search

/// The name of what's open, in the toolbar. A click turns it into a field to type a path in; where
/// there's no status bar with the whole path, it opens the folders above instead.
class PathBar extends StatefulWidget {
  final FmController ctl;
  const PathBar({super.key, required this.ctl});
  @override
  State<PathBar> createState() => _PathBarState();
}

class _PathBarState extends State<PathBar> {
  final _t = TextEditingController();
  final _focus = FocusNode();
  String _was = '';
  List<String> _last = const [];

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && widget.ctl.editingPath) {
        widget.ctl.editingPath = false;
        if (mounted) setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _t.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _edit() {
    final l = widget.ctl.pane.loc;
    _t.text = l.isDir ? l.path! : '';
    _t.selection = TextSelection(baseOffset: 0, extentOffset: _t.text.length);
    widget.ctl.editingPath = true;
    _was = _t.text;
    _last = const [];
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus.requestFocus());
  }

  void _up() {
    final ctl = widget.ctl, box = context.findRenderObject() as RenderBox;
    final crumbs = ctl.crumbs(ctl.pane.loc);
    showFmMenu(context, box.localToGlobal(Offset(0, box.size.height + 4)), [
      for (final (name, to) in crumbs.reversed.skip(1)) MenuSpec(name, icon: locIcon(to), onTap: to.isDir || to.isArc ? () => ctl.go(to) : null),
      const MenuSpec.divider(),
      MenuSpec('Type a path…', icon: Icons.keyboard_rounded, onTap: _edit),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.ctl;
    final l = ctl.pane.loc;
    final fit = context.fit;
    if (ctl.editingPath && !_focus.hasFocus && _t.text.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _edit());
    if (!ctl.editingPath) {
      final tap = !l.isDir && !l.isArc
          ? null
          : fit.statusBar && l.isDir
          ? _edit
          : _up;
      return Tooltip(
        message: tap == null ? '' : fit.statusBar ? 'Click to type a path' : 'The folders above',
        child: InkWell(
          onTap: tap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: c.hover,
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: fit.compact ? 2 : 6, vertical: fit.compact ? 0 : 4),
            child: Text(
              ctl.locName(l),
              key: const ValueKey('fm-title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: fit.compact ? (fit.short ? 21 : 32) : 19, height: 1.2, letterSpacing: fit.compact ? -.5 : -.2, fontWeight: FontWeight.w700, color: c.ink),
            ),
          ),
        ),
      );
    }
    final Widget inner;
    {
      Future<void> submit(String v) async {
        final files = FmFocus.of(context);
        final ok = await ctl.goToTyped(v);
        files?.requestFocus();
        if (!ok) ctl.say('There’s no folder at “$v”.', error: true);
        ctl.editingPath = false;
        _t.clear();
        if (mounted) setState(() {});
      }

      inner = RawAutocomplete<String>(
        textEditingController: _t,
        focusNode: _focus,
        // Not for the path that's there already, only for what's typed.
        optionsBuilder: (v) async => v.text == _was ? const [] : _last = await ctl.suggest(v.text),
        onSelected: submit,
        fieldViewBuilder: (context, t, focus, _) => Focus(
          onKeyEvent: (_, e) {
            // Tab fills in the first folder, ready to type on.
            if (e is! KeyDownEvent) return KeyEventResult.ignored;
            if (e.logicalKey == LogicalKeyboardKey.escape) {
              FmFocus.of(context)?.requestFocus();
              return KeyEventResult.handled;
            }
            if (e.logicalKey != LogicalKeyboardKey.tab || _last.isEmpty) return KeyEventResult.ignored;
            final to = '${_last.first}${p.separator}';
            t.value = TextEditingValue(text: to, selection: TextSelection.collapsed(offset: to.length));
            return KeyEventResult.handled;
          },
          child: TextField(
            key: const ValueKey('path-field'),
            controller: t,
            focusNode: focus,
            style: TextStyle(fontSize: 15, color: c.ink),
            decoration: const InputDecoration.collapsed(hintText: null),
            onSubmitted: submit,
          ),
        ),
        optionsViewBuilder: (context, pick, options) => Align(
          alignment: Alignment.topLeft,
          child: Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Material(
              key: const ValueKey('path-options'),
              color: c.float,
              elevation: 8,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
                side: BorderSide(color: c.line),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 420, maxHeight: 300),
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(5),
                  children: [
                    for (final o in options)
                      InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: () => pick(o),
                        child: Container(
                          height: context.tall(context.fit.compact ? 48 : 34),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              Icon(Icons.folder_rounded, size: 18, color: c.folder),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(o, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.ink)),
                              ),
                            ],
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
    return Container(
      height: groupHeight(context),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(12), border: Border.all(color: c.acc.withValues(alpha: .6), width: 2.5)),
      child: Row(
        children: [
          Icon(Icons.folder_rounded, size: 20, color: c.folder),
          const SizedBox(width: 8),
          Expanded(child: ClipRect(child: inner)),
        ],
      ),
    );
  }
}

/// The folders down to the open one, in the status bar. Each can be clicked and dropped on.
class Crumbs extends StatelessWidget {
  final FmController ctl;
  final Future<void> Function(List<String> paths, String dir) onDrop;
  const Crumbs({super.key, required this.ctl, required this.onDrop});
  @override
  Widget build(BuildContext context) {
    final c = context.fm, l = ctl.pane.loc, crumbs = ctl.crumbs(l);
    IconData icon(int i, Loc to) => !to.isDir
        ? locIcon(to)
        : p.equals(to.path!, ctl.home)
        ? Icons.home_rounded
        : i == 0
        ? Icons.storage_rounded
        : Icons.folder_rounded;
    return LayoutBuilder(
      builder: (context, box) {
        // As many folders as fit, the open one always; the rest are behind "…".
        const style = TextStyle(fontSize: 13);
        final scaler = MediaQuery.textScalerOf(context);
        double wide(String t) {
          final tp = TextPainter(text: TextSpan(text: t, style: DefaultTextStyle.of(context).style.merge(style)), textScaler: scaler, textDirection: TextDirection.ltr, maxLines: 1)..layout();
          final w = tp.width;
          tp.dispose();
          return w.clamp(0.0, 150.0) + 37;
        }

        var used = wide(crumbs.last.$1), first = crumbs.length - 1;
        while (first > 0 && used + wide(crumbs[first - 1].$1) + 17 + (first > 1 ? wide('…') + 17 : 0) <= box.maxWidth) {
          first--;
          used += wide(crumbs[first].$1) + 17;
        }
        final more = first > 0 && box.maxWidth > 110;
        return Row(
          children: [
            if (more) _Crumb(label: '…', tooltip: crumbs.take(first).map((e) => e.$1).join(' › '), onTap: () => ctl.go(crumbs[first - 1].$2)),
            for (final (i, (name, to)) in crumbs.indexed.skip(first)) ...[
              if (i > first || more) Icon(Icons.chevron_right_rounded, size: 17, color: c.faint),
              Flexible(
                flex: i == crumbs.length - 1 ? 1000 : 1,
                child: !to.isDir
                    ? _Crumb(label: name, icon: icon(i, to), last: i == crumbs.length - 1, onTap: to.isArc ? () => ctl.go(to) : null)
                    : FmDropTarget(
                        dir: to.path,
                        accepts: (d) => d.paths.every((x) => !p.equals(p.dirname(x), to.path!) && !p.equals(x, to.path!)),
                        onDrop: (d) => onDrop(d.paths, to.path!),
                        builder: (context, dropping) => _Crumb(label: name, icon: icon(i, to), last: i == crumbs.length - 1, dropping: dropping, onTap: () => ctl.go(to)),
                      ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Crumb extends StatelessWidget {
  final String label;
  final String? tooltip;
  final IconData? icon;
  final bool dropping, last;
  final VoidCallback? onTap;
  const _Crumb({required this.label, this.icon, this.tooltip, this.dropping = false, this.last = false, this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final w = Material(
      color: dropping ? c.drop : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        hoverColor: c.hover,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 190),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[Icon(icon, size: 17, color: c.acc), const SizedBox(width: 6)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: last ? c.ink : c.mut),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? w : Tooltip(message: tooltip!, child: w);
  }
}

class SearchBox extends StatefulWidget {
  final FmController ctl;
  final FocusNode focus;
  final double width;

  /// On narrow windows the box is just a search button until it's used.
  final bool open;
  const SearchBox({super.key, required this.ctl, required this.focus, required this.width, required this.open});
  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  final _t = TextEditingController();
  PaneState? _for;

  @override
  void initState() {
    super.initState();
    widget.focus.addListener(_onFocus);
  }

  void _onFocus() {
    // The window makes room for the box on narrow windows.
    if (mounted) widget.ctl.poke();
  }

  @override
  void dispose() {
    widget.focus.removeListener(_onFocus);
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.ctl;
    final pn = ctl.pane, fit = context.fit, focus = widget.focus.hasFocus;

    if (_for != pn || (_t.text != pn.query && !widget.focus.hasFocus)) {
      _for = pn;
      _t.text = pn.query;
    }
    if (!widget.open) return TbGroup([TbButton(icon: Icons.search_rounded, tooltip: 'Search (${shownKeys('Ctrl+F')})', onTap: pn.loc.hasFiles ? widget.focus.requestFocus : null)]);
    return Container(
      width: widget.width,
      height: fit.compact ? context.tall(44) : groupHeight(context),
      padding: const EdgeInsets.only(left: 13, right: 6),
      decoration: BoxDecoration(
        color: fit.compact ? c.hover : c.group,
        borderRadius: BorderRadius.circular(fit.compact ? 14 : 40),
        border: Border.all(color: focus ? c.acc.withValues(alpha: .6) : (fit.compact ? Colors.transparent : c.groupLine), width: focus ? 2.5 : 1),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: c.mut),
          const SizedBox(width: 7),
          Expanded(
            child: TextField(
              key: const ValueKey('search-field'),
              controller: _t,
              focusNode: widget.focus,
              enabled: pn.loc.hasFiles,
              style: TextStyle(fontSize: fit.compact ? 16.5 : 15, color: c.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: fit.compact ? 'Search ${ctl.locName(pn.loc)}' : 'Search',
                hintMaxLines: 1,
                hintStyle: TextStyle(fontSize: fit.compact ? 16.5 : 15, color: c.faint, overflow: TextOverflow.ellipsis),
              ),
              onChanged: ctl.setQuery,
              onSubmitted: (_) => FocusScope.of(context).unfocus(),
            ),
          ),
          if (pn.query.isNotEmpty)
            InkWell(
              onTap: () {
                _t.clear();
                ctl.clearSearch();
              },
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Icon(Icons.close_rounded, size: 17, color: c.mut, semanticLabel: 'Clear search'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Under the toolbar while searching: where to look.
class SearchScope extends StatelessWidget {
  final FmController ctl;
  const SearchScope({super.key, required this.ctl});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final pn = ctl.pane;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FmChip('This folder', on: !pn.deep, onTap: () => ctl.setDeep(false)),
                if (pn.loc.isDir) FmChip('Subfolders too', on: pn.deep && !pn.everywhere, onTap: () => ctl.setDeep(true)),
                FmChip('Everywhere', on: pn.everywhere, onTap: () => ctl.setSearch(deep: true, everywhere: true)),
                if (pn.deep) FmChip('In the text of files', on: pn.inFiles, onTap: () => ctl.setSearch(inFiles: !pn.inFiles)),
                _Pick('Kind', FindKind.values, pn.filter.kind, (k) => k.label, (k) => ctl.setSearch(filter: pn.filter.copyWith(kind: k))),
                _Pick('Date', FindDate.values, pn.filter.date, (k) => k.label, (k) => ctl.setSearch(filter: pn.filter.copyWith(date: k))),
                if (pn.loc.isDir && (pn.query.trim().isNotEmpty || !pn.filter.isEmpty)) FmChip('Save search', on: false, onTap: ctl.saveSearch),
                _Pick('Size', FindSize.values, pn.filter.size, (k) => k.label, (k) => ctl.setSearch(filter: pn.filter.copyWith(size: k))),
                if (pn.searching) SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.acc)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text('${pn.visible.length} found', style: TextStyle(fontSize: 13, color: c.mut)),
        ],
      ),
    );
  }
}

/// A filter that opens a menu; the first choice means "any".
class _Pick<T> extends StatelessWidget {
  final String name;
  final List<T> all;
  final T now;
  final String Function(T v) label;
  final void Function(T v) onPick;
  const _Pick(this.name, this.all, this.now, this.label, this.onPick);
  @override
  Widget build(BuildContext context) => FmChip(
    '${label(now)} ▾',
    on: now != all.first,
    onTap: () {
      final box = context.findRenderObject() as RenderBox;
      showFmMenu(context, box.localToGlobal(Offset(0, box.size.height + 4)), [for (final v in all) MenuSpec(label(v), checked: v == now, onTap: () => onPick(v))]);
    },
  );
}

// ------------------------------------------------------------------ status bar, toast, copy queue

/// The bar at the bottom: the path on the left, counts and free space on the right.
class StatusBar extends StatelessWidget {
  final Widget path;
  final List<Widget> right;
  const StatusBar({super.key, required this.path, this.right = const []});
  @override
  Widget build(BuildContext context) {
    final c = context.fm, short = context.fit.short;
    return Container(
      height: context.tall(short ? 32 : 40),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: 13, color: c.mut),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              Expanded(child: path),
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: box.maxWidth * .62),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final w in right)
                      Flexible(
                        child: Padding(padding: const EdgeInsets.only(left: 16), child: w),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ToastView extends StatelessWidget {
  final Toast toast;
  final VoidCallback onUndo;
  final VoidCallback onClose;
  const ToastView({super.key, required this.toast, required this.onUndo, required this.onClose});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final bg = c.light ? const Color(0xFF1D1D1F) : const Color(0xFFECECEE);
    final fg = c.light ? Colors.white : const Color(0xFF1D1D1F);
    return Material(
      key: const ValueKey('fm-toast'),
      color: bg,
      elevation: 6,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 7, 8, 7),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (toast.error)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(Icons.error_rounded, size: 18, color: c.err),
              ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Text(toast.text, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: fg)),
              ),
            ),
            if (toast.undo || toast.action != null)
              TextButton(
                onPressed: toast.action != null ? toast.onAction : onUndo,
                child: Text(
                  toast.action ?? 'Undo',
                  style: TextStyle(color: c.light ? const Color(0xFF64B5FF) : c.acc, fontWeight: FontWeight.w600),
                ),
              ),
            IconButton(
              onPressed: onClose,
              iconSize: 17,
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close_rounded, color: fg.withValues(alpha: .7)),
              tooltip: 'Dismiss',
            ),
          ],
        ),
      ),
    );
  }
}

/// Copies and moves in progress, bottom right: progress, pause and cancel.
class JobsView extends StatelessWidget {
  final List<FileJob> jobs;
  const JobsView({super.key, required this.jobs});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final j in jobs)
          ListenableBuilder(
            listenable: j,
            builder: (context, _) => Container(
              constraints: const BoxConstraints(maxWidth: 350),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: c.float,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.line),
                boxShadow: c.shadow,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          j.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                        ),
                      ),
                      TbButton(icon: j.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: j.paused ? 'Resume' : 'Pause', height: 32, onTap: j.paused ? j.resume : j.pause),
                      TbButton(icon: Icons.close_rounded, tooltip: 'Cancel', height: 32, onTap: j.cancel),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: j.waiting ? 0 : j.total > 0 ? j.fraction : null, minHeight: 5, backgroundColor: c.line, color: c.acc),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    j.paused
                        ? 'Paused'
                        : j.waiting
                        ? 'Waits until the other copy is done'
                        : ['${fileSizeShort(j.done)} of ${fileSizeShort(j.total)}', if (j.speed > 0) '${fileSizeShort(j.speed.round())}/s', if (j.left case final t?) timeLeft(t) else if (j.current.isNotEmpty) j.current].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: c.mut),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// "about 2 min left".
String timeLeft(Duration t) {
  if (t.inSeconds < 5) return 'a few seconds left';
  if (t.inSeconds < 60) return '${(t.inSeconds / 5).ceil() * 5} s left';
  if (t.inMinutes < 60) return 'about ${(t.inSeconds / 60).round()} min left';
  final h = t.inMinutes ~/ 60, m = t.inMinutes % 60;
  return 'about $h h${m == 0 ? '' : ' $m min'} left';
}

String fileSizeShort(int b) {
  if (b < 1 << 20) return '${(b / 1024).round()} KB';
  if (b < 1 << 30) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
}

/// The phone layout's navigation, floating over the files: Files, Recent, Nearby and Settings.
class BottomNav extends StatelessWidget {
  final FmController ctl;
  final bool nearby, placesOpen;

  /// Null hides the Cloud tab; true puts a dot on it, while something uploads.
  final bool? cloudBusy;
  final VoidCallback onPlaces;
  const BottomNav({super.key, required this.ctl, required this.nearby, required this.placesOpen, required this.onPlaces, this.cloudBusy});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final l = ctl.pane.loc;
    final tiny = context.fit.tiny;
    final files = l.isDir || l.isArc || l.kind == 'trash' || const {'network', 'pc', 'space', 'activity'}.contains(l.app) || (l.app?.startsWith('device:') ?? false);
    Widget item(IconData off, IconData on, String label, bool here, VoidCallback tap, {bool dot = false}) => Expanded(
      child: Semantics(
        button: true,
        selected: here,
        label: label,
        excludeSemantics: true,
        child: Material(
          color: here ? c.here : Colors.transparent,
          borderRadius: BorderRadius.circular(28),
          child: InkWell(
            key: ValueKey('nav-$label'),
            borderRadius: BorderRadius.circular(28),
            onTap: tap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge(isLabelVisible: dot, smallSize: 8, backgroundColor: c.acc, child: Icon(here ? on : off, size: 26, color: here ? c.acc : c.mut)),
                if (!tiny) ...[
                  const SizedBox(height: 1),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: here ? c.acc : c.mut),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return SizedBox(
      key: const ValueKey('bottom-nav'),
      height: height(context),
      child: FloatBox(
        radius: height(context) / 2,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              item(Icons.folder_outlined, Icons.folder_rounded, 'Files', files && !placesOpen, onPlaces),
              item(Icons.schedule_rounded, Icons.schedule_rounded, 'Recent', l == const Loc.recent(), () => ctl.go(const Loc.recent())),
              if (nearby) item(Icons.cell_tower_rounded, Icons.cell_tower_rounded, 'Nearby', l == const Loc.app('nearby'), () => ctl.go(const Loc.app('nearby'))),
              if (cloudBusy case final busy?) item(Icons.cloud_outlined, Icons.cloud_rounded, 'Cloud', l == const Loc.app('cloud'), () => ctl.go(const Loc.app('cloud')), dot: busy),
              item(Icons.settings_outlined, Icons.settings_rounded, 'Settings', l == const Loc.app('settings'), () => ctl.go(const Loc.app('settings'))),
            ],
          ),
        ),
      ),
    );
  }

  static double height(BuildContext context) => context.fit.tiny ? 50 : 50 + context.tall(16);

  /// What lists leave free at their end, so nothing stays hidden behind the bar.
  static double room(BuildContext context) => context.fit.compact ? height(context) + (context.fit.tiny ? 12 : 22) : 0;
}
