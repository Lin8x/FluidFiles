import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../files/hidden.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_drag.dart';
import 'fm_icons.dart';
import 'fm_status.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// What the views ask the window to do: menus, drops and sending.
abstract class FmHost {
  FmController get ctl;
  void itemMenu(FsItem it, Offset at, PaneState pane);
  void backgroundMenu(Offset at, PaneState pane);
  Future<void> dropPaths(List<String> paths, String dir);

  /// Whether other apps can take these: not what's inside an archive or only in the cloud.
  bool canDragOut(List<String> paths);
  Widget statusCell(FsItem it, {required bool onSel, bool words = true});
  bool get statusColumn;
  int? folderCount(FsItem it);

  /// Columns the person switched off.
  Set<String> get columnsOff;

  /// The colour tag's colour, or null.
  Color? tagOf(FsItem it);

  /// Asks for the access a folder needs (Android), or null when nothing can be asked.
  VoidCallback? get askAccess;
}

/// The columns the Details view shows at this pane width, and how wide they are. Every column
/// shows as long as names keep a readable width; then Kind goes first, then Status, then Date.
class DetailCols {
  final double status, date, size, kind; // 0: hidden
  final bool statusWords;
  const DetailCols({this.status = 116, this.date = 150, this.size = 84, this.kind = 128, this.statusWords = true});
  static DetailCols forWidth(double width, {required bool status, bool compact = false, double text = 1, Set<String> off = const {}}) {
    // Larger text needs wider columns, so fewer fit.
    final w = width / text;
    final c = w >= 760
        ? DetailCols(status: status ? 116 : 0)
        : _fitting(w, status: status, off: off, name: compact ? 240 : 180);
    return DetailCols(status: c.status, date: off.contains('date') ? 0 : c.date * text, size: off.contains('size') ? 0 : c.size * text, kind: off.contains('kind') ? 0 : c.kind * text, statusWords: c.statusWords);
  }

  static DetailCols _fitting(double w, {required bool status, required Set<String> off, required double name}) {
    if (w < 240) return const DetailCols(status: 0, date: 0, size: 0, kind: 0, statusWords: false);
    var left = w - 8 - name - (off.contains('size') ? 0 : 78);
    double take(double col, bool wanted) {
      if (!wanted || left < col) return 0;
      left -= col;
      return col;
    }

    final date = take(124, !off.contains('date')), st = take(46, status), kind = take(104, !off.contains('kind'));
    return DetailCols(status: st, date: date, size: 78, kind: kind, statusWords: false);
  }
}

/// A file's row: a finger tall in the phone layout, and taller with larger text.
double rowHeight(BuildContext context) => context.tall(context.fit.compact ? Breakpoints.finger : engine.settings.theme.roomy ? 36 : 28);

/// The files in one pane, in the chosen view.
class FilesView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const FilesView({super.key, required this.host, required this.pane, required this.active});

  @override
  Widget build(BuildContext context) {
    final ctl = host.ctl;
    final c = context.fm;
    if (pane.loading && pane.visible.isEmpty) {
      return Center(
        child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2, color: c.mut)),
      );
    }
    if (pane.needs case final n?) {
      final (sub, action, onTap) = needsHelp(n);
      return _Empty(icon: Icons.lock_outline_rounded, title: pane.error!, sub: sub, action: action, onAction: onTap);
    }
    if (pane.error != null) {
      return _Empty(
        icon: pane.loc.isArc ? Icons.folder_zip_outlined : Icons.folder_off_rounded,
        title: pane.error!,
        sub: '',
        action: 'Allow access',
        onAction: pane.loc.isArc ? null : host.askAccess,
      );
    }
    if (pane.visible.isEmpty && ctl.view != ViewMode.columns) {
      final searching = pane.query.isNotEmpty;
      return _Background(
        host: host,
        pane: pane,
        child: _Empty(
          icon: searching
              ? Icons.search_off_rounded
              : pane.loc.kind == 'trash'
              ? Icons.delete_outline_rounded
              : Icons.folder_open_rounded,
          title: searching
              ? (pane.searching ? 'Searching…' : 'No matches')
              : pane.loc.kind == 'trash'
              ? 'The Trash is empty'
              : pane.loc.kind == 'recent'
              ? 'Nothing opened recently'
              : 'This folder is empty',
          sub: pane.loc.isDir && !searching ? 'Drop files here to add them.' : '',
        ),
      );
    }
    return switch (ctl.view) {
      ViewMode.details => _DetailsList(host: host, pane: pane, active: active),
      ViewMode.list => _ListView(host: host, pane: pane, active: active),
      ViewMode.icons => _IconsView(host: host, pane: pane, active: active),
      ViewMode.columns => _ColumnsView(host: host, pane: pane, active: active),
      ViewMode.gallery => _GalleryView(host: host, pane: pane, active: active),
    };
  }
}

/// What to do about an Android folder that only opens with Shizuku, and the button for it.
(String, String, VoidCallback) needsHelp(HiddenState s) => switch (s) {
  HiddenState.missing => ('Shizuku, a free app, can open it for FluidFiles without root. Install it, start it with Wireless debugging as it explains, then come back here.', 'Get Shizuku', HiddenFolders.backend.openManager),
  HiddenState.old => ('This version of Shizuku is too old. Update it, start it again, then come back here.', 'Open Shizuku', HiddenFolders.backend.openManager),
  HiddenState.denied => ('FluidFiles isn’t allowed to use Shizuku. Turn it on in Shizuku under Authorized applications.', 'Open Shizuku', HiddenFolders.backend.openManager),
  HiddenState.ask => ('Shizuku is running. Allow FluidFiles to use it, and this folder opens.', 'Allow access', HiddenFolders.backend.ask),
  _ => ('Shizuku isn’t running. Start it, then come back here. If nothing changes, close FluidFiles and open it again. Shizuku has to be started again after the phone restarts.', 'Open Shizuku', HiddenFolders.backend.openManager),
};

class _Empty extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final String? action;
  final VoidCallback? onAction;
  const _Empty({required this.icon, required this.title, required this.sub, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: c.faint),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: c.mut),
            ),
            if (sub.isNotEmpty)
              Text(
                sub,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12.5, color: c.faint),
              ),
            if (onAction != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: FmBtn(action!, primary: true, onTap: onAction),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ shared item behaviour

/// Set by an item's pointer-down so the background underneath knows not to clear the selection.
bool _itemHit = false;

/// Empty space: a click clears the selection, a right-click opens the folder's menu, and
/// files dropped here go into the open folder.
class _Background extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final Widget child;
  const _Background({required this.host, required this.pane, required this.child});

  @override
  Widget build(BuildContext context) {
    final dir = pane.loc.isDir ? pane.loc.path : null;
    final Widget body = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) {
        if (_itemHit) {
          _itemHit = false;
          return;
        }
        if (e.kind == PointerDeviceKind.touch) return;
        if (e.buttons == kSecondaryMouseButton) {
          host.ctl.activate(pane);
          host.backgroundMenu(e.position, pane);
        } else if (!ctrlDown && !shiftDown) {
          host.ctl.clearSelection(pane);
        }
        FocusScope.of(context).requestFocus(FmFocus.of(context));
      },
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        supportedDevices: const {PointerDeviceKind.touch},
        onTap: () => host.ctl.clearSelection(pane),
        onLongPressStart: (d) {
          host.ctl.activate(pane);
          host.backgroundMenu(d.globalPosition, pane);
        },
        child: child,
      ),
    );
    if (dir == null) return body;
    return FmDropTarget(
      dir: dir,
      accepts: (d) => d.paths.every((x) => !p.equals(p.dirname(x), dir) && !p.equals(x, dir)),
      onDrop: (d) => host.dropPaths(d.paths, dir),
      builder: (context, dropping) => Container(
        foregroundDecoration: !dropping
            ? null
            : BoxDecoration(
                border: Border.all(color: context.fm.selBorder, width: 2),
                borderRadius: BorderRadius.circular(8),
              ),
        child: body,
      ),
    );
  }
}

/// The focus node the whole file manager listens to keys on.
class FmFocus extends InheritedWidget {
  final FocusNode node;
  const FmFocus({super.key, required this.node, required super.child});
  static FocusNode? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FmFocus>()?.node;
  @override
  bool updateShouldNotify(FmFocus old) => old.node != node;
}

/// Click, Ctrl/Shift-click, double-click, right-click, dragging and dropping onto folders.
class ItemGestures extends StatefulWidget {
  final FmHost host;
  final PaneState pane;
  final FsItem item;
  final Widget Function(BuildContext context, bool dropping) builder;
  const ItemGestures({super.key, required this.host, required this.pane, required this.item, required this.builder});
  @override
  State<ItemGestures> createState() => _ItemGesturesState();
}

DateTime _lastDown = DateTime(0);
String? _lastDownPath;

class _ItemGesturesState extends State<ItemGestures> {
  bool _pending = false;
  bool _dragged = false;
  bool _out = false; // being dragged by the system

  FmController get ctl => widget.host.ctl;

  /// Touch: a tap opens, or picks once picking has started; touch-and-hold picks and shows
  /// the menu.
  void _tap() {
    final it = widget.item;
    if (ctl.renaming == it.path) return;
    ctl.activate(widget.pane);
    if (ctl.picking) {
      ctl.togglePick(it, on: widget.pane);
    } else {
      ctl.click(it, on: widget.pane);
      ctl.open(it, on: widget.pane);
    }
  }

  void _hold(LongPressStartDetails d) {
    HapticFeedback.selectionClick();
    final had = ctl.picking;
    ctl.pick(widget.item, on: widget.pane);
    if (!had) widget.host.itemMenu(widget.item, d.globalPosition, widget.pane);
  }

  void _down(PointerDownEvent e) {
    _itemHit = true;
    if (e.kind == PointerDeviceKind.touch) return;
    FocusScope.of(context).requestFocus(FmFocus.of(context));
    final it = widget.item;
    if (e.buttons == kSecondaryMouseButton) {
      ctl.ensureSelected(it, on: widget.pane);
      widget.host.itemMenu(it, e.position, widget.pane);
      return;
    }
    if (e.buttons != kPrimaryButton) return;
    final now = DateTime.now();
    final dbl = _lastDownPath == it.path && now.difference(_lastDown) < kDoubleTapTimeout && !ctrlDown && !shiftDown;
    _lastDown = now;
    _lastDownPath = it.path;
    if (dbl) {
      _lastDownPath = null;
      ctl.open(it, on: widget.pane);
      return;
    }
    _dragged = false;
    if (widget.pane.sel.contains(it.path) && !ctrlDown && !shiftDown) {
      // Keep a multiple selection until the button comes up, so it can be dragged together.
      _pending = true;
      ctl.activate(widget.pane);
      widget.pane.focus = it.path;
    } else {
      ctl.click(it, ctrl: ctrlDown, shift: shiftDown, on: widget.pane);
    }
  }

  void _up(PointerUpEvent e) {
    if (_pending && !_dragged) ctl.click(widget.item, on: widget.pane);
    _pending = false;
  }

  List<String> get _paths => widget.pane.sel.contains(widget.item.path) ? widget.pane.selected.map((i) => i.path).toList() : [widget.item.path];

  /// Hands the drag to the system, so the files can go to other windows too.
  bool _dragOut() {
    final paths = _paths;
    if (!SystemDrag.instance.available || !widget.host.canDragOut(paths)) return false;
    _dragged = true;
    _pending = false;
    setState(() => _out = true);
    final c = context.fm;
    unawaited(
      SystemDrag.instance.start(paths, back: c.light ? Colors.white : c.bar, ink: c.ink).whenComplete(() {
        if (mounted) setState(() => _out = false);
      }),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item;
    final pn = widget.pane;
    final c = context.fm;
    final trash = pn.loc.kind == 'trash';
    Widget body(bool dropping) => widget.builder(context, dropping);
    Widget w = it.isDir && !trash
        ? FmDropTarget(
            dir: it.path,
            accepts: (d) => !d.paths.contains(it.path) && d.paths.every((x) => !p.equals(p.dirname(x), it.path) && !p.isWithin(x, it.path)),
            onDrop: (d) => widget.host.dropPaths(d.paths, it.path),
            builder: (context, dropping) => body(dropping),
          )
        : body(false);
    if (ctl.renaming != it.path && !trash) {
      final paths = _paths;
      w = _MouseDraggable(
        dragOut: _dragOut,
        data: FmDrag(paths),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragStarted: () {
          _dragged = true;
          _pending = false;
        },
        feedback: FmTheme(
          c: c,
          child: _DragFeedback(item: it, count: paths.length),
        ),
        childWhenDragging: Opacity(opacity: .5, child: w),
        child: Opacity(opacity: _out ? .5 : 1, child: w),
      );
    }
    return Listener(
      onPointerDown: _down,
      onPointerUp: _up,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        supportedDevices: const {PointerDeviceKind.touch},
        onTap: _tap,
        onLongPressStart: _hold,
        child: Semantics(
          selected: pn.sel.contains(it.path),
          child: MouseRegion(cursor: SystemMouseCursors.basic, child: w),
        ),
      ),
    );
  }
}

/// Dragging with a mouse, pen or trackpad; a finger scrolls instead.
class _MouseDraggable extends Draggable<FmDrag> {
  /// Tried first; the drag stays inside the window when it says no.
  final bool Function() dragOut;
  const _MouseDraggable({required this.dragOut, required super.data, required super.feedback, required super.child, super.childWhenDragging, super.dragAnchorStrategy, super.onDragStarted});
  @override
  MultiDragGestureRecognizer createRecognizer(GestureMultiDragStartCallback onStart) =>
      ImmediateMultiDragGestureRecognizer(supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.stylus, PointerDeviceKind.trackpad})..onStart = (at) => dragOut() ? null : onStart(at);
}

/// The tick box in front of a row while picking.
class PickBox extends StatelessWidget {
  final bool on, onSelection;
  const PickBox(this.on, {super.key, this.onSelection = false});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: Icon(
      on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
      size: 20,
      color: onSelection ? Colors.white : context.fm.mut,
      semanticLabel: on ? 'Picked' : 'Not picked',
    ),
  );
}

class _DragFeedback extends StatelessWidget {
  final FsItem item;
  final int count;
  const _DragFeedback({required this.item, required this.count});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Transform.translate(
      offset: const Offset(8, 8),
      child: Material(
        color: Colors.transparent,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: c.light ? Colors.white : c.bar,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: c.line),
                boxShadow: c.shadow,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FileIcon(item, size: 22),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 200),
                    child: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: c.ink),
                    ),
                  ),
                ],
              ),
            ),
            if (count > 1)
              Positioned(
                right: -8,
                top: -8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(color: c.acc, borderRadius: BorderRadius.circular(9)),
                  child: Text(
                    '$count',
                    style: const TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Renaming in place: the name without its extension is selected, Enter keeps it, Esc cancels.
class RenameField extends StatefulWidget {
  final FmController ctl;
  final FsItem item;
  final TextAlign align;
  const RenameField({super.key, required this.ctl, required this.item, this.align = TextAlign.start});
  @override
  State<RenameField> createState() => _RenameFieldState();
}

class _RenameFieldState extends State<RenameField> {
  late final TextEditingController _t = TextEditingController(text: widget.item.name);
  final _focus = FocusNode();
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final n = widget.item.name;
    final dot = n.lastIndexOf('.');
    _t.selection = TextSelection(baseOffset: 0, extentOffset: !widget.item.isDir && dot > 0 ? dot : n.length);
    _focus.addListener(() {
      if (!_focus.hasFocus) _commit();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _commit() {
    if (_done) return;
    _done = true;
    widget.ctl.commitRename(widget.item.path, _t.text);
  }

  @override
  void dispose() {
    _t.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Focus(
      onKeyEvent: (n, e) {
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
          _done = true;
          widget.ctl.cancelRename();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        key: const ValueKey('rename-field'),
        controller: _t,
        focusNode: _focus,
        textAlign: widget.align,
        style: TextStyle(fontSize: 13, color: c.ink),
        cursorColor: c.acc,
        onSubmitted: (_) => _commit(),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c.bg,
          contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: c.acc),
            borderRadius: BorderRadius.circular(4),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: c.acc, width: 1.5),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
      ),
    );
  }
}

String sizeCell(FmHost host, FsItem it) {
  if (!it.isDir) return fileSize(it.size);
  final n = host.folderCount(it);
  return n == null ? '—' : (n == 1 ? '1 item' : '$n items');
}

// ------------------------------------------------------------------ details

class _DetailsList extends StatefulWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const _DetailsList({required this.host, required this.pane, required this.active});
  @override
  State<_DetailsList> createState() => _DetailsListState();
}

class _DetailsListState extends State<_DetailsList> {
  FmHost get host => widget.host;
  PaneState get pane => widget.pane;
  bool get active => widget.active;
  double? _rowH;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Rows are taller in the phone layout: keep the same files at the top of the list.
    final h = rowHeight(context), old = _rowH;
    _rowH = h;
    if (old == null || old == h || !pane.scroll.hasClients) return;
    final to = pane.scroll.offset * h / old;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (pane.scroll.hasClients) pane.scroll.jumpTo(to.clamp(0, pane.scroll.position.maxScrollExtent));
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctl = host.ctl;
    final rowH = rowHeight(context), big = context.fit.compact;
    final c = context.fm;
    final cut = ctl.clip?.cut == true ? ctl.clip!.paths.toSet() : const <String>{};
    final trash = pane.loc.kind == 'trash';
    return LayoutBuilder(
      builder: (context, box) {
        final cols = DetailCols.forWidth(box.maxWidth, status: host.statusColumn, compact: big, text: context.tall(1), off: host.columnsOff);
        Widget head(String label, SortKey? k, {double? w, bool flex = false}) {
          final on = k != null && ctl.sortKey == k;
          final cell = InkWell(
            onTap: k == null ? null : () => ctl.sortBy(k),
            hoverColor: c.hover,
            child: Container(
              height: context.tall(28),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w500, color: on ? c.ink : c.mut),
                    ),
                  ),
                  if (on) Icon(ctl.sortAsc ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 13, color: c.mut),
                ],
              ),
            ),
          );
          return flex ? Expanded(child: cell) : SizedBox(width: w, child: cell);
        }

        final header = Container(
          decoration: BoxDecoration(
            color: c.bg,
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              head('Name', SortKey.name, flex: true),
              if (cols.status > 0) head('Status', null, w: cols.status),
              if (cols.date > 0) head(trash ? 'Date deleted' : 'Date modified', SortKey.date, w: cols.date),
              if (cols.size > 0) head('Size', SortKey.size, w: cols.size),
              if (cols.kind > 0) head(trash ? 'From' : 'Kind', SortKey.kind, w: cols.kind),
            ],
          ),
        );
        return Column(
          children: [
            header,
            Expanded(
              child: _Background(
                host: host,
                pane: pane,
                child: Scrollbar(
                  controller: pane.scroll,
                  child: ListView.builder(
                    controller: pane.scroll,
                    padding: const EdgeInsets.only(top: 2, bottom: 40),
                    itemExtent: rowH,
                    itemCount: pane.visible.length,
                    itemBuilder: (context, i) {
                      final it = pane.visible[i];
                      final sel = pane.sel.contains(it.path);
                      return ItemGestures(
                        key: ValueKey(it.path),
                        host: host,
                        pane: pane,
                        item: it,
                        builder: (context, dropping) {
                          final onSel = sel && active;
                          final ink = sel ? c.selInk(active) : c.ink, mut = sel ? c.selMut(active) : c.mut;
                          final rec = trash ? pane.trash[it.path] : null;
                          Widget cell(String t, double w) => SizedBox(
                            width: w,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: Text(
                                t,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: big ? 12.5 : 13, color: mut),
                              ),
                            ),
                          );
                          return Opacity(
                            opacity: cut.contains(it.path) ? .45 : 1,
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              decoration: BoxDecoration(
                                color: dropping ? c.drop : (sel ? (active ? c.rowSel : c.rowSelInactive) : null),
                                borderRadius: BorderRadius.circular(5),
                                border: dropping ? Border.all(color: c.selBorder) : null,
                              ),
                              child: _Hover(
                                enabled: !sel && !dropping,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 8),
                                        child: Row(
                                          children: [
                                            if (ctl.picking) PickBox(sel, onSelection: onSel),
                                            FileIcon(it, size: big ? 24 : 18, onSelection: onSel),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: ctl.renaming == it.path
                                                  ? RenameField(ctl: ctl, item: it)
                                                  : Text(
                                                      rec?.name ?? it.name,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(fontSize: big ? 14 : 13, color: ink),
                                                    ),
                                            ),
                                            if (host.tagOf(it) case final t?) TagDot(t),
                                            if (cols.status == 0) CloudMark(it, onSelection: onSel),
                                            if (it.isLink) Icon(Icons.link_rounded, size: 14, color: mut),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (cols.status > 0)
                                      SizedBox(
                                        width: cols.status,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 8),
                                          child: host.statusCell(it, onSel: onSel, words: cols.statusWords),
                                        ),
                                      ),
                                    if (cols.date > 0) cell(rec == null && it.modified.year < 1971 ? '' : fileDate(rec?.deletedAt ?? it.modified), cols.date),
                                    if (cols.size > 0) cell(sizeCell(host, it), cols.size),
                                    if (cols.kind > 0) cell(rec != null ? p.dirname(rec.originalPath) : kindText(it.name, dir: it.isDir), cols.kind),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A small colour tag.
class TagDot extends StatelessWidget {
  final Color color;
  const TagDot(this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 8,
    height: 8,
    margin: const EdgeInsets.symmetric(horizontal: 5),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Hover extends StatefulWidget {
  final bool enabled;
  final Widget child;
  final BorderRadius radius;
  const _Hover({required this.enabled, required this.child, this.radius = const BorderRadius.all(Radius.circular(5))});
  @override
  State<_Hover> createState() => _HoverState();
}

class _HoverState extends State<_Hover> {
  bool on = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => on = true),
    onExit: (_) => setState(() => on = false),
    child: Container(
      decoration: BoxDecoration(color: on && widget.enabled ? context.fm.hover : null, borderRadius: widget.radius),
      child: widget.child,
    ),
  );
}

// ------------------------------------------------------------------ list

class _ListView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const _ListView({required this.host, required this.pane, required this.active});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = host.ctl;
    final rowH = rowHeight(context);
    return _Background(
      host: host,
      pane: pane,
      child: LayoutBuilder(
        builder: (context, box) {
          final perCol = math.max(1, ((box.maxHeight - 16) / rowH).floor());
          final cols = (pane.visible.length / perCol).ceil();
          ctl.gridColumns = 1;
          return Scrollbar(
            controller: pane.scroll,
            child: ListView.builder(
              controller: pane.scroll,
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.all(8),
              itemCount: cols,
              itemBuilder: (context, col) => SizedBox(
                width: math.min(context.tall(240), box.maxWidth - 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = col * perCol; i < math.min(pane.visible.length, (col + 1) * perCol); i++)
                      SizedBox(
                        height: rowH,
                        child: ItemGestures(
                          key: ValueKey(pane.visible[i].path),
                          host: host,
                          pane: pane,
                          item: pane.visible[i],
                          builder: (context, dropping) {
                            final it = pane.visible[i];
                            final sel = pane.sel.contains(it.path);
                            return Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              decoration: BoxDecoration(color: dropping ? c.drop : (sel ? (active ? c.rowSel : c.rowSelInactive) : null), borderRadius: BorderRadius.circular(5)),
                              child: Row(
                                children: [
                                  if (ctl.picking) PickBox(sel, onSelection: sel && active),
                                  FileIcon(it, size: 18, onSelection: sel && active),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: ctl.renaming == it.path
                                        ? RenameField(ctl: ctl, item: it)
                                        : Text(
                                            it.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: 13, color: sel ? c.selInk(active) : c.ink),
                                          ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ icons

class _IconsView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const _IconsView({required this.host, required this.pane, required this.active});
  @override
  Widget build(BuildContext context) {
    final ctl = host.ctl;
    final c = context.fm;
    final cell = ctl.iconSize;
    final cut = ctl.clip?.cut == true ? ctl.clip!.paths.toSet() : const <String>{};
    return _Background(
      host: host,
      pane: pane,
      child: LayoutBuilder(
        builder: (context, box) {
          final ext = cell + 28;
          ctl.gridColumns = math.max(1, ((box.maxWidth - 16) / (ext + 4)).ceil());
          return Scrollbar(
            controller: pane.scroll,
            child: GridView.builder(
              controller: pane.scroll,
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 40),
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: ext,
                mainAxisExtent: cell * .84 + 20 + context.tall(54),
                crossAxisSpacing: 4,
                mainAxisSpacing: 4,
              ),
              itemCount: pane.visible.length,
              itemBuilder: (context, i) {
                final it = pane.visible[i];
                final sel = pane.sel.contains(it.path);
                return ItemGestures(
                  key: ValueKey(it.path),
                  host: host,
                  pane: pane,
                  item: it,
                  builder: (context, dropping) => Opacity(
                    opacity: cut.contains(it.path) ? .45 : 1,
                    child: _Hover(
                      enabled: !sel,
                      radius: BorderRadius.circular(8),
                      child: Container(
                        decoration: BoxDecoration(
                          color: dropping ? c.drop : null,
                          borderRadius: BorderRadius.circular(8),
                          border: dropping ? Border.all(color: c.selBorder) : null,
                        ),
                        padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                        child: Column(
                          children: [
                            Container(
                              width: cell,
                              height: cell * .84,
                              alignment: Alignment.center,
                              foregroundDecoration: ctl.picking && sel
                                  ? BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: c.acc, width: 2),
                                    )
                                  : null,
                              decoration: BoxDecoration(
                                color: sel ? c.hover.withValues(alpha: c.light ? .08 : .12) : null,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: BigIcon(it, size: cell * .84),
                            ),
                            const SizedBox(height: 4),
                            if (ctl.renaming == it.path)
                              RenameField(ctl: ctl, item: it, align: TextAlign.center)
                            else
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 5),
                                decoration: BoxDecoration(color: sel ? (active ? c.rowSel : c.rowSelInactive) : null, borderRadius: BorderRadius.circular(5)),
                                child: Text(
                                  it.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(fontSize: 12, height: 1.3, color: sel ? c.selInk(active) : c.ink),
                                ),
                              ),
                            Text(
                              sizeCell(host, it),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: c.faint),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// A big icon or thumbnail, for the icons view, the gallery and the Details pane.
class BigIcon extends StatelessWidget {
  final FsItem item;
  final double size;

  /// Backup and encryption badges in the corner.
  final bool badges;
  const BigIcon(this.item, {super.key, required this.size, this.badges = true});
  @override
  Widget build(BuildContext context) {
    final icon = item.kind.visual
        ? FileIcon(item, size: size)
        : SizedBox(
            width: size,
            height: size * .84,
            child: Center(child: FileIcon(item, size: size * .72)),
          );
    if (!badges || size < 40) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          right: item.kind.visual ? 4 : size * .1,
          bottom: 4,
          child: StatusBadges(item: item, size: size),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ columns

class _ColumnsView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const _ColumnsView({required this.host, required this.pane, required this.active});

  @override
  Widget build(BuildContext context) {
    final ctl = host.ctl;
    final c = context.fm;
    final rowH = rowHeight(context);
    final here = pane.loc.isDir ? pane.loc.path : null;
    if (here == null) return _DetailsList(host: host, pane: pane, active: active);
    final top = p.isWithin(ctl.home, here) || p.equals(ctl.home, here)
        ? ctl.home
        : p.rootPrefix(here).isEmpty
        ? '/'
        : p.rootPrefix(here);
    final chain = <String>[here];
    while (!p.equals(chain.first, top) && p.dirname(chain.first) != chain.first) {
      chain.insert(0, p.dirname(chain.first));
    }
    final sel = pane.selected;
    final preview = sel.length == 1 && !sel.first.isDir ? sel.first : null;
    Widget row(FsItem it, {required bool onPath, required bool selected, required VoidCallback onTap}) => Container(
      height: rowH,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: selected
            ? (active ? c.rowSel : c.rowSelInactive)
            : onPath
            ? c.s2
            : null,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Row(
        children: [
          FileIcon(it, size: 17, onSelection: selected && active),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              it.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: selected ? c.selInk(active) : c.ink),
            ),
          ),
          if (it.isDir) Icon(Icons.chevron_right_rounded, size: 16, color: selected ? c.selMut(active) : c.faint),
        ],
      ),
    );
    final columns = <Widget>[
      for (var i = 0; i < chain.length - 1; i++)
        _Col(
          child: FutureBuilder<List<FsItem>>(
            future: ctl.columnItems(chain[i]),
            builder: (context, snap) => ListView(
              padding: const EdgeInsets.symmetric(vertical: 4),
              children: [
                for (final it in snap.data ?? const <FsItem>[])
                  GestureDetector(
                    onTap: () {
                      ctl.activate(pane);
                      ctl.go(Loc.dir(it.isDir ? it.path : p.dirname(it.path)), on: pane);
                    },
                    child: row(it, onPath: p.equals(it.path, chain[i + 1]), selected: false, onTap: () {}),
                  ),
              ],
            ),
          ),
        ),
      _Col(
        child: _Background(
          host: host,
          pane: pane,
          child: ListView(
            controller: pane.scroll,
            padding: const EdgeInsets.symmetric(vertical: 4),
            children: [
              for (final it in pane.visible)
                ItemGestures(
                  key: ValueKey(it.path),
                  host: host,
                  pane: pane,
                  item: it,
                  builder: (context, dropping) => Container(
                    decoration: dropping ? BoxDecoration(color: c.drop, borderRadius: BorderRadius.circular(5)) : null,
                    child: ctl.renaming == it.path
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: SizedBox(
                              height: rowH,
                              child: RenameField(ctl: ctl, item: it),
                            ),
                          )
                        : row(it, onPath: false, selected: pane.sel.contains(it.path), onTap: () {}),
                  ),
                ),
            ],
          ),
        ),
      ),
      if (preview != null)
        SizedBox(
          width: 240,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 20, 14, 14),
            child: Column(
              children: [
                BigIcon(preview, size: 150),
                const SizedBox(height: 10),
                Text(
                  preview.name,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink),
                ),
                Text('${kindText(preview.name)} · ${fileSize(preview.size)}', style: TextStyle(fontSize: 11.5, color: c.mut)),
                Text(fileDate(preview.modified), style: TextStyle(fontSize: 11.5, color: c.mut)),
              ],
            ),
          ),
        ),
    ];
    return LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth),
          child: SizedBox(
            height: box.maxHeight,
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: columns),
          ),
        ),
      ),
    );
  }
}

class _Col extends StatelessWidget {
  final Widget child;
  const _Col({required this.child});
  @override
  Widget build(BuildContext context) => Container(
    width: 220,
    decoration: BoxDecoration(
      border: Border(right: BorderSide(color: context.fm.line)),
    ),
    child: child,
  );
}

// ------------------------------------------------------------------ gallery

class _GalleryView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const _GalleryView({required this.host, required this.pane, required this.active});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = host.ctl;
    final cur = pane.focused ?? (pane.selected.isNotEmpty ? pane.selected.first : pane.visible.first);
    ctl.gridColumns = 1;
    return _Background(
      host: host,
      pane: pane,
      child: LayoutBuilder(
        builder: (context, all) => Column(
          children: [
            // Hardly any height: just the strip.
            if (all.maxHeight > 190)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: LayoutBuilder(
                    builder: (context, box) => Row(
                      children: [
                        Expanded(
                          child: Container(
                            decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(10)),
                            alignment: Alignment.center,
                            child: BigIcon(cur, size: math.max(24, math.min(box.maxHeight - 24, box.maxWidth - (box.maxWidth > 420 ? 240 : 24)) * .8)),
                          ),
                        ),
                        if (box.maxWidth > 420 && box.maxHeight > 90) ...[
                          const SizedBox(width: 14),
                          SizedBox(
                            width: 200,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  cur.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  cur.isDir ? 'Folder' : '${kindText(cur.name)} · ${fileSize(cur.size)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: c.mut),
                                ),
                                Text(
                                  fileDate(cur.modified),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 12, color: c.mut),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            Container(
              height: math.min(all.maxHeight, context.tall(18) + 90),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: ListView.builder(
                controller: pane.scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                itemCount: pane.visible.length,
                itemBuilder: (context, i) {
                  final it = pane.visible[i];
                  final sel = pane.sel.contains(it.path);
                  return ItemGestures(
                    key: ValueKey(it.path),
                    host: host,
                    pane: pane,
                    item: it,
                    builder: (context, dropping) => Container(
                      width: 76,
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: dropping ? c.drop : null,
                        border: Border.all(color: sel ? (active ? c.acc : c.rowSelInactive) : Colors.transparent, width: 2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          Expanded(child: Center(child: BigIcon(it, size: 48))),
                          Text(
                            it.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: c.ink),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
