import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../core/categories.dart' show androidStorage;
import 'apps.dart';
import 'hidden.dart';
import 'programs.dart' show cleanEnvironment;

String get homePath => Platform.isAndroid ? androidStorage : Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? Directory.current.path;

/// The usual folders (Desktop, Documents...), from `~/.config/user-dirs.dirs` on Linux so
/// renamed or translated folders are found, and the standard names elsewhere.
Map<String, String> userDirs({String? home}) {
  final h = home ?? homePath;
  if (Platform.isAndroid) {
    return {for (final (k, d) in const [('camera', 'DCIM'), ('documents', 'Documents'), ('downloads', 'Download'), ('pictures', 'Pictures'), ('music', 'Music'), ('videos', 'Movies')]) k: p.join(h, d)};
  }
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

/// The newest files in the usual folders, for systems without a list of recently used files.
Future<List<String>> newestFiles(Iterable<String> dirs, {int max = 60, Duration within = const Duration(days: 60)}) {
  final roots = dirs.toList();
  return Isolate.run(() {
    final after = DateTime.now().subtract(within);
    final found = <(String, DateTime)>[];
    void walk(String dir, int depth) {
      try {
        for (final e in Directory(dir).listSync(followLinks: false)) {
          if (p.basename(e.path).startsWith('.')) continue;
          if (e is Directory && depth > 0) {
            walk(e.path, depth - 1);
          } else if (e is File) {
            final t = e.statSync().modified;
            if (t.isAfter(after)) found.add((e.path, t));
          }
        }
      } catch (_) {}
    }

    for (final r in roots) {
      walk(r, 2);
    }
    found.sort((a, b) => b.$2.compareTo(a.$2));
    return found.take(max).map((f) => f.$1).toList();
  });
}

/// Recently used files, newest first: the desktop's own list on Linux (`recently-used.xbel`),
/// the newest files in the usual folders elsewhere.
Future<List<String>> recentFiles({int max = 60, Iterable<String>? dirs}) async {
  if (!Platform.isLinux) return newestFiles((dirs ?? userDirs().values).toSet(), max: max);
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

/// Tests take the opening over, so nothing opens on the desktop they run on.
Future<void> Function(String path)? openWithSystemForTests;

/// Opens a file with the system's default app. False when no app is set for it, or it couldn't
/// be started; then the person can pick one.
Future<bool> openWithSystem(String path) async {
  if (openWithSystemForTests case final f?) {
    await f(path);
    return true;
  }
  try {
    if (Platform.isAndroid) {
      path = await HiddenFolders.readable(path);
      // No app set for this kind: let the person pick one.
      if (await shellChannel.invokeMethod<bool>('open', {'path': path}).catchError((_) => false) == true) return true;
      return await SystemApps.instance.chooser(path);
    } else if (Platform.isWindows) {
      // Like a double-click in Explorer: programs start in their own folder, and Windows asks
      // its own questions about downloads and administrators.
      return (await ChannelApps().open(path) ?? true) || await SystemApps.instance.chooser(path);
    } else if (Platform.isMacOS) {
      return (await Process.run('open', [path])).exitCode == 0;
    }
    // Started as the system would, but it can be told whether there is an app at all.
    final app = await SystemApps.instance.defaultFor(path);
    if (app == null) return false;
    await Process.start('xdg-open', [path], environment: cleanEnvironment(), includeParentEnvironment: false, mode: ProcessStartMode.detached);
    return true;
  } catch (_) {
    return false;
  }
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
          ['ptyxis', '--new-window', '-d', dir],
          ['kgx', '--working-directory=$dir'],
          ['xfce4-terminal', '--working-directory=$dir'],
          ['kitty', '-d', dir],
          ['alacritty', '--working-directory', dir],
          ['foot', '-D', dir],
          ['wezterm', 'start', '--cwd', dir],
          ['xterm'],
        ];
  // The one that belongs to the desktop first.
  if (Platform.isLinux && (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase().contains('KDE')) tries.insert(0, tries.removeAt(1));
  for (final t in tries) {
    try {
      await Process.start(t.first, t.sublist(1), environment: cleanEnvironment(), includeParentEnvironment: false, workingDirectory: dir, mode: ProcessStartMode.detached);
      return true;
    } catch (_) {}
  }
  return false;
}
