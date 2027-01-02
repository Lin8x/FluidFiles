import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../files/quick_key.dart';
import 'files/fm_theme.dart';
import 'layout.dart';

/// Who draws the window's frame.
enum FrameKind {
  /// The desktop: its own title bar sits above the app. Also phones, and screen tests.
  system,

  /// The app: round buttons in its own bars (Linux and Windows).
  app,

  /// macOS: its own round buttons, over the app's bars.
  mac,
}

/// The app's window: moving, minimizing, maximizing and closing it from the app's own bars.
/// Each desktop's runner answers the "fluidtransfer/window" channel.
class AppWindow extends ChangeNotifier {
  AppWindow._();
  static final instance = AppWindow._();
  static const _channel = MethodChannel('fluidtransfer/window');

  FrameKind kind = FrameKind.system;
  bool maximized = false, active = true;

  /// Whether the corners outside the app's rounded ones show what's behind the window (Linux).
  bool seeThrough = false;

  /// Asks the runner what it has. Without an answer the desktop's title bar stays.
  Future<void> init() async {
    if (Platform.isAndroid || Platform.isIOS) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'state') _take(call.arguments as Map);
      if (call.method == 'hotkey') QuickKey.pressed?.call(null);
    });
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('hello', {'frame': engine.settings.theme.winButtons == 'system' ? 'system' : 'app'});
      if (m != null) _take(m);
    } on MissingPluginException {
      // An older runner.
    } on PlatformException catch (e) {
      debugPrint('FluidFiles window: $e');
    }
  }

  void _take(Map m) {
    kind = FrameKind.values.asNameMap()[m['frame']] ?? kind;
    maximized = m['maximized'] as bool? ?? maximized;
    active = m['active'] as bool? ?? active;
    seeThrough = m['seeThrough'] as bool? ?? seeThrough;
    notifyListeners();
  }

  /// Uses the desktop's own title bar, or the app's. Returns whether the app has to start again for it.
  Future<bool> setFrame(bool system) async {
    try {
      return await _channel.invokeMethod<bool>('frame', {'frame': system ? 'system' : 'app'}) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  void _tell(String what) => unawaited(_channel.invokeMethod<void>(what).catchError((_) {}));
  void move() => _tell('move');
  void minimize() => _tell('minimize');
  void toggleMaximize() => _tell('maximize');
  void close() => _tell('close');

  /// The room the window's buttons need in the top left and top right corner, when they're over the app.
  (double, double) room(double scale) => switch (kind) {
    FrameKind.system => (0, 0),
    FrameKind.mac => (78 / scale, 0),
    FrameKind.app => engine.settings.theme.winButtons == 'right' ? (0, 82) : (82, 0),
  };

  bool get over => kind != FrameKind.system;
}

/// Puts the window's buttons over whatever is open, rounds the window's corners, and keeps pages
/// that don't make room for the buttons themselves below them.
class WindowFrame extends StatelessWidget {
  /// The height pages leave free for the buttons.
  static const double strip = 34;
  final Widget child;
  const WindowFrame({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppWindow.instance,
    builder: (context, _) {
      final w = AppWindow.instance;
      if (!w.over) return child;
      final c = context.fm, fit = context.fit, mq = MediaQuery.of(context);
      final right = engine.settings.theme.winButtons == 'right';
      final round = w.kind == FrameKind.app && w.seeThrough && !w.maximized;
      final page = MediaQuery(
        data: mq.copyWith(padding: mq.padding.copyWith(top: mq.padding.top + strip), viewPadding: mq.viewPadding.copyWith(top: mq.viewPadding.top + strip)),
        child: child,
      );
      final Widget all = Stack(
        fit: StackFit.expand,
        children: [
          page,
          if (w.kind == FrameKind.app)
            Positioned(
              left: right ? null : (fit.compact ? 13 : fit.rail ? 17 : 22),
              right: right ? (fit.compact ? 13 : 20) : null,
              top: fit.compact ? 10 : fit.short ? 14 : 23,
              child: WindowButtons(right: right, colors: c),
            ),
        ],
      );
      if (!round) return all;
      return DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0x24FFFFFF), width: .5)),
        child: ClipRRect(borderRadius: BorderRadius.circular(12), child: all),
      );
    },
  );
}

/// Close, minimize and maximize as three round buttons. Their signs show under the pointer, as on macOS.
class WindowButtons extends StatefulWidget {
  final bool right;
  final FmColors colors;
  const WindowButtons({super.key, required this.right, required this.colors});
  @override
  State<WindowButtons> createState() => _WindowButtonsState();
}

class _WindowButtonsState extends State<WindowButtons> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final w = AppWindow.instance;
    Widget b(String label, Color color, IconData icon, VoidCallback onTap) => Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4.5, vertical: 4),
          child: Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: w.active || _over ? color : widget.colors.s2,
              shape: BoxShape.circle,
              border: Border.all(color: const Color(0x22000000), width: .5),
            ),
            child: _over ? Icon(icon, size: 10, color: const Color(0x99000000)) : null,
          ),
        ),
      ),
    );
    final l = [
      b('Close', const Color(0xFFFF5F57), Icons.close_rounded, w.close),
      b('Minimize', const Color(0xFFFEBC2E), Icons.remove_rounded, w.minimize),
      b(w.maximized ? 'Restore' : 'Maximize', const Color(0xFF28C840), w.maximized ? Icons.close_fullscreen_rounded : Icons.open_in_full_rounded, w.toggleMaximize),
    ];
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Transform.translate(
        // The tappable edge isn't part of where they seem to be.
        offset: Offset(widget.right ? 4.5 : -4.5, -4),
        child: Row(mainAxisSize: MainAxisSize.min, children: widget.right ? l.reversed.toList() : l),
      ),
    );
  }
}

/// An empty part of a bar: dragging it moves the window, a double click maximizes it. Without
/// the app's own frame it's just its child.
class WindowHandle extends StatefulWidget {
  final Widget child;
  const WindowHandle({super.key, required this.child});
  @override
  State<WindowHandle> createState() => _WindowHandleState();
}

class _WindowHandleState extends State<WindowHandle> {
  Duration _last = Duration.zero;
  Offset _at = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final w = AppWindow.instance;
    if (!w.over) return widget.child;
    return RawGestureDetector(
      behavior: HitTestBehavior.opaque,
      gestures: {
        PanGestureRecognizer: GestureRecognizerFactoryWithHandlers<PanGestureRecognizer>(
          PanGestureRecognizer.new,
          (g) => g.onStart = (_) => w.move(),
        ),
        TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
          TapGestureRecognizer.new,
          (g) => g.onTapUp = (d) {
            final now = Duration(microseconds: DateTime.now().microsecondsSinceEpoch);
            if (now - _last < kDoubleTapTimeout && (d.globalPosition - _at).distance < kDoubleTapSlop) {
              _last = Duration.zero;
              w.toggleMaximize();
            } else {
              _last = now;
              _at = d.globalPosition;
            }
          },
        ),
      },
      child: widget.child,
    );
  }
}
