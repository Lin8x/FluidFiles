import 'package:material_ui/material_ui.dart';

import '../../core/look.dart';
import '../../files/kinds.dart';

/// The file manager's colours, from the approved mockup (draft 16): neutral greys like Finder,
/// one system-blue accent, solid blue row selection (grey in the inactive pane).
class FmColors {
  final bool light;
  final Color bg, side, bar, s1, s2, hover, line, ink, mut, faint, acc, onAcc, sel, selBorder, drop, ok, err, warn, folder, rowSel, rowSelInactive;
  final List<BoxShadow> shadow;
  final Map<Kind, Color> kinds;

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
    this.kinds = const {},
  });

  static const dark = FmColors._(
    light: false,
    bg: Color(0xFF1D1D1F),
    side: Color(0xFF2A2B2E),
    bar: Color(0xFF2B2B2E),
    s1: Color(0xFF28282B),
    s2: Color(0xFF3C3C40),
    hover: Color(0x12FFFFFF),
    line: Color(0x1AFFFFFF),
    ink: Color(0xFFF2F2F4),
    mut: Color(0xFFAEAEB4),
    faint: Color(0xFF85858C),
    acc: Color(0xFF0A84FF),
    onAcc: Color(0xFFFFFFFF),
    sel: Color(0x380A84FF),
    selBorder: Color(0x990A84FF),
    drop: Color(0x290A84FF),
    ok: Color(0xFF32D74B),
    err: Color(0xFFFF453A),
    warn: Color(0xFFFF9F0A),
    folder: Color(0xFF58AEF2),
    rowSel: Color(0xFF0A62D6),
    rowSelInactive: Color(0xFF3A3A3C),
    shadow: [BoxShadow(color: Color(0x80000000), blurRadius: 36, offset: Offset(0, 12))],
  );

  static const lightTheme = FmColors._(
    light: true,
    bg: Color(0xFFFFFFFF),
    side: Color(0xFFEEF0F3),
    bar: Color(0xFFF8F8FA),
    s1: Color(0xFFF5F5F7),
    s2: Color(0xFFE3E3E8),
    hover: Color(0x0D000000),
    line: Color(0x1A000000),
    ink: Color(0xFF1D1D1F),
    mut: Color(0xFF63636A),
    faint: Color(0xFF85858C),
    acc: Color(0xFF007AFF),
    onAcc: Color(0xFFFFFFFF),
    sel: Color(0x21007AFF),
    selBorder: Color(0x80007AFF),
    drop: Color(0x1A007AFF),
    ok: Color(0xFF28A745),
    err: Color(0xFFE5352B),
    warn: Color(0xFFD97706),
    folder: Color(0xFF46A4EE),
    rowSel: Color(0xFF0A66E0),
    rowSelInactive: Color(0xFFDCDCE1),
    shadow: [BoxShadow(color: Color(0x29000000), blurRadius: 32, offset: Offset(0, 12))],
  );

  /// The colours for a look: its light or dark base, with the preset's and the person's own on top.
  static FmColors of(ThemeSettings t, Brightness system) {
    final sysLight = system == Brightness.light, light = t.isLight(sysLight);
    final b = light ? lightTheme : dark, m = t.effective(sysLight);
    if (m.isEmpty) return b;
    Color g(String k, Color or) => m[k] == null ? or : Color(m[k]!);
    final acc = g('acc', b.acc);
    final row = m['rowsel'] != null
        ? Color(m['rowsel']!)
        : m['acc'] != null
        ? _calmer(acc)
        : b.rowSel;
    return FmColors._(
      light: light,
      bg: g('bg', b.bg),
      side: g('side', b.side),
      bar: g('bar', b.bar),
      s1: g('s1', b.s1),
      s2: g('s2', b.s2),
      hover: g('hover', b.hover),
      line: g('line', b.line),
      ink: g('ink', b.ink),
      mut: g('mut', b.mut),
      faint: g('faint', b.faint),
      acc: acc,
      onAcc: on(acc),
      sel: m['acc'] == null ? b.sel : acc.withValues(alpha: light ? .13 : .22),
      selBorder: m['acc'] == null ? b.selBorder : acc.withValues(alpha: .6),
      drop: m['acc'] == null ? b.drop : acc.withValues(alpha: light ? .1 : .16),
      ok: g('ok', b.ok),
      err: g('err', b.err),
      warn: g('warn', b.warn),
      folder: g('fold', b.folder),
      rowSel: row,
      rowSelInactive: g('rowsel2', b.rowSelInactive),
      shadow: b.shadow,
      kinds: {for (final k in Kind.values) if (m['kind.${k.name}'] != null) k: Color(m['kind.${k.name}']!)},
    );
  }

  /// Darkened until white text is easy to read on it.
  static Color _calmer(Color c) {
    var x = c;
    while (x.computeLuminance() > .22) {
      x = Color.lerp(x, Colors.black, .12)!;
    }
    return x;
  }

  /// Black or white, whichever reads better on [c].
  static Color on(Color c) => c.computeLuminance() > .4 ? const Color(0xFF111113) : Colors.white;

  /// Every other row of a list.
  Color get stripe => light ? const Color(0x07000000) : const Color(0x08FFFFFF);

  /// The round groups the toolbar's buttons sit in, and their edge.
  Color get group => light ? bg : const Color(0x16FFFFFF);
  Color get groupLine => light ? const Color(0x17000000) : const Color(0x17FFFFFF);

  /// Behind the cards of a page such as Settings.
  Color get page => light ? Color.alphaBlend(const Color(0x0A000000), bg) : bg;

  /// What floats over the files: menus and dialogs.
  Color get float => light ? bg : bar;

  /// The folder or page that's open, in the sidebar.
  Color get here => ink.withValues(alpha: light ? .1 : .13);

  Color kind(Kind k) => k == Kind.folder ? folder : kinds[k] ?? k.color;

  /// The colour behind an id from Settings › Appearance.
  Color byId(String id) => switch (id) {
    'bg' => bg,
    'side' => side,
    'bar' => bar,
    's1' => s1,
    's2' => s2,
    'line' => line,
    'hover' => hover,
    'ink' => ink,
    'mut' => mut,
    'faint' => faint,
    'acc' => acc,
    'rowsel' => rowSel,
    'rowsel2' => rowSelInactive,
    'fold' => folder,
    'ok' => ok,
    'warn' => warn,
    'err' => err,
    _ => kind(Kind.values.asNameMap()[id.replaceFirst('kind.', '')] ?? Kind.other),
  };

  /// Text on a selected row.
  Color selInk(bool activePane) => activePane ? on(rowSel) : ink;
  Color selMut(bool activePane) => activePane ? on(rowSel).withValues(alpha: .82) : mut;

  ThemeData theme(ThemeData base) => base.copyWith(
    colorScheme: base.colorScheme.copyWith(primary: acc, onPrimary: onAcc, surface: bg, onSurface: ink, outline: line, onSurfaceVariant: mut),
    scaffoldBackgroundColor: bg,
    dividerColor: line,
    tooltipTheme: TooltipThemeData(
      waitDuration: const Duration(milliseconds: 600),
      decoration: BoxDecoration(color: light ? const Color(0xFF3A3A3C) : const Color(0xFFE5E5EA), borderRadius: BorderRadius.circular(8)),
      textStyle: TextStyle(fontSize: 13, color: light ? Colors.white : const Color(0xFF1D1D1F)),
    ),
    textSelectionTheme: TextSelectionThemeData(cursorColor: acc, selectionColor: acc.withValues(alpha: .35), selectionHandleColor: acc),
    scrollbarTheme: ScrollbarThemeData(thickness: const WidgetStatePropertyAll(7), radius: const Radius.circular(4), thumbColor: WidgetStatePropertyAll(mut.withValues(alpha: .4))),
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
  static const double body = 15;
  static const double small = 13;
  static const double tiny = 12.5;
}
