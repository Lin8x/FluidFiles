import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

/// One icon file in a theme.
class IconFile {
  final String path;
  final String theme; // the theme folder it's in
  final int size; // nominal size; 0 for scalable
  final bool scalable;
  const IconFile(this.path, this.theme, this.size, this.scalable);
}

/// The system's file icons, found the way the desktop finds them: the file's MIME type from
/// the shared MIME database (`globs2`), then the icon of that name in the current icon theme
/// (freedesktop.org Icon Theme spec), following the theme's `Inherits=` chain down to
/// `hicolor`. Linux only; other systems keep the app's own icons for now.
class SystemIcons {
  /// Lower-case extension (or whole file name) → MIME type.
  final Map<String, String> globs;

  /// MIME type → icon names to try, best first (its own icon, then the generic one).
  final Map<String, String> mimeIcon, genericIcon;

  /// Icon name → files in the theme chain (earlier themes first).
  final Map<String, List<IconFile>> icons;
  final String theme;

  SystemIcons._(this.globs, this.mimeIcon, this.genericIcon, this.icons, this.theme);

  static SystemIcons? instance;

  /// Folders with their own icons (Documents, Downloads...): path → icon name.
  static Map<String, String> special = {};

  /// Loads the theme index on a background isolate. Does nothing off Linux, or when there is
  /// no MIME database or icon theme.
  static Future<SystemIcons?> load({String? themeOverride, Map<String, String>? env}) async {
    if (!Platform.isLinux && env == null) return null;
    env ??= Platform.environment;
    final theme = themeOverride ?? await _currentTheme(env);
    try {
      final e = env;
      final r = await Isolate.run(() => _build(e, theme));
      return instance = r;
    } catch (_) {
      return null;
    }
  }

  String? mimeOf(String name) {
    final lower = name.toLowerCase();
    final whole = globs['=$lower'];
    if (whole != null) return whole;
    // Longest extension first: "a.tar.gz" is a compressed tar, not just gzip.
    var i = lower.indexOf('.', 1);
    while (i >= 0) {
      final m = globs[lower.substring(i + 1)];
      if (m != null) return m;
      i = lower.indexOf('.', i + 1);
    }
    return null;
  }

  /// The icon names to try for a file, best first.
  List<String> namesFor(String name, {bool dir = false, String? special}) {
    if (dir) return [?special, 'folder', 'inode-directory'];
    final mime = mimeOf(name);
    if (mime == null) return const ['text-x-generic', 'unknown', 'application-octet-stream'];
    final top = mime.split('/').first;
    return [?mimeIcon[mime], mime.replaceAll('/', '-'), ?genericIcon[mime], '$top-x-generic', if (top == 'application') 'application-x-executable', 'text-x-generic', 'unknown'];
  }

  /// The best file for [names] at [size] logical pixels (a scalable one if there is one, else
  /// the smallest bitmap at least that big, else the biggest).
  IconFile? lookup(List<String> names, double size) {
    for (final n in names) {
      final files = icons[n];
      if (files == null || files.isEmpty) continue;
      // Only the first theme in the chain that has this icon counts.
      final same = files.where((f) => f.theme == files.first.theme).toList();
      // Scalable icons are the full-colour designs; small fixed sizes are often monochrome
      // panel glyphs. Without a scalable one, the smallest at least this big.
      final svg = same.where((f) => f.scalable).toList();
      if (svg.isNotEmpty) return svg.first;
      final sized = same.where((f) => f.size >= size).toList()..sort((a, b) => a.size.compareTo(b.size));
      if (sized.isNotEmpty) return sized.first;
      same.sort((a, b) => b.size.compareTo(a.size));
      return same.first;
    }
    return null;
  }

  /// Folder icons for the usual places (Documents, Downloads...).
  static String? specialFolder(String path, Map<String, String> dirs, String home) {
    if (path == home) return 'user-home';
    for (final MapEntry(key: k, value: v) in dirs.entries) {
      if (v == path) {
        return const {'desktop': 'user-desktop', 'documents': 'folder-documents', 'downloads': 'folder-download', 'pictures': 'folder-pictures', 'music': 'folder-music', 'videos': 'folder-videos'}[k];
      }
    }
    return null;
  }
}

Future<String> _currentTheme(Map<String, String> env) async {
  final home = env['HOME'] ?? '/';
  // KDE Plasma
  try {
    final f = File(p.join(env['XDG_CONFIG_HOME'] ?? p.join(home, '.config'), 'kdeglobals'));
    if (await f.exists()) {
      var inIcons = false;
      for (final l in await f.readAsLines()) {
        final t = l.trim();
        if (t.startsWith('[')) inIcons = t == '[Icons]';
        if (inIcons && t.startsWith('Theme=')) return t.substring(6).trim();
      }
    }
  } catch (_) {}
  // GNOME and friends
  try {
    final r = await Process.run('gsettings', ['get', 'org.gnome.desktop.interface', 'icon-theme']);
    final v = (r.stdout as String).trim().replaceAll("'", '');
    if (r.exitCode == 0 && v.isNotEmpty) return v;
  } catch (_) {}
  final desk = (env['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase();
  return desk.contains('KDE') ? 'breeze' : 'Adwaita';
}

List<String> _dataDirs(Map<String, String> env) {
  final home = env['HOME'] ?? '/';
  final dirs = (env['XDG_DATA_DIRS'] ?? '').split(':').where((d) => d.isNotEmpty).toList();
  if (dirs.isEmpty) dirs.addAll(['/usr/local/share', '/usr/share']);
  return [env['XDG_DATA_HOME'] ?? p.join(home, '.local', 'share'), ...dirs];
}

SystemIcons _build(Map<String, String> env, String theme) {
  final home = env['HOME'] ?? '/';
  final data = _dataDirs(env);
  final iconBases = [p.join(home, '.icons'), for (final d in data) p.join(d, 'icons'), '/usr/share/pixmaps'];

  // MIME database: globs2 lines are weight:type:glob, highest weight first per file.
  final globs = <String, String>{};
  final weights = <String, int>{};
  final mimeIcon = <String, String>{}, generic = <String, String>{};
  for (final d in data.reversed) {
    final dir = p.join(d, 'mime');
    final g2 = File(p.join(dir, 'globs2'));
    if (g2.existsSync()) {
      for (final l in g2.readAsLinesSync()) {
        if (l.startsWith('#')) continue;
        final parts = l.split(':');
        if (parts.length < 3) continue;
        final w = int.tryParse(parts[0]) ?? 50;
        final type = parts[1], glob = parts[2].toLowerCase();
        String? key;
        if (glob.startsWith('*.') && !glob.substring(2).contains(RegExp(r'[*?\[]'))) {
          key = glob.substring(2);
        } else if (!glob.contains(RegExp(r'[*?\[]'))) {
          key = '=$glob';
        }
        if (key == null) continue;
        if ((weights[key] ?? -1) < w) {
          weights[key] = w;
          globs[key] = type;
        }
      }
    }
    for (final (name, into) in [('icons', mimeIcon), ('generic-icons', generic)]) {
      final f = File(p.join(dir, name));
      if (!f.existsSync()) continue;
      for (final l in f.readAsLinesSync()) {
        final i = l.indexOf(':');
        if (i > 0) into[l.substring(0, i)] = l.substring(i + 1).trim();
      }
    }
  }

  // The theme chain: the theme, what it inherits (depth first), then hicolor.
  final chain = <String>[];
  void add(String t) {
    if (chain.contains(t)) return;
    final idx = _findTheme(iconBases, t);
    if (idx == null) return;
    chain.add(t);
    for (final parent in _inherits(idx)) {
      add(parent);
    }
  }

  add(theme);
  if (chain.isEmpty) {
    for (final t in ['breeze', 'Adwaita']) {
      add(t);
    }
  }
  add('hicolor');

  final icons = <String, List<IconFile>>{};
  for (final t in chain) {
    for (final base in iconBases) {
      final root = p.join(base, t);
      final idx = File(p.join(root, 'index.theme'));
      if (!idx.existsSync()) continue;
      for (final (dir, size, scalable) in _dirs(idx)) {
        final full = Directory(p.join(root, dir));
        if (!full.existsSync()) continue;
        List<FileSystemEntity> files;
        try {
          files = full.listSync(followLinks: false);
        } catch (_) {
          continue;
        }
        for (final f in files) {
          final n = p.basename(f.path);
          final ext = p.extension(n);
          if (ext != '.svg' && ext != '.png') continue;
          // Links inside themes point at the real file; Flutter loads them either way.
          icons.putIfAbsent(p.basenameWithoutExtension(n), () => []).add(IconFile(f.path, root, size, scalable));
        }
      }
    }
  }
  return SystemIcons._(globs, mimeIcon, generic, icons, chain.isEmpty ? theme : chain.first);
}

File? _findTheme(List<String> bases, String theme) {
  for (final b in bases) {
    final f = File(p.join(b, theme, 'index.theme'));
    if (f.existsSync()) return f;
  }
  return null;
}

List<String> _inherits(File index) {
  for (final l in index.readAsLinesSync()) {
    if (l.startsWith('Inherits=')) return l.substring(9).split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
  }
  return const [];
}

/// The theme's folders that hold file and folder icons: (folder, size, scalable).
List<(String, int, bool)> _dirs(File index) {
  final lines = index.readAsLinesSync();
  final out = <(String, int, bool)>[];
  String? section;
  int size = 0, scale = 1;
  String type = 'Threshold', context = '';
  void flush() {
    final s = section;
    if (s == null || s == 'Icon Theme') return;
    final ctx = context.toLowerCase();
    final dir = s.toLowerCase();
    final wanted = ctx == 'mimetypes' || ctx == 'places' || ctx == 'devices' || dir.contains('mime') || dir.contains('places') || dir.contains('devices');
    if (!wanted || scale != 1 || dir.contains('symbolic')) return;
    out.add((s, size, type == 'Scalable'));
  }

  for (final raw in lines) {
    final l = raw.trim();
    if (l.startsWith('[') && l.endsWith(']')) {
      flush();
      section = l.substring(1, l.length - 1);
      size = 0;
      scale = 1;
      type = 'Threshold';
      context = '';
      continue;
    }
    final i = l.indexOf('=');
    if (i <= 0) continue;
    final k = l.substring(0, i), v = l.substring(i + 1);
    switch (k) {
      case 'Size':
        size = int.tryParse(v) ?? 0;
      case 'Scale':
        scale = int.tryParse(v) ?? 1;
      case 'Type':
        type = v;
      case 'Context':
        context = v;
    }
  }
  flush();
  return out;
}
