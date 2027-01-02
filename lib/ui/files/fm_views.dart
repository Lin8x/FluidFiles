import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/platform.dart';
import '../../files/hidden.dart';
import '../../files/git.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../layout.dart';
import '../../files/trash.dart';
import 'controller.dart';
import 'fm_bars.dart';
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

  /// What Git says about a file, or null.
  GitMark? gitOf(FsItem it);

  /// Asks for the access a folder needs (Android), or null when nothing can be asked.
  VoidCallback? get askAccess;
}

/// The columns the Details view shows at this pane width, and how wide they are. Every column
/// shows as long as names keep a readable width; then Kind goes first, then Status, then Date.
class DetailCols {
  final double status, date, size, kind; // 0: hidden
  final bool statusWords;
  const DetailCols({this.status = 130, this.date = 176, this.size = 100, this.kind = 150, this.statusWords = true});
  static DetailCols forWidth(double width, {required bool status, bool compact = false, double text = 1, Set<String> off = const {}}) {
    // Larger text needs wider columns, so fewer fit.
    final w = width / text;
    final c = w >= (status ? 890 : 760)
        ? DetailCols(status: status ? 130 : 0)
        : _fitting(w, status: status, off: off, name: compact ? 240 : 180);
    return DetailCols(status: c.status, date: off.contains('date') ? 0 : c.date * text, size: off.contains('size') ? 0 : c.size * text, kind: off.contains('kind') ? 0 : c.kind * text, statusWords: c.statusWords);
  }

  static DetailCols _fitting(double w, {required bool status, required Set<String> off, required double name}) {
    if (w < 240) return const DetailCols(status: 0, date: 0, size: 0, kind: 0, statusWords: false);
    var left = w - 20 - name - (off.contains('size') ? 0 : 92);
    double take(double col, bool wanted) {
      if (!wanted || left < col) return 0;
      left -= col;
      return col;
    }

    final date = take(150, !off.contains('date')), st = take(46, status), kind = take(140, !off.contains('kind'));
    return DetailCols(status: st, date: date, size: 92, kind: kind, statusWords: false);
  }
}

/// How big a file's icon is in a row.
double rowIcon(BuildContext context) => context.fit.compact ? 36 : context.fit.short ? 21 : 25;

/// A name's text size in a row.
double rowText(BuildContext context) => context.fit.compact ? 16.5 : 15;

/// A file's row: a finger tall in the phone layout, and taller with larger text.
double rowHeight(BuildContext context) => context.tall(context.fit.compact ? 58 : engine.settings.theme.roomy ? 44 : context.fit.short ? 30 : 36);

/// The files in one pane, in the chosen view.
class FilesView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const FilesView({super.key, required this.host, required this.pane, required this.active});

  @override
  Widget build(BuildContext context) {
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
    if (pane.visible.isEmpty && (pane.look.view != ViewMode.columns || pane.found != null)) {
      final searching = pane.query.isNotEmpty || !pane.filter.isEmpty;
      final photos = pane.look.view == ViewMode.photos && !searching;
      return _Background(
        host: host,
        pane: pane,
        child: _Empty(
          icon: searching
              ? Icons.search_off_rounded
              : photos
              ? Icons.photo_library_outlined
              : pane.loc.kind == 'trash'
              ? Icons.delete_outline_rounded
              : Icons.folder_open_rounded,
          title: searching
              ? (pane.searching ? 'Searching…' : 'No matches')
              : photos
              ? 'No photos or videos in this folder'
              : pane.loc.kind == 'trash'
              ? 'The $trashName is empty'
              : pane.loc.kind == 'recent'
              ? 'Nothing opened recently'
              : 'This folder is empty',
          sub: photos && pane.all.isNotEmpty ? 'The other views show everything that’s here.' : pane.loc.isDir && !searching ? 'Drop files here to add them.' : '',
        ),
      );
    }
    return switch (pane.look.view) {
      ViewMode.details => _DetailsList(host: host, pane: pane, active: active),
      ViewMode.list => _ListView(host: host, pane: pane, active: active),
      ViewMode.icons => _IconsView(host: host, pane: pane, active: active),
      ViewMode.columns => _ColumnsView(host: host, pane: pane, active: active),
      ViewMode.gallery => _GalleryView(host: host, pane: pane, active: active),
      ViewMode.cards || ViewMode.photos => _TilesView(host: host, pane: pane, active: active),
    };
  }
}

/// What to do about an Android folder that only opens with Shizuku, and the button for it.
(String, String, VoidCallback?) needsHelp(HiddenState s) => switch (s) {
  HiddenState.otherUser => ('Without root, it can only be opened in the phone’s main user. Android keeps it closed in other users and profiles, also for Shizuku.', '', null),
  HiddenState.missing => ('Shizuku, a free app, can open it for FluidFiles without root. Install it, start it with Wireless debugging as it explains, then come back here.', 'Get Shizuku', HiddenFolders.backend.openManager),
  HiddenState.old => ('This version of Shizuku is too old. Update it, start it again, then come back here.', 'Open Shizuku', HiddenFolders.backend.openManager),
  HiddenState.denied => ('FluidFiles isn’t allowed to use Shizuku. Turn it on in Shizuku under Authorized applications.', 'Open Shizuku', HiddenFolders.backend.openManager),
  HiddenState.blocked => ('FluidFiles may see all files, but Android still refuses this folder. On GrapheneOS, turn off Storage Scopes for FluidFiles, allow all files, then come back here.', 'Open app settings', Sys.openAppSettings),
  HiddenState.failed => ('It’s running and FluidFiles is allowed, but the helper it starts for FluidFiles stopped. Stop and start Shizuku, then try again. On GrapheneOS, Shizuku’s guide says Secure app spawning may have to be off.', 'Try again', () => HiddenFolders.changed.value++),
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
            Icon(icon, size: 58, color: c.faint),
            const SizedBox(height: 8),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
            ),
            if (sub.isNotEmpty)
              Text(
                sub,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 15, color: c.mut),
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

/// Set by an item's pointer-down on an empty part of its row: dragging from there draws a box.
bool _bandOk = false;

/// What was selected before that press.
Set<String> _before = const {};

/// Empty space: a click clears the selection, dragging draws a box that selects, a right-click
/// opens the folder's menu, and files dropped here go into the open folder.
class _Background extends StatefulWidget {
  final FmHost host;
  final PaneState pane;
  final Widget child;
  const _Background({required this.host, required this.pane, required this.child});
  @override
  State<_Background> createState() => _BackgroundState();
}

class _BackgroundState extends State<_Background> {
  FmHost get host => widget.host;
  PaneState get pane => widget.pane;

  Offset? _from, _at; // where the box started (in the list) and where the pointer is (in view)
  bool _band = false;
  Set<String> _base = const {};
  Timer? _scroll;

  Offset get _offset {
    if (!pane.scroll.hasClients) return Offset.zero;
    final at = pane.scroll.position;
    return at.axis == Axis.horizontal ? Offset(at.pixels, 0) : Offset(0, at.pixels);
  }

  void _down(PointerDownEvent e) {
    final item = _itemHit, blank = _bandOk;
    _itemHit = _bandOk = false;
    if (e.kind == PointerDeviceKind.touch) return;
    if (e.buttons == kPrimaryButton && (!item || blank)) {
      _from = e.localPosition + _offset;
      _base = !ctrlDown && !shiftDown ? const {} : item ? _before : {...pane.sel};
    }
    if (item) return;
    if (e.buttons == kSecondaryMouseButton) {
      host.ctl.activate(pane);
      host.backgroundMenu(e.position, pane);
    } else if (e.buttons == kPrimaryButton && !ctrlDown && !shiftDown) {
      host.ctl.clearSelection(pane);
    }
    FocusScope.of(context).requestFocus(FmFocus.of(context));
  }

  void _move(PointerMoveEvent e) {
    final from = _from;
    if (from == null || pane.rectOf == null) return;
    if (!_band && (e.localPosition + _offset - from).distance < 5) return;
    _band = true;
    _at = e.localPosition;
    _select();
    _scroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) => _creep());
  }

  /// Past the edge of the list, the list moves along.
  void _creep() {
    final size = context.size, p = _at;
    if (size == null || p == null || !pane.scroll.hasClients) return;
    final at = pane.scroll.position, side = at.axis == Axis.horizontal;
    final x = side ? p.dx : p.dy, end = side ? size.width : size.height;
    final by = x < 0 ? x : x > end ? x - end : 0.0;
    if (by == 0) return;
    final to = (at.pixels + by.clamp(-60, 60) / 2).clamp(0.0, at.maxScrollExtent);
    if (to == at.pixels) return;
    pane.scroll.jumpTo(to);
    _select();
  }

  void _select() {
    host.ctl.selectBox(pane, Rect.fromPoints(_from!, _at! + _offset), _base, toggle: ctrlDown);
    setState(() {});
  }

  void _up(PointerEvent _) {
    _from = null;
    _scroll?.cancel();
    _scroll = null;
    if (_band && mounted) setState(() => _band = false);
  }

  @override
  void dispose() {
    _scroll?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final dir = pane.loc.isDir ? pane.loc.path : null;
    final Widget body = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        supportedDevices: const {PointerDeviceKind.touch},
        onTap: () => host.ctl.clearSelection(pane),
        onLongPressStart: (d) {
          host.ctl.activate(pane);
          host.backgroundMenu(d.globalPosition, pane);
        },
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (_band)
              Positioned.fromRect(
                rect: Rect.fromPoints(_from! - _offset, _at!),
                child: IgnorePointer(
                  child: DecoratedBox(
                    key: const ValueKey('fm-band'),
                    decoration: BoxDecoration(
                      color: c.acc.withValues(alpha: .16),
                      border: Border.all(color: c.acc),
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (dir == null) {
      final ctl = host.ctl;
      if (!ctl.canChangeArc || ctl.pane != pane) return body;
      return FmDropTarget(
        accepts: (d) => d.paths.every((x) => ctl.inArchive(x) == null),
        onDrop: (d) => ctl.changeArc(add: d.paths),
        builder: (context, dropping) => Container(
          foregroundDecoration: dropping ? BoxDecoration(border: Border.all(color: c.acc, width: 2)) : null,
          child: body,
        ),
      );
    }
    return FmDropTarget(
      dir: dir,
      accepts: (d) => d.paths.every((x) => !p.equals(p.dirname(x), dir) && !p.equals(x, dir)),
      onDrop: (d) => host.dropPaths(d.paths, dir),
      builder: (context, dropping) => Container(
        foregroundDecoration: !dropping
            ? null
            : BoxDecoration(
                border: Border.all(color: c.selBorder, width: 2),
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

  /// Whether a spot is beside the item's icon and name: dragging from there selects with a box.
  final bool Function(Offset at)? blank;
  const ItemGestures({super.key, required this.host, required this.pane, required this.item, required this.builder, this.blank});
  @override
  State<ItemGestures> createState() => _ItemGesturesState();
}

DateTime _lastDown = DateTime(0);
String? _lastDownPath;

class _ItemGesturesState extends State<ItemGestures> {
  bool _pending = false;
  bool _dragged = false;
  bool _out = false; // being dragged by the system
  bool _blank = false; // pressed beside the name, where a drag draws a box
  Timer? _spring;

  @override
  void dispose() {
    _spring?.cancel();
    super.dispose();
  }

  bool _tapped = false;

  FmController get ctl => widget.host.ctl;
  PaneState get pane => widget.pane;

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
    final tick = _tickHit;
    _tickHit = false;
    if (e.kind == PointerDeviceKind.touch) return;
    FocusScope.of(context).requestFocus(FmFocus.of(context));
    final it = widget.item;
    if (e.buttons == kSecondaryMouseButton) {
      ctl.ensureSelected(it, on: widget.pane);
      widget.host.itemMenu(it, e.position, widget.pane);
      return;
    }
    if (e.buttons == kMiddleMouseButton) {
      // Like a link in a browser: a new tab, behind this one.
      if (it.isDir && it.archive == null && pane.loc.kind != 'trash') ctl.newTab(Loc.dir(it.path), true);
      return;
    }
    if (e.buttons != kPrimaryButton) return;
    _blank = !widget.pane.sel.contains(it.path) && (widget.blank?.call(e.localPosition) ?? false);
    _bandOk = _blank;
    if (_blank) _before = {...pane.sel};
    _tapped = !ctrlDown && !shiftDown && !tick;
    final now = DateTime.now();
    final dbl = _lastDownPath == it.path && now.difference(_lastDown) < kDoubleTapTimeout && !ctrlDown && !shiftDown && !tick;
    _lastDown = now;
    _lastDownPath = it.path;
    if (dbl && !ctl.oneClick) {
      _lastDownPath = null;
      ctl.open(it, on: widget.pane);
      return;
    }
    _dragged = false;
    if (widget.pane.sel.contains(it.path) && !ctrlDown && !shiftDown && !tick) {
      // Keep a multiple selection until the button comes up, so it can be dragged together.
      _pending = true;
      ctl.activate(widget.pane);
      widget.pane.focus = it.path;
    } else {
      ctl.click(it, ctrl: ctrlDown || tick, shift: shiftDown, on: widget.pane);
    }
  }

  void _up(PointerUpEvent e) {
    if (_pending && !_dragged) ctl.click(widget.item, on: widget.pane);
    _pending = false;
    if (!mounted) return; // dragged into another folder
    final size = context.size;
    if (ctl.oneClick && _tapped && !_dragged && !_blank && ctl.renaming != widget.item.path && size != null && size.contains(e.localPosition)) ctl.open(widget.item, on: widget.pane);
    _tapped = false;
  }

  List<String> get _paths => widget.pane.sel.contains(widget.item.path) ? widget.pane.selectedPaths : [widget.item.path];

  /// Holding files over a folder opens it, to drop them further inside.
  void _springOpen() {
    _spring?.cancel();
    _spring = Timer(const Duration(milliseconds: 1000), () {
      if (mounted) ctl.go(Loc.dir(widget.item.path), on: widget.pane);
    });
  }

  /// Hands the drag to the system, so the files can go to other windows too. True as well when
  /// this isn't a drag of files at all, but a box being drawn.
  bool _dragOut() {
    if (_blank) return true;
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
            accepts: (d) {
              if (d.paths.contains(it.path) || d.paths.any((x) => p.isWithin(x, it.path))) return false;
              if (it.archive == null) _springOpen();
              return d.paths.every((x) => !p.equals(p.dirname(x), it.path));
            },
            onLeave: () => _spring?.cancel(),
            onDrop: (d) {
              _spring?.cancel();
              widget.host.dropPaths(d.paths, it.path);
            },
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
      _MoveToDrag(supportedDevices: const {PointerDeviceKind.mouse, PointerDeviceKind.stylus, PointerDeviceKind.trackpad})..onStart = (at) => dragOut() ? null : onStart(at);
}

/// Starts a drag once the pointer moved a little. Flutter's own starts one with the press when
/// nothing else wants it, so a plain click would count as a drag.
class _MoveToDrag extends MultiDragGestureRecognizer {
  _MoveToDrag({super.supportedDevices}) : super(debugOwner: null);
  @override
  MultiDragPointerState createNewPointerState(PointerDownEvent event) => _MoveToDragState(event.position, event.kind, gestureSettings);
  @override
  String get debugDescription => 'move to drag';
}

class _MoveToDragState extends MultiDragPointerState {
  _MoveToDragState(super.initialPosition, super.kind, super.gestureSettings);
  GestureMultiDragStartCallback? _start;

  bool get _moved => pendingDelta!.distance > 4;

  @override
  void checkForResolutionAfterMove() {
    if (!_moved) return;
    final f = _start;
    if (f == null) return resolve(GestureDisposition.accepted);
    _start = null;
    f(initialPosition);
  }

  @override
  void accepted(GestureMultiDragStartCallback starter) {
    _moved ? starter(initialPosition) : _start = starter;
  }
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
      size: 22,
      color: onSelection ? Colors.white : context.fm.mut,
      semanticLabel: on ? 'Picked' : 'Not picked',
    ),
  );
}

/// The press that's being handled was on a tick box: like Ctrl, it only changes that one.
bool _tickHit = false;

class _Tick extends StatelessWidget {
  final Widget child;
  const _Tick({required this.child});
  @override
  Widget build(BuildContext context) => Listener(onPointerDown: (_) => _tickHit = true, behavior: HitTestBehavior.opaque, child: child);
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
                color: c.float,
                borderRadius: BorderRadius.circular(10),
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
                      style: TextStyle(fontSize: 14, color: c.ink),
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
                    style: const TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w600),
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

  void _commit({int next = 0}) {
    final l = widget.ctl.pane.visible, i = widget.ctl.pane.indexOf(widget.item.path) + next;
    // The list is in another order afterwards, so it's looked up now.
    final then = next == 0 || i < 0 || i >= l.length ? null : l[i].path;
    if (_done) return;
    _done = true;
    final done = widget.ctl.commitRename(widget.item.path, _t.text);
    if (then != null) unawaited(done.then((_) => widget.ctl.startRename(then)));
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
        // Tab goes on with the next file, Shift+Tab with the one before.
        if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.tab) {
          _commit(next: shiftDown ? -1 : 1);
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: TextField(
        key: const ValueKey('rename-field'),
        controller: _t,
        focusNode: _focus,
        textAlign: widget.align,
        style: TextStyle(fontSize: rowText(context), color: c.ink),
        cursorColor: c.acc,
        onSubmitted: (_) => _commit(),
        decoration: InputDecoration(
          isDense: true,
          filled: true,
          fillColor: c.bg,
          contentPadding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
          enabledBorder: OutlineInputBorder(
            borderSide: BorderSide(color: c.acc),
            borderRadius: BorderRadius.circular(6),
          ),
          focusedBorder: OutlineInputBorder(
            borderSide: BorderSide(color: c.acc, width: 1.5),
            borderRadius: BorderRadius.circular(6),
          ),
        ),
      ),
    );
  }
}

/// How wide a name is drawn.
double _nameWidth(BuildContext context, String name, double size) {
  final tp = TextPainter(
    text: TextSpan(text: name, style: DefaultTextStyle.of(context).style.merge(TextStyle(fontSize: size))),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final w = tp.width;
  tp.dispose();
  return w;
}

/// A heading among grouped files.
class _GroupHead extends StatelessWidget {
  final String text;
  final int count;
  const _GroupHead(this.text, this.count);
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Semantics(
      header: true,
      child: Container(
        alignment: Alignment.bottomLeft,
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 7),
        child: Text.rich(
          TextSpan(
            text: text,
            children: [TextSpan(text: '  $count', style: TextStyle(color: c.faint, fontWeight: FontWeight.w400))],
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.mut),
        ),
      ),
    );
  }
}

/// How many items the group that starts at [i] has.
int _groupSize(PaneState pane, int i) => (i + 1 < pane.groups.length ? pane.groups[i + 1].$2 : pane.visible.length) - pane.groups[i].$2;

/// Where a file found by a search is, seen from where the search started.
String _foundIn(FmController ctl, PaneState pane, FsItem it) {
  final from = pane.everywhere ? ctl.home : pane.loc.path ?? '', dir = p.dirname(it.path);
  return p.equals(from, dir) ? 'Here' : p.relative(dir, from: from);
}

String sizeCell(FmHost host, FsItem it) {
  if (!it.isDir) return fileSize(it.size);
  if (host.ctl.sizeOf(it) case final b?) return fileSize(b);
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
    final rowH = rowHeight(context), big = context.fit.compact, iconW = rowIcon(context), textS = rowText(context);
    final side = big ? 8.0 : 10.0;
    final c = context.fm;
    final cut = ctl.clip?.cut == true ? ctl.clip!.paths.toSet() : const <String>{};
    final trash = pane.loc.kind == 'trash';
    return LayoutBuilder(
      builder: (context, box) {
        final cols = DetailCols.forWidth(box.maxWidth, status: host.statusColumn, compact: big, text: context.tall(1), off: host.columnsOff);
        // Headings take a row of their own.
        final heads = {for (final (i, g) in pane.groups.indexed) g.$2 + i: i};
        int rowOf(int item) {
          var n = 0, end = pane.groups.length;
          while (n < end) {
            final mid = (n + end) ~/ 2;
            pane.groups[mid].$2 <= item ? n = mid + 1 : end = mid;
          }
          return item + n;
        }

        // The item in a row that isn't a heading: as many rows up as there are headings above it.
        int itemIn(int row) {
          var n = 0, end = pane.groups.length;
          while (n < end) {
            final mid = (n + end) ~/ 2;
            pane.groups[mid].$2 + mid < row ? n = mid + 1 : end = mid;
          }
          return row - n;
        }

        pane
          ..stepY = 1
          ..stepX = 0
          ..rectOf = (i) => Rect.fromLTWH(side, 2 + rowOf(i) * rowH, box.maxWidth - 2 * side, rowH);
        final found = pane.found != null;
        Widget head(String label, SortKey? k, {double? w, bool flex = false}) {
          final on = k != null && pane.look.sort == k;
          final cell = InkWell(
            onTap: k == null
                ? null
                : () {
                    ctl.activate(pane);
                    ctl.sortBy(k);
                  },
            hoverColor: c.hover,
            child: Container(
              height: context.tall(context.fit.short ? 30 : 36),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: on ? c.ink : c.mut),
                    ),
                  ),
                  if (on) Icon(pane.look.asc ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 15, color: c.mut),
                ],
              ),
            ),
          );
          if (flex) return Expanded(child: cell);
          return SizedBox(
            width: w,
            child: Stack(
              children: [
                cell,
                Positioned(left: 0, top: 10, bottom: 10, width: 1, child: ColoredBox(color: c.line)),
              ],
            ),
          );
        }

        final header = Container(
          decoration: BoxDecoration(
            color: c.bg,
            border: Border(bottom: BorderSide(color: c.line)),
          ),
          padding: EdgeInsets.symmetric(horizontal: side),
          child: Row(
            children: [
              head('Name', SortKey.name, flex: true),
              if (cols.status > 0) head('Status', null, w: cols.status),
              if (cols.date > 0) head(trash ? 'Date deleted' : 'Date modified', SortKey.date, w: cols.date),
              if (cols.size > 0) head('Size', SortKey.size, w: cols.size),
              if (cols.kind > 0) head(trash ? 'From' : found ? 'Folder' : 'Kind', SortKey.kind, w: cols.kind),
            ],
          ),
        );
        return Column(
          children: [
            // In the phone layout the Sort button does this.
            if (!big) header,
            Expanded(
              child: _Background(
                host: host,
                pane: pane,
                child: Scrollbar(
                  controller: pane.scroll,
                  child: ListView.builder(
                    controller: pane.scroll,
                    padding: EdgeInsets.only(top: 2, bottom: 40 + BottomNav.room(context)),
                    itemExtent: rowH,
                    itemCount: pane.visible.length + heads.length,
                    itemBuilder: (context, r) {
                      if (heads[r] case final g?) return _GroupHead(pane.groups[g].$1, _groupSize(pane, g));
                      final n = itemIn(r), it = pane.visible[n];
                      final sel = pane.sel.contains(it.path);
                      return ItemGestures(
                        key: ValueKey(it.path),
                        host: host,
                        pane: pane,
                        item: it,
                        blank: (at) => at.dx > side + 10 + iconW + 11 + _nameWidth(context, trash ? pane.trash[it.path]?.name ?? it.name : it.name, textS) + 10,
                        builder: (context, dropping) {
                          final onSel = sel && active;
                          final ink = sel ? c.selInk(active) : c.ink, mut = sel ? c.selMut(active) : c.mut;
                          final rec = trash ? pane.trash[it.path] : null;
                          Widget cell(String t, double w) => SizedBox(
                            width: w,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Text(
                                t,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 15, color: mut),
                              ),
                            ),
                          );
                          return Opacity(
                            opacity: cut.contains(it.path) ? .45 : 1,
                            child: Container(
                              margin: EdgeInsets.symmetric(horizontal: side),
                              decoration: BoxDecoration(
                                color: dropping ? c.drop : (sel ? (active ? c.rowSel : c.rowSelInactive) : (!big && n.isEven ? c.stripe : null)),
                                borderRadius: BorderRadius.circular(big ? 12 : 8),
                                border: dropping ? Border.all(color: c.selBorder) : null,
                              ),
                              child: _Hover(
                                enabled: !sel && !dropping,
                                line: big && n > 0 && !sel,
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10),
                                        child: Row(
                                          children: [
                                            if (ctl.picking || ctl.checks) _Tick(child: PickBox(sel, onSelection: onSel)),
                                            FileIcon(it, size: iconW, onSelection: onSel),
                                            const SizedBox(width: 11),
                                            Expanded(
                                              child: ctl.renaming == it.path
                                                  ? RenameField(ctl: ctl, item: it)
                                                  : Text(
                                                      rec?.name ?? it.name,
                                                      maxLines: 1,
                                                      overflow: TextOverflow.ellipsis,
                                                      style: TextStyle(fontSize: textS, color: ink),
                                                    ),
                                            ),
                                            if (host.tagOf(it) case final t?) TagDot(t),
                                            if (host.gitOf(it) case final g?) GitLetter(g, onSelection: onSel),
                                            if (cols.status == 0) CloudMark(it, onSelection: onSel),
                                            if (it.isLink) Icon(Icons.link_rounded, size: 16, color: mut),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (cols.status > 0)
                                      SizedBox(
                                        width: cols.status,
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(horizontal: 10),
                                          child: host.statusCell(it, onSel: onSel, words: cols.statusWords),
                                        ),
                                      ),
                                    if (cols.date > 0) cell(rec == null && it.modified.year < 1971 ? '' : fileDate(rec?.deletedAt ?? it.modified), cols.date),
                                    if (cols.size > 0) cell(sizeCell(host, it), cols.size),
                                    if (cols.kind > 0) cell(rec != null ? p.dirname(rec.originalPath) : found ? _foundIn(ctl, pane, it) : kindText(it.name, dir: it.isDir), cols.kind),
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

/// Git's letter for a changed file.
class GitLetter extends StatelessWidget {
  final GitMark mark;
  final bool onSelection;
  const GitLetter(this.mark, {super.key, this.onSelection = false});
  @override
  Widget build(BuildContext context) => Tooltip(
    message: '${mark.label} since the last commit',
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(mark.letter, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: onSelection ? Colors.white : Color(mark.color))),
    ),
  );
}

/// A small colour tag.
class TagDot extends StatelessWidget {
  final Color color;
  const TagDot(this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 10,
    height: 10,
    margin: const EdgeInsets.symmetric(horizontal: 5),
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Hover extends StatefulWidget {
  final bool enabled;
  final Widget child;
  final BorderRadius radius;

  /// A thin line above, starting at the name: between rows in the phone layout.
  final bool line;
  const _Hover({required this.enabled, required this.child, this.line = false, this.radius = const BorderRadius.all(Radius.circular(8))});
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
      child: !widget.line
          ? widget.child
          : Stack(
              fit: StackFit.expand,
              children: [
                widget.child,
                Positioned(left: 57, right: 0, top: 0, height: 1, child: IgnorePointer(child: ColoredBox(color: context.fm.line))),
              ],
            ),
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
    final rowH = rowHeight(context), iconW = rowIcon(context), textS = rowText(context), nav = BottomNav.room(context);
    return _Background(
      host: host,
      pane: pane,
      child: LayoutBuilder(
        builder: (context, box) {
          final perCol = math.max(1, ((box.maxHeight - 16 - nav) / rowH).floor());
          final cols = (pane.visible.length / perCol).ceil();
          final colW = math.min(context.tall(270), box.maxWidth - 16);
          pane
            ..stepY = 1
            ..stepX = perCol
            ..rectOf = (i) => Rect.fromLTWH(8 + (i ~/ perCol) * colW, 8 + (i % perCol) * rowH, colW - 6, rowH);
          return Scrollbar(
            controller: pane.scroll,
            child: ListView.builder(
              controller: pane.scroll,
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(8, 8, 8, 8 + nav),
              itemCount: cols,
              itemExtent: colW,
              itemBuilder: (context, col) => SizedBox(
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
                          blank: (at) => at.dx > 8 + iconW + 10 + _nameWidth(context, pane.visible[i].name, textS) + 10,
                          builder: (context, dropping) {
                            final it = pane.visible[i];
                            final sel = pane.sel.contains(it.path);
                            return Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              decoration: BoxDecoration(color: dropping ? c.drop : (sel ? (active ? c.rowSel : c.rowSelInactive) : null), borderRadius: BorderRadius.circular(8)),
                              child: Row(
                                children: [
                                  if (ctl.picking || ctl.checks) _Tick(child: PickBox(sel, onSelection: sel && active)),
                                  FileIcon(it, size: iconW, onSelection: sel && active),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: ctl.renaming == it.path
                                        ? RenameField(ctl: ctl, item: it)
                                        : Text(
                                            it.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(fontSize: textS, color: sel ? c.selInk(active) : c.ink),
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
    return _GroupGrid(
      host: host,
      pane: pane,
      gap: 4,
      columns: (w) => math.max(1, (w / (cell + 32)).ceil()),
      tileHeight: cell * .84 + 24 + context.tall(58),
      tile: (context, i, tileW) {
        final it = pane.visible[i];
        final sel = pane.sel.contains(it.path);
        return ItemGestures(
          key: ValueKey(it.path),
          host: host,
          pane: pane,
          item: it,
          blank: (at) => at.dy < cell * .84 + 10 && (at.dx - tileW / 2).abs() > cell / 2,
          builder: (context, dropping) => Opacity(
            opacity: cut.contains(it.path) ? .45 : 1,
            child: _Hover(
              enabled: !sel,
              radius: BorderRadius.circular(12),
              child: Container(
                decoration: BoxDecoration(
                  color: dropping ? c.drop : null,
                  borderRadius: BorderRadius.circular(8),
                  border: dropping ? Border.all(color: c.selBorder) : null,
                ),
                padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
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
                      child: BigIcon(it, size: cell * .9),
                    ),
                    const SizedBox(height: 6),
                    if (ctl.renaming == it.path)
                      RenameField(ctl: ctl, item: it, align: TextAlign.center)
                    else
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7),
                        decoration: BoxDecoration(color: sel ? (active ? c.rowSel : c.rowSelInactive) : null, borderRadius: BorderRadius.circular(6)),
                        child: Text(
                          it.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, height: 1.3, color: sel ? c.selInk(active) : c.ink),
                        ),
                      ),
                    Text(
                      sizeCell(host, it),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12.5, color: c.mut),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Tiles of one size in rows, under headings when the files are grouped. Tells [pane] where each
/// one is, for box select and the arrow keys.
class _GroupGrid extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final double gap, tileHeight;

  /// How many fit side by side in a width.
  final int Function(double width) columns;
  final Widget Function(BuildContext context, int i, double width) tile;
  const _GroupGrid({required this.host, required this.pane, required this.gap, required this.tileHeight, required this.columns, required this.tile});
  @override
  Widget build(BuildContext context) {
    final headH = context.tall(40);
    return _Background(
      host: host,
      pane: pane,
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = math.max(1, columns(box.maxWidth - 16)), tileH = tileHeight, tileW = (box.maxWidth - 16 - (cols - 1) * gap) / cols;
          final groups = pane.groups.isEmpty ? [('', 0)] : pane.groups, headed = pane.groups.isNotEmpty;
          int count(int g) => headed ? _groupSize(pane, g) : pane.visible.length;
          // Where each group's tiles start.
          final tops = <double>[];
          var y = 8.0;
          for (var g = 0; g < groups.length; g++) {
            if (headed) y += headH;
            tops.add(y);
            y += (count(g) / cols).ceil() * (tileH + gap);
          }
          pane
            ..stepY = cols
            ..stepX = 1
            ..rectOf = (i) {
              var g = groups.length - 1;
              while (g > 0 && groups[g].$2 > i) {
                g--;
              }
              final n = i - groups[g].$2;
              return Rect.fromLTWH(8 + (n % cols) * (tileW + gap), tops[g] + (n ~/ cols) * (tileH + gap), tileW, tileH);
            };
          return Scrollbar(
            controller: pane.scroll,
            child: CustomScrollView(
              controller: pane.scroll,
              slivers: [
                const SliverPadding(padding: EdgeInsets.only(top: 8)),
                for (final (g, (title, from)) in groups.indexed) ...[
                  if (headed) SliverToBoxAdapter(child: SizedBox(height: headH, child: _GroupHead(title, count(g)))),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(8, 0, 8, gap),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: cols, mainAxisExtent: tileH, crossAxisSpacing: gap, mainAxisSpacing: gap),
                      itemCount: count(g),
                      itemBuilder: (context, i) => tile(context, from + i, tileW),
                    ),
                  ),
                ],
                SliverPadding(padding: EdgeInsets.only(bottom: 32 + BottomNav.room(context))),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Cards: a picture with the name, kind, size and date beside it. Or Photos: nothing but the
/// pictures themselves, a heading for each month.
class _TilesView extends StatelessWidget {
  final FmHost host;
  final PaneState pane;
  final bool active;
  const _TilesView({required this.host, required this.pane, required this.active});

  @override
  Widget build(BuildContext context) {
    final photos = pane.look.view == ViewMode.photos, phone = context.fit.compact;
    return _GroupGrid(
      host: host,
      pane: pane,
      gap: photos ? 5 : 8,
      columns: photos ? (w) => math.max(3, (w / 210).round()) : (w) => math.max(1, (w / context.tall(300)).floor()),
      tileHeight: photos ? (phone ? 118 : 170) : context.tall(92),
      tile: (context, i, _) {
        final it = pane.visible[i], ctl = host.ctl;
        final sel = pane.sel.contains(it.path), faint = ctl.clip?.cut == true && ctl.clip!.paths.contains(it.path);
        return ItemGestures(
          key: ValueKey(it.path),
          host: host,
          pane: pane,
          item: it,
          builder: (context, dropping) => Opacity(opacity: faint ? .45 : 1, child: photos ? _photo(context, it, sel) : _card(context, it, sel, dropping)),
        );
      },
    );
  }

  Widget _photo(BuildContext context, FsItem it, bool sel) {
    final c = context.fm, ctl = host.ctl, round = BorderRadius.circular(8);
    return Tooltip(
      message: it.name,
      waitDuration: const Duration(milliseconds: 700),
      child: Semantics(
        label: it.name,
        image: true,
        selected: sel,
        child: Container(
          foregroundDecoration: BoxDecoration(borderRadius: round, border: sel ? Border.all(color: active ? c.acc : c.mut, width: 3) : null),
          child: ClipRRect(
            borderRadius: round,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ExcludeSemantics(child: PhotoFill(it)),
                if (it.kind == Kind.video) const Positioned(right: 6, bottom: 6, child: Icon(Icons.play_circle_fill_rounded, size: 26, color: Colors.white, shadows: [Shadow(blurRadius: 5)])),
                if (ctl.picking || ctl.checks) Positioned(left: 6, top: 6, child: _Tick(child: PickBox(sel, onSelection: false))),
                if (ctl.renaming == it.path) Align(alignment: Alignment.bottomCenter, child: ColoredBox(color: c.bg, child: RenameField(ctl: ctl, item: it))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(BuildContext context, FsItem it, bool sel, bool dropping) {
    final c = context.fm, ctl = host.ctl, ink = sel ? c.selInk(active) : c.ink, soft = sel ? ink.withValues(alpha: .8) : c.mut;
    Widget small(String t) => Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, height: 1.35, color: soft));
    return _Hover(
      enabled: !sel,
      radius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: dropping ? c.drop : (sel ? (active ? c.rowSel : c.rowSelInactive) : c.s1.withValues(alpha: .6)),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            if (ctl.picking || ctl.checks) _Tick(child: PickBox(sel, onSelection: sel && active)),
            BigIcon(it, size: 62),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (ctl.renaming == it.path)
                    RenameField(ctl: ctl, item: it)
                  else
                    Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.3, fontWeight: FontWeight.w600, color: ink)),
                  small(it.isDir ? sizeCell(host, it) : '${kindText(it.name)} · ${fileSize(it.size)}'),
                  small(pane.found != null ? _foundIn(ctl, pane, it) : fileDate(it.modified)),
                ],
              ),
            ),
          ],
        ),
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
    final icon = FileIcon(item, size: size);
    if (!badges || size < 40) return icon;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        icon,
        Positioned(
          right: item.kind.visual ? 4 : size * .14,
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
    final rowH = rowHeight(context), nav = BottomNav.room(context);
    final here = pane.loc.isDir ? pane.loc.path : null;
    if (here == null || pane.found != null) return _DetailsList(host: host, pane: pane, active: active);
    final top = p.isWithin(ctl.home, here) || p.equals(ctl.home, here)
        ? ctl.home
        : p.rootPrefix(here).isEmpty
        ? '/'
        : p.rootPrefix(here);
    final chain = <String>[here];
    while (!p.equals(chain.first, top) && p.dirname(chain.first) != chain.first) {
      chain.insert(0, p.dirname(chain.first));
    }
    pane
      ..stepY = 1
      ..stepX = 0
      ..rectOf = (i) => Rect.fromLTWH(8, 8 + i * rowH, 234, rowH);
    final sel = pane.selected;
    final preview = sel.length == 1 && !sel.first.isDir ? sel.first : null;
    Widget row(FsItem it, {required bool onPath, required bool selected, required VoidCallback onTap}) => Container(
      height: rowH,
      margin: const EdgeInsets.symmetric(horizontal: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: selected
            ? (active ? c.rowSel : c.rowSelInactive)
            : onPath
            ? c.here
            : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          FileIcon(it, size: rowIcon(context), onSelection: selected && active),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              it.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: rowText(context), color: selected ? c.selInk(active) : c.ink),
            ),
          ),
          if (it.isDir) Icon(Icons.chevron_right_rounded, size: 18, color: selected ? c.selMut(active) : c.faint),
        ],
      ),
    );
    final columns = <Widget>[
      for (var i = 0; i < chain.length - 1; i++)
        _Col(
          child: FutureBuilder<List<FsItem>>(
            future: ctl.columnItems(chain[i]),
            builder: (context, snap) => ListView.builder(
              padding: EdgeInsets.only(top: 8, bottom: 8 + nav),
              itemExtent: rowH,
              itemCount: snap.data?.length ?? 0,
              itemBuilder: (context, n) {
                final it = snap.data![n];
                return GestureDetector(
                  onTap: () {
                    ctl.activate(pane);
                    ctl.go(Loc.dir(it.isDir ? it.path : p.dirname(it.path)), on: pane);
                  },
                  child: row(it, onPath: p.equals(it.path, chain[i + 1]), selected: false, onTap: () {}),
                );
              },
            ),
          ),
        ),
      _Col(
        child: _Background(
          host: host,
          pane: pane,
          child: ListView.builder(
            controller: pane.scroll,
            padding: EdgeInsets.only(top: 8, bottom: 8 + nav),
            itemExtent: rowH,
            itemCount: pane.visible.length,
            itemBuilder: (context, n) {
              final it = pane.visible[n];
              return ItemGestures(
                  key: ValueKey(it.path),
                  host: host,
                  pane: pane,
                  item: it,
                  builder: (context, dropping) => Container(
                    decoration: dropping ? BoxDecoration(color: c.drop, borderRadius: BorderRadius.circular(8)) : null,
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
                );
            },
          ),
        ),
      ),
      if (preview != null)
        SizedBox(
          width: 270,
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(16, 24, 16, 16 + nav),
            child: Column(
              children: [
                BigIcon(preview, size: 150),
                const SizedBox(height: 10),
                Text(
                  preview.name,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
                ),
                Text('${kindText(preview.name)} · ${fileSize(preview.size)}', style: TextStyle(fontSize: 14, color: c.mut)),
                Text(fileDate(preview.modified), style: TextStyle(fontSize: 14, color: c.mut)),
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
    width: 250,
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
    final cur = pane.focused ?? (pane.selected.isNotEmpty ? pane.selected.first : pane.visible.first);
    pane
      ..stepY = 1
      ..stepX = 1
      ..rectOf = (i) => Rect.fromLTWH(14 + i * 92, 8, 88, 100);
    return _Background(
      host: host,
      pane: pane,
      child: LayoutBuilder(
        builder: (context, all) => Padding(
          padding: EdgeInsets.only(bottom: math.min(all.maxHeight / 2, BottomNav.room(context))),
          child: Column(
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
                            decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(14)),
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
                                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  cur.isDir ? 'Folder' : '${kindText(cur.name)} · ${fileSize(cur.size)}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, color: c.mut),
                                ),
                                Text(
                                  fileDate(cur.modified),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, color: c.mut),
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
              height: math.min(all.maxHeight, context.tall(20) + 98),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: c.line)),
              ),
              child: ListView.builder(
                controller: pane.scroll,
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                itemExtent: 92,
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
                      width: 88,
                      margin: const EdgeInsets.only(right: 4),
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: dropping ? c.drop : null,
                        border: Border.all(color: sel ? (active ? c.acc : c.rowSelInactive) : Colors.transparent, width: 2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Column(
                        children: [
                          Expanded(child: Center(child: BigIcon(it, size: 58))),
                          Text(
                            it.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 12.5, color: c.ink),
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
      ),
    );
  }
}
