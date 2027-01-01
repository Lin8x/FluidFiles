import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'hidden.dart';
import 'kinds.dart';
import 'programs.dart' show cleanEnvironment, runInTerminal;

/// The native side of system integration: Windows and macOS runners, and MainActivity.
const shellChannel = MethodChannel('fluidtransfer/shell');

/// An app that can open files: a desktop entry id on Linux, a bundle path on macOS, a
/// handler name on Windows, a component name on Android.
class AppRef {
  final String id;
  final String name;
  const AppRef(this.id, this.name);

  /// FluidFiles itself: archives opened like folders.
  static const self = AppRef('self', 'FluidFiles');

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  static AppRef? fromJson(Object? j) => j is Map && j['id'] is String ? AppRef(j['id'], '${j['name'] ?? j['id']}') : null;

  @override
  bool operator ==(Object other) => other is AppRef && other.id == id;
  @override
  int get hashCode => id.hashCode;
  @override
  String toString() => 'AppRef($id)';
}

/// How long a choice in "Open with" is remembered.
enum OpenScope { once, file, ext, kind }

/// Choices remembered from "Open with" and Settings › File types. The most exact one wins:
/// this file, then its extension, then its kind, then whatever the system uses.
class OpenChoices {
  final Map<String, dynamic> m;
  final void Function() save;
  OpenChoices(this.m, this.save);

  Map _of(OpenScope s) => m[s.name] is Map ? m[s.name] as Map : m[s.name] = <String, dynamic>{};
  static String _key(String path, OpenScope s) => switch (s) {
    OpenScope.ext => extOf(p.basename(path)),
    OpenScope.kind => kindOfName(p.basename(path)).name,
    _ => path,
  };

  /// The remembered app for [path], or null for the system's choice.
  AppRef? of(String path) {
    for (final s in [OpenScope.file, OpenScope.ext, OpenScope.kind]) {
      final a = AppRef.fromJson(_of(s)[_key(path, s)]);
      if (a != null) return a;
    }
    return null;
  }

  AppRef? forExt(String ext) => AppRef.fromJson(_of(OpenScope.ext)[ext]);

  void remember(String path, OpenScope s, AppRef app) {
    if (s == OpenScope.once) return;
    // A wider choice replaces narrower ones for this file, or it would seem to do nothing.
    for (final n in OpenScope.values.skip(1).takeWhile((x) => x != s)) {
      _of(n).remove(_key(path, n));
    }
    _of(s)[_key(path, s)] = app.toJson();
    save();
  }

  void setExt(String ext, AppRef? app) {
    app == null ? _of(OpenScope.ext).remove(ext) : _of(OpenScope.ext)[ext] = app.toJson();
    save();
  }

  /// Back to the system's choice for this file.
  void forget(String path) {
    for (final s in OpenScope.values.skip(1)) {
      _of(s).remove(_key(path, s));
    }
    save();
  }
}

/// The apps on this device and what the system opens files with.
abstract class SystemApps {
  static SystemApps instance = Platform.isLinux ? LinuxApps() : ChannelApps();

  /// What the system opens [path] with, or null when it doesn't know.
  Future<AppRef?> defaultFor(String path);

  /// Apps that can open [path], the system's choice first.
  Future<List<AppRef>> appsFor(String path);

  /// Every app that opens files, by name.
  Future<List<AppRef>> all();

  Future<bool> openWith(String path, AppRef app);

  /// The system's own "choose an app" window. False when it has none.
  Future<bool> chooser(String path) async => false;
}

/// Windows, macOS and Android, through their own APIs.
class ChannelApps extends SystemApps {
  Future<List<AppRef>> _list(String method, String path) async {
    try {
      final l = await shellChannel.invokeListMethod<Map>(method, {'path': path});
      return [for (final m in l ?? const <Map>[]) ?AppRef.fromJson(m)];
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<AppRef?> defaultFor(String path) async => (await _list('defaultApp', path)).firstOrNull;

  @override
  Future<List<AppRef>> appsFor(String path) async {
    final d = await defaultFor(path);
    // Windows names the default by its title and handlers by their program.
    return [?d, for (final a in await _list('apps', path)) if (a != d && a.name != d?.name) a];
  }

  @override
  Future<List<AppRef>> all() => _list('apps', '');

  @override
  Future<bool> openWith(String path, AppRef app) async {
    try {
      return await shellChannel.invokeMethod<bool>('openWith', {'path': await HiddenFolders.readable(path), 'app': app.id}) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Opens with the system's own choice. Null when it can't say whether that worked.
  Future<bool?> open(String path, {bool admin = false}) async {
    try {
      return await shellChannel.invokeMethod<bool>('open', {'path': path, 'admin': admin});
    } catch (_) {
      return null;
    }
  }

  @override
  Future<bool> chooser(String path) async {
    if (Platform.isMacOS) return false;
    try {
      return await shellChannel.invokeMethod<bool>('chooser', {'path': await HiddenFolders.readable(path)}) ?? false;
    } catch (_) {
      return false;
    }
  }
}

/// One installed app from its .desktop file.
class DesktopEntry {
  final String id, name, exec, file;
  final String? icon;
  final List<String> mimes;
  final bool terminal, hidden;
  const DesktopEntry(this.id, this.name, this.exec, this.file, this.icon, this.mimes, {this.terminal = false, this.hidden = false});
}

/// Linux: .desktop files, mimeapps.list and xdg-mime (the freedesktop.org specs).
class LinuxApps extends SystemApps {
  final Map<String, String> env;

  /// Runs xdg-mime. Replaceable in tests.
  final Future<String> Function(List<String> args) xdgMime;

  LinuxApps({Map<String, String>? env, Future<String> Function(List<String>)? xdgMime}) : env = env ?? Platform.environment, xdgMime = xdgMime ?? _xdgMime;

  static Future<String> _xdgMime(List<String> args) async {
    try {
      final r = await Process.run('xdg-mime', args).timeout(const Duration(seconds: 4));
      return r.exitCode == 0 ? (r.stdout as String).trim() : '';
    } catch (_) {
      return '';
    }
  }

  Future<LinuxAppDb>? _db;
  Future<LinuxAppDb> get db => _db ??= () {
    final e = Map.of(env);
    return Isolate.run(() => _readDb(e));
  }();

  /// Forgets what's installed, so newly installed apps show.
  void refresh() => _db = null;

  final _mimes = <String, String>{};

  Future<String> mimeOf(String path) async {
    final name = p.basename(path);
    if (_mimes[path] case final m?) return m;
    final byName = (await db).mimeOfName(name);
    // The name is enough for nearly everything; the content settles the rest.
    var m = byName ?? '';
    if (m.isEmpty && FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) m = await xdgMime(['query', 'filetype', path]);
    return _mimes[path] = m.isEmpty ? 'application/octet-stream' : m.split(';').first;
  }

  @override
  Future<AppRef?> defaultFor(String path) async {
    final d = await db, mime = await mimeOf(path);
    for (final id in [d.defaults[mime], (await xdgMime(['query', 'default', mime])).split(';').first, ...d.added[mime] ?? const <String>[]]) {
      final e = d.entries[id];
      if (e != null) return AppRef(e.id, e.name);
    }
    return d.forMime(mime).firstOrNull;
  }

  @override
  Future<List<AppRef>> appsFor(String path) async {
    final d = await db, mime = await mimeOf(path), def = await defaultFor(path);
    return {?def, ...d.forMime(mime), if (mime.startsWith('text/')) ...d.forMime('text/plain')}.toList();
  }

  @override
  Future<List<AppRef>> all() async {
    final l = [
      for (final e in (await db).entries.values)
        if (!e.hidden) AppRef(e.id, e.name),
    ];
    return l..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  @override
  Future<bool> openWith(String path, AppRef app) async {
    final e = (await db).entries[app.id];
    return e != null && await launch(e.exec, [path], name: e.name, icon: e.icon, file: e.file, terminal: e.terminal);
  }

  /// Runs an Exec= line on [paths].
  static Future<bool> launch(String exec, List<String> paths, {String name = '', String? icon, String file = '', bool terminal = false, String? dir}) async {
    final at = dir != null && Directory(dir).existsSync() ? dir : paths.isEmpty ? null : p.dirname(paths.first);
    var ok = true;
    for (final args in execArgs(exec, paths, name: name, icon: icon, file: file)) {
      if (args.isEmpty) return false;
      try {
        if (terminal) {
          ok = await runInTerminal(args, at ?? env0('HOME')) && ok;
          continue;
        }
        await Process.start(args.first, args.sublist(1), environment: cleanEnvironment(), includeParentEnvironment: false, mode: ProcessStartMode.detached, workingDirectory: at);
      } catch (_) {
        ok = false;
      }
    }
    return ok;
  }
}

String env0(String name) => Platform.environment[name] ?? '/';

/// The commands an Exec= line means for [paths]: one for all of them (%F, %U), or one each
/// (%f, %u). Nothing goes through a shell.
List<List<String>> execArgs(String exec, List<String> paths, {String name = '', String? icon, String file = ''}) {
  final words = <String>[];
  final b = StringBuffer();
  var quoted = false, any = false;
  for (var i = 0; i < exec.length; i++) {
    final c = exec[i];
    if (c == '"') {
      quoted = !quoted;
      any = true;
    } else if (c == r'\' && i + 1 < exec.length) {
      b.write(exec[++i]);
    } else if (c == ' ' && !quoted) {
      if (b.isNotEmpty || any) words.add(b.toString());
      b.clear();
      any = false;
    } else {
      b.write(c);
    }
  }
  if (b.isNotEmpty || any) words.add(b.toString());
  final many = words.any((w) => w == '%F' || w == '%U');
  final takes = many || words.any((w) => w.contains('%f') || w.contains('%u'));
  List<String> fill(List<String> ps) => [
    for (final w in words)
      if (w == '%F')
        ...ps
      else if (w == '%U')
        ...ps.map((x) => Uri.file(x).toString())
      else if (w == '%i')
        ...icon == null ? const <String>[] : ['--icon', icon]
      else if (const {'%d', '%D', '%n', '%N', '%v', '%m'}.contains(w))
        ...const <String>[]
      else
        w.replaceAllMapped(
          RegExp('%(.)'),
          (m) => switch (m[1]) {
            'f' => ps.firstOrNull ?? '',
            'u' => ps.isEmpty ? '' : Uri.file(ps.first).toString(),
            'c' => name,
            'k' => file,
            '%' => '%',
            _ => '',
          },
        ),
  ];
  if (!takes) return [[...fill(const []), ...paths]];
  return many || paths.length < 2 ? [fill(paths)] : [for (final x in paths) fill([x])];
}

class LinuxAppDb {
  final Map<String, DesktopEntry> entries;
  final Map<String, String> defaults;
  final Map<String, List<String>> added;
  final Map<String, Set<String>> removed;
  final Map<String, String> globs;
  const LinuxAppDb(this.entries, this.defaults, this.added, this.removed, this.globs);

  String? mimeOfName(String name) {
    final l = name.toLowerCase();
    var i = l.indexOf('.', 1);
    while (i >= 0) {
      final m = globs[l.substring(i + 1)];
      if (m != null) return m;
      i = l.indexOf('.', i + 1);
    }
    return null;
  }

  Iterable<AppRef> forMime(String mime) sync* {
    final no = removed[mime] ?? const <String>{};
    for (final id in added[mime] ?? const <String>[]) {
      final e = entries[id];
      if (e != null) yield AppRef(e.id, e.name);
    }
    for (final e in entries.values) {
      if (!e.hidden && e.mimes.contains(mime) && !no.contains(e.id)) yield AppRef(e.id, e.name);
    }
  }
}

List<String> xdgDataDirs(Map<String, String> env) {
  final home = env['HOME'] ?? '/';
  final dirs = (env['XDG_DATA_DIRS'] ?? '').split(':').where((d) => d.isNotEmpty).toList();
  if (dirs.isEmpty) dirs.addAll(['/usr/local/share', '/usr/share']);
  final own = env['XDG_DATA_HOME'];
  return [own != null && own.isNotEmpty ? own : p.join(home, '.local', 'share'), ...dirs];
}

/// The groups of a .desktop file: group → key → value.
Map<String, Map<String, String>> readDesktopFile(File f) {
  final out = <String, Map<String, String>>{};
  Map<String, String>? cur;
  for (final raw in f.readAsLinesSync()) {
    final l = raw.trim();
    if (l.isEmpty || l.startsWith('#')) continue;
    if (l.startsWith('[') && l.endsWith(']')) {
      cur = out.putIfAbsent(l.substring(1, l.length - 1), () => {});
      continue;
    }
    final i = l.indexOf('=');
    if (i > 0) cur?.putIfAbsent(l.substring(0, i).trim(), () => l.substring(i + 1).trim());
  }
  return out;
}

List<String> _semi(String? s) => (s ?? '').split(';').map((x) => x.trim()).where((x) => x.isNotEmpty).toList();

LinuxAppDb _readDb(Map<String, String> env) {
  final home = env['HOME'] ?? '/', data = xdgDataDirs(env), lang = (env['LANG'] ?? '').split('.').first;
  final entries = <String, DesktopEntry>{};
  for (final d in data) {
    final root = Directory(p.join(d, 'applications'));
    if (!root.existsSync()) continue;
    List<FileSystemEntity> files;
    try {
      files = root.listSync(recursive: true);
    } catch (_) {
      continue;
    }
    for (final f in files) {
      if (f is! File || !f.path.endsWith('.desktop')) continue;
      final id = p.relative(f.path, from: root.path).replaceAll('/', '-');
      if (entries.containsKey(id)) continue;
      try {
        final m = readDesktopFile(f)['Desktop Entry'];
        if (m == null || m['Type'] != 'Application' || m['Exec'] == null) continue;
        final name = m['Name[$lang]'] ?? m['Name[${lang.split('_').first}]'] ?? m['Name'] ?? id;
        final gone = m['Hidden'] == 'true';
        // Apps that can't take files aren't offered, but can still be a default.
        final takes = RegExp('%[fFuU]').hasMatch(m['Exec']!);
        entries[id] = DesktopEntry(id, name, m['Exec']!, f.path, m['Icon'], gone ? const [] : _semi(m['MimeType']), terminal: m['Terminal'] == 'true', hidden: gone || m['NoDisplay'] == 'true' || !takes);
      } catch (_) {}
    }
  }
  final cfg = env['XDG_CONFIG_HOME'];
  final desk = (env['XDG_CURRENT_DESKTOP'] ?? '').toLowerCase().split(':').where((x) => x.isNotEmpty);
  final dirs = [cfg != null && cfg.isNotEmpty ? cfg : p.join(home, '.config'), ...(env['XDG_CONFIG_DIRS'] ?? '/etc/xdg').split(':'), for (final d in data) p.join(d, 'applications')];
  final defaults = <String, String>{}, added = <String, List<String>>{}, removed = <String, Set<String>>{};
  for (final d in dirs) {
    for (final n in [for (final x in desk) '$x-mimeapps.list', 'mimeapps.list']) {
      final f = File(p.join(d, n));
      if (!f.existsSync()) continue;
      try {
        final g = readDesktopFile(f);
        g['Default Applications']?.forEach((k, v) {
          final hit = _semi(v).where(entries.containsKey).firstOrNull;
          if (hit != null) defaults.putIfAbsent(k, () => hit);
        });
        g['Added Associations']?.forEach((k, v) => (added[k] ??= []).addAll(_semi(v)));
        g['Removed Associations']?.forEach((k, v) => (removed[k] ??= {}).addAll(_semi(v)));
      } catch (_) {}
    }
  }
  final globs = <String, String>{}, weight = <String, int>{};
  for (final d in data.reversed) {
    final f = File(p.join(d, 'mime', 'globs2'));
    if (!f.existsSync()) continue;
    for (final l in f.readAsLinesSync()) {
      final c = l.split(':');
      if (c.length < 3 || l.startsWith('#') || !c[2].startsWith('*.')) continue;
      final k = c[2].substring(2).toLowerCase(), w = int.tryParse(c[0]) ?? 50;
      if ((weight[k] ?? -1) < w) {
        weight[k] = w;
        globs[k] = c[1];
      }
    }
  }
  return LinuxAppDb(entries, defaults, added, removed, globs);
}
