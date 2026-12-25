import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/platform.dart' show Sys;
import 'archives.dart';
import 'hidden.dart';
import 'item.dart';
import 'kinds.dart' show fileSize;
import 'notes.dart';
import 'trash.dart';

part 'ops_archive.dart';

/// What to do when something with the same name is already there.
///
/// [merge] is for two folders: what's inside is put together, and files with the same name are
/// asked about one by one.
enum ConflictChoice { skip, keepBoth, replace, merge }

/// One name clash, asked about before anything is copied.
class Conflict {
  final FsItem incoming;
  final FsItem existing;
  final String destDir;
  const Conflict(this.incoming, this.existing, this.destDir);

  /// Both are folders, so they can be merged.
  bool get folders => incoming.isDir && existing.isDir && !incoming.isLink && !existing.isLink;
}

/// The answer to a [Conflict]; [forAll] applies it to the rest of this operation.
class ConflictAnswer {
  final ConflictChoice choice;
  final bool forAll;
  const ConflictAnswer(this.choice, {this.forAll = false});
}

/// Asked once per clash (or once for all of them). Null cancels the whole operation.
typedef ConflictAsker = Future<ConflictAnswer?> Function(Conflict c, int remaining);

/// What to do about a file that couldn't be copied. [skipAll] skips every later one too.
enum TroubleChoice { retry, skip, skipAll, stop }

/// Asked when one file of a copy fails; the rest waits for the answer.
typedef TroubleAsker = Future<TroubleChoice> Function(String path, String message);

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

  /// Bytes a second lately, and 0 while that isn't known yet.
  double speed = 0;
  final _clock = Stopwatch();
  int _lastMs = 0, _lastDone = 0;

  /// Notes how far it got, and works out how fast it goes.
  void tick(int bytes, String name, {int? ms}) {
    done = bytes;
    current = name;
    if (ms == null && !_clock.isRunning) _clock.start();
    final now = ms ?? _clock.elapsedMilliseconds;
    if (now - _lastMs >= 500) {
      final v = (done - _lastDone) * 1000 / (now - _lastMs);
      speed = speed == 0 ? v : speed * .7 + v * .3;
      _lastMs = now;
      _lastDone = done;
    }
    notifyListeners();
  }

  /// How long it still takes, or null while that would be a wild guess.
  Duration? get left => speed < 1 || total <= done ? null : Duration(seconds: ((total - done) / speed).ceil());

  double get fraction => total <= 0 ? (finished ? 1 : 0) : (done / total).clamp(0, 1);

  void pause() => _send('pause', () => paused = true);
  void resume() => _send('resume', () {
    paused = false;
    // The time it stood still doesn't count.
    _lastMs = _clock.elapsedMilliseconds;
    _lastDone = done;
  });
  void cancel() => _send('cancel', () => canceled = true);

  void _send(String m, VoidCallback apply) {
    apply();
    _ctl?.send(m);
    _on?.call(m);
    notifyListeners();
  }
}

/// Something that can be undone, newest last on [FileOps.undoStack], and done again after that.
abstract class UndoStep {
  String get label;
  Future<void> undo(FileOps ops);
  Future<void> redo(FileOps ops);

  /// Whether [redo] works.
  bool get canRedo => true;
}

class _MoveStep extends UndoStep {
  final List<(String from, String to)> moves;
  List<TrashRecord> replaced;

  /// Folders that were empty after merging them, and so were removed.
  final List<String> emptied;

  /// Copied only, because a part of the original couldn't be read.
  List<String> copied;
  List<TrashRecord> _copies = const [];
  _MoveStep(this.moves, this.replaced, {this.emptied = const [], this.copied = const []});
  @override
  String get label => moves.length == 1 ? 'Move of “${p.basename(moves.first.$2)}”' : 'Move of ${moves.length} items';
  @override
  bool get canRedo => copied.isEmpty;
  @override
  Future<void> undo(FileOps ops) async {
    for (final d in emptied) {
      await ops._makeDir(d);
    }
    _copies = await ops._trashThere(copied);
    for (final (from, to) in moves.reversed) {
      await ops._moveAnywhere(to, from);
    }
    await ops._putBack(replaced);
  }

  @override
  Future<void> redo(FileOps ops) async {
    replaced = [for (final r in replaced) ...await ops._trashThere([r.originalPath])];
    for (final (from, to) in moves) {
      await ops._moveAnywhere(from, to);
    }
    await ops._putBack(_copies);
    for (final d in emptied.reversed) {
      await ops._deleteEmpty(d);
    }
  }
}

class _CopyStep extends UndoStep {
  final List<String> created;
  List<TrashRecord> replaced;
  List<TrashRecord> _gone = const [];
  _CopyStep(this.created, this.replaced);
  @override
  String get label => created.length == 1 ? 'Copy of “${p.basename(created.first)}”' : 'Copy of ${created.length} items';
  @override
  Future<void> undo(FileOps ops) async {
    // Copies go to the trash rather than being deleted, so they can be brought back.
    _gone = await ops._trashThere(created);
    await ops._putBack(replaced);
  }

  @override
  Future<void> redo(FileOps ops) async {
    replaced = [for (final r in replaced) ...await ops._trashThere([r.originalPath])];
    await ops._putBack(_gone);
  }
}

class _RenameStep extends UndoStep {
  final List<(String from, String to)> names;
  _RenameStep(this.names);
  @override
  String get label => names.length == 1 ? 'Rename of “${p.basename(names.first.$1)}”' : 'Rename of ${names.length} items';
  @override
  Future<void> undo(FileOps ops) => ops._renameAll([for (final (a, b) in names) (b, a)]);
  @override
  Future<void> redo(FileOps ops) => ops._renameAll(names);
}

class _TrashStep extends UndoStep {
  List<TrashRecord> records;
  _TrashStep(this.records);
  @override
  String get label => records.length == 1 ? 'Move to Trash of “${records.first.name}”' : 'Move to Trash of ${records.length} items';
  @override
  Future<void> undo(FileOps ops) => ops._putBack(records.reversed);
  @override
  Future<void> redo(FileOps ops) async => records = await ops._trashThere([for (final r in records) r.originalPath]);
}

class _CreateStep extends UndoStep {
  final String path;
  List<TrashRecord> _gone = const [];
  _CreateStep(this.path);
  @override
  String get label => 'New “${p.basename(path)}”';
  @override
  Future<void> undo(FileOps ops) async => _gone = await ops._trashThere([path]);
  @override
  Future<void> redo(FileOps ops) => ops._putBack(_gone);
}

/// The result of a copy or move: where things ended up (to select them afterwards).
class OpResult {
  final List<String> created;
  final int skipped;
  final bool canceled;

  /// Files that couldn't be read or written, and were skipped.
  final int failed;
  const OpResult(this.created, {this.skipped = 0, this.canceled = false, this.failed = 0});
}

/// Real file operations for the file manager. Every change that can be undone is pushed on
/// [undoStack]. Bulk copying runs on a background isolate so the window never stutters.
class FileOps extends ChangeNotifier {
  final Trash trash;
  final List<UndoStep> undoStack = [], redoStack = [];
  final List<FileJob> jobs = [];

  /// Called after anything changes on disk, with the folders that changed.
  final void Function(Set<String> dirs)? onChanged;

  /// Comments, colour tags and where files came from. They follow a file when it moves.
  final FileNotes? notes;

  /// Asks what to do about a file that can't be copied. Without it the copy stops there.
  TroubleAsker? onTrouble;

  FileOps(this.trash, {this.onChanged, this.notes, this.onTrouble});

  void _ping() => notifyListeners();

  void _changed(Iterable<String> paths) {
    onChanged?.call({for (final x in paths) p.dirname(x)});
    notifyListeners();
  }

  void _push(UndoStep s) {
    undoStack.add(s);
    redoStack.clear();
    if (undoStack.length > 100) undoStack.removeAt(0);
  }

  String? get undoLabel => undoStack.isEmpty ? null : undoStack.last.label;
  String? get redoLabel => redoStack.isEmpty ? null : redoStack.last.label;

  /// Undoes the last change. Returns what was undone, or null if there was nothing.
  Future<String?> undo() => _step(undoStack, redoStack, (s) => s.undo(this));

  /// Does the last undone change again. Returns what it was, or null if there was nothing.
  Future<String?> redo() => _step(redoStack, undoStack, (s) => s.redo(this));

  Future<String?> _step(List<UndoStep> from, List<UndoStep> to, Future<void> Function(UndoStep s) run) async {
    if (from.isEmpty) return null;
    final s = from.removeLast();
    try {
      await run(s);
      if (s.canRedo) to.add(s);
    } finally {
      onChanged?.call(const {});
      notifyListeners();
    }
    return s.label;
  }

  Future<void> _putBack(Iterable<TrashRecord> recs) async {
    for (final r in recs) {
      await trash.restore(r);
    }
  }

  /// Trashes those of [paths] that are still there.
  Future<List<TrashRecord>> _trashThere(Iterable<String> paths) async => [
    for (final x in paths)
      if (await _exists(x)) await trash.trash(x),
  ];

  Future<void> _makeDir(String dir) async => HiddenFolders.covers(dir) ? await HiddenFolders.mkdir(dir) : await Directory(dir).create(recursive: true);

  Future<void> _deleteEmpty(String dir) async {
    try {
      if (HiddenFolders.covers(dir)) {
        // The helper deletes what's inside too, so look first.
        if ((await HiddenFolders.list(dir)).isEmpty) await HiddenFolders.delete(dir);
        return;
      }
      await Directory(dir).delete();
    } on FileSystemException {
      // Something is still in it.
    }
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
    _push(_RenameStep([(path, to)]));
    _changed([to]);
    return to;
  }

  /// Renames many at once. Names may swap places; nothing changes when one of them can't be used.
  Future<List<String>> renameAll(Map<String, String> names) async {
    final pairs = <(String, String)>[], from = names.keys.toSet(), taken = <String>{};
    for (final MapEntry(key: path, value: name) in names.entries) {
      final err = checkName(name);
      if (err != null) throw FileOpError(err);
      final to = p.join(p.dirname(path), name.trim());
      if (!taken.add(to)) throw FileOpError('Two items would both be called “${name.trim()}”.');
      if (to == path) continue;
      if (!from.contains(to) && await _exists(to) && to.toLowerCase() != path.toLowerCase()) throw FileOpError('“${name.trim()}” is already here.');
      pairs.add((path, to));
    }
    if (pairs.isEmpty) return const [];
    await _renameAll(pairs);
    _push(_RenameStep(pairs));
    _changed([for (final (_, to) in pairs) to]);
    return [for (final (_, to) in pairs) to];
  }

  Future<void> _renameAll(List<(String from, String to)> pairs) async {
    if (pairs.length == 1) return _movePath(pairs.first.$1, pairs.first.$2);
    final now = [for (final (a, _) in pairs) a];
    try {
      // Through names nobody has, so "1" and "2" can swap.
      for (final (i, (from, _)) in pairs.indexed) {
        final mid = p.join(p.dirname(from), '.fluidfiles-$pid-$i-${p.basename(from).hashCode}');
        await _movePath(from, mid);
        now[i] = mid;
      }
      for (final (i, (_, to)) in pairs.indexed) {
        if (await _exists(to)) throw FileOpError('“${p.basename(to)}” is already here.');
        await _movePath(now[i], to);
        now[i] = to;
      }
    } catch (_) {
      // All or nothing: first out of each other's way, then back to the old names.
      for (final (i, (from, _)) in pairs.indexed) {
        if (now[i] == from || p.basename(now[i]).startsWith('.fluidfiles-')) continue;
        final mid = p.join(p.dirname(from), '.fluidfiles-$pid-$i-back');
        await _movePath(now[i], mid);
        now[i] = mid;
      }
      for (final (i, (from, _)) in pairs.indexed) {
        if (now[i] != from) await _movePath(now[i], from);
      }
      rethrow;
    }
  }

  /// Makes a link to [path] in [dir]: a shortcut on Windows, a symbolic link elsewhere.
  Future<String> link(String path, String dir) async {
    final String at;
    if (Platform.isWindows) {
      at = await _freeName(dir, '${p.basename(path)} - Shortcut.lnk');
      // The paths go in as variables, never as a part of the script.
      final r = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        r'$s=(New-Object -ComObject WScript.Shell).CreateShortcut($env:FF_AT);$s.TargetPath=$env:FF_TO;$s.Save()',
      ], environment: {'FF_AT': at, 'FF_TO': path});
      if (r.exitCode != 0) throw FileOpError('Windows couldn’t make the shortcut.');
    } else {
      final base = p.basename(path), dot = base.lastIndexOf('.');
      final file = dot > 0 && !await FileSystemEntity.isDirectory(path);
      at = await _freeName(dir, file ? '${base.substring(0, dot)} link${base.substring(dot)}' : '$base link');
      await Link(at).create(path);
    }
    _push(_CreateStep(at));
    _changed([at]);
    return at;
  }

  /// Deletes at once, without the trash. This can't be undone.
  Future<int> deleteNow(List<String> paths) async {
    var n = 0;
    try {
      for (final x in paths) {
        if (HiddenFolders.covers(x)) {
          await HiddenFolders.delete(x);
          n++;
          continue;
        }
        final type = await FileSystemEntity.type(x, followLinks: false);
        switch (type) {
          case FileSystemEntityType.notFound:
            continue;
          case FileSystemEntityType.link:
            await Link(x).delete();
          case FileSystemEntityType.directory:
            await Directory(x).delete(recursive: true);
          default:
            await File(x).delete();
        }
        n++;
      }
    } finally {
      _changed(paths);
    }
    return n;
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
    final items = [for (final s in sources) ?await FsItem.stat(s)];
    for (final it in items) {
      if (it.isDir && !it.isLink && (p.equals(destDir, it.path) || p.isWithin(it.path, destDir))) {
        throw FileOpError('“${it.name}” can’t go inside itself.');
      }
    }
    // Ask about clashes before anything changes.
    final plan = _Plan(ask, move: move);
    if (!await plan.add(items, destDir)) return OpResult(const [], skipped: items.length, canceled: true);
    if (plan.items.isEmpty) {
      if (move) await _clearMerged(plan.merged);
      if (plan.merged.isNotEmpty) _changed([for (final m in plan.merged) ...[m.$1, m.$2]]);
      return OpResult([for (final m in plan.merged) if (p.equals(p.dirname(m.$2), destDir)) m.$2], skipped: plan.skipped);
    }

    // What's replaced goes to the trash, so the operation can be undone.
    final replaced = <String, TrashRecord>{};
    final created = <String>[], moves = <(String, String)>[], half = <String>[];
    var canceled = false, failed = 0;
    Object? trouble;
    FileJob? j;
    try {
      final toCopy = <(FsItem, String)>[];
      Future<void> clear(String dst, bool replace) async {
        if (replace) replaced[dst] = await trash.trash(dst);
      }

      if (move) {
        for (final (src, dst, rep) in plan.items) {
          await clear(dst, rep);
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
        toCopy.addAll([for (final (s, d, _) in plan.items) (s, d)]);
      }
      if (toCopy.isNotEmpty) {
        j = job ?? FileJob(_title(items.map((e) => e.name).toList(), move), move: move);
        jobs.add(j);
        notifyListeners();
        final hidden = toCopy.any((e) => HiddenFolders.covers(e.$1.path) || HiddenFolders.covers(e.$2));
        final pairs = <List<String>>[];
        if (!hidden) {
          for (final (i, (src, dst)) in toCopy.indexed) {
            pairs.addAll(await _expand(src, dst));
            pairs.add(['', dst, 'end', '$i']);
          }
        }
        j.total = hidden ? (await HiddenFolders.size([for (final (x, _) in toCopy) x.path])).$1 : await _sizeOf(pairs);
        final free = await Sys.freeSpace(destDir);
        if (free > 0 && j.total > free) throw FileOpError('There isn’t enough room: this needs ${fileSize(j.total)}, and ${fileSize(free)} is free.');
        if (!move) {
          for (final (_, dst, rep) in plan.items) {
            await clear(dst, rep);
          }
        }
        final run = hidden ? await _copyHidden(j, toCopy) : await _runCopy(j, pairs);
        canceled = j.canceled;
        failed = run.failed.length;
        if (j.error != null) trouble = FileOpError(j.error!);
        for (final (i, (src, dst)) in toCopy.indexed) {
          if (!run.done.contains(i)) {
            // Stopped before this one was whole.
            await _deletePath(dst, HiddenFolders.covers(dst) || await FileSystemEntity.isDirectory(dst));
            continue;
          }
          if (!await _exists(dst)) continue; // skipped
          created.add(dst);
          if (!move) continue;
          if (run.failed.any((x) => x == src.path || p.isWithin(src.path, x))) {
            half.add(dst); // the original stays, as it's the only whole one
            continue;
          }
          await _deletePath(src.path, src.isDir && !src.isLink);
          await notes?.moved(src.path, dst);
          moves.add((src.path, dst));
        }
      }
    } catch (e) {
      trouble = e;
    } finally {
      if (j != null) {
        j.finished = true;
        j.notifyListeners();
        jobs.remove(j);
      }
    }
    // Nothing came in its place after all.
    for (final dst in replaced.keys.toList()) {
      if (!created.contains(dst)) await trash.restore(replaced.remove(dst)!);
    }
    final emptied = move ? await _clearMerged(plan.merged) : const <String>[];
    if (created.isNotEmpty || emptied.isNotEmpty) {
      _push(move && !fresh ? _MoveStep(moves, replaced.values.toList(), emptied: emptied, copied: half) : _CopyStep(created, replaced.values.toList()));
    }
    _changed([destDir, ...created, ...plan.items.map((e) => e.$1.path), ...emptied]);
    if (trouble != null) throw trouble;
    // A merged folder is shown as one thing, not as everything that went into it.
    final tops = {for (final x in created) p.join(destDir, p.split(p.relative(x, from: destDir)).first)}.toList();
    return OpResult(tops, skipped: plan.skipped, canceled: canceled, failed: failed);
  }

  /// Removes what merging left empty, deepest first. Returns what's gone, top first.
  Future<List<String>> _clearMerged(List<(String, String)> merged) async {
    final gone = <String>[];
    for (final (src, _) in merged.reversed) {
      await _deleteEmpty(src);
      if (!await _exists(src)) gone.insert(0, src);
    }
    return gone;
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
  Future<({Set<int> done, List<String> failed})> _copyHidden(FileJob j, List<(FsItem, String)> items) async {
    final whole = <int>{};
    try {
      var before = 0;
      for (final (i, (src, dst)) in items.indexed) {
        if (j.canceled) break;
        var last = 0;
        await HiddenFolders.copy(src.path, dst, onStart: (control) {
          j._on = control;
          if (j.paused) control('pause');
        }, onProgress: (bytes, name) {
          last = bytes;
          j.tick(before + bytes, name);
        });
        if (j.canceled) break;
        whole.add(i);
        before += src.isDir ? last : src.size;
      }
    } on FileSystemException catch (e) {
      if (!j.canceled) j.error = '${e.message}: ${e.path} (${e.osError?.message})';
    } finally {
      j._on = null;
    }
    return (done: whole, failed: const <String>[]);
  }

  Future<({Set<int> done, List<String> failed})> _runCopy(FileJob j, List<List<String>> pairs) async {
    final rx = ReceivePort();
    final done = Completer<void>();
    final whole = <int>{}, failed = <String>[];
    rx.listen((m) async {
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
        j.tick(m[1] as int, m[2] as String);
      } else if (m is List && m.first == 'item') {
        whole.add(m[1] as int);
      } else if (m is List && m.first == 'failed') {
        failed.add(m[1] as String);
      } else if (m is List && m.first == 'trouble') {
        final a = await (onTrouble?.call(m[1] as String, m[2] as String) ?? Future.value(TroubleChoice.stop));
        j._ctl?.send(a.name);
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
    return (done: whole, failed: failed);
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

  /// Moves, also to another drive (then it's copied and the original removed).
  Future<void> _moveAnywhere(String from, String to) async {
    if (!await _exists(p.dirname(to))) await _makeDir(p.dirname(to));
    try {
      return await _movePath(from, to);
    } on FileSystemException catch (e) {
      if (!_crossDevice(e)) rethrow;
    }
    final it = await FsItem.stat(from);
    if (it == null) throw FileOpError('“${p.basename(from)}” isn’t there any more.');
    final j = FileJob(_title([it.name], true), move: true);
    jobs.add(j);
    notifyListeners();
    try {
      final pairs = await _expand(it, to);
      j.total = await _sizeOf(pairs);
      final run = await _runCopy(j, pairs);
      if (j.canceled || j.error != null || run.failed.isNotEmpty) {
        await _deletePath(to, it.isDir && !it.isLink);
        throw FileOpError(j.error ?? 'Stopped. “${it.name}” stays where it is.');
      }
      await _deletePath(from, it.isDir && !it.isLink);
      await notes?.moved(from, to);
    } finally {
      j.finished = true;
      jobs.remove(j);
      notifyListeners();
    }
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

/// Works out where everything goes, asking about each name that's taken.
class _Plan {
  final ConflictAsker ask;
  final bool move;
  final items = <(FsItem src, String dst, bool replace)>[];

  /// Folders put together with one that was there, outer ones first.
  final merged = <(String src, String dst)>[];
  int skipped = 0;
  ConflictChoice? _files, _folders;
  _Plan(this.ask, {required this.move});

  /// False when the person gave up.
  Future<bool> add(List<FsItem> from, String dir, [int more = 0]) async {
    final clashes = <FsItem, FsItem>{};
    for (final it in from) {
      final target = p.join(dir, it.name);
      if (p.equals(target, it.path)) continue;
      final ex = await FsItem.stat(target);
      if (ex != null) clashes[it] = ex;
    }
    var left = clashes.length + more;
    for (final it in from) {
      final target = p.join(dir, it.name);
      if (p.equals(target, it.path)) {
        move ? skipped++ : items.add((it, await _free(dir, it.name), false));
        continue;
      }
      final ex = clashes[it];
      if (ex == null) {
        items.add((it, target, false));
        continue;
      }
      final c = Conflict(it, ex, dir);
      var choice = c.folders ? _folders : _files;
      if (choice == null) {
        final a = await ask(c, left);
        if (a == null) return false;
        choice = a.choice;
        if (choice == ConflictChoice.merge && !c.folders) choice = ConflictChoice.keepBoth;
        if (a.forAll) {
          // Replacing files never replaces whole folders without asking, nor the other way round.
          final both = choice == ConflictChoice.skip || choice == ConflictChoice.keepBoth;
          if (c.folders || both) _folders = choice;
          if (!c.folders || both) _files = choice;
        }
      }
      left--;
      switch (choice) {
        case ConflictChoice.skip:
          skipped++;
        case ConflictChoice.keepBoth:
          items.add((it, await _free(dir, it.name), false));
        case ConflictChoice.replace:
          items.add((it, target, true));
        case ConflictChoice.merge:
          merged.add((it.path, target));
          if (!await add(await listFolder(it.path), target, left)) return false;
      }
    }
    return true;
  }

  /// A free name that nothing else in this plan takes either.
  Future<String> _free(String dir, String name) async {
    var at = p.join(dir, name);
    for (var i = 2; await FileOps._exists(at) || items.any((x) => x.$2 == at); i++) {
      at = p.join(dir, numberedName(name, i));
    }
    return at;
  }
}

// ------------------------------------------------------------------ the copy isolate

final int Function(Pointer<Utf8>, int)? _chmod = () {
  if (Platform.isWindows) return null;
  try {
    return DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Utf8>, Uint32), int Function(Pointer<Utf8>, int)>('chmod');
  } catch (_) {
    return null;
  }
}();

/// Gives the copy the original's permissions, so programs still run. Drives without
/// permissions (USB sticks, Android's storage) just don't take them.
void _copyMode(String src, String dst) {
  final f = _chmod;
  if (f == null) return;
  final mode = FileStat.statSync(src).mode & 0x1ff;
  if (mode == 0 || FileStat.statSync(dst).mode & 0x1ff == mode) return;
  final c = dst.toNativeUtf8();
  f(c, mode);
  malloc.free(c);
}

String _why(Object e) => e is FileSystemException ? (e.osError?.message ?? e.message) : '$e';

Future<void> _copyMain(List args) async {
  final reply = args[0] as SendPort;
  final pairs = (args[1] as List).cast<List>();
  final ctl = ReceivePort();
  reply.send(ctl.sendPort);
  var canceled = false, skipAll = false;
  Completer<void>? gate;
  Completer<String>? answer;
  ctl.listen((m) {
    if (m == 'cancel') {
      canceled = true;
      gate?.complete();
      gate = null;
      answer?.complete('stop');
      answer = null;
    } else if (m == 'pause') {
      gate ??= Completer<void>();
    } else if (m == 'resume') {
      gate?.complete();
      gate = null;
    } else {
      answer?.complete('$m');
      answer = null;
    }
  });
  var done = 0;
  var lastSent = DateTime.now();
  String? error;
  final dirs = <(String, String)>[];

  Future<void> one(String src, String dst, String kind, String? target) async {
    switch (kind) {
      case 'dir':
        await Directory(dst).create(recursive: true);
        dirs.add((src, dst));
      case 'link':
        await Directory(p.dirname(dst)).create(recursive: true);
        await Link(dst).create(target!);
      default:
        await Directory(p.dirname(dst)).create(recursive: true);
        final tmp = File('$dst.ftpart'), before = done;
        var whole = false;
        try {
          final out = tmp.openWrite();
          try {
            // Through addStream's back pressure, so a slow drive doesn't fill the memory.
            await out.addStream(() async* {
              await for (final chunk in File(src).openRead()) {
                if (gate != null) await gate!.future;
                if (canceled) return;
                yield chunk;
                done += chunk.length;
                final now = DateTime.now();
                if (now.difference(lastSent).inMilliseconds > 80) {
                  lastSent = now;
                  reply.send(['prog', done, p.basename(src)]);
                }
              }
            }());
          } finally {
            await out.close();
          }
          if (canceled) return;
          await tmp.rename(dst);
          whole = true;
        } finally {
          if (!whole) {
            done = before;
            try {
              await tmp.delete();
            } catch (_) {}
          }
        }
        try {
          await File(dst).setLastModified(await File(src).lastModified());
        } catch (_) {}
        try {
          _copyMode(src, dst);
        } catch (_) {}
        reply.send(['prog', done, p.basename(src)]);
    }
  }

  copying:
  for (final x in pairs) {
    if (gate != null) await gate!.future;
    if (canceled) break;
    final src = x[0] as String, dst = x[1] as String, kind = x[2] as String;
    if (kind == 'end') {
      // Folders last: one that's read-only couldn't be filled.
      for (final (from, to) in dirs.reversed) {
        try {
          _copyMode(from, to);
        } catch (_) {}
      }
      dirs.clear();
      reply.send(['item', int.parse(x[3] as String)]);
      continue;
    }
    while (true) {
      try {
        await one(src, dst, kind, x.length > 3 ? x[3] as String : null);
        break;
      } catch (e) {
        if (canceled) break copying;
        var what = 'skip';
        if (!skipAll) {
          final a = answer = Completer<String>();
          reply.send(['trouble', src, _why(e)]);
          what = await a.future;
        }
        if (what == 'retry') continue;
        if (what == 'stop') {
          if (!canceled) error = '“${p.basename(src)}” couldn’t be copied. ${_why(e)}';
          break copying;
        }
        if (what == 'skipAll') skipAll = true;
        reply.send(['failed', src]);
        break;
      }
    }
  }
  reply.send(['end', error, canceled]);
  ctl.close();
}
