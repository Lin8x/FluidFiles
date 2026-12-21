import 'dart:io';

import 'package:path/path.dart' as p;

String get homePath => Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? Directory.current.path;

/// The usual folders (Desktop, Documents...), from `~/.config/user-dirs.dirs` on Linux so
/// renamed or translated folders are found, and the standard names elsewhere.
Map<String, String> userDirs({String? home}) {
  final h = home ?? homePath;
  final out = <String, String>{
    'desktop': p.join(h, 'Desktop'),
    'documents': p.join(h, 'Documents'),
    'downloads': p.join(h, 'Downloads'),
    'pictures': p.join(h, 'Pictures'),
    'music': p.join(h, 'Music'),
    'videos': p.join(h, Platform.isMacOS ? 'Movies' : 'Videos'),
  };
  if (!Platform.isLinux) return out;
  try {
    final cfg = Platform.environment['XDG_CONFIG_HOME'];
    final f = File(p.join(cfg != null && cfg.isNotEmpty ? cfg : p.join(h, '.config'), 'user-dirs.dirs'));
    if (!f.existsSync()) return out;
    const keys = {'DESKTOP': 'desktop', 'DOCUMENTS': 'documents', 'DOWNLOAD': 'downloads', 'PICTURES': 'pictures', 'MUSIC': 'music', 'VIDEOS': 'videos'};
    for (final line in f.readAsLinesSync()) {
      final m = RegExp(r'^XDG_([A-Z]+)_DIR="(.*)"').firstMatch(line.trim());
      if (m == null || !keys.containsKey(m.group(1))) continue;
      final v = m.group(2)!.replaceFirst(r'$HOME', h);
      if (v != h && v != '$h/') out[keys[m.group(1)]!] = v;
    }
  } catch (_) {}
  return out;
}

/// A drive or volume to show under Drives.
class Drive {
  final String name;
  final String path;
  final int total; // bytes, -1 when unknown
  final int free;
  final bool removable;
  const Drive(this.name, this.path, this.total, this.free, {this.removable = false});

  double get usedFraction => total <= 0 ? 0 : ((total - free) / total).clamp(0, 1);
}

/// Mounted drives: the system drive plus removable and extra ones.
Future<List<Drive>> listDrives() async {
  try {
    if (Platform.isWindows) {
      final out = <Drive>[];
      for (var c = 'C'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++) {
        final root = '${String.fromCharCode(c)}:\\';
        if (await Directory(root).exists()) out.add(Drive('Local Disk (${String.fromCharCode(c)}:)', root, -1, -1, removable: c > 'C'.codeUnitAt(0)));
      }
      return out;
    }
    final paths = <String>['/'];
    if (Platform.isMacOS) {
      await for (final e in Directory('/Volumes').list()) {
        if (e is Directory || e is Link) paths.add(e.path);
      }
    } else {
      for (final l in await File('/proc/mounts').readAsLines()) {
        final cols = l.split(' ');
        if (cols.length < 3) continue;
        final m = cols[1].replaceAll(r'\040', ' ');
        if (m.startsWith('/media/') || m.startsWith('/run/media/') || (m.startsWith('/mnt/') && m.split('/').length == 3)) paths.add(m);
      }
    }
    final df = await Process.run('df', ['-Pk', ...paths]);
    final rows = (df.stdout as String).trim().split('\n').skip(1).toList();
    final out = <Drive>[];
    for (final (i, path) in paths.indexed) {
      var total = -1, free = -1;
      if (i < rows.length) {
        final c = rows[i].split(RegExp(r'\s+'));
        if (c.length >= 4) {
          total = (int.tryParse(c[1]) ?? -1) * 1024;
          free = (int.tryParse(c[3]) ?? -1) * 1024;
        }
      }
      final name = path == '/' ? (Platform.isMacOS ? 'Macintosh HD' : 'File system') : p.basename(path);
      out.add(Drive(name, path, total, free, removable: path != '/'));
    }
    return out;
  } catch (_) {
    return [Drive(Platform.isWindows ? 'Local Disk (C:)' : 'File system', Platform.isWindows ? 'C:\\' : '/', -1, -1)];
  }
}

/// Recently used files from the desktop's own list (`recently-used.xbel` on Linux), newest first.
Future<List<String>> recentFiles({int max = 60}) async {
  if (!Platform.isLinux) return const [];
  try {
    final f = File(p.join(homePath, '.local', 'share', 'recently-used.xbel'));
    if (!await f.exists()) return const [];
    final text = await f.readAsString();
    final found = <(String, String)>[];
    for (final m in RegExp(r'<bookmark href="file://([^"]+)"[^>]*modified="([^"]+)"').allMatches(text)) {
      found.add((Uri.decodeFull(m.group(1)!.replaceAll('&amp;', '&')), m.group(2)!));
    }
    found.sort((a, b) => b.$2.compareTo(a.$2));
    final out = <String>[];
    final seen = <String>{};
    for (final (path, _) in found) {
      if (seen.add(path) && await FileSystemEntity.type(path) != FileSystemEntityType.notFound) out.add(path);
      if (out.length >= max) break;
    }
    return out;
  } catch (_) {
    return const [];
  }
}

/// Opens a file with the system's default app.
Future<void> openWithSystem(String path) async {
  try {
    if (Platform.isWindows) {
      await Process.start('cmd', ['/c', 'start', '', path], mode: ProcessStartMode.detached);
    } else if (Platform.isMacOS) {
      await Process.start('open', [path], mode: ProcessStartMode.detached);
    } else {
      await Process.start('xdg-open', [path], mode: ProcessStartMode.detached);
    }
  } catch (_) {}
}

/// Opens a terminal in [dir] (F4 in the mockup).
Future<bool> openTerminal(String dir) async {
  final tries = Platform.isMacOS
      ? [
          ['open', '-a', 'Terminal', dir],
        ]
      : Platform.isWindows
      ? [
          ['wt', '-d', dir],
          ['cmd', '/c', 'start', 'cmd'],
        ]
      : [
          ['x-terminal-emulator'],
          ['konsole', '--workdir', dir],
          ['gnome-terminal', '--working-directory=$dir'],
          ['xfce4-terminal', '--working-directory=$dir'],
          ['kitty', '-d', dir],
          ['alacritty', '--working-directory', dir],
          ['xterm'],
        ];
  for (final t in tries) {
    try {
      await Process.start(t.first, t.sublist(1), workingDirectory: dir, mode: ProcessStartMode.detached);
      return true;
    } catch (_) {}
  }
  return false;
}
