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
import 'fm_theme.dart';
import 'fm_views.dart' show FmFocus;
import 'fm_widgets.dart';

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
  const TabStrip({super.key, required this.ctl, required this.onDrop});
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
      MenuSpec('New tab', icon: Icons.add_rounded, shortcut: 'Ctrl+T', onTap: () => ctl.newTab()),
      MenuSpec(ctl.tabs[i].pinned ? 'Unpin tab' : 'Pin tab', icon: Icons.push_pin_outlined, onTap: () => ctl.togglePinned(i)),
      MenuSpec('Duplicate tab', icon: Icons.content_copy_rounded, onTap: () => ctl.newTab(ctl.tabs[i].pane.loc)),
      const MenuSpec.divider(),
      MenuSpec('Close tab', icon: Icons.close_rounded, shortcut: 'Ctrl+W', onTap: ctl.tabs.length > 1 ? () => ctl.closeTab(i) : null),
      MenuSpec('Close other tabs', onTap: ctl.tabs.length > 1 ? () => ctl.closeOtherTabs(i) : null),
      MenuSpec('Close tabs to the left', onTap: i > 0 ? () => ctl.closeTabs((x) => x < i) : null),
      MenuSpec('Close tabs to the right', onTap: i < ctl.tabs.length - 1 ? () => ctl.closeTabs((x) => x > i) : null),
      MenuSpec('Reopen closed tab', icon: Icons.restore_rounded, shortcut: 'Ctrl+Shift+T', onTap: ctl.canReopenTab ? ctl.reopenTab : null),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.ctl;
    final fit = context.fit;
    final barH = context.tall(fit.short ? 30 : fit.compact ? 36 : 42), tabH = barH - (fit.short ? 4 : fit.compact ? 5 : 7);
    return Container(
      height: barH,
      padding: EdgeInsets.only(left: fit.compact ? 4 : 10),
      decoration: BoxDecoration(
        color: c.side,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: ListView(
              key: const PageStorageKey('fm-tabs'),
              scrollDirection: Axis.horizontal,
              shrinkWrap: true,
              padding: EdgeInsets.only(top: barH - tabH - 1),
              children: [
                for (final (i, t) in ctl.tabs.indexed)
                  FmDropTarget(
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
                      height: tabH,
                      maxWidth: fit.compact ? 130 : 200,
                      key: ValueKey('tab-$i'),
                      label: ctl.locName(t.pane.loc),
                      icon: t.pinned ? Icons.push_pin_rounded : locIcon(t.pane.loc),
                      current: i == ctl.tab,
                      dropping: dropping,
                      canClose: ctl.tabs.length > 1 && !t.pinned,
                      onTap: () => ctl.selectTab(i),
                      onClose: () => ctl.closeTab(i),
                      onMenu: (at) => _menu(i, at),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: _TabPlus(size: tabH, onTap: () => ctl.newTab()),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _TabPlus extends StatelessWidget {
  final double size;
  final VoidCallback onTap;
  const _TabPlus({required this.size, required this.onTap});
  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'New tab (Ctrl+T)',
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: SizedBox(
        width: context.fit.compact ? Breakpoints.finger : 34,
        height: size,
        child: Icon(Icons.add_rounded, size: 18, color: context.fm.mut, semanticLabel: 'New tab'),
      ),
    ),
  );
}

class _Tab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool current, dropping, canClose;
  final VoidCallback onTap, onClose;
  final void Function(Offset at) onMenu;
  final double height, maxWidth;
  const _Tab({
    this.height = 35,
    this.maxWidth = 200,
    super.key,
    required this.label,
    required this.icon,
    required this.current,
    required this.dropping,
    required this.canClose,
    required this.onTap,
    required this.onClose,
    required this.onMenu,
  });
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return GestureDetector(
      onSecondaryTapDown: (d) => onMenu(d.globalPosition),
      onTertiaryTapUp: canClose ? (_) => onClose() : null,
      child: Material(
        color: dropping ? c.drop : (current ? c.bg : Colors.transparent),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
        child: InkWell(
          onTap: onTap,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
          hoverColor: c.hover,
          child: Container(
            height: height,
            constraints: BoxConstraints(maxWidth: maxWidth),
            padding: const EdgeInsets.only(left: 12, right: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: current ? c.ink : c.mut),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12.5, color: current ? c.ink : c.mut),
                  ),
                ),
                if (canClose)
                  InkWell(
                    onTap: onClose,
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(3),
                      child: Icon(Icons.close_rounded, size: 14, color: c.mut, semanticLabel: 'Close tab'),
                    ),
                  )
                else
                  const SizedBox(width: 6),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ path and search

class PathBar extends StatefulWidget {
  final FmController ctl;
  final Future<void> Function(List<String> paths, String dir) onDrop;
  const PathBar({super.key, required this.ctl, required this.onDrop});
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

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.ctl;
    final l = ctl.pane.loc;
    if (ctl.editingPath && !_focus.hasFocus && _t.text.isEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _edit());
    final Widget inner;
    if (ctl.editingPath) {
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
            style: TextStyle(fontSize: 12.5, color: c.ink),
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
              color: c.light ? c.bg : c.bar,
              elevation: 8,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(9),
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
                          height: context.tall(context.fit.compact ? Breakpoints.finger : 30),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Row(
                            children: [
                              Icon(Icons.folder_rounded, size: 16, color: c.folder),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(o, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.ink)),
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
    } else {
      final crumbs = ctl.crumbs(l);
      inner = LayoutBuilder(
        builder: (context, box) {
          // As many folders as fit, the open one always; the rest are behind "…".
          final style = TextStyle(fontSize: 12.5, color: c.ink), scaler = MediaQuery.textScalerOf(context);
          double wide(String t) {
            final tp = TextPainter(text: TextSpan(text: t, style: DefaultTextStyle.of(context).style.merge(style)), textScaler: scaler, textDirection: TextDirection.ltr, maxLines: 1)..layout();
            final w = tp.width;
            tp.dispose();
            return w.clamp(0.0, 160.0) + 14;
          }

          var used = wide(crumbs.last.$1), first = crumbs.length - 1;
          while (first > 0 && used + wide(crumbs[first - 1].$1) + 15 + (first > 1 ? wide('…') + 15 : 0) <= box.maxWidth - 24) {
            first--;
            used += wide(crumbs[first].$1) + 15;
          }
          final room = math.max(0.0, box.maxWidth - (first > 0 ? wide('…') + 15 : 0));
          return Row(
            children: [
              if (first > 0 && box.maxWidth > 90)
                _Crumb(label: '…', tooltip: crumbs.take(first).map((e) => e.$1).join(' › '), onTap: () => ctl.go(crumbs[first - 1].$2)),
              for (final (i, (name, to)) in crumbs.indexed.skip(first)) ...[
                if (i > first || first > 0) Icon(Icons.chevron_right_rounded, size: 15, color: c.faint),
                Flexible(
                  flex: i == crumbs.length - 1 ? 1000 : 0,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: room),
                    child: !to.isDir
                        ? _Crumb(label: name, onTap: to.isArc ? () => ctl.go(to) : null)
                        : FmDropTarget(
                            dir: to.path,
                            accepts: (d) => d.paths.every((x) => !p.equals(p.dirname(x), to.path!) && !p.equals(x, to.path!)),
                            onDrop: (d) => widget.onDrop(d.paths, to.path!),
                            builder: (context, dropping) => _Crumb(label: name, dropping: dropping, onTap: () => ctl.go(to)),
                          ),
                  ),
                ),
              ],
              Expanded(
                child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: l.isDir ? _edit : null, child: const SizedBox(height: 28)),
              ),
            ],
          );
        },
      );
    }
    return Container(
      height: barHeight(context),
      padding: const EdgeInsets.only(left: 8, right: 4),
      decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(7)),
      child: Row(
        children: [
          Icon(locIcon(l), size: 16, color: c.mut),
          const SizedBox(width: 4),
          Expanded(child: ClipRect(child: inner)),
        ],
      ),
    );
  }
}

/// The path bar and the search box.
double barHeight(BuildContext context) => context.tall(context.fit.short ? 28 : context.fit.compact ? 40 : 34);

class _Crumb extends StatelessWidget {
  final String label;
  final String? tooltip;
  final bool dropping;
  final VoidCallback? onTap;
  const _Crumb({required this.label, this.tooltip, this.dropping = false, this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final w = Material(
      color: dropping ? c.drop : Colors.transparent,
      borderRadius: BorderRadius.circular(5),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        hoverColor: c.s2,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 160),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: c.ink),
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
    final pn = ctl.pane;

    if (_for != pn || (_t.text != pn.query && !widget.focus.hasFocus)) {
      _for = pn;
      _t.text = pn.query;
    }
    if (!widget.open) return TbButton(icon: Icons.search_rounded, tooltip: 'Search (Ctrl+F)', onTap: pn.loc.hasFiles ? widget.focus.requestFocus : null);
    return Container(
      width: widget.width,
      height: barHeight(context),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(7)),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 16, color: c.mut),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              key: const ValueKey('search-field'),
              controller: _t,
              focusNode: widget.focus,
              enabled: pn.loc.hasFiles,
              style: TextStyle(fontSize: 12.5, color: c.ink),
              decoration: InputDecoration(
                isCollapsed: true,
                border: InputBorder.none,
                hintText: 'Search ${ctl.locName(pn.loc)}',
                hintMaxLines: 1,
                hintStyle: TextStyle(fontSize: 12.5, color: c.faint, overflow: TextOverflow.ellipsis),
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
                child: Icon(Icons.close_rounded, size: 15, color: c.mut, semanticLabel: 'Clear search'),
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
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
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
          Text('${pn.visible.length} found', style: TextStyle(fontSize: 12, color: c.mut)),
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

class StatusBar extends StatelessWidget {
  final List<Widget> left;
  final List<Widget> right;
  const StatusBar({super.key, required this.left, this.right = const []});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final style = TextStyle(fontSize: 11.5, color: c.mut);
    return Container(
      height: context.tall(26),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: c.bar,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: DefaultTextStyle.merge(
        style: style,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        child: IconTheme(
          data: IconThemeData(size: 13, color: c.mut),
          child: Row(
            children: [
              Expanded(
                child: ClipRect(
                  child: Row(
                    children: [
                      for (final w in left)
                        Flexible(
                          child: Padding(padding: const EdgeInsets.only(right: 14), child: w),
                        ),
                    ],
                  ),
                ),
              ),
              for (final w in right) Padding(padding: const EdgeInsets.only(left: 14), child: w),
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
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 6, 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (toast.error)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(Icons.error_rounded, size: 16, color: c.err),
              ),
            Flexible(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Text(toast.text, maxLines: 4, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: fg)),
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
              iconSize: 15,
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
              constraints: const BoxConstraints(maxWidth: 320),
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.light ? Colors.white : c.bar,
                borderRadius: BorderRadius.circular(12),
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
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: c.ink),
                        ),
                      ),
                      TbButton(icon: j.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: j.paused ? 'Resume' : 'Pause', height: 26, onTap: j.paused ? j.resume : j.pause),
                      TbButton(icon: Icons.close_rounded, tooltip: 'Cancel', height: 26, onTap: j.cancel),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(value: j.total > 0 ? j.fraction : null, minHeight: 5, backgroundColor: c.line, color: c.acc),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    j.paused
                        ? 'Paused'
                        : ['${fileSizeShort(j.done)} of ${fileSizeShort(j.total)}', if (j.speed > 0) '${fileSizeShort(j.speed.round())}/s', if (j.left case final t?) timeLeft(t) else if (j.current.isNotEmpty) j.current].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, color: c.mut),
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

/// The phone layout's navigation: Files, Recent, Nearby and Settings.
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
        child: InkWell(
          key: ValueKey('nav-$label'),
          onTap: tap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: context.layoutAnim,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                decoration: BoxDecoration(color: here ? c.sel : Colors.transparent, borderRadius: BorderRadius.circular(14)),
                child: Badge(isLabelVisible: dot, smallSize: 7, backgroundColor: c.acc, child: Icon(here ? on : off, size: 22, color: here ? c.acc : c.mut)),
              ),
              if (!tiny) ...[
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: here ? c.ink : c.mut),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return Container(
      key: const ValueKey('bottom-nav'),
      height: tiny ? 46 : 44 + context.tall(16),
      decoration: BoxDecoration(
        color: c.side,
        border: Border(top: BorderSide(color: c.line)),
      ),
      child: Material(
        type: MaterialType.transparency,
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
    );
  }
}
