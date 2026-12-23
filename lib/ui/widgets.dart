import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'files/fm_widgets.dart' show MenuSpec, showMenuUnder;
import 'layout.dart';
import 'theme.dart';

const iconFor = <String, IconData>{
  'photo_library': Icons.photo_library_rounded,
  'movie': Icons.movie_rounded,
  'library_music': Icons.library_music_rounded,
  'download': Icons.download_rounded,
  'description': Icons.description_rounded,
  'mic': Icons.mic_rounded,
  'desktop': Icons.desktop_windows_rounded,
  'folder': Icons.folder_rounded,
};

IconData deviceIcon(String kind, [String os = '']) {
  if (kind == 'phone') return Icons.smartphone_rounded;
  if (os.contains('macOS')) return Icons.laptop_mac_rounded;
  if (os.contains('Windows')) return Icons.desktop_windows_rounded;
  return Icons.computer_rounded;
}

// ------------------------------------------------------------------ logo

/// The "Swap" app icon: two opposing arrows on a blue gradient.
class Logo extends StatelessWidget {
  final double size;
  final bool mono;
  final Color? color;
  const Logo({super.key, this.size = 40, this.mono = false, this.color});
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _LogoPainter(mono, color ?? context.pal.ink));
}

class _LogoPainter extends CustomPainter {
  final bool mono;
  final Color color;
  _LogoPainter(this.mono, this.color);

  Path _glyph() => Path()
    ..moveTo(32, 46)
    ..lineTo(84, 46)
    ..moveTo(71, 33)
    ..lineTo(84, 46)
    ..lineTo(71, 59)
    ..moveTo(88, 75)
    ..lineTo(36, 75)
    ..moveTo(49, 62)
    ..lineTo(36, 75)
    ..lineTo(49, 88);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 120);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (mono) {
      canvas.drawPath(_glyph(), stroke
        ..color = color
        ..strokeWidth = 12);
      return;
    }
    final r = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 120, 120), const Radius.circular(27));
    canvas.drawRRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF5AC8FA), Color(0xFF0A5CFF)]).createShader(const Rect.fromLTWH(0, 0, 120, 120)));
    final hl = Path()
      ..moveTo(0, 27)
      ..arcToPoint(const Offset(27, 0), radius: const Radius.circular(27))
      ..lineTo(93, 0)
      ..arcToPoint(const Offset(120, 27), radius: const Radius.circular(27))
      ..lineTo(120, 47)
      ..cubicTo(80, 38, 40, 38, 0, 47)
      ..close();
    canvas.drawPath(hl, Paint()..color = Colors.white.withValues(alpha: .1));
    canvas.save();
    canvas.translate(0, 3);
    canvas.drawPath(_glyph(), Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 10
      ..color = const Color(0xFF002A80).withValues(alpha: .25));
    canvas.restore();
    canvas.drawPath(_glyph(), stroke
      ..color = Colors.white
      ..strokeWidth = 10);
  }

  @override
  bool shouldRepaint(_LogoPainter o) => o.mono != mono || o.color != color;
}

// ------------------------------------------------------------------ hero picture

enum HeroState { idle, search, linked }

/// This device and the other one, joined by two currents when linked.
class DevicesHero extends StatefulWidget {
  final HeroState state;
  final bool mePhone;
  final bool otherPhone;
  const DevicesHero({super.key, required this.state, required this.mePhone, required this.otherPhone});
  @override
  State<DevicesHero> createState() => _DevicesHeroState();
}

class _DevicesHeroState extends State<DevicesHero> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    if (pal.calm) _c.stop();
    if (!pal.calm && !_c.isAnimating) _c.repeat();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: AspectRatio(
        aspectRatio: 330 / 156,
        child: AnimatedBuilder(animation: _c, builder: (_, _) => CustomPaint(painter: _HeroPainter(widget, pal, _c.value))),
      ),
    );
  }
}

class _HeroPainter extends CustomPainter {
  final DevicesHero w;
  final Pal pal;
  final double t;
  _HeroPainter(this.w, this.pal, this.t);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 330);
    final linked = w.state == HeroState.linked;
    double half(bool phone) => phone ? 29 : 51;
    final both = !w.mePhone && !w.otherPhone;
    final L = w.mePhone ? 78.0 : (both ? 80.0 : 92.0), R = w.otherPhone ? 252.0 : (both ? 250.0 : 236.0);
    final fillScreen = linked ? pal.pc : pal.bg;

    if (w.state == HeroState.search && !pal.calm) {
      for (final d in [0.0, .33, .66]) {
        final k = (t + d) % 1;
        canvas.drawCircle(Offset(L, 80), 34 + 42 * k, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = pal.p.withValues(alpha: .55 * (1 - k)));
      }
    }
    final shadow = Paint()..color = pal.ink.withValues(alpha: .07);
    canvas.drawOval(Rect.fromCenter(center: Offset(L, 146), width: (half(w.mePhone) + 6) * 2, height: 10), shadow);
    canvas.drawOval(Rect.fromCenter(center: Offset(R, 146), width: (half(w.otherPhone) + 12) * 2, height: 10), shadow);

    void dev(bool phone, double cx, double alpha) {
      final body = Paint()..color = pal.s2.withValues(alpha: alpha);
      final scr = Paint()..color = fillScreen.withValues(alpha: alpha);
      if (phone) {
        canvas.drawRRect(RRect.fromLTRBR(cx - 29, 24, cx + 29, 136, const Radius.circular(14)), body);
        canvas.drawRRect(RRect.fromLTRBR(cx - 24, 31, cx + 24, 129, const Radius.circular(9)), scr);
      } else {
        canvas.drawRRect(RRect.fromLTRBR(cx - 51, 40, cx + 51, 110, const Radius.circular(9)), body);
        canvas.drawRRect(RRect.fromLTRBR(cx - 44, 47, cx + 44, 103, const Radius.circular(4)), scr);
        canvas.drawPath(Path()
          ..moveTo(cx - 63, 114)
          ..lineTo(cx + 63, 114)
          ..lineTo(cx + 54, 128)
          ..lineTo(cx - 54, 128)
          ..close(), body);
      }
    }

    dev(w.mePhone, L, 1);
    dev(w.otherPhone, R, w.state == HeroState.search ? .4 : 1);

    final x1 = L + half(w.mePhone) + 10, x2 = R - half(w.otherPhone) - 10, a = x1 + (x2 - x1) * .33, b = x1 + (x2 - x1) * .66;
    final w1 = Path()
      ..moveTo(x1, 66)
      ..cubicTo(a, 46, b, 86, x2, 62);
    final w2 = Path()
      ..moveTo(x1, 92)
      ..cubicTo(a, 72, b, 112, x2, 88);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    if (linked) {
      canvas.drawPath(w1, line..color = pal.p);
      canvas.drawPath(w2, line..color = pal.aq);
      if (!pal.calm) {
        Offset at(Path path, double k) {
          final m = path.computeMetrics().first;
          return m.getTangentForOffset(m.length * k)!.position;
        }

        final k = (t * 2100 / 1800) % 1;
        canvas.drawCircle(at(w2, k), 5, Paint()..color = pal.aq);
        canvas.drawCircle(at(w1, (k + .5) % 1), 5, Paint()..color = pal.p);
      }
      final cy = w.mePhone ? 80.0 : 75.0;
      canvas.drawCircle(Offset(L, cy), 14, Paint()..color = pal.p);
      canvas.drawPath(Path()
        ..moveTo(L - 6, cy)
        ..lineTo(L - 2, cy + 4)
        ..lineTo(L + 6, cy - 4), Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = pal.onP);
    } else {
      for (final path in [w1, w2]) {
        for (final m in path.computeMetrics()) {
          for (double d = 0; d < m.length; d += 12) {
            canvas.drawPath(m.extractPath(d, d + 2), line..color = pal.line);
          }
        }
      }
    }
  }

  @override
  bool shouldRepaint(_HeroPainter o) => true;
}

// ------------------------------------------------------------------ water progress

/// A circle that fills with water as data arrives.
class WaterCircle extends StatefulWidget {
  final double fraction;
  final bool still;
  final String label;
  const WaterCircle({super.key, required this.fraction, required this.still, required this.label});
  @override
  State<WaterCircle> createState() => _WaterCircleState();
}

class _WaterCircleState extends State<WaterCircle> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    if (widget.still || pal.calm) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
    // Sized from the window (not from the parent) so screens can measure it; smaller when short.
    final win = MediaQuery.sizeOf(context);
    final s = math.min(240.0, math.min(win.width * .6, math.max(120.0, win.height * .34)));
    return Center(
        child: SizedBox.square(
          dimension: s,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: widget.fraction),
            duration: const Duration(milliseconds: 400),
            builder: (_, f, _) => AnimatedBuilder(
              animation: _c,
              builder: (_, _) => CustomPaint(
                painter: _WaterPainter(f, _c.value, pal),
                child: Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Text('${(widget.fraction * 100).floor()}%', style: TextStyle(fontSize: s * .23, fontWeight: FontWeight.w600, letterSpacing: -1.5, height: 1, color: pal.ink, fontFeatures: const [FontFeature.tabularFigures()])),
                    const SizedBox(height: 4),
                    Text(widget.label, style: TextStyle(fontSize: 14, color: pal.ink.withValues(alpha: .75))),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
  }
}

class _WaterPainter extends CustomPainter {
  final double f, t;
  final Pal pal;
  _WaterPainter(this.f, this.t, this.pal);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 200);
    const c = Offset(100, 100);
    canvas.drawCircle(c, 94, Paint()..color = pal.s1);
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: 94)));
    final y = 200 * (1 - f) - 6;
    final path = Path()..moveTo(-100 * t, y + 8);
    for (var x = -100 * t; x < 300; x += 50) {
      path.relativeQuadraticBezierTo(12.5, -12, 25, 0);
      path.relativeQuadraticBezierTo(12.5, 12, 25, 0);
    }
    path
      ..lineTo(300, 240)
      ..lineTo(-100, 240)
      ..close();
    canvas.drawPath(path, Paint()..color = pal.water);
    canvas.restore();
    canvas.drawCircle(c, 94, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..color = pal.p);
  }

  @override
  bool shouldRepaint(_WaterPainter o) => o.f != f || o.t != t || o.pal != pal;
}

/// The backup "how much is covered" ring.
class Ring extends StatelessWidget {
  final double fraction;
  final String label;
  const Ring({super.key, required this.fraction, required this.label});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return SizedBox.square(
      dimension: 96,
      child: CustomPaint(
        painter: _RingPainter(fraction, pal),
        child: Center(child: Text(label, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: pal.ink))),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double f;
  final Pal pal;
  _RingPainter(this.f, this.pal);
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromCircle(center: size.center(Offset.zero), radius: size.width * .42);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * .09
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(r, 0, math.pi * 2, false, p..color = pal.s2);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * f, false, p..color = pal.aq);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.f != f || o.pal != pal;
}

// ------------------------------------------------------------------ building blocks

/// The top bar: back, title, an optional action. Compact when the window is short. The back
/// button shows only when there is somewhere to go back to.
class TopBar extends StatelessWidget {
  final String title;
  final Widget? action;
  final bool back;
  final VoidCallback? onBack;
  const TopBar({super.key, this.title = '', this.action, this.back = true, this.onBack});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final short = context.shape.short;
    final pane = PaneScope.maybeOf(context);
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    final VoidCallback? goBack = onBack ?? (canPop ? () => Navigator.of(context).maybePop() : pane?.onBack);
    return AnimatedContainer(
      duration: context.layoutAnim,
      height: context.tall(short ? 44 : 54),
      child: Row(children: [
        const SizedBox(width: 8),
        if (back && goBack != null) IconBtn(icon: Icons.arrow_back_rounded, label: 'Back', onTap: goBack) else const SizedBox(width: 6),
        const SizedBox(width: 6),
        Expanded(child: Text(title, style: TextStyle(fontSize: short ? 16 : 18, fontWeight: FontWeight.w600, color: pal.ink), overflow: TextOverflow.ellipsis, maxLines: 1)),
        ?action,
        const SizedBox(width: 8),
      ]),
    );
  }
}

class IconBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const IconBtn({super.key, required this.icon, required this.label, required this.onTap});
  @override
  Widget build(BuildContext context) => IconButton(
        onPressed: onTap,
        tooltip: label,
        icon: Icon(icon, color: context.pal.ink),
        iconSize: 24,
        padding: const EdgeInsets.all(12),
        constraints: const BoxConstraints(minWidth: Breakpoints.touch, minHeight: Breakpoints.touch),
      );
}

/// A screen: top bar, scrolling body, and buttons kept at the bottom.
///
/// Every screen scrolls, so nothing is ever pushed off a short window. When the window is short
/// the buttons scroll with the content instead of taking height from it, and the body keeps
/// clear of the on-screen keyboard. Content stops growing at a readable width ([wide] screens
/// may use more of it for columns).
class Screen extends StatelessWidget {
  final Widget? top;
  final List<Widget> body;
  final List<Widget> foot;
  final bool scroll;
  final bool wide;

  /// The body has [Expanded] or [Spacer] parts that fill the window when it's tall enough.
  final bool fill;

  /// Remembers the scroll position under this name, also across layout changes.
  final String? id;
  final CrossAxisAlignment align;
  const Screen({super.key, this.top, required this.body, this.foot = const [], this.scroll = true, this.wide = false, this.fill = true, this.id, this.align = CrossAxisAlignment.stretch});

  static double maxWidthFor(WindowShape shape, {bool wide = false}) {
    if (!wide) return Breakpoints.readable;
    return switch (shape) {
      WindowShape.veryWide => Breakpoints.readableVeryWide,
      WindowShape.wide || WindowShape.shortWide => Breakpoints.readableWide,
      _ => Breakpoints.readable,
    };
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final shape = context.shape;
    final footInBody = shape.short && foot.isNotEmpty;
    final pad = shape.short ? 16.0 : 20.0;
    final footer = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final (i, f) in foot.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: f)]);
    final kids = [...body, if (footInBody) Padding(padding: const EdgeInsets.only(top: 12), child: footer)];
    final content = Column(crossAxisAlignment: align, mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min, children: kids);
    final key = id == null ? null : PageStorageKey<String>('scroll:$id');
    return Scaffold(
      backgroundColor: pal.bg,
      body: SafeArea(
        child: Center(
          child: AnimatedContainer(
            duration: context.layoutAnim,
            constraints: BoxConstraints(maxWidth: maxWidthFor(shape, wide: wide)),
            child: Column(children: [
                top ?? SizedBox(height: shape.short ? 8 : 12),
                Expanded(
                  child: scroll
                      ? LayoutBuilder(builder: (context, box) => SingleChildScrollView(
                            key: key,
                            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
                            padding: EdgeInsets.fromLTRB(pad, 0, pad, pad),
                            child: fill
                                ? ConstrainedBox(constraints: BoxConstraints(minHeight: math.max(0, box.maxHeight - pad)), child: IntrinsicHeight(child: content))
                                : content,
                          ))
                      : Padding(padding: EdgeInsets.fromLTRB(pad, 0, pad, pad), child: content),
                ),
                if (foot.isNotEmpty && !footInBody) Padding(padding: EdgeInsets.fromLTRB(pad, 8, pad, 14), child: footer),
              ]),
          ),
        ),
      ),
    );
  }
}

class Title1 extends StatelessWidget {
  final String text;
  final bool center;
  const Title1(this.text, {super.key, this.center = false});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(text, textAlign: center ? TextAlign.center : TextAlign.start, style: TextStyle(fontSize: context.shape.short ? 19 : 24, height: 1.15, fontWeight: FontWeight.w600, letterSpacing: -.3, color: context.pal.ink)),
      );
}

class Lede extends StatelessWidget {
  final String text;
  final bool center;
  final double bottom;
  const Lede(this.text, {super.key, this.center = false, this.bottom = 18});
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(bottom: bottom),
        child: Text(text, textAlign: center ? TextAlign.center : TextAlign.start, style: TextStyle(fontSize: 14, height: 1.45, color: context.pal.mut)),
      );
}

class Sub extends StatelessWidget {
  final String text;
  final bool center;
  final Color? color;
  const Sub(this.text, {super.key, this.center = false, this.color});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Text(text, textAlign: center ? TextAlign.center : TextAlign.start, style: TextStyle(fontSize: 12.5, height: 1.4, color: color ?? context.pal.mut)),
      );
}

class H3 extends StatelessWidget {
  final String text;
  const H3(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(6, 10, 6, 8),
        child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.pal.ink)),
      );
}

enum BtnKind { fill, tonal, text, plain }

/// Buttons from the mockup: big filled, tonal, plain.
class Btn extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onTap;
  final BtnKind kind;
  final bool big;
  final bool small;
  const Btn(this.label, {super.key, this.icon, this.onTap, this.kind = BtnKind.fill, this.big = false, this.small = false});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (bg, fg) = switch (kind) {
      BtnKind.fill => (pal.p, pal.onP),
      BtnKind.tonal => (pal.s2, pal.ink),
      BtnKind.text => (Colors.transparent, pal.p),
      BtnKind.plain => (pal.ink.withValues(alpha: .1), pal.ink),
    };
    final h = context.tall(big ? 44 : small ? 32 : 36);
    return Opacity(
      opacity: onTap == null ? .38 : 1,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r2)),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r2)),
          child: Container(
            height: h,
            padding: EdgeInsets.symmetric(horizontal: small ? 12 : 16),
            alignment: Alignment.center,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (icon != null) ...[Icon(icon, color: fg, size: big ? 20 : 17), const SizedBox(width: 7)],
              Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(color: fg, fontWeight: FontWeight.w600, fontSize: big ? 14.5 : 13))),
            ]),
          ),
        ),
      ),
    );
  }
}

class LinkBtn extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  const LinkBtn(this.label, {super.key, required this.onTap});
  @override
  Widget build(BuildContext context) => Center(
        child: TextButton(
          onPressed: onTap,
          style: TextButton.styleFrom(foregroundColor: context.pal.p, minimumSize: const Size(0, 44)),
          child: Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ),
      );
}

/// A rounded group of rows with thin lines between them.
class Group extends StatelessWidget {
  final List<Widget> children;
  final Color? color;
  final EdgeInsets padding;
  const Group({super.key, required this.children, this.color, this.padding = EdgeInsets.zero});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final kids = <Widget>[];
    for (final (i, c) in children.indexed) {
      if (i > 0) kids.add(Divider(height: 1, thickness: 1, color: pal.line));
      kids.add(c);
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: color ?? pal.s1,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r1)),
        child: Padding(padding: padding, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: kids)),
      ),
    );
  }
}

/// One row in a [Group].
class Row1 extends StatelessWidget {
  final Widget? lead;
  final IconData? icon;
  final String title;
  final String? sub;
  final Widget? subWidget;
  final Widget? trail;
  final VoidCallback? onTap;
  final bool chevron;
  final bool selected;
  final Color? titleColor;
  const Row1({super.key, this.lead, this.icon, required this.title, this.sub, this.subWidget, this.trail, this.onTap, this.chevron = false, this.selected = false, this.titleColor});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Material(
      color: selected ? pal.pc : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        hoverColor: pal.s2,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(children: [
              if (lead != null) ...[lead!, const SizedBox(width: 14)] else if (icon != null) ...[Icon(icon, color: titleColor ?? pal.mut), const SizedBox(width: 14)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, height: 1.3, color: titleColor ?? pal.ink)),
                  if (subWidget != null) subWidget! else if (sub != null && sub!.isNotEmpty) Text(sub!, style: TextStyle(fontSize: 12, height: 1.35, color: pal.mut)),
                ]),
              ),
              if (trail != null) ...[const SizedBox(width: 10), trail!],
              if (chevron) Icon(Icons.chevron_right_rounded, color: pal.mut),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Coloured round-cornered icon used in Settings.
class Bub extends StatelessWidget {
  final IconData icon;
  final bool second;
  const Bub(this.icon, {super.key, this.second = false});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final c = mix(second ? pal.aq : pal.p, Colors.white, .85);
    return Container(width: 30, height: 30, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(8)), child: Icon(icon, size: 17, color: const Color(0xFF0B0C10)));
  }
}

class Toggle extends StatelessWidget {
  final bool value;
  final ValueChanged<bool> onChanged;
  const Toggle(this.value, this.onChanged, {super.key});
  @override
  Widget build(BuildContext context) => SizedBox(width: 44, height: 28, child: FittedBox(child: Switch(value: value, onChanged: onChanged)));
}

/// A setting: what it is, and its control. On narrow pages a wide control goes under the text
/// instead of squeezing it; a switch always stays beside it.
class SettingRow extends StatelessWidget {
  final String title;
  final String? sub;
  final Widget control;
  final bool wide;
  final IconData? icon;
  const SettingRow({super.key, required this.title, this.sub, required this.control, this.wide = true, this.icon});

  /// A switch.
  SettingRow.toggle({super.key, required this.title, this.sub, required bool value, required ValueChanged<bool> onChanged, this.icon})
    : wide = false,
      control = Toggle(value, onChanged);

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, height: 1.3, color: pal.ink)),
        if (sub != null && sub!.isNotEmpty) Text(sub!, style: TextStyle(fontSize: 12, height: 1.35, color: pal.mut)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: LayoutBuilder(
        builder: (context, box) {
          final lead = icon == null ? const <Widget>[] : [Icon(icon, size: 18, color: pal.mut), const SizedBox(width: 12)];
          if (wide && box.maxWidth < context.tall(400)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(children: [...lead, Expanded(child: text)]),
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerLeft, child: control),
              ],
            );
          }
          return Row(
            children: [
              ...lead,
              Expanded(child: text),
              const SizedBox(width: 14),
              wide ? ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * .55), child: control) : control,
            ],
          );
        },
      ),
    );
  }
}

/// A drop-down: shows the choice, opens a menu with the others.
class SelectBtn<T> extends StatefulWidget {
  final T value;
  final List<(T, String)> options;
  final ValueChanged<T> onChanged;
  final String? label; // for screen readers
  const SelectBtn({super.key, required this.value, required this.options, required this.onChanged, this.label});
  @override
  State<SelectBtn<T>> createState() => _SelectBtnState<T>();
}

class _SelectBtnState<T> extends State<SelectBtn<T>> {
  final _key = GlobalKey();
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final now = widget.options.where((o) => o.$1 == widget.value).firstOrNull ?? widget.options.first;
    return Semantics(
      button: true,
      label: widget.label,
      value: now.$2,
      child: Material(
        key: _key,
        color: pal.s2,
        borderRadius: BorderRadius.circular(pal.r2),
        child: InkWell(
          borderRadius: BorderRadius.circular(pal.r2),
          onTap: () => showMenuUnder(context, _key, [for (final (v, l) in widget.options) MenuSpec(l, checked: v == widget.value, onTap: () => widget.onChanged(v))]),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: 12, vertical: context.fit.compact ? 11 : 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(now.$2, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.ink)),
                ),
                const SizedBox(width: 4),
                Icon(Icons.expand_more_rounded, size: 17, color: pal.mut),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum NoteKind { info, warn, err, ok }

class Note extends StatelessWidget {
  final IconData icon;
  final String? title;
  final String text;
  final NoteKind kind;
  final String? action;
  final VoidCallback? onAction;
  const Note({super.key, required this.icon, this.title, required this.text, this.kind = NoteKind.info, this.action, this.onAction});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final (bg, ic) = switch (kind) {
      NoteKind.info => (pal.pc, pal.p),
      NoteKind.warn => (pal.warnc, pal.warn),
      NoteKind.err => (pal.errc, pal.err),
      NoteKind.ok => (pal.aqc, pal.aq),
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(pal.r1)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: ic),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (title != null) Text(title!, style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14, color: pal.ink)),
            Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: pal.ink)),
            if (action != null) Padding(padding: const EdgeInsets.only(top: 8), child: Btn(action!, kind: BtnKind.plain, small: true, onTap: onAction)),
          ]),
        ),
      ]),
    );
  }
}

/// A small rounded label, optionally with a blinking dot.
class Pill extends StatefulWidget {
  final String text;
  final bool live;
  final bool spinner;
  final Color? bg;
  const Pill(this.text, {super.key, this.live = false, this.spinner = false, this.bg});
  @override
  State<Pill> createState() => _PillState();
}

class _PillState extends State<Pill> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400));
  @override
  void initState() {
    super.initState();
    if (widget.live) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Center(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: widget.bg ?? pal.s1, borderRadius: BorderRadius.circular(999)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (widget.spinner)
            SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2.4, color: pal.p))
          else
            FadeTransition(opacity: Tween(begin: 1.0, end: .25).animate(_c), child: Container(width: 8, height: 8, decoration: BoxDecoration(color: pal.aq, shape: BoxShape.circle))),
          const SizedBox(width: 8),
          Flexible(child: Text(widget.text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: pal.mut))),
        ]),
      ),
    );
  }
}

/// Big round tick (or other icon) at the top of a result screen.
class BigCheck extends StatelessWidget {
  final IconData icon;
  final Color? bg;
  final Color? fg;
  const BigCheck({super.key, this.icon = Icons.check_rounded, this.bg, this.fg});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Center(
      child: Container(
        margin: const EdgeInsets.fromLTRB(0, 28, 0, 8),
        width: 112,
        height: 112,
        decoration: BoxDecoration(color: bg ?? pal.aqc, shape: BoxShape.circle),
        child: Icon(icon, size: 60, color: fg ?? pal.aq),
      ),
    );
  }
}

/// A rounded avatar holding an icon.
class Av extends StatelessWidget {
  final IconData icon;
  const Av(this.icon, {super.key});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Container(width: 48, height: 48, decoration: BoxDecoration(color: pal.pc, borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: pal.p));
  }
}

/// A sheet that slides up from the bottom on a narrow window and shows as a centred card
/// otherwise. Either way it scrolls and keeps clear of the keyboard.
Future<T?> showSheet<T>(BuildContext context, Widget Function(BuildContext) build, {bool dismissible = true}) {
  final pal = context.pal;
  Widget wrap(BuildContext c) => PalScope(
        pal: pal,
        child: Theme(
          data: pal.theme(),
          child: Builder(builder: build),
        ),
      );
  if (!context.shape.bottomSheets) {
    return showDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      barrierColor: Colors.black.withValues(alpha: .55),
      builder: (c) => Dialog(
        insetPadding: EdgeInsets.symmetric(horizontal: 24, vertical: c.shape.short ? 8 : 24),
        backgroundColor: pal.s1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r1)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(padding: EdgeInsets.fromLTRB(20, c.shape.short ? 14 : 20, 20, c.shape.short ? 16 : 24), child: wrap(c)),
        ),
      ),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useRootNavigator: true,
    isDismissible: dismissible,
    enableDrag: dismissible,
    backgroundColor: pal.s1,
    barrierColor: Colors.black.withValues(alpha: .55),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    builder: (c) => ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * .88),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 10, 20, 24 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 36, height: 4, margin: const EdgeInsets.fromLTRB(0, 4, 0, 14), decoration: BoxDecoration(color: pal.mut.withValues(alpha: .5), borderRadius: BorderRadius.circular(4)))),
          wrap(c),
        ]),
      ),
    ),
  );
}

class SheetTitle extends StatelessWidget {
  final String text;
  const SheetTitle(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: context.pal.ink)),
      );
}

/// A radio row: title, small text, and a selected state.
class Opt extends StatelessWidget {
  final String title;
  final String? sub;
  final bool selected;
  final VoidCallback onTap;
  final bool check;
  final Widget? trail;
  const Opt({super.key, required this.title, this.sub, required this.selected, required this.onTap, this.check = false, this.trail});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 46),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 14),
          child: Row(children: [
            Icon(
              check ? (selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded) : (selected ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded),
              color: selected ? pal.p : pal.mut,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: TextStyle(fontSize: 13.5, color: pal.ink, height: 1.3)),
                if (sub != null) Text(sub!, style: TextStyle(fontSize: 12, color: pal.mut, height: 1.3)),
              ]),
            ),
            ?trail,
          ]),
        ),
      ),
    );
  }
}

void snack(BuildContext context, String text, {IconData icon = Icons.check_circle_rounded}) {
  final pal = context.pal;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      duration: const Duration(seconds: 3),
      content: Row(children: [Icon(icon, color: pal.bg), const SizedBox(width: 12), Expanded(child: Text(text))]),
    ));
}

String linkLabel(String link) => const {'wifi': 'Wi-Fi', 'usb': 'USB cable', 'tether': 'USB tethering', 'direct': 'Wi-Fi Direct', 'manual': 'Typed address', 'folder': 'Folder', 'auto': 'Automatic'}[link] ?? link;
IconData linkIcon(String link) => const {'wifi': Icons.wifi_rounded, 'usb': Icons.usb_rounded, 'tether': Icons.settings_ethernet_rounded, 'manual': Icons.lan_rounded, 'folder': Icons.folder_rounded}[link] ?? Icons.wifi_rounded;
