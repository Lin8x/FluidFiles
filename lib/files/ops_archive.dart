part of 'ops.dart';

/// The format an archive can be written in again, or null.
String? changeFormat(String path) => switch (arcExt(path)) {
  'zip' => 'zip',
  'tar' => 'tar',
  'tar.gz' || 'tgz' => 'tar.gz',
  '7z' => '7z',
  _ => null,
};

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
      await _clear(stage);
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
      await _clear(stage);
    }
  }

  /// Unpacks one file to a temporary place, to open it. Null when canceled.
  Future<String?> extractTemp(String archive, String inner, {String? password, int bytes = 0}) async {
    final box = await ArcTemp.dir.createTemp('open-');
    if (!await _unpack(archive, box, only: {inner}, password: password, bytes: bytes)) return null;
    return p.join(box.path, p.posix.basename(inner));
  }

  /// Takes away what a job no longer needs. Windows keeps a file while the work that was just
  /// canceled lets go of it, so it's tried for a moment.
  Future<void> _clear(FileSystemEntity x) async {
    for (var n = 0; ; n++) {
      try {
        if (await x.exists()) await x.delete(recursive: true);
        return;
      } on FileSystemException {
        if (n == 20) return;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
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
    final (bytes, _) = await sizeMany(paths);
    try {
      if (!await _job('Compressing to “${p.basename(out)}”', bytes, _packMain, (paths, part, format, level, password, tools.sevenZip))) return null;
      // 7-Zip adds its own extension to a name it doesn't know.
      final made = File(part).existsSync() ? part : '$part.$format';
      await _movePath(made, out);
      _push(_CreateStep(out));
      _changed([out]);
      return out;
    } finally {
      for (final x in [part, '$part.$format']) {
        await _clear(File(x));
      }
    }
  }

  /// Changes [archive]: puts [add] in its folder [inner] and takes [remove] out. It's written
  /// again beside the old one, which then goes to the Trash. False when it was canceled.
  Future<bool> changeArchive(String archive, {List<String> add = const [], String inner = '', Set<String> remove = const {}, String? password}) async {
    final name = p.basename(archive), dir = p.dirname(archive), format = changeFormat(archive);
    final tools = await ArcTools.find();
    if (format == null || format == '7z' && tools.sevenZip == null) throw FileOpError('FluidFiles can’t write this kind of archive. Extract it, and compress it again.');
    final was = await listArchive(archive, password: password);
    if (format != 'zip' && was.entries.any((e) => e.encrypted)) throw FileOpError('This archive has a password, which FluidFiles can’t keep for this kind.');
    final locked = was.entries.any((e) => e.encrypted);
    add = await HiddenFolders.readableAll(add);
    final stage = await _stage(dir);
    try {
      final box = await Directory(p.join(stage.path, 'box')).create();
      if (!await _unpack(archive, box, password: password, bytes: was.bytesOf(null))) return false;
      // What can't be written again isn't lost without a word.
      for (final x in box.listSync(recursive: true, followLinks: false)) {
        if (x is Link) throw FileOpError('There are links in this archive, which would get lost. Extract it, and change it there.');
      }
      final want = was.entries.where((e) => !e.isDir).map((e) => e.path).toSet();
      if (want.any((x) => !File(p.joinAll([box.path, ...x.split('/')])).existsSync())) throw FileOpError('Not everything in this archive could be read, so it stays as it is.');
      for (final x in remove) {
        final at = p.joinAll([box.path, ...x.split('/')]);
        if (await FileOps._exists(at)) await _deletePath(at, await FileSystemEntity.isDirectory(at));
      }
      final into = await Directory(p.joinAll([box.path, if (inner.isNotEmpty) ...inner.split('/')])).create(recursive: true);
      if (add.isNotEmpty) {
        final items = <CopyItem>[];
        for (final x in (await statAll(add)).nonNulls) {
          if (x.isLink) throw FileOpError('“${x.name}” is a link, which can’t go in an archive.');
          final to = p.join(into.path, x.name);
          if (await FileOps._exists(to)) await _deletePath(to, await FileSystemEntity.isDirectory(to));
          items.add((src: x.path, dst: to, isDir: x.isDir, isLink: false));
        }
        final ctl = CopyControl(copyWorkers(add.first, dir) + 1);
        final r = await copyTree(items, ctl, ready: (_) async => true, trouble: (_, _) async => 'stop');
        if (r.error != null) throw FileOpError(r.error!);
        ctl.free();
      }
      final kids = [for (final x in box.listSync(followLinks: false)) x.path];
      if (kids.isEmpty) throw FileOpError('That would leave the archive empty. Delete the archive instead.');
      final part = p.join(stage.path, 'new.$format');
      final (bytes, _) = await sizeMany(kids);
      if (!await _job('Writing “$name”', bytes, _packMain, (kids, part, format, 6, locked ? password : null, tools.sevenZip))) return false;
      // Read back before the old one goes.
      final files = box.listSync(recursive: true, followLinks: false).whereType<File>().length;
      if ((await listArchive(part, password: password)).entries.where((e) => !e.isDir).length != files) throw FileOpError('The new archive isn’t complete, so the old one stays.');
      await asOne('Changing “$name”', () async {
        await moveToTrash([archive]);
        await _movePath(part, archive);
        _push(_CreateStep(archive));
      });
      _changed([archive]);
      return true;
    } finally {
      await _clear(stage);
    }
  }

  /// Runs [main] on its own isolate as a job. False when it was canceled.
  Future<bool> _job<A>(String title, int bytes, Future<void> Function((SendPort, A)) main, A args, {void Function(Object x)? onNote}) async {
    final j = FileJob(title, move: false)..total = bytes;
    jobs.add(j);
    _ping();
    final rx = ReceivePort(), over = ReceivePort();
    final stop = Stop();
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
        case ('note', final Object x):
          onNote?.call(x);
        case final int pid:
          child = pid;
          if (j.canceled) signal(ProcessSignal.sigterm);
        case 'done':
          finish(null);
        case final ArchiveError e:
          finish(e);
        case final String e:
          finish(FileOpError(e));
      }
    });
    over.listen((_) {
      over.close();
      stop.free();
      finish(FileOpError('It stopped unexpectedly.'));
    });
    Isolate? iso;
    Capability? hold;
    Timer? slow;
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
          stop.now();
          signal(ProcessSignal.sigkill);
          if (hold != null) iso?.resume(hold!);
          hold = null;
          // It stops by itself, unless it's deep in one thing.
          slow = Timer(const Duration(seconds: 15), () => iso?.kill(priority: Isolate.immediate));
      }
    };
    try {
      iso = await Isolate.spawn(_watched<A>, (stop.address, main, (rx.sendPort, args)), onExit: over.sendPort);
      final e = await end.future;
      if (j.canceled) return false;
      if (e != null) throw e;
      return true;
    } finally {
      slow?.cancel();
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

Future<void> _watched<A>((int, Future<void> Function((SendPort, A)), (SendPort, A)) a) {
  Stop.listen(a.$1);
  return a.$2(a.$3);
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
