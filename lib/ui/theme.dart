import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/store.dart';

/// Wallpapers and colour themes from the approved mockup.
class Wall {
  final Color bg, s1, s2, ink, mut, line, warn, err;
  const Wall(this.bg, this.s1, this.s2, this.ink, this.mut, this.line, this.warn, this.err);
}

const walls = {
  'black': Wall(Color(0xFF000000), Color(0xFF111216), Color(0xFF1C1E24), Color(0xFFF2F3F8), Color(0xFF9A9DAB), Color(0xFF24262D), Color(0xFFFFB547), Color(0xFFFF8A80)),
  'dark': Wall(Color(0xFF16171C), Color(0xFF202229), Color(0xFF2B2E36), Color(0xFFECEEF4), Color(0xFFA3A6B4), Color(0xFF33363F), Color(0xFFFFB547), Color(0xFFFF8A80)),
  'light': Wall(Color(0xFFFBFBFE), Color(0xFFF0F1F7), Color(0xFFE4E6EF), Color(0xFF16171C), Color(0xFF5B5E6C), Color(0xFFDCDEE8), Color(0xFF9A5A00), Color(0xFFB3261E)),
};

const presets = <String, (String, int, int)>{
  'fluid': ('Fluid', 0xFF0A84FF, 0xFF64D2FF),
  'aurora': ('Aurora', 0xFF8FA8FF, 0xFF3EE6C1),
  'ocean': ('Ocean', 0xFF4FC3FF, 0xFF5EF0E0),
  'ember': ('Ember', 0xFFFF8A5C, 0xFFFFCF5C),
  'rose': ('Rose', 0xFFFF7EB6, 0xFFC7A2FF),
  'forest': ('Forest', 0xFF7DDC8A, 0xFFD4F06B),
  'mono': ('Mono', 0xFFE6E7EE, 0xFF9DA3B4),
};

const swatches = [0xFF0A84FF, 0xFF64D2FF, 0xFF8FA8FF, 0xFF4FC3FF, 0xFF3EE6C1, 0xFF7DDC8A, 0xFFD4F06B, 0xFFFFCF5C, 0xFFFF8A5C, 0xFFFF6B6B, 0xFFFF7EB6, 0xFFC7A2FF, 0xFFE6E7EE];

double _lum(Color c) {
  double ch(double v) => v <= .03928 ? v / 12.92 : math.pow((v + .055) / 1.055, 2.4).toDouble();
  return .2126 * ch(c.r) + .7152 * ch(c.g) + .0722 * ch(c.b);
}

Color _darken(Color c, double t) => Color.from(alpha: 1, red: c.r * (1 - t), green: c.g * (1 - t), blue: c.b * (1 - t));
Color mix(Color a, Color b, double t) => Color.lerp(b, a, t)!;

/// The colours one screen is drawn with.
class Pal {
  final Wall w;
  final Color p, aq, onP;
  final double r1, r2;
  final double textScale;
  final bool calm;
  final bool light;

  Pal._(this.w, this.p, this.aq, this.onP, this.r1, this.r2, this.textScale, this.calm, this.light);

  factory Pal.from(ThemeSettings t, Brightness platform) {
    final wallName = t.wall == 'system' ? (platform == Brightness.light ? 'light' : 'black') : t.wall;
    final w = walls[wallName] ?? walls['black']!;
    var p = Color(t.primary), aq = Color(t.second);
    if (wallName == 'light') {
      while (_lum(p) > .28) {
        p = _darken(p, .12);
      }
      while (_lum(aq) > .3) {
        aq = _darken(aq, .12);
      }
    }
    final r = [(8.0, 6.0), (18.0, 14.0), (28.0, 20.0)][t.corners.clamp(0, 2)];
    return Pal._(w, p, aq, _lum(p) > .4 ? const Color(0xFF0A0B10) : Colors.white, r.$1, r.$2, t.textScale / 100, t.calm, wallName == 'light');
  }

  Color get bg => w.bg;
  Color get s1 => w.s1;
  Color get s2 => w.s2;
  Color get ink => w.ink;
  Color get mut => w.mut;
  Color get line => w.line;
  Color get warn => w.warn;
  Color get err => w.err;
  Color get pc => mix(p, bg, .22);
  Color get aqc => mix(aq, bg, .18);
  Color get water => mix(p, bg, .55);
  Color get warnc => mix(warn, bg, .18);
  Color get errc => mix(err, bg, .18);

  ThemeData theme() {
    final scheme = ColorScheme(
      brightness: light ? Brightness.light : Brightness.dark,
      primary: p, onPrimary: onP, secondary: aq, onSecondary: onP, error: err, onError: bg,
      surface: bg, onSurface: ink, surfaceContainerHighest: s2, surfaceContainer: s1, outline: line, onSurfaceVariant: mut,
    );
    return ThemeData(
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
      fontFamily: 'Roboto Flex',
      splashFactory: InkSparkle.splashFactory,
      dividerColor: line,
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? onP : mut),
        trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p : s2),
        trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p : mut),
      ),
      checkboxTheme: CheckboxThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p : Colors.transparent), checkColor: WidgetStatePropertyAll(onP), side: BorderSide(color: mut, width: 2)),
      radioTheme: RadioThemeData(fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p : mut)),
      sliderTheme: SliderThemeData(activeTrackColor: p, thumbColor: p, inactiveTrackColor: s2),
      textSelectionTheme: TextSelectionThemeData(cursorColor: p, selectionColor: p.withValues(alpha: .35)),
      snackBarTheme: SnackBarThemeData(backgroundColor: ink, contentTextStyle: TextStyle(color: bg, fontSize: 15, fontWeight: FontWeight.w500), behavior: SnackBarBehavior.floating, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(r2))),
      progressIndicatorTheme: ProgressIndicatorThemeData(color: p),
      textTheme: const TextTheme().apply(bodyColor: ink, displayColor: ink, fontFamily: 'Roboto Flex'),
    );
  }
}

/// Makes the current [Pal] available to every screen.
class PalScope extends InheritedWidget {
  final Pal pal;
  const PalScope({super.key, required this.pal, required super.child});
  static Pal of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<PalScope>()!.pal;
  @override
  bool updateShouldNotify(PalScope old) => old.pal != pal;
}

extension PalX on BuildContext {
  Pal get pal => PalScope.of(this);
}
