import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

/// Files being dragged over the window.
class FmDrag {
  /// Empty while files from another app are still in the air: they're only known once dropped.
  final List<String> paths;

  /// From another app.
  final bool external;
  const FmDrag(this.paths, {this.external = false});
}

/// A place files can be dropped on, whether the drag started here or in another app.
class FmDropTarget extends StatefulWidget {
  /// Asked once when a drag arrives, and again with the real files when they're dropped.
  final bool Function(FmDrag d) accepts;
  final void Function(FmDrag d) onDrop;
  final VoidCallback? onLeave;

  /// The folder files land in, when it is one: tells whether they'd be moved or copied.
  final String? dir;
  final Widget Function(BuildContext context, bool dropping) builder;
  const FmDropTarget({super.key, required this.accepts, required this.onDrop, this.onLeave, this.dir, required this.builder});
  @override
  State<FmDropTarget> createState() => _FmDropTargetState();
}

class _FmDropTargetState extends State<FmDropTarget> {
  bool _over = false;

  void _setOver(bool v) {
    if (mounted && _over != v) setState(() => _over = v);
  }

  @override
  Widget build(BuildContext context) => MetaData(
    metaData: this,
    behavior: HitTestBehavior.translucent,
    child: DragTarget<FmDrag>(
      onWillAcceptWithDetails: (d) => widget.accepts(d.data),
      onAcceptWithDetails: (d) => widget.onDrop(d.data),
      onLeave: (_) => widget.onLeave?.call(),
      builder: (context, cand, _) => widget.builder(context, _over || cand.isNotEmpty),
    ),
  );
}

/// Drags the system runs: files from other apps, and on Linux also the ones that start here, so
/// they can be dropped on any window. Finds the [FmDropTarget] under the pointer.
class SystemDrag {
  static final instance = SystemDrag._();
  SystemDrag._();

  static const _channel = MethodChannel('fluidtransfer/drag');

  /// Whether files can be dragged out of the window.
  bool available = false;

  /// Whether dropping these files in this folder moves them.
  bool Function(List<String> paths, String dir)? moves;

  /// Ctrl and Shift during a system drag, when Flutter gets no key events; null otherwise.
  ({bool ctrl, bool shift, bool external})? keys;

  List<String> _own = const [];
  List<_FmDropTargetState> _under = const [];
  _FmDropTargetState? _target;

  Future<void> init() async {
    if (!Platform.isLinux) return;
    _channel.setMethodCallHandler(_call);
    available = await _channel.invokeMethod<bool>('hello').catchError((_) => false, test: (e) => e is MissingPluginException) ?? false;
  }

  /// Drags files out; done when they're dropped or the drag is given up.
  Future<void> start(List<String> paths, {required Color back, required Color ink}) async {
    String css(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
    _own = paths;
    try {
      await _channel.invokeMethod<bool>('start', {'paths': paths, 'label': paths.length == 1 ? p.basename(paths.first) : '${paths.length} items', 'colors': 'background-color: ${css(back)}; color: ${css(ink)};'});
    } finally {
      _own = const [];
      leave();
    }
  }

  Future<Object?> _call(MethodCall call) async {
    if (call.method == 'leave') {
      leave();
      return null;
    }
    final a = call.arguments as Map;
    final at = Offset(a['x'] as double, a['y'] as double), own = a['own'] as bool;
    keys = (ctrl: a['ctrl'] as bool, shift: a['shift'] as bool, external: !own);
    try {
      if (call.method == 'motion') return motion(at, FmDrag(own ? _own : const [], external: !own));
      if (call.method == 'drop') drop(at, FmDrag((a['paths'] as List).cast<String>(), external: !own));
    } finally {
      keys = null;
    }
    return null;
  }

  List<_FmDropTargetState> _at(Offset at) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, at, WidgetsBinding.instance.platformDispatcher.views.first.viewId);
    return [
      for (final e in hit.path)
        if (e.target case RenderMetaData(metaData: final _FmDropTargetState t) when t.mounted) t,
    ];
  }

  /// Marks the target under the pointer. Says what a drop would do: move, copy or none.
  String motion(Offset at, FmDrag d) {
    final now = _at(at);
    if (now.length != _under.length || now.indexed.any((e) => e.$2 != _under[e.$1])) {
      leave();
      _under = now;
      for (final t in now) {
        if (t.widget.accepts(d)) {
          _target = t.._setOver(true);
          break;
        }
        t.widget.onLeave?.call();
      }
    }
    final t = _target;
    if (t == null) return 'none';
    final dir = t.widget.dir;
    return !d.external && dir != null && (moves?.call(d.paths, dir) ?? false) ? 'move' : 'copy';
  }

  void leave() {
    _target?._setOver(false);
    if (_target?.mounted ?? false) _target!.widget.onLeave?.call();
    _target = null;
    _under = const [];
  }

  void drop(Offset at, FmDrag d) {
    leave();
    if (d.paths.isEmpty) return;
    for (final t in _at(at)) {
      if (t.widget.accepts(d)) {
        t.widget.onLeave?.call();
        t.widget.onDrop(d);
        return;
      }
      t.widget.onLeave?.call();
    }
  }
}

/// Takes files from other apps on Windows and macOS (Linux has its own channel).
class SystemDropArea extends StatelessWidget {
  final Widget child;
  const SystemDropArea({super.key, required this.child});

  static const _air = FmDrag([], external: true);

  @override
  Widget build(BuildContext context) {
    if (!Platform.isWindows && !Platform.isMacOS) return child;
    final s = SystemDrag.instance;
    return DropTarget(
      onDragEntered: (d) => s.motion(d.globalPosition, _air),
      onDragUpdated: (d) => s.motion(d.globalPosition, _air),
      onDragExited: (_) => s.leave(),
      onDragDone: (d) {
        s.keys = (ctrl: false, shift: false, external: true);
        try {
          s.drop(d.globalPosition, FmDrag([for (final f in d.files) f.path], external: true));
        } finally {
          s.keys = null;
        }
      },
      child: child,
    );
  }
}
