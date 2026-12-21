import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/ops.dart';
import 'controller.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

IconData locIcon(Loc l) => switch (l.kind) {
  'recent' => Icons.schedule_rounded,
  'trash' => Icons.delete_outline_rounded,
  'app' => switch (l.app) {
    'nearby' => Icons.cell_tower_rounded,
    'activity' => Icons.swap_vert_rounded,
    'backup' => Icons.backup_rounded,
    'devices' => Icons.devices_rounded,
    'auto' => Icons.bolt_rounded,
    'settings' => Icons.settings_rounded,
    _ => Icons.devices_other_rounded,
  },
  _ => Icons.folder_rounded,
};

// ------------------------------------------------------------------ tabs

class TabStrip extends StatefulWidget {
  final FmController ctl;
  final Future<void> Function(List<String> paths, String dir) onDrop;
  final bool compact;
  const TabStrip({super.key, required this.ctl, required this.onDrop, this.compact = false});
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
      MenuSpec('Duplicate tab', icon: Icons.content_copy_rounded, onTap: () => ctl.newTab(ctl.tabs[i].pane.loc)),
      const MenuSpec.divider(),
      MenuSpec('Close tab', icon: Icons.close_rounded, shortcut: 'Ctrl+W', onTap: ctl.tabs.length > 1 ? () => ctl.closeTab(i) : null),
      MenuSpec('Close other tabs', onTap: ctl.tabs.length > 1 ? () => ctl.closeOtherTabs(i) : null),
      MenuSpec('Reopen closed tab', icon: Icons.restore_rounded, shortcut: 'Ctrl+Shift+T', onTap: ctl.canReopenTab ? ctl.reopenTab : null),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.ctl;
    return Container(
      height: widget.compact ? 36 : 42,
      padding: EdgeInsets.only(left: 10, top: widget.compact ? 5 : 7),
      decoration: BoxDecoration(
        color: c.side,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Flexible(
            child: ListView(
              scrollDirection: Axis.horizontal,
              shrinkWrap: true,
              children: [
                for (final (i, t) in ctl.tabs.indexed)
                  DragTarget<FmDrag>(
                    onWillAcceptWithDetails: (d) {
                      // Hovering a dragged file over a tab opens it.
                      _spring?.cancel();
                      _spring = Timer(const Duration(milliseconds: 600), () => ctl.selectTab(i));
                      return t.pane.loc.isDir;
                    },
                    onLeave: (_) => _spring?.cancel(),
                    onAcceptWithDetails: (d) {
                      _spring?.cancel();
                      widget.onDrop(d.data.paths, t.pane.loc.path!);
                    },
                    builder: (context, cand, _) => _Tab(
                      height: widget.compact ? 30 : 35,
                      key: ValueKey('tab-$i'),
                      label: ctl.locName(t.pane.loc),
                      icon: locIcon(t.pane.loc),
                      current: i == ctl.tab,
                      dropping: cand.isNotEmpty,
                      canClose: ctl.tabs.length > 1,
                      onTap: () => ctl.selectTab(i),
                      onClose: () => ctl.closeTab(i),
                      onMenu: (at) => _menu(i, at),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 3, left: 2),
            child: TbButton(icon: Icons.add_rounded, tooltip: 'New tab (Ctrl+T)', height: 30, onTap: () => ctl.newTab()),
          ),
          const Spacer(),
        ],
      ),
    );
  }
}

class _Tab extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool current, dropping, canClose;
  final VoidCallback onTap, onClose;
  final void Function(Offset at) onMenu;
  final double height;
  const _Tab({
    this.height = 35,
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
            constraints: const BoxConstraints(maxWidth: 200),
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
      inner = TextField(
        key: const ValueKey('path-field'),
        controller: _t,
        focusNode: _focus,
        style: TextStyle(fontSize: 12.5, color: c.ink),
        decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.symmetric(vertical: 9)),
        onSubmitted: (v) async {
          final ok = await ctl.goToTyped(v);
          if (!ok) ctl.say('There’s no folder at “$v”.', error: true);
          ctl.editingPath = false;
          _t.clear();
          if (mounted) setState(() {});
        },
      );
    } else {
      final crumbs = l.isDir ? ctl.crumbs(l.path!) : [(ctl.locName(l), '')];
      final shown = crumbs.length > 4 ? crumbs.sublist(crumbs.length - 3) : crumbs;
      inner = Row(
        children: [
          if (shown.length < crumbs.length) _Crumb(label: '…', tooltip: crumbs.take(crumbs.length - 3).map((e) => e.$1).join(' › '), onTap: () => ctl.go(Loc.dir(crumbs[crumbs.length - 4].$2))),
          for (final (i, (name, path)) in shown.indexed) ...[
            if (i > 0 || shown.length < crumbs.length) Icon(Icons.chevron_right_rounded, size: 15, color: c.faint),
            path.isEmpty
                ? _Crumb(label: name)
                : DragTarget<FmDrag>(
                    onWillAcceptWithDetails: (d) => d.data.paths.every((x) => !p.equals(p.dirname(x), path) && !p.equals(x, path)),
                    onAcceptWithDetails: (d) => widget.onDrop(d.data.paths, path),
                    builder: (context, cand, _) => _Crumb(label: name, dropping: cand.isNotEmpty, onTap: () => ctl.go(Loc.dir(path))),
                  ),
          ],
          Expanded(
            child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: l.isDir ? _edit : null, child: const SizedBox(height: 34)),
          ),
        ],
      );
    }
    return Container(
      height: 34,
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

  /// On narrow windows the box is just a search button until it's clicked.
  final bool collapses;
  const SearchBox({super.key, required this.ctl, required this.focus, this.width = 220, this.collapses = false});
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
    if (mounted) setState(() {});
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
    final collapsed = widget.collapses && !widget.focus.hasFocus && pn.query.isEmpty;
    if (collapsed) {
      return TbButton(icon: Icons.search_rounded, tooltip: 'Search (Ctrl+F)', height: 34, onTap: pn.loc.hasFiles ? widget.focus.requestFocus : null);
    }
    if (_for != pn || (_t.text != pn.query && !widget.focus.hasFocus)) {
      _for = pn;
      _t.text = pn.query;
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      width: widget.collapses ? 160 : widget.width,
      height: 34,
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
                isDense: true,
                border: InputBorder.none,
                hintText: 'Search ${ctl.locName(pn.loc)}',
                hintStyle: TextStyle(fontSize: 12.5, color: c.faint),
                contentPadding: const EdgeInsets.symmetric(vertical: 9),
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
              child: Icon(Icons.close_rounded, size: 15, color: c.mut, semanticLabel: 'Clear search'),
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
    Widget chip(String label, bool on, VoidCallback tap) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: Material(
        color: on ? c.sel : Colors.transparent,
        shape: StadiumBorder(side: BorderSide(color: on ? c.selBorder : c.line)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: tap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Text(label, style: TextStyle(fontSize: 11.5, color: on ? c.ink : c.mut)),
          ),
        ),
      ),
    );
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        children: [
          Text('Search in:', style: TextStyle(fontSize: 12, color: c.mut)),
          const SizedBox(width: 8),
          chip('This folder', !pn.deep, () => ctl.setDeep(false)),
          if (pn.loc.isDir) chip('Subfolders too', pn.deep, () => ctl.setDeep(true)),
          if (pn.searching) SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: c.acc)),
          const Spacer(),
          Text('${pn.visible.length} found', style: TextStyle(fontSize: 12, color: c.mut)),
        ],
      ),
    );
  }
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
      height: 26,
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
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Text(toast.text, style: TextStyle(fontSize: 13, color: fg)),
            ),
            if (toast.undo)
              TextButton(
                onPressed: onUndo,
                child: Text(
                  'Undo',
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
              width: 320,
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
                    j.paused ? 'Paused' : '${fileSizeShort(j.done)} of ${fileSizeShort(j.total)}${j.current.isEmpty ? '' : ' · ${j.current}'}',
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

String fileSizeShort(int b) {
  if (b < 1 << 20) return '${(b / 1024).round()} KB';
  if (b < 1 << 30) return '${(b / (1 << 20)).toStringAsFixed(1)} MB';
  return '${(b / (1 << 30)).toStringAsFixed(1)} GB';
}
