import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import '../core/categories.dart' show androidStorage;
import 'bulk.dart';
import 'fastio.dart';
import 'hidden.dart';
import 'item.dart';
import 'recycle_bin.dart';

/// One thing in the trash: where it is now and where it came from.
class TrashRecord {
  final String trashedPath; // the file or folder inside the trash
  final String infoPath; // its .trashinfo file
  final String originalPath;
  final DateTime deletedAt;
  final bool isDir;
  const TrashRecord(this.trashedPath, this.infoPath, this.originalPath, this.deletedAt, this.isDir);

  String get name => p.basename(originalPath);
}

/// What this system calls it.
final trashName = Platform.isWindows ? 'Recycle Bin' : 'Trash';

/// A trash folder laid out like the freedesktop.org trash spec (`files/` plus `info/*.trashinfo`),
/// so on Linux it is the same trash the desktop's own file manager and `gio trash` use.
///
/// Linux: `$XDG_DATA_HOME/Trash` for the home drive, and `<mount>/.Trash-<uid>` for other
/// drives. Windows: the Recycle Bin, and a folder like this only where a drive has none.
/// macOS: a FluidFiles trash folder in the app's data, as macOS keeps apps out of Finder's.
class Trash {
  /// The trash for files on the home drive.
  final String root;

  /// Works out the mount point of a path (null: same drive as [root]). Replaceable in tests.
  final Future<String?> Function(String path)? mountOf;

  /// Whether things go to the Recycle Bin of Windows.
  final bool recycle;

  Trash(this.root, {this.mountOf, this.recycle = false});

  static Trash forThisDevice({required String appData}) {
    if (Platform.isLinux) {
      final xdg = Platform.environment['XDG_DATA_HOME'];
      final home = Platform.environment['HOME'] ?? '/';
      return Trash(p.join(xdg != null && xdg.isNotEmpty ? xdg : p.join(home, '.local', 'share'), 'Trash'), mountOf: _linuxMount);
    }
    if (Platform.isAndroid) {
      // On the shared storage itself, so deleting is a quick move and not a copy.
      return Trash(p.join(androidStorage, '.FluidFiles', 'Trash'));
    }
    if (Platform.isWindows) return Trash(p.join(appData, 'Trash'), mountOf: (path) async => p.rootPrefix(path), recycle: true);
    return Trash(p.join(appData, 'Trash'));
  }

  String get filesDir => p.join(root, 'files');
  String get infoDir => p.join(root, 'info');

  /// Every trash folder this device knows about (the home one first).
  Future<List<String>> roots() async {
    final out = [root];
    if (Platform.isLinux && mountOf != null) {
      final uid = await _uid();
      for (final m in await _linuxMounts()) {
        final t = p.join(m, '.Trash-$uid');
        if (await Directory(t).exists()) out.add(t);
      }
    }
    if (Platform.isWindows) {
      for (var c = 'C'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++) {
        final t = '${String.fromCharCode(c)}:\\.Trash-1000';
        if (await Directory(t).exists()) out.add(t);
      }
    }
    return out;
  }

  /// Moves [path] to the trash.
  Future<TrashRecord> trash(String path) async {
    final abs = p.normalize(p.absolute(path));
    final isDir = HiddenFolders.covers(abs) ? (await FsItem.stat(abs))?.isDir ?? false : await FileSystemEntity.isDirectory(abs);
    if (recycle) {
      if (await RecycleBin.on(abs) case final bin?) {
        final now = DateTime.now();
        final (file, info) = await bin.add(abs, isDir: isDir, size: isDir ? 0 : await File(abs).length(), when: now);
        return TrashRecord(file, info, abs, now, isDir);
      }
    }
    var where = root;
    try {
      return await _moveInto(where, abs, isDir);
    } on FileSystemException catch (e) {
      // EXDEV: a different drive. Use that drive's own trash folder.
      if (mountOf == null || !crossDevice(e)) rethrow;
      final m = await mountOf!(abs);
      if (m == null) rethrow;
      where = p.join(m, '.Trash-${await _uid()}');
      return _moveInto(where, abs, isDir);
    }
  }

  /// Moves many things to the trash and adds each to [out] as it goes, so what's done is known
  /// when one of them fails.
  Future<void> trashAll(List<String> paths, List<TrashRecord> out) async {
    var rest = paths;
    if (!recycle && paths.length > 1 && !paths.any(HiddenFolders.covers)) {
      final (done, left, problem) = await _trashMany(root, paths);
      out.addAll(done);
      if (problem != null) throw problem;
      rest = left; // on other drives
    }
    for (final x in rest) {
      out.add(await trash(x));
    }
  }

  Future<TrashRecord> _moveInto(String trashRoot, String abs, bool isDir) async {
    final files = Directory(p.join(trashRoot, 'files')), info = Directory(p.join(trashRoot, 'info'));
    await files.create(recursive: true);
    await info.create(recursive: true);
    final base = p.basename(abs);
    var name = base;
    for (var i = 2; await _exists(p.join(files.path, name)) || await File(p.join(info.path, '$name.trashinfo')).exists(); i++) {
      name = _numbered(base, i);
    }
    final now = DateTime.now();
    final infoFile = File(p.join(info.path, '$name.trashinfo'));
    // The info file is written first, as the spec asks, so a crash never loses where it came from.
    await infoFile.writeAsString('[Trash Info]\nPath=${Uri.encodeFull(abs)}\nDeletionDate=${_isoLocal(now)}\n');
    final dst = p.join(files.path, name);
    try {
      await _rename(abs, dst, isDir);
    } catch (_) {
      await infoFile.delete();
      rethrow;
    }
    return TrashRecord(dst, infoFile.path, abs, now, isDir);
  }

  /// What's in every trash folder, newest first.
  Future<List<TrashRecord>> list() async {
    final out = <TrashRecord>[];
    for (final r in await roots()) {
      if (await Directory(p.join(r, 'info')).exists()) out.addAll(await _listIn(r));
    }
    if (recycle) {
      for (final bin in await RecycleBin.all()) {
        for (final (file, info, from, at, isDir) in await bin.list()) {
          out.add(TrashRecord(file, info, from, at, isDir));
        }
      }
    }
    out.sort((a, b) => b.deletedAt.compareTo(a.deletedAt));
    return out;
  }

  /// How many things are in it, without reading where each came from.
  Future<int> count() async {
    var n = 0;
    for (final r in await roots()) {
      n += await _countIn(r);
    }
    if (recycle) {
      for (final bin in await RecycleBin.all()) {
        n += (await bin.list()).length;
      }
    }
    return n;
  }

  /// Puts it back where it was. If something new has that name, the restored one is numbered.
  /// Returns where it went.
  Future<String> restore(TrashRecord r) async {
    final home = p.dirname(r.originalPath);
    HiddenFolders.covers(home) ? await HiddenFolders.mkdir(home) : await Directory(home).create(recursive: true);
    var dst = r.originalPath;
    for (var i = 2; await _exists(dst); i++) {
      dst = p.join(p.dirname(r.originalPath), _numbered(p.basename(r.originalPath), i));
    }
    await _rename(r.trashedPath, dst, r.isDir);
    try {
      await File(r.infoPath).delete();
    } catch (_) {}
    return dst;
  }

  /// Deletes it for good.
  Future<void> delete(TrashRecord r) async {
    final type = await FileSystemEntity.type(r.trashedPath, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      await Directory(r.trashedPath).delete(recursive: true);
    } else if (type != FileSystemEntityType.notFound) {
      await File(r.trashedPath).delete();
    }
    try {
      await File(r.infoPath).delete();
    } catch (_) {}
  }

  /// Deletes them for good. What can't be deleted stays in the trash, and the first problem is thrown.
  Future<void> deleteAll(List<TrashRecord> recs) async {
    final problem = await _deleteMany([for (final r in recs) (r.trashedPath, r.infoPath)]);
    if (problem != null) throw problem;
  }

  Future<int> empty() async {
    final all = await list();
    await deleteAll(all);
    return all.length;
  }
}

Future<FileSystemException?> _deleteMany(List<(String, String)> items) => Isolate.run(() {
  FileSystemException? problem;
  for (final (path, info) in items) {
    try {
      deleteNowAt(path);
      deleteNowAt(info);
    } on FileSystemException catch (e) {
      problem ??= e;
    }
  }
  return problem;
});

Future<List<TrashRecord>> _listIn(String root) => Isolate.run(() {
  final out = <TrashRecord>[];
  try {
    for (final e in Directory(p.join(root, 'info')).listSync()) {
      if (e is! File || !e.path.endsWith('.trashinfo')) continue;
      if (_read(root, e) case final r?) out.add(r);
    }
  } catch (_) {}
  return out;
});

Future<int> _countIn(String root) => Isolate.run(() {
  try {
    final there = {for (final e in listRaw(p.join(root, 'files'), details: false)) e.name};
    return listRaw(p.join(root, 'info'), details: false).where((e) => e.name.endsWith('.trashinfo') && there.contains(p.basenameWithoutExtension(e.name))).length;
  } catch (_) {
    return 0;
  }
});

TrashRecord? _read(String trashRoot, File info) {
  try {
    String? path;
    DateTime? when;
    for (final line in info.readAsLinesSync()) {
      if (line.startsWith('Path=')) path = Uri.decodeFull(line.substring(5).trim());
      if (line.startsWith('DeletionDate=')) when = DateTime.tryParse(line.substring(13).trim());
    }
    if (path == null) return null;
    // Paths in a drive's own trash are relative to that drive.
    if (!p.isAbsolute(path)) path = p.join(p.dirname(trashRoot), path);
    final trashed = p.join(trashRoot, 'files', p.basenameWithoutExtension(info.path));
    final type = FileSystemEntity.typeSync(trashed, followLinks: false);
    if (type == FileSystemEntityType.notFound) return null;
    return TrashRecord(trashed, info.path, path, when ?? info.statSync().modified, type == FileSystemEntityType.directory);
  } catch (_) {
    return null;
  }
}

/// Puts [paths] in the trash at [root]. Returns what's done, what's on another drive, and the
/// problem it stopped at.
Future<(List<TrashRecord>, List<String>, FileSystemException?)> _trashMany(String root, List<String> paths) => Isolate.run(() {
  final done = <TrashRecord>[], left = <String>[];
  final files = p.join(root, 'files'), info = p.join(root, 'info');
  try {
    Directory(files).createSync(recursive: true);
    Directory(info).createSync(recursive: true);
    // What's there is looked up once, not for every file.
    final taken = {for (final e in listRaw(files, details: false)) e.name, for (final e in listRaw(info, details: false)) p.basenameWithoutExtension(e.name)};
    final now = DateTime.now(), stamp = _isoLocal(now);
    for (final x in paths) {
      final abs = p.normalize(p.absolute(x)), base = p.basename(abs);
      final isDir = FileSystemEntity.isDirectorySync(abs);
      var name = base;
      for (var i = 2; taken.contains(name) || FileSystemEntity.typeSync(p.join(files, name), followLinks: false) != FileSystemEntityType.notFound; i++) {
        name = _numbered(base, i);
      }
      final note = File(p.join(info, '$name.trashinfo')), dst = p.join(files, name);
      note.writeAsStringSync('[Trash Info]\nPath=${Uri.encodeFull(abs)}\nDeletionDate=$stamp\n');
      try {
        renameNow(abs, dst);
      } on FileSystemException catch (e) {
        note.deleteSync();
        if (!crossDevice(e)) return (done, left, e);
        left.add(x);
        continue;
      }
      taken.add(name);
      done.add(TrashRecord(dst, note.path, abs, now, isDir));
    }
  } on FileSystemException catch (e) {
    return (done, left, e);
  }
  return (done, left, null);
});

/// "Report.pdf" → "Report (2).pdf"; folders and dotfiles keep their whole name in front.
String _numbered(String name, int n) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0) return '$name ($n)';
  return '${name.substring(0, dot)} ($n)${name.substring(dot)}';
}

String numberedName(String name, int n) => _numbered(name, n);

Future<bool> _exists(String path) async => HiddenFolders.covers(path) ? await HiddenFolders.stat(path) != null : await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound;

Future<void> _rename(String from, String to, bool isDir) async {
  if (HiddenFolders.covers(from) || HiddenFolders.covers(to)) {
    await HiddenFolders.move(from, to);
  } else if (await FileSystemEntity.isLink(from)) {
    await Link(from).rename(to);
  } else if (isDir) {
    await Directory(from).rename(to);
  } else {
    await File(from).rename(to);
  }
}

String _isoLocal(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${t.year}-${two(t.month)}-${two(t.day)}T${two(t.hour)}:${two(t.minute)}:${two(t.second)}';
}

String? _uidCache;
Future<String> _uid() async {
  if (_uidCache != null) return _uidCache!;
  if (Platform.isWindows) return _uidCache = '1000';
  try {
    final r = await Process.run('id', ['-u']);
    return _uidCache = (r.stdout as String).trim();
  } catch (_) {
    return _uidCache = '1000';
  }
}

Future<String?> _linuxMount(String path) async {
  try {
    final r = await Process.run('df', ['-P', p.dirname(path)]);
    final lines = (r.stdout as String).trim().split('\n');
    if (lines.length < 2) return null;
    final cols = lines.last.split(RegExp(r'\s+'));
    return cols.length >= 6 ? cols.sublist(5).join(' ') : null;
  } catch (_) {
    return null;
  }
}

Future<List<String>> _linuxMounts() async {
  try {
    final lines = await File('/proc/mounts').readAsLines();
    // Real drives wherever they're mounted, and network folders.
    return {
      for (final l in lines)
        if (l.split(' ') case [final from, final at, final type, ...] when from.startsWith('/dev/') || const {'nfs', 'nfs4', 'cifs', 'smb3', 'fuse.sshfs', 'zfs', 'btrfs', 'tmpfs'}.contains(type))
          at.replaceAllMapped(RegExp(r'\\([0-7]{3})'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 8))),
    }.where((m) => m != '/' && !m.startsWith('/proc') && !m.startsWith('/sys') && !m.startsWith('/dev') && !m.startsWith('/snap/') && !m.startsWith('/boot')).toList();
  } catch (_) {
    return const [];
  }
}
