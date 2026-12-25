import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'archives.dart';
import 'hidden.dart';
import 'item.dart';
import 'notes.dart';
import 'trash.dart';

part 'ops_archive.dart';

/// What to do when something with the same name is already there.
enum ConflictChoice { skip, keepBoth, replace }

/// One name clash, asked about before anything is copied.
class Conflict {
  final FsItem incoming;
  final FsItem existing;
  final String destDir;
  const Conflict(this.incoming, this.existing, this.destDir);
}

/// The answer to a [Conflict]; [forAll] applies it to the rest of this operation.
class ConflictAnswer {
  final ConflictChoice choice;
  final bool forAll;
  const ConflictAnswer(this.choice, {this.forAll = false});
}

/// Asked once per clash (or once for all of them). Null cancels the whole operation.
typedef ConflictAsker = Future<ConflictAnswer?> Function(Conflict c, int remaining);

class FileOpError implements Exception {
  final String message;
  FileOpError(this.message);
  @override
  String toString() => message;
}

/// A copy or move that runs on a background isolate, with progress, pause and cancel.
class FileJob extends ChangeNotifier {
  final String title;
  final bool move;
  int total = 0; // bytes
  int done = 0;
  String current = '';
  bool paused = false;
  bool canceled = false;
  bool finished = false;
  String? error;
  SendPort? _ctl;

  /// Pause, resume and cancel for work that runs another way than the copy isolate.
  void Function(String what)? _on;

  FileJob(this.title, {required this.move});

  void _ping() => notifyListeners();

  double get fraction => total <= 0 ? (finished ? 1 : 0) : (done / total).clamp(0, 1);

  void pause() => _send('pause', () => paused = true);
  void resume() => _send('resume', () => paused = false);
  void cancel() => _send('cancel', () => canceled = true);

  void _send(String m, VoidCallback apply) {
    apply();
    _ctl?.send(m);
    _on?.call(m);
    notifyListeners();
  }
}

/// Something that can be undone, newest last on [FileOps.undoStack].
abstract class UndoStep {
  String get label;
  Future<void> undo(FileOps ops);
}

class _MoveStep extends UndoStep {
  final List<(String from, String to)> moves;
  final List<TrashRecord> replaced;
  _MoveStep(this.moves, this.replaced);
  @override
  String get label => moves.length == 1 ? 'Move of “${p.basename(moves.first.$2)}”' : 'Move of ${moves.length} items';
  @override
  Future<void> undo(FileOps ops) async {
    for (final (from, to) in moves.reversed) {
      await ops._movePath(to, from);
    }
    for (final r in replaced) {
      await ops.trash.restore(r);
    }
  }
}

class _CopyStep extends UndoStep {
  final List<String> created;
  final List<TrashRecord> replaced;
  _CopyStep(this.created, this.replaced);
  @override
  String get label => created.length == 1 ? 'Copy of “${p.basename(created.first)}”' : 'Copy of ${created.length} items';
  @override
  Future<void> undo(FileOps ops) async {
    // Copies go to the trash rather than being deleted, so undoing an undo is still possible.
    for (final c in created) {
      if (await FileOps._exists(c)) await ops.trash.trash(c);
    }
    for (final r in replaced) {
      await ops.trash.restore(r);
    }
  }
}

class _RenameStep extends UndoStep {
  final String from, to;
  _RenameStep(this.from, this.to);
  @override
  String get label => 'Rename of “${p.basename(from)}”';
  @override
  Future<void> undo(FileOps ops) => ops._movePath(to, from);
}

class _TrashStep extends UndoStep {
  final List<TrashRecord> records;
  _TrashStep(this.records);
  @override
  String get label => records.length == 1 ? 'Move to Trash of “${records.first.name}”' : 'Move to Trash of ${records.length} items';
  @override
  Future<void> undo(FileOps ops) async {
    for (final r in records.reversed) {
      await ops.trash.restore(r);
    }
  }
}

class _CreateStep extends UndoStep {
  final String path;
  _CreateStep(this.path);
  @override
  String get label => 'New “${p.basename(path)}”';
  @override
  Future<void> undo(FileOps ops) async => ops.trash.trash(path);
}

/// The result of a copy or move: where things ended up (to select them afterwards).
class OpResult {
  final List<String> created;
  final int skipped;
  final bool canceled;
  const OpResult(this.created, {this.skipped = 0, this.canceled = false});
}

/// Real file operations for the file manager. Every change that can be undone is pushed on
/// [undoStack]. Bulk copying runs on a background isolate so the window never stutters.
class FileOps extends ChangeNotifier {
  final Trash trash;
  final List<UndoStep> undoStack = [];
  final List<FileJob> jobs = [];

  /// Called after anything changes on disk, with the folders that changed.
  final void Function(Set<String> dirs)? onChanged;

  /// Comments, colour tags and where files came from. They follow a file when it moves.
  final FileNotes? notes;

  FileOps(this.trash, {this.onChanged, this.notes});

  void _ping() => notifyListeners();

  void _changed(Iterable<String> paths) {
    onChanged?.call({for (final x in paths) p.dirname(x)});
    notifyListeners();
  }

  void _push(UndoStep s) {
    undoStack.add(s);
    if (undoStack.length > 100) undoStack.removeAt(0);
  }

  String? get undoLabel => undoStack.isEmpty ? null : undoStack.last.label;

  /// Undoes the last change. Returns what was undone, or null if there was nothing.
  Future<String?> undo() async {
    if (undoStack.isEmpty) return null;
    final s = undoStack.removeLast();
    await s.undo(this);
    onChanged?.call(const {});
    notifyListeners();
    return s.label;
  }

  // ------------------------------------------------------------ simple changes

  static final _bad = RegExp(r'[/\\\x00]');

  /// Why [name] can't be used, or null when it's fine.
  static String? checkName(String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Type a name.';
    if (n == '.' || n == '..') return 'That name is reserved.';
    if (_bad.hasMatch(n) || (Platform.isWindows && RegExp(r'[<>:"|?*]').hasMatch(n))) return 'Names can’t contain / or \\.';
    if (n.length > 255) return 'That name is too long.';
    return null;
  }

  Future<String> rename(String path, String newName) async {
    final err = checkName(newName);
    if (err != null) throw FileOpError(err);
    final to = p.join(p.dirname(path), newName.trim());
    if (to == path) return path;
    // A change of case only is allowed on case-insensitive drives.
    if (await _exists(to) && to.toLowerCase() != path.toLowerCase()) throw FileOpError('“${newName.trim()}” is already here.');
    await _movePath(path, to);
    _push(_RenameStep(path, to));
    _changed([to]);
    return to;
  }

  /// Makes "New folder" (or "New folder 2"...) in [dir]. Returns its path.
  Future<String> newFolder(String dir, [String name = 'New folder']) async {
    final path = await _freeName(dir, name);
    HiddenFolders.covers(path) ? await HiddenFolders.mkdir(path) : await Directory(path).create();
    _push(_CreateStep(path));
    _changed([path]);
    return path;
  }

  /// Makes an empty file such as "New document.txt".
  Future<String> newFile(String dir, [String name = 'New document.txt']) async {
    final path = await _freeName(dir, name);
    HiddenFolders.covers(path) ? await HiddenFolders.create(path) : await File(path).create(exclusive: true);
    _push(_CreateStep(path));
    _changed([path]);
    return path;
  }

  Future<List<TrashRecord>> moveToTrash(List<String> paths) async {
    final recs = <TrashRecord>[];
    try {
      for (final x in paths) {
        recs.add(await trash.trash(x));
      }
    } finally {
      if (recs.isNotEmpty) {
        _push(_TrashStep(recs));
        _changed(paths);
      }
    }
    return recs;
  }

  Future<void> restore(List<TrashRecord> recs) async {
    final out = <String>[];
    for (final r in recs) {
      out.add(await trash.restore(r));
    }
    _changed([...out, ...recs.map((r) => r.trashedPath)]);
  }

  Future<void> deleteForever(List<TrashRecord> recs) async {
    for (final r in recs) {
      await trash.delete(r);
    }
    _changed(recs.map((r) => r.trashedPath));
  }

  Future<int> emptyTrash() async {
    final n = await trash.empty();
    _changed([p.join(trash.filesDir, 'x')]);
    return n;
  }

  // ------------------------------------------------------------ copy and move

  /// Copies or moves [sources] into [destDir]. Name clashes are asked about first, through
  /// [ask]; a clash with the item itself (copying into its own folder) keeps both.
  ///
  /// [fresh]: the sources are new files made by the app (unpacked from an archive), so Undo
  /// removes them instead of putting them back.
  Future<OpResult> transfer(List<String> sources, String destDir, {required bool move, required ConflictAsker ask, FileJob? job, bool fresh = false}) async {
    destDir = p.normalize(destDir);
    final plan = <(FsItem src, String dst, bool replace)>[];
    final items = <FsItem>[];
    for (final s in sources) {
      final it = await FsItem.stat(s);
      if (it != null) items.add(it);
    }
    for (final it in items) {
      if (it.isDir && (p.equals(destDir, it.path) || p.isWithin(it.path, destDir))) {
        throw FileOpError('“${it.name}” can’t go inside itself.');
      }
    }
    // Ask about clashes before anything changes.
    ConflictAnswer? all;
    var skipped = 0;
    final clashes = <FsItem, FsItem>{};
    for (final it in items) {
      final target = p.join(destDir, it.name);
      if (p.equals(target, it.path)) continue;
      final ex = await FsItem.stat(target);
      if (ex != null) clashes[it] = ex;
    }
    var left = clashes.length;
    for (final it in items) {
      final target = p.join(destDir, it.name);
      if (p.equals(target, it.path)) {
        if (move) {
          skipped++;
          continue;
        }
        plan.add((it, await _freeName(destDir, it.name), false));
        continue;
      }
      final ex = clashes[it];
      if (ex == null) {
        plan.add((it, target, false));
        continue;
      }
      final a = all ?? await ask(Conflict(it, ex, destDir), left);
      left--;
      if (a == null) return OpResult(const [], skipped: items.length, canceled: true);
      if (a.forAll) all = a;
      switch (a.choice) {
        case ConflictChoice.skip:
          skipped++;
        case ConflictChoice.keepBoth:
          plan.add((it, await _freeName(destDir, it.name), false));
        case ConflictChoice.replace:
          plan.add((it, target, true));
      }
    }
    if (plan.isEmpty) return OpResult(const [], skipped: skipped);

    // What's replaced goes to the trash, so the operation can be undone.
    final replaced = <TrashRecord>[];
    for (final (_, dst, rep) in plan) {
      if (rep) replaced.add(await trash.trash(dst));
    }

    final created = <String>[];
    final moves = <(String, String)>[];
    final toCopy = <(FsItem, String)>[];
    if (move) {
      for (final (src, dst, _) in plan) {
        try {
          await _movePath(src.path, dst, sameDrive: true);
          moves.add((src.path, dst));
          created.add(dst);
        } on FileSystemException catch (e) {
          if (!_crossDevice(e)) rethrow;
          toCopy.add((src, dst)); // another drive: copy, then remove the original
        }
      }
    } else {
      toCopy.addAll([for (final (s, d, _) in plan) (s, d)]);
    }

    var canceled = false;
    if (toCopy.isNotEmpty) {
      final j = job ?? FileJob(_title(toCopy.map((e) => e.$1.name).toList(), move), move: move);
      jobs.add(j);
      notifyListeners();
      try {
        if (toCopy.any((e) => HiddenFolders.covers(e.$1.path) || HiddenFolders.covers(e.$2))) {
          await _copyHidden(j, toCopy);
        } else {
          final pairs = <List<String>>[];
          for (final (src, dst) in toCopy) {
            pairs.addAll(await _expand(src, dst));
          }
          j.total = await _sizeOf(pairs);
          await _runCopy(j, pairs);
        }
        canceled = j.canceled;
        if (!canceled && j.error == null) {
          for (final (src, dst) in toCopy) {
            created.add(dst);
            if (move) {
              await _deletePath(src.path, src.isDir);
              await notes?.moved(src.path, dst);
              moves.add((src.path, dst));
            }
          }
        } else {
          // Remove what a canceled or failed copy left half done.
          for (final (_, dst) in toCopy) {
            await _deletePath(dst, HiddenFolders.covers(dst) || await FileSystemEntity.isDirectory(dst));
          }
        }
      } finally {
        j.finished = true;
        j.notifyListeners();
        jobs.remove(j);
      }
      if (j.error != null) {
        _changed([destDir]);
        throw FileOpError(j.error!);
      }
    }
    if (move && !fresh && moves.isNotEmpty) {
      _push(_MoveStep(moves, replaced));
    } else if ((!move || fresh) && created.isNotEmpty) {
      _push(_CopyStep(created, replaced));
    }
    _changed([...created, ...plan.map((e) => e.$1.path)]);
    return OpResult(created, skipped: skipped, canceled: canceled);
  }

  String _title(List<String> names, bool move) {
    final what = names.length == 1 ? '“${names.first}”' : '${names.length} items';
    return '${move ? 'Moving' : 'Copying'} $what';
  }

  /// Lists every file to copy as [src, dst, kind]; folders are made here, files in the isolate.
  Future<List<List<String>>> _expand(FsItem src, String dst) async {
    if (src.isLink) {
      final target = await Link(src.path).target();
      return [
        [src.path, dst, 'link', target],
      ];
    }
    if (!src.isDir) {
      return [
        [src.path, dst, 'file'],
      ];
    }
    final out = <List<String>>[
      [src.path, dst, 'dir'],
    ];
    await for (final e in Directory(src.path).list(recursive: true, followLinks: false)) {
      final rel = p.relative(e.path, from: src.path);
      final to = p.join(dst, rel);
      if (e is Link) {
        out.add([e.path, to, 'link', await e.target()]);
      } else if (e is Directory) {
        out.add([e.path, to, 'dir']);
      } else {
        out.add([e.path, to, 'file']);
      }
    }
    return out;
  }

  Future<int> _sizeOf(List<List<String>> pairs) async {
    var n = 0;
    for (final x in pairs) {
      if (x[2] == 'file') n += (await FileStat.stat(x[0])).size;
    }
    return n;
  }

  /// Copies into or out of a hidden Android folder: the helper does all of it.
  Future<void> _copyHidden(FileJob j, List<(FsItem, String)> items) async {
    try {
      j.total = (await HiddenFolders.size([for (final (s, _) in items) s.path])).$1;
      var before = 0;
      for (final (src, dst) in items) {
        if (j.canceled) return;
        var last = 0;
        await HiddenFolders.copy(src.path, dst, onStart: (control) {
          j._on = control;
          if (j.paused) control('pause');
        }, onProgress: (bytes, name) {
          last = bytes;
          j.done = before + bytes;
          j.current = name;
          j._ping();
        });
        before += src.isDir ? last : src.size;
      }
    } on FileSystemException catch (e) {
      if (!j.canceled) j.error = '${e.message}: ${e.path} (${e.osError?.message})';
    } finally {
      j._on = null;
    }
  }

  Future<void> _runCopy(FileJob j, List<List<String>> pairs) async {
    final rx = ReceivePort();
    final done = Completer<void>();
    rx.listen((m) {
      if (m == null) {
        // The isolate ended without saying so (it crashed).
        if (!done.isCompleted) {
          j.error ??= 'The copy stopped unexpectedly.';
          done.complete();
        }
      } else if (m is SendPort) {
        j._ctl = m;
        if (j.paused) m.send('pause');
        if (j.canceled) m.send('cancel');
      } else if (m is List && m.first == 'prog') {
        j.done = m[1] as int;
        j.current = m[2] as String;
        j.notifyListeners();
      } else if (m is List && m.first == 'end') {
        if (m[1] != null) j.error = m[1] as String;
        if (m[2] == true) j.canceled = true;
        if (!done.isCompleted) done.complete();
      }
    });
    final iso = await Isolate.spawn(_copyMain, [rx.sendPort, pairs], onExit: rx.sendPort, errorsAreFatal: true);
    await done.future;
    rx.close();
    iso.kill();
  }

  // ------------------------------------------------------------ helpers

  /// With [sameDrive], a move that would have to copy fails, so it can be done with progress.
  Future<void> _movePath(String from, String to, {bool sameDrive = false}) async {
    if (HiddenFolders.covers(from) || HiddenFolders.covers(to)) {
      if (!await _exists(from)) throw FileOpError('“${p.basename(from)}” isn’t there any more.');
      sameDrive ? await HiddenFolders.rename(from, to) : await HiddenFolders.move(from, to);
      await notes?.moved(from, to);
      return;
    }
    final type = await FileSystemEntity.type(from, followLinks: false);
    switch (type) {
      case FileSystemEntityType.link:
        await Link(from).rename(to);
      case FileSystemEntityType.directory:
        await Directory(from).rename(to);
      case FileSystemEntityType.notFound:
        throw FileOpError('“${p.basename(from)}” isn’t there any more.');
      default:
        await File(from).rename(to);
    }
    await notes?.moved(from, to);
  }

  Future<void> _deletePath(String path, bool isDir) async {
    try {
      if (HiddenFolders.covers(path)) {
        await HiddenFolders.delete(path);
      } else if (await FileSystemEntity.isLink(path)) {
        await Link(path).delete();
      } else if (isDir) {
        await Directory(path).delete(recursive: true);
      } else {
        await File(path).delete();
      }
    } on FileSystemException {
      // Already gone.
    }
  }

  static Future<bool> _exists(String path) async => HiddenFolders.covers(path) ? await HiddenFolders.stat(path) != null : await FileSystemEntity.type(path, followLinks: false) != FileSystemEntityType.notFound;

  /// "name", or "name (2)", "name (3)"... whichever is free in [dir].
  static Future<String> _freeName(String dir, String name) async {
    var path = p.join(dir, name);
    for (var i = 2; await _exists(path); i++) {
      path = p.join(dir, numberedName(name, i));
    }
    return path;
  }

  static Future<String> freeName(String dir, String name) => _freeName(dir, name);
}

bool _crossDevice(FileSystemException e) =>
    e.osError?.errorCode == (Platform.isWindows ? 17 : 18) || (e.osError?.message.toLowerCase().contains('cross-device') ?? false);

// ------------------------------------------------------------------ the copy isolate

Future<void> _copyMain(List args) async {
  final reply = args[0] as SendPort;
  final pairs = (args[1] as List).cast<List>();
  final ctl = ReceivePort();
  reply.send(ctl.sendPort);
  var canceled = false;
  Completer<void>? gate;
  ctl.listen((m) {
    if (m == 'cancel') {
      canceled = true;
      gate?.complete();
      gate = null;
    } else if (m == 'pause') {
      gate ??= Completer<void>();
    } else if (m == 'resume') {
      gate?.complete();
      gate = null;
    }
  });
  var done = 0;
  var lastSent = DateTime.now();
  String? error;
  try {
    for (final x in pairs) {
      if (canceled) break;
      final src = x[0] as String, dst = x[1] as String, kind = x[2] as String;
      switch (kind) {
        case 'dir':
          await Directory(dst).create(recursive: true);
        case 'link':
          await Directory(p.dirname(dst)).create(recursive: true);
          await Link(dst).create(x[3] as String);
        default:
          await Directory(p.dirname(dst)).create(recursive: true);
          final tmp = File('$dst.ftpart');
          final out = tmp.openWrite();
          try {
            await for (final chunk in File(src).openRead()) {
              if (gate != null) await gate!.future;
              if (canceled) break;
              out.add(chunk);
              done += chunk.length;
              final now = DateTime.now();
              if (now.difference(lastSent).inMilliseconds > 80) {
                lastSent = now;
                reply.send(['prog', done, p.basename(src)]);
              }
            }
          } finally {
            await out.close();
          }
          if (canceled) {
            await tmp.delete();
            break;
          }
          await tmp.rename(dst);
          try {
            await File(dst).setLastModified(await File(src).lastModified());
          } catch (_) {}
          reply.send(['prog', done, p.basename(src)]);
      }
    }
  } catch (e) {
    error = e is FileSystemException ? '${e.message}${e.path != null ? ': ${e.path}' : ''}${e.osError != null ? ' (${e.osError!.message})' : ''}' : '$e';
  }
  reply.send(['end', error, canceled]);
  ctl.close();
}
