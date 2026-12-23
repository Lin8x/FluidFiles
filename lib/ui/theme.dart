import 'package:material_ui/material_ui.dart';

import '../core/store.dart';
import 'files/fm_theme.dart';

/// The surfaces and texts one page is drawn with.
class Wall {
  final Color bg, s1, s2, ink, mut, line, warn, err;
  const Wall(this.bg, this.s1, this.s2, this.ink, this.mut, this.line, this.warn, this.err);
}

Color mix(Color a, Color b, double t) => Color.lerp(b, a, t)!;

/// The colours one screen is drawn with.
class Pal {
  final Wall w;
  final Color p, aq, onP;
  final double r1, r2;
  final double textScale;
  final bool calm;
  final bool light;
  final String? font;

  Pal._(this.w, this.p, this.aq, this.onP, this.r1, this.r2, this.textScale, this.calm, this.light, this.font);

  /// The same colours as the file manager's ([FmColors]), for the app's other pages.
  factory Pal.from(ThemeSettings t, Brightness platform) {
    final c = FmColors.of(t, platform);
    // Lines are see-through in the file manager; here they also sit on raised surfaces.
    final w = Wall(c.bg, c.s1, c.s2, c.ink, c.mut, Color.alphaBlend(c.line, c.s1), c.warn, c.err);
    final r = [(4.0, 3.0), (10.0, 8.0), (16.0, 12.0)][t.corners.clamp(0, 2)];
    return Pal._(w, c.acc, c.light ? c.acc : Color.lerp(c.acc, const Color(0xFF64D2FF), .5)!, c.onAcc, r.$1, r.$2, t.textScale / 100, t.calm, c.light, switch (t.font) { '' => 'Roboto Flex', 'system' => null, 'mono' => 'monospace', _ => t.font });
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
      fontFamily: font,
      fontFamilyFallback: const ['Roboto Flex'],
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
      textTheme: const TextTheme().apply(bodyColor: ink, displayColor: ink, fontFamily: font, fontFamilyFallback: const ['Roboto Flex']),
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
