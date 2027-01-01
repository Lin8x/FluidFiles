import 'dart:convert';

/// Every colour of the app that can be changed, by id, with its name in Settings.
const lookColors = <String, String>{
  'bg': 'Background',
  'side': 'Sidebar',
  'bar': 'Bars and menus',
  's1': 'Surface',
  's2': 'Raised surface',
  'line': 'Lines',
  'hover': 'Hover',
  'ink': 'Text',
  'mut': 'Secondary text',
  'faint': 'Faint text',
  'acc': 'Accent',
  'rowsel': 'Selected row',
  'rowsel2': 'Selected row, other pane',
  'fold': 'Folders',
  'ok': 'Success',
  'warn': 'Warning',
  'err': 'Error',
};

/// The colour of each kind of file, by id: "kind.image" and so on.
const lookKinds = <String, String>{
  'kind.image': 'Images',
  'kind.video': 'Videos',
  'kind.audio': 'Audio',
  'kind.pdf': 'PDFs',
  'kind.doc': 'Documents',
  'kind.sheet': 'Spreadsheets',
  'kind.slides': 'Presentations',
  'kind.archive': 'Archives',
  'kind.code': 'Code',
  'kind.app': 'Apps',
};

/// A ready-made theme: its name, whether it starts from dark or light, and what it changes.
class LookPreset {
  final String name;
  final bool light;
  final Map<String, int> colors;
  const LookPreset(this.name, this.colors, {this.light = false});
}

const lookPresets = <String, LookPreset>{
  'ff-dark': LookPreset('FluidFiles Dark', {}),
  'ff-light': LookPreset('FluidFiles Light', {}, light: true),
  'finder': LookPreset('Finder', {'side': 0xFF2B2B2D, 'bar': 0xFF2C2C2E, 'rowsel': 0xFF0058D0, 'fold': 0xFF4FA4F7}),
  'win11': LookPreset('Windows 11', {'bg': 0xFF202020, 'side': 0xFF1C1C1C, 'bar': 0xFF2B2B2B, 's1': 0xFF2D2D2D, 's2': 0xFF383838, 'acc': 0xFF4CC2FF, 'rowsel': 0xFF2D4B62, 'fold': 0xFFF8D775}),
  'breeze': LookPreset('Breeze (KDE)', {'bg': 0xFF232629, 'side': 0xFF2A2E32, 'bar': 0xFF31363B, 's1': 0xFF2F3439, 's2': 0xFF3B4045, 'acc': 0xFF3DAEE9, 'rowsel': 0xFF2A6F96, 'fold': 0xFF3DAEE9}),
  'nord': LookPreset('Nord', {'bg': 0xFF2E3440, 'side': 0xFF3B4252, 'bar': 0xFF353C4A, 's1': 0xFF3B4252, 's2': 0xFF434C5E, 'ink': 0xFFECEFF4, 'mut': 0xFFA3ABBA, 'faint': 0xFF7B8394, 'acc': 0xFF88C0D0, 'rowsel': 0xFF5E81AC, 'fold': 0xFF81A1C1}),
  'dracula': LookPreset('Dracula', {'bg': 0xFF282A36, 'side': 0xFF21222C, 'bar': 0xFF2C2E3B, 's1': 0xFF343746, 's2': 0xFF44475A, 'ink': 0xFFF8F8F2, 'mut': 0xFFB6B9CC, 'faint': 0xFF7F83A0, 'acc': 0xFFBD93F9, 'rowsel': 0xFF6272A4, 'fold': 0xFF8BE9FD}),
  'solar': LookPreset('Solarized Light', {'bg': 0xFFFDF6E3, 'side': 0xFFEEE8D5, 'bar': 0xFFF5EFDC, 's1': 0xFFEEE8D5, 's2': 0xFFE4DDC8, 'ink': 0xFF073642, 'mut': 0xFF586E75, 'faint': 0xFF93A1A1, 'acc': 0xFF268BD2, 'rowsel': 0xFF268BD2, 'rowsel2': 0xFFE4DDC8, 'fold': 0xFFB58900}, light: true),
  'oled': LookPreset('OLED black', {'bg': 0xFF000000, 'side': 0xFF000000, 'bar': 0xFF0A0A0A, 's1': 0xFF111111, 's2': 0xFF1C1C1C, 'rowsel2': 0xFF1C1C1C}),
  'hc': LookPreset('High contrast', {'bg': 0xFF000000, 'side': 0xFF000000, 'bar': 0xFF000000, 's1': 0xFF000000, 's2': 0xFF1A1A1A, 'line': 0xFFFFFFFF, 'ink': 0xFFFFFFFF, 'mut': 0xFFFFFFFF, 'faint': 0xFFD0D0D0, 'acc': 0xFFFFFF00, 'rowsel': 0xFF1A1AFF, 'fold': 0xFFFFFF00}),
};

/// The icon and colour picked for one file extension.
class ExtIcon {
  final String glyph;
  final int color;
  const ExtIcon(this.glyph, this.color);
}

const toolbarButtons = <String, String>{
  'new': 'New',
  'share': 'Share',
  'transfers': 'Transfers',
  'cloud': 'Cloud and backup',
  'sort': 'Sort',
  'view': 'View',
  'details': 'Details pane',
  'cut': 'Cut',
  'copy': 'Copy',
  'paste': 'Paste',
  'rename': 'Rename',
  'delete': 'Delete',
  'organize': 'Organize',
  'split': 'Split view',
  'up': 'Up one folder',
};
const windowButtons = {'left': 'On the left', 'right': 'On the right', 'system': 'From my desktop'};
const defaultToolbar = {'new', 'share', 'transfers', 'cloud', 'sort', 'view', 'details'};
const sidebarSections = {'fav': 'Favourites', 'devices': 'Devices', 'cloud': 'Cloud and backup', 'drives': 'Drives', 'network': 'Network'};
const detailColumns = {'date': 'Date modified', 'size': 'Size', 'kind': 'Kind', 'status': 'Status'};

/// How the app looks: a preset, what was changed on top of it, and which parts show.
class ThemeSettings {
  /// dark | light | system (follows the system, with the FluidFiles colours).
  String wall;
  String preset; // a key of [lookPresets], or the name of one of [saved]
  /// What's changed on top of the preset: ids from [lookColors] and [lookKinds].
  Map<String, int> colors;

  /// Presets the person saved: name → base and colours.
  Map<String, LookPreset> saved;
  int corners; // 0 square, 1 soft, 2 round
  int textScale; // percent
  int uiScale; // percent
  String font; // '' the app's own, 'system', 'mono', or a font's name
  bool filled; // icons
  bool roomy; // taller rows
  bool calm; // less motion
  bool thumbs;
  String icons; // app | mono | system (the desktop's icon theme, on Linux)
  Map<String, ExtIcon> ext;
  Set<String> toolbar;
  Set<String> hidden; // sidebar sections
  Set<String> columnsOff;

  /// Where the window's own buttons are: a key of [windowButtons]. macOS keeps its own.
  String winButtons;

  /// Changed shortcuts: command → keys, like "Ctrl+Shift+N".
  Map<String, String> keys;

  ThemeSettings({
    this.wall = 'dark',
    this.preset = 'ff-dark',
    Map<String, int>? colors,
    Map<String, LookPreset>? saved,
    this.corners = 1,
    this.textScale = 100,
    this.uiScale = 100,
    this.font = '',
    this.filled = true,
    this.roomy = false,
    this.calm = false,
    this.thumbs = true,
    this.icons = 'app',
    Map<String, ExtIcon>? ext,
    Set<String>? toolbar,
    Set<String>? hidden,
    Set<String>? columnsOff,
    Map<String, String>? keys,
    this.winButtons = 'left',
  }) : colors = colors ?? {},
       saved = saved ?? {},
       ext = ext ?? {},
       toolbar = toolbar ?? {...defaultToolbar},
       hidden = hidden ?? {},
       columnsOff = columnsOff ?? {},
       keys = keys ?? {};

  LookPreset get base => lookPresets[preset] ?? saved[preset] ?? lookPresets['ff-dark']!;
  bool isLight(bool systemLight) => wall == 'system' ? systemLight : wall == 'light';

  /// The preset's colours with the person's own on top. When the light or dark base was
  /// switched by hand, the preset's own colours don't fit it any more.
  Map<String, int> effective(bool systemLight) => {if (wall != 'system' && base.light == isLight(systemLight)) ...base.colors, ...colors};

  void usePreset(String id) {
    preset = id;
    colors = {};
    wall = base.light ? 'light' : 'dark';
  }

  /// Keeps the look as it is now under [name].
  void saveAs(String name, bool systemLight) {
    final light = isLight(systemLight);
    saved = {...saved, name: LookPreset(name, effective(systemLight), light: light)};
    usePreset(name);
  }

  /// A theme as a file others can use: colours, shapes and file icons, nothing personal.
  String export(bool systemLight) => const JsonEncoder.withIndent('  ').convert({
    'fluidfilesTheme': 1,
    'name': colors.isEmpty ? base.name : '${base.name}, changed',
    'base': isLight(systemLight) ? 'light' : 'dark',
    'colors': {for (final e in effective(systemLight).entries) e.key: hexOf(e.value)},
    'corners': corners,
    'filled': filled,
    if (ext.isNotEmpty) 'icons': {for (final e in ext.entries) e.key: {'icon': e.value.glyph, 'color': hexOf(e.value.color)}},
  });

  /// Adds a theme from a file and uses it. Returns its name. Throws [FormatException] when it
  /// isn't a theme; anything in it that isn't known is left out.
  String import(String text) {
    final Object? j;
    try {
      j = jsonDecode(text);
    } catch (_) {
      throw const FormatException('This isn’t a theme file.');
    }
    if (j is! Map || j['fluidfilesTheme'] is! int || j['colors'] is! Map) throw const FormatException('This isn’t a FluidFiles theme.');
    final c = <String, int>{};
    for (final MapEntry(key: k, value: v) in (j['colors'] as Map).entries) {
      final n = parseHex('$v');
      if (n != null && (lookColors.containsKey(k) || lookKinds.containsKey(k))) c['$k'] = n;
    }
    var name = '${j['name'] ?? 'Imported theme'}'.replaceAll(RegExp(r'[\x00-\x1f]'), ' ').trim();
    if (name.length > 40) name = name.substring(0, 40);
    if (name.isEmpty) name = 'Imported theme';
    final plain = name;
    for (var i = 2; saved.containsKey(name) || lookPresets.values.any((p) => p.name == name); i++) {
      name = '$plain $i';
    }
    saved = {...saved, name: LookPreset(name, c, light: j['base'] == 'light')};
    usePreset(name);
    if (j['corners'] case final int n) corners = n.clamp(0, 2);
    if (j['filled'] case final bool b) filled = b;
    if (j['icons'] case final Map m) ext = {...ext, ..._ext(m)};
    return name;
  }

  static Map<String, ExtIcon> _ext(Map m) => {
    for (final MapEntry(key: k, value: v) in m.entries)
      if (RegExp(r'^[a-z0-9_+-]{1,16}$').hasMatch('$k') && v is Map && parseHex('${v['color']}') != null) '$k': ExtIcon('${v['icon']}', parseHex('${v['color']}')!),
  };

  Map<String, dynamic> toJson() => {
    'wall': wall,
    'preset': preset,
    'colors': {for (final e in colors.entries) e.key: hexOf(e.value)},
    'saved': {for (final e in saved.entries) e.key: {'light': e.value.light, 'colors': {for (final c in e.value.colors.entries) c.key: hexOf(c.value)}}},
    'corners': corners,
    'text': textScale,
    'ui': uiScale,
    'font': font,
    'filled': filled,
    'roomy': roomy,
    'calm': calm,
    'thumbs': thumbs,
    'icons': icons,
    'ext': {for (final e in ext.entries) e.key: {'icon': e.value.glyph, 'color': hexOf(e.value.color)}},
    'toolbar': toolbar.toList(),
    'hidden': hidden.toList(),
    'columnsOff': columnsOff.toList(),
    'keys': keys,
    'winButtons': winButtons,
  };

  static ThemeSettings fromJson(Map j) {
    Map<String, int> cols(Object? m) => {if (m is Map) for (final e in m.entries) '${e.key}': ?parseHex('${e.value}')};
    Set<String> set(Object? l, Set<String> or) => l is List ? {for (final x in l) '$x'} : {...or};
    final t = ThemeSettings(
      // "black" was the default before 0.3.0; the greys replaced it.
      wall: const {'light', 'system'}.contains(j['wall']) ? j['wall'] : 'dark',
      preset: '${j['preset'] ?? 'ff-dark'}',
      colors: cols(j['colors']),
      saved: {
        if (j['saved'] case final Map m)
          for (final e in m.entries)
            if (e.value is Map) '${e.key}': LookPreset('${e.key}', cols((e.value as Map)['colors']), light: (e.value as Map)['light'] == true),
      },
      corners: (j['corners'] as num?)?.toInt().clamp(0, 2) ?? 1,
      textScale: (j['text'] as num?)?.toInt().clamp(80, 150) ?? 100,
      uiScale: (j['ui'] as num?)?.toInt().clamp(80, 140) ?? 100,
      font: '${j['font'] ?? ''}',
      filled: j['filled'] ?? true,
      roomy: j['roomy'] ?? false,
      calm: j['calm'] ?? false,
      thumbs: j['thumbs'] ?? true,
      // 'auto' was the default before the app had its own full set of icons.
      icons: switch (j['icons']) {
        'mono' => 'mono',
        'system' => 'system',
        _ => 'app',
      },
      ext: j['ext'] is Map ? _ext(j['ext']) : null,
      toolbar: set(j['toolbar'], defaultToolbar),
      hidden: set(j['hidden'], const {}),
      columnsOff: set(j['columnsOff'], const {}),
      keys: {if (j['keys'] case final Map m) for (final e in m.entries) '${e.key}': '${e.value}'},
      winButtons: windowButtons.containsKey(j['winButtons']) ? j['winButtons'] : 'left',
    );
    if (!lookPresets.containsKey(t.preset) && !t.saved.containsKey(t.preset)) {
      // A theme from 0.2.0: its main colour becomes the accent.
      final old = j['p'];
      if (old is int && old != 0xFF0A84FF) t.colors['acc'] = old;
      t.preset = t.wall == 'light' ? 'ff-light' : 'ff-dark';
    }
    return t;
  }
}

/// "#0a84ff", or "#160a84ff" when it's see-through (alpha first).
String hexOf(int c) {
  final s = (c & 0xffffffff).toRadixString(16).padLeft(8, '0');
  return '#${s.startsWith('ff') ? s.substring(2) : s}';
}

int? parseHex(String s) {
  final m = RegExp(r'^#?([0-9a-fA-F]{6}|[0-9a-fA-F]{8}|[0-9a-fA-F]{3})$').firstMatch(s.trim());
  if (m == null) return null;
  var h = m[1]!;
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  return int.parse(h.length == 6 ? 'ff$h' : h, radix: 16);
}
