import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import 'names.dart';

/// One file in a backup.
class BackupItem {
  final String rel; // "Photos/DCIM/Camera/IMG_1.jpg"
  final String orig; // where it was on the device that was backed up
  final int size;
  final int mtime;
  final String sha;
  BackupItem(this.rel, this.orig, this.size, this.mtime, this.sha);
  Map<String, dynamic> toJson() => {'rel': rel, 'orig': orig, 'size': size, 'mtime': mtime, 'sha': sha};
  static BackupItem fromJson(Map j) => BackupItem(j['rel'], j['orig'], j['size'], j['mtime'], j['sha']);
}

class Snapshot {
  final String name; // 2026-12-12T21-04-00
  final DateTime when;
  final int bytes;
  final int files;
  Snapshot(this.name, this.when, this.bytes, this.files);
  Map<String, dynamic> toJson() => {'name': name, 'when': when.toIso8601String(), 'bytes': bytes, 'files': files};
  static Snapshot fromJson(Map j) => Snapshot(j['name'], DateTime.parse(j['when']), j['bytes'], j['files']);
}

String snapshotName(DateTime t) =>
    '${t.year}-${_two(t.month)}-${_two(t.day)}T${_two(t.hour)}-${_two(t.minute)}-${_two(t.second)}';
String _two(int n) => n.toString().padLeft(2, '0');

/// A backup store in a folder: every file is kept once, named by its SHA-256, and each run
/// writes a small list of what the device held then. Unchanged files cost nothing the next
/// night, and any day can be restored.
///
/// ```text
///   <root>/FluidFiles Backups/<device id>/device.json
///   <root>/FluidFiles Backups/<device id>/objects/ab/abcdef…
///   <root>/FluidFiles Backups/<device id>/snapshots/2026-12-12T21-04-00.json
/// ```
class BackupRepo {
  final Directory dir;
  BackupRepo(String root, String deviceId) : dir = Directory(p.join(backupsFolder(root), deviceId));

  File object(String sha) => File(p.join(dir.path, 'objects', sha.substring(0, 2), sha));
  Directory get _snaps => Directory(p.join(dir.path, 'snapshots'));

  Future<void> init(String deviceName) async {
    await Directory(p.join(dir.path, 'objects')).create(recursive: true);
    await _snaps.create(recursive: true);
    await File(p.join(dir.path, 'device.json')).writeAsString(jsonEncode({'name': deviceName}));
  }

  Future<bool> has(String sha) => object(sha).exists();

  /// Moves a finished, checked file into the store.
  Future<void> adopt(File f, String sha) async {
    final o = object(sha);
    await o.parent.create(recursive: true);
    if (await o.exists()) {
      await f.delete();
      return;
    }
    try {
      await f.rename(o.path);
    } on FileSystemException {
      await f.copy(o.path);
      await f.delete();
    }
  }

  Future<void> writeSnapshot(DateTime when, List<BackupItem> items) async {
    await _snaps.create(recursive: true);
    final s = Snapshot(snapshotName(when), when, items.fold(0, (a, i) => a + i.size), items.length);
    final f = File(p.join(_snaps.path, '${s.name}.json'));
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({...s.toJson(), 'items': items.map((i) => i.toJson()).toList()}));
    await tmp.rename(f.path);
  }

  Future<List<Snapshot>> snapshots() async {
    if (!await _snaps.exists()) return [];
    final out = <Snapshot>[];
    await for (final e in _snaps.list()) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      try {
        final j = await Isolate.run(() => jsonDecode(File(e.path).readAsStringSync()) as Map);
        out.add(Snapshot.fromJson(j));
      } catch (_) {}
    }
    out.sort((a, b) => b.when.compareTo(a.when));
    return out;
  }

  Future<List<BackupItem>> items(String snapshot) async {
    final path = p.join(_snaps.path, '$snapshot.json');
    final j = await Isolate.run(() => jsonDecode(File(path).readAsStringSync()) as Map);
    return [for (final i in j['items'] as List) BackupItem.fromJson(i)];
  }

  /// Which backups stay: 7 daily, 4 weekly and 6 monthly. [all] is newest first.
  static Set<String> keepers(List<Snapshot> all) {
    final keep = <String>{};
    final days = <String>{}, weeks = <String>{}, months = <String>{};
    for (final s in all) {
      final d = '${s.when.year}-${s.when.month}-${s.when.day}';
      final monday = s.when.subtract(Duration(days: s.when.weekday - 1));
      final w = '${monday.year}-${monday.month}-${monday.day}';
      final m = '${s.when.year}-${s.when.month}';
      if (days.length < 7 && days.add(d)) keep.add(s.name);
      if (weeks.length < 4 && weeks.add(w)) keep.add(s.name);
      if (months.length < 6 && months.add(m)) keep.add(s.name);
    }
    return keep;
  }

  /// Removes the backups that don't stay, then the files no backup needs.
  Future<void> prune() async {
    final all = await snapshots();
    final keep = keepers(all);
    for (final s in all) {
      if (!keep.contains(s.name)) {
        try {
          await File(p.join(_snaps.path, '${s.name}.json')).delete();
        } catch (_) {}
      }
    }
    final needed = <String>{};
    for (final s in all.where((s) => keep.contains(s.name))) {
      for (final i in await items(s.name)) {
        needed.add(i.sha);
      }
    }
    final objs = Directory(p.join(dir.path, 'objects'));
    if (!await objs.exists()) return;
    await for (final e in objs.list(recursive: true)) {
      if (e is File && !needed.contains(p.basename(e.path))) {
        try {
          await e.delete();
        } catch (_) {}
      }
    }
  }

  /// Finds the backup folders kept under [root], one per device.
  static Future<List<(String id, String name)>> devicesIn(String root) async {
    final d = Directory(backupsFolder(root));
    if (!await d.exists()) return [];
    final out = <(String, String)>[];
    await for (final e in d.list()) {
      if (e is! Directory) continue;
      var name = p.basename(e.path);
      try {
        name = (jsonDecode(await File(p.join(e.path, 'device.json')).readAsString()) as Map)['name'] ?? name;
      } catch (_) {}
      out.add((p.basename(e.path), name));
    }
    return out;
  }
}

/// Remembers each file's SHA-256 by path, size and date, so a nightly backup only reads
/// files that changed.
class HashCache {
  final File file;
  Map<String, dynamic> _m = {};
  HashCache(String dir) : file = File(p.join(dir, 'hash-cache.json'));

  Future<void> load() async {
    try {
      _m = jsonDecode(await file.readAsString());
    } catch (_) {
      _m = {};
    }
  }

  Future<void> save() async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(_m));
    await tmp.rename(file.path);
  }

  String? lookup(String path, int size, int mtime) {
    final e = _m[path];
    if (e is List && e[0] == size && e[1] == mtime) return e[2] as String;
    return null;
  }

  void put(String path, int size, int mtime, String sha) => _m[path] = [size, mtime, sha];
}

/// SHA-256 of a whole file, read on a background isolate.
Future<String> hashFile(String path) => Isolate.run(() async {
      final out = await sha256.bind(File(path).openRead()).first;
      return out.toString();
    });
