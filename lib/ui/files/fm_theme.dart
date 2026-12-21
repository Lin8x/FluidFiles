import 'package:material_ui/material_ui.dart';

/// The file manager's colours, from the approved mockup (draft 12): neutral greys like Finder,
/// one system-blue accent, solid blue row selection (grey in the inactive pane).
class FmColors {
  final bool light;
  final Color bg, side, bar, s1, s2, hover, line, ink, mut, faint, acc, onAcc, sel, selBorder, drop, ok, err, warn, folder, rowSel, rowSelInactive;
  final List<BoxShadow> shadow;

  const FmColors._({
    required this.light,
    required this.bg,
    required this.side,
    required this.bar,
    required this.s1,
    required this.s2,
    required this.hover,
    required this.line,
    required this.ink,
    required this.mut,
    required this.faint,
    required this.acc,
    required this.onAcc,
    required this.sel,
    required this.selBorder,
    required this.drop,
    required this.ok,
    required this.err,
    required this.warn,
    required this.folder,
    required this.rowSel,
    required this.rowSelInactive,
    required this.shadow,
  });

  static const dark = FmColors._(
    light: false,
    bg: Color(0xFF1E1E1E),
    side: Color(0xFF252526),
    bar: Color(0xFF2A2A2B),
    s1: Color(0xFF2C2C2E),
    s2: Color(0xFF3A3A3C),
    hover: Color(0x0EFFFFFF),
    line: Color(0x16FFFFFF),
    ink: Color(0xFFECECEE),
    mut: Color(0xFFA1A1A6),
    faint: Color(0xFF6E6E73),
    acc: Color(0xFF0A84FF),
    onAcc: Color(0xFFFFFFFF),
    sel: Color(0x380A84FF),
    selBorder: Color(0x990A84FF),
    drop: Color(0x290A84FF),
    ok: Color(0xFF32D74B),
    err: Color(0xFFFF453A),
    warn: Color(0xFFFF9F0A),
    folder: Color(0xFF5AA9FF),
    rowSel: Color(0xFF0A64D8),
    rowSelInactive: Color(0xFF3A3A3C),
    shadow: [BoxShadow(color: Color(0x80000000), blurRadius: 36, offset: Offset(0, 12))],
  );

  static const lightTheme = FmColors._(
    light: true,
    bg: Color(0xFFFFFFFF),
    side: Color(0xFFF3F3F5),
    bar: Color(0xFFF7F7F8),
    s1: Color(0xFFF2F2F4),
    s2: Color(0xFFE5E5EA),
    hover: Color(0x0B000000),
    line: Color(0x17000000),
    ink: Color(0xFF1D1D1F),
    mut: Color(0xFF6E6E73),
    faint: Color(0xFFA1A1A6),
    acc: Color(0xFF007AFF),
    onAcc: Color(0xFFFFFFFF),
    sel: Color(0x21007AFF),
    selBorder: Color(0x80007AFF),
    drop: Color(0x1A007AFF),
    ok: Color(0xFF28A745),
    err: Color(0xFFE5352B),
    warn: Color(0xFFD97706),
    folder: Color(0xFF3D8EF0),
    rowSel: Color(0xFF0A6CFF),
    rowSelInactive: Color(0xFFDCDCE1),
    shadow: [BoxShadow(color: Color(0x29000000), blurRadius: 32, offset: Offset(0, 12))],
  );

  /// Text on a selected row: white on blue, normal on the grey of an inactive pane.
  Color selInk(bool activePane) => activePane ? Colors.white : ink;
  Color selMut(bool activePane) => activePane ? const Color(0xD1FFFFFF) : mut;

  ThemeData theme(ThemeData base) => base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: acc, onPrimary: onAcc, surface: bg, onSurface: ink, outline: line, onSurfaceVariant: mut),
    scaffoldBackgroundColor: bg,
    dividerColor: line,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      decoration: BoxDecoration(color: light ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA), borderRadius: BorderRadius.circular(6)),
      textStyle: TextStyle(fontSize: 12, color: light ? Colors.white : const Color(0xFF1D1D1F)),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: acc, selectionColor: acc.withValues(alpha: .35), selectionHandleColor: acc),
    scrollbarTheme: ScrollbarThemeData(thickness: const WidgetStatePropertyAll(6), radius: const Radius.circular(3), thumbColor: WidgetStatePropertyAll(mut.withValues(alpha: .4))),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? acc : Colors.transparent),
      checkColor: WidgetStatePropertyAll(onAcc),
      side: BorderSide(color: mut, width: 1.5),
    ),
  );
}

class FmTheme extends InheritedWidget {
  final FmColors c;
  const FmTheme({super.key, required this.c, required super.child});
  static FmColors of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FmTheme>()?.c ?? FmColors.dark;
  @override
  bool updateShouldNotify(FmTheme old) => old.c != c;
}

extension FmX on BuildContext {
  FmColors get fm => FmTheme.of(this);
}

/// Text sizes from the mockup.
abstract final class FmText {
  static const double body = 13;
  static const double small = 12;
  static const double tiny = 11.5;
}
