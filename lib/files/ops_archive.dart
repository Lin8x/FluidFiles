part of 'ops.dart';

/// Unpacking, packing and organizing: each with progress, cancel and one Undo step.
extension ArchiveOps on FileOps {
  /// Extract all: unpacks [archive] into a new folder in [into] (next to it by default), named
  /// after it. Returns the folder, or null when it was canceled.
  Future<String?> extractAll(String archive, {String? password, String? into, int bytes = 0}) async {
    final parent = into ?? p.dirname(archive), base = arcBaseName(p.basename(archive));
    final stage = await _stage(parent);
    try {
      if (!await _unpack(archive, stage, password: password, bytes: bytes)) return null;
      final kids = await stage.list(followLinks: false).toList();
      // "Photos.zip" that holds just a "Photos" folder gives one folder, not two.
      final only = kids.length == 1 && kids.first is Directory && p.basename(kids.first.path) == base;
      final out = await FileOps._freeName(parent, base);
      await _movePath(only ? kids.first.path : stage.path, out);
      _push(_CreateStep(out));
      _changed([out]);
      return out;
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  /// Copies [inner] entries out of [archive] into [destDir], asking about name clashes.
  Future<OpResult> extractSome(String archive, Set<String> inner, String destDir, {String? password, int bytes = 0, required ConflictAsker ask}) async {
    final stage = await _stage(destDir);
    try {
      if (!await _unpack(archive, stage, only: inner, password: password, bytes: bytes)) return const OpResult([], canceled: true);
      final kids = [await for (final x in stage.list(followLinks: false)) x.path];
      return await transfer(kids, destDir, move: true, ask: ask, fresh: true);
    } finally {
      if (await stage.exists()) await stage.delete(recursive: true);
    }
  }

  /// Unpacks one file to a temporary place, to open it. Null when canceled.
  Future<String?> extractTemp(String archive, String inner, {String? password, int bytes = 0}) async {
    final box = await ArcTemp.dir.createTemp('open-');
    if (!await _unpack(archive, box, only: {inner}, password: password, bytes: bytes)) return null;
    return p.join(box.path, p.posix.basename(inner));
  }

  /// A hidden folder on the same drive, so the finished files move into place at once.
  Future<Directory> _stage(String dir) async => HiddenFolders.covers(dir) ? HiddenFolders.box() : Directory(dir).createTemp('.fluidfiles-');

  Future<bool> _unpack(String archive, Directory to, {Set<String>? only, String? password, int bytes = 0}) async {
    final tools = await ArcTools.find();
    return _job('Extracting “${p.basename(archive)}”', bytes, _unpackMain, (archive, to.path, only, password, ArcTemp.dir.path, tools));
  }

  /// Packs [paths] into a new archive in [destDir]. Returns its path, or null when canceled.
  Future<String?> compress(List<String> paths, String destDir, String name, String format, {int level = 6, String? password}) async {
    final err = FileOps.checkName(name);
    if (err != null) throw FileOpError(err);
    // The archive tools can't look into hidden folders, so those files are copied out first.
    paths = await HiddenFolders.readableAll(paths);
    final tools = await ArcTools.find();
    final out = await FileOps._freeName(destDir, '$name.$format');
    final part = p.join(HiddenFolders.covers(destDir) ? (await HiddenFolders.box()).path : destDir, '.${p.basename(out)}.part');
    var bytes = 0;
    for (final x in paths) {
      final it = await FsItem.stat(x);
      if (it != null) bytes += await _sizeOf(await _expand(it, ''));
    }
    try {
      if (!await _job('Compressing to “${p.basename(out)}”', bytes, _packMain, (paths, part, format, level, password, tools.sevenZip))) return null;
      // 7-Zip adds its own extension to a name it doesn't know.
      final made = File(part).existsSync() ? part : '$part.$format';
      await _movePath(made, out);
      _push(_CreateStep(out));
      _changed([out]);
      return out;
    } finally {
      for (final x in [part, '$part.tarpart', '$part.$format']) {
        if (File(x).existsSync()) await File(x).delete();
      }
    }
  }

  /// Runs [main] on its own isolate as a job. False when it was canceled.
  Future<bool> _job<A>(String title, int bytes, Future<void> Function((SendPort, A)) main, A args) async {
    final j = FileJob(title, move: false)..total = bytes;
    jobs.add(j);
    _ping();
    final rx = ReceivePort();
    final end = Completer<Object?>();
    int? child;
    void signal(ProcessSignal s) {
      if (child != null) Process.killPid(child!, s);
    }

    void finish(Object? e) {
      if (!end.isCompleted) end.complete(e);
    }

    rx.listen((m) {
      switch (m) {
        case (final int bytes, final String name):
          j.tick(bytes, name);
        case final int pid:
          child = pid;
          if (j.canceled) signal(ProcessSignal.sigterm);
        case 'done':
          finish(null);
        case final ArchiveError e:
          finish(e);
        case final String e:
          finish(FileOpError(e));
        case null:
          finish(FileOpError('It stopped unexpectedly.'));
      }
    });
    Isolate? iso;
    Capability? hold;
    j._on = (what) {
      switch (what) {
        case 'pause':
          if (!Platform.isWindows) signal(ProcessSignal.sigstop);
          hold ??= iso?.pause();
        case 'resume':
          if (!Platform.isWindows) signal(ProcessSignal.sigcont);
          if (hold != null) iso?.resume(hold!);
          hold = null;
        case 'cancel':
          signal(ProcessSignal.sigkill);
          iso?.kill(priority: Isolate.immediate);
          finish(null);
      }
    };
    try {
      iso = await Isolate.spawn(main, (rx.sendPort, args), onExit: rx.sendPort);
      if (j.canceled) iso.kill(priority: Isolate.immediate);
      final e = await end.future;
      if (j.canceled) {
        // Wait until the isolate is really gone, so nothing is written after the cleanup.
        await Future<void>.delayed(const Duration(milliseconds: 150));
        return false;
      }
      if (e != null) throw e;
      return true;
    } finally {
      rx.close();
      j.finished = true;
      jobs.remove(j);
      j._ping();
      _ping();
    }
  }

  /// Moves files into the folders [plan] names, below [dir]. One Undo puts it all back.
  /// A file whose name is taken there gets a number. Returns how many moved.
  Future<int> organize(String dir, Map<String, List<String>> plan) async {
    final moves = <(String, String)>[], made = <String>[];
    try {
      for (final MapEntry(key: name, value: files) in plan.entries) {
        final to = p.join(dir, name);
        final there = await FsItem.stat(to);
        if (there == null || !there.isDir) {
          if (there != null) throw FileOpError('There’s already a file called “$name” here.');
          HiddenFolders.covers(to) ? await HiddenFolders.mkdir(to) : await Directory(to).create();
          made.add(to);
        }
        for (final f in files) {
          if (!await FileOps._exists(f)) continue;
          final dst = await FileOps._freeName(to, p.basename(f));
          await _movePath(f, dst);
          moves.add((f, dst));
        }
      }
    } finally {
      if (moves.isNotEmpty || made.isNotEmpty) {
        _push(_OrganizeStep(moves, made));
        _changed([for (final (a, b) in moves) ...[a, b], ...made]);
      }
    }
    return moves.length;
  }

  /// Runs a change that knows how to undo itself (properties, permissions, metadata).
  /// With [redo] it can be done again too.
  void didChange(String label, List<String> paths, Future<void> Function() undo, {Future<void> Function()? redo}) {
    _push(_ChangeStep(label, undo, redo));
    _changed(paths);
  }
}

class _OrganizeStep extends UndoStep {
  final List<(String from, String to)> moves;
  final List<String> made;
  _OrganizeStep(this.moves, this.made);
  @override
  String get label => 'Organizing ${moves.length} file${moves.length == 1 ? '' : 's'}';
  @override
  Future<void> undo(FileOps ops) async {
    for (final (from, to) in moves.reversed) {
      if (await FileOps._exists(to)) await ops._movePath(to, await FileOps._exists(from) ? await FileOps._freeName(p.dirname(from), p.basename(from)) : from);
    }
    for (final d in made) {
      try {
        await Directory(d).delete(); // only when it's empty again
      } on FileSystemException {
        // Something else was put in it since.
      }
    }
  }

  @override
  Future<void> redo(FileOps ops) async {
    for (final d in made) {
      await ops._makeDir(d);
    }
    for (final (from, to) in moves) {
      if (await FileOps._exists(from) && !await FileOps._exists(to)) await ops._movePath(from, to);
    }
  }
}

class _ChangeStep extends UndoStep {
  @override
  final String label;
  final Future<void> Function() _undo;
  final Future<void> Function()? _redo;
  _ChangeStep(this.label, this._undo, this._redo);
  @override
  bool get canRedo => _redo != null;
  @override
  Future<void> undo(FileOps ops) => _undo();
  @override
  Future<void> redo(FileOps ops) async => _redo?.call();
}

Object _tell(Object e) => e is ArchiveError
    ? e
    : e is FileSystemException
    ? '${e.message}${e.osError != null ? ' (${e.osError!.message})' : ''}'
    : '$e'.replaceFirst('FormatException: ', '');

Future<void> _unpackMain((SendPort, (String, String, Set<String>?, String?, String, ArcTools)) a) async {
  final (port, (archive, dest, only, password, tmp, tools)) = a;
  try {
    await extractArchive(archive, dest, only: only, password: password, tmp: tmp, tools: tools, progress: (b, n) => port.send((b, n)), onPid: port.send);
    port.send('done');
  } catch (e) {
    port.send(_tell(e));
  }
}

Future<void> _packMain((SendPort, (List<String>, String, String, int, String?, String?)) a) async {
  final (port, (paths, out, format, level, password, z)) = a;
  try {
    await writeArchive(paths, out, format, level: level, password: password, sevenZip: z, progress: (b, n) => port.send((b, n)), onPid: port.send);
    port.send('done');
  } catch (e) {
    port.send(_tell(e));
  }
}
