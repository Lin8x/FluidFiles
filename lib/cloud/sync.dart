part of 'service.dart';

/// What's known about one file or folder of an account: how it was in the cloud, and how the
/// copy here was, when the two were last the same.
class CloudEntry {
  final bool dir;
  int size, mod; // in the cloud; mod in milliseconds
  String tag;
  bool enc, webOnly;

  /// There's a copy here, which was [lsize] and [lmod] when it last matched.
  bool local;
  int lsize, lmod;

  /// Always keep on this device.
  bool pin;
  CloudEntry({this.dir = false, this.size = 0, this.mod = 0, this.tag = '', this.enc = false, this.webOnly = false, this.local = false, this.lsize = 0, this.lmod = 0, this.pin = false});

  factory CloudEntry.of(RemoteItem i, {bool enc = false}) => CloudEntry(dir: i.isDir, size: i.size, mod: i.modified.millisecondsSinceEpoch, tag: i.tag, enc: enc, webOnly: i.webOnly);

  List<Object> toJson() => [dir ? 1 : 0, size, mod, tag, (enc ? 1 : 0) | (webOnly ? 2 : 0) | (local ? 4 : 0) | (pin ? 8 : 0), lsize, lmod];
  static CloudEntry fromJson(List j) {
    final f = j[4] as int;
    return CloudEntry(dir: j[0] == 1, size: j[1], mod: j[2], tag: j[3], enc: f & 1 != 0, webOnly: f & 2 != 0, local: f & 4 != 0, pin: f & 8 != 0, lsize: j[5], lmod: j[6]);
  }
}

/// How a file in a cloud folder stands, for its badge and the Details pane.
enum CloudState {
  online('Online-only'),
  local('On this device'),
  pinned('Always on this device'),
  busy('Syncing'),
  waiting('Waiting to upload');

  final String label;
  const CloudState(this.label);
}

typedef _Found = ({String rel, bool dir, int size, int mod});

/// Everything below [root], links left out.
Future<List<_Found>> _walkHere(String root) => Isolate.run(() {
  final out = <_Found>[];
  void go(Directory d, String rel) {
    for (final e in d.listSync(followLinks: false)) {
      final at = joinRel(rel, p.basename(e.path));
      if (e is Directory) {
        out.add((rel: at, dir: true, size: 0, mod: 0));
        go(e, at);
      } else if (e is File) {
        final st = e.statSync();
        if (st.type == FileSystemEntityType.file) out.add((rel: at, dir: false, size: st.size, mod: st.modified.millisecondsSinceEpoch));
      }
    }
  }

  go(Directory(root), '');
  return out;
});

/// Keeps one account and its folder here in step.
class AccountSync {
  final CloudService service;
  final CloudAccount account;
  final Map<String, CloudEntry> index = {};
  AccountSync(this.service, this.account);

  /// Why it isn't working, or null.
  CloudError? problem;

  /// Files that disappeared here all at once: too many to delete in the cloud unasked.
  List<String> held = const [];
  final _heldOk = <String>{};

  bool scanning = false, closed = false;
  CloudProvider? _provider;
  Future<CloudProvider>? _connecting;
  final Set<String> _listed = {};

  File get _file => File(p.join(service.dir, '${account.id}.json'));
  String abs(String rel) => rel.isEmpty ? account.root : p.joinAll([account.root, ...rel.split('/')]);

  /// The place of [path] in this account, or null when it's elsewhere.
  String? relOf(String path) => p.equals(path, account.root)
      ? ''
      : p.isWithin(account.root, path)
      ? p.split(p.relative(path, from: account.root)).join('/')
      : null;

  String remotePath(String rel, CloudEntry e) => e.enc ? '$rel$cryptEnding' : rel;

  Future<void> load() async {
    try {
      final j = jsonDecode(await _file.readAsString()) as Map;
      (j['files'] as Map).forEach((k, v) => index['$k'] = CloudEntry.fromJson(v as List));
    } catch (_) {}
  }

  Timer? _saveSoon;
  void _touch() {
    _saveSoon ??= Timer(const Duration(seconds: 1), () => unawaited(save().catchError((_) {})));
  }

  Future<void> _saving = Future.value();
  Future<void> save() {
    _saveSoon?.cancel();
    _saveSoon = null;
    return _saving = _saving.catchError((_) {}).then((_) async {
      if (closed) return;
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(jsonEncode({'files': {for (final e in index.entries) e.key: e.value.toJson()}}), flush: true);
      await tmp.rename(_file.path);
    });
  }

  Future<CloudProvider> provider() {
    final had = _provider;
    if (had != null) return Future.value(had);
    return _connecting ??= service.connector(account).then((c) => _provider = c).whenComplete(() => _connecting = null);
  }

  void disconnect() {
    _provider?.close();
    _provider = null;
  }

  // One change to the whole at a time: scans, listings, renames and deletions.
  Future<void> _last = Future.value();
  Future<T> _alone<T>(Future<T> Function() f) {
    final r = _last.catchError((_) {}).then((_) => f());
    _last = r.then((_) {}, onError: (_) {});
    return r;
  }

  void _trouble(Object e) {
    problem = e is CloudError
        ? e
        : e is FileSystemException
        ? CloudError(e.osError?.errorCode == 28 ? 'This drive is full.' : 'Its folder here can’t be used. ${e.osError?.message ?? e.message}')
        : CloudError('$e');
    service.changed();
  }

  /// The folder here is the one that was made for this account. When a drive is unplugged
  /// or the folder was deleted, nothing may be taken for "the person deleted it all".
  Future<bool> _rootOk() async {
    if (await File(p.join(account.root, CloudAccount.marker)).exists()) return true;
    problem = CloudError('Its folder isn’t there: ${account.root}. Nothing is synced until it’s back.');
    service.changed();
    return false;
  }

  Future<void> makeRoot() async {
    await Directory(account.root).create(recursive: true);
    await File(p.join(account.root, CloudAccount.marker)).writeAsString('FluidFiles keeps this folder in step with ${account.kind.label}. Don’t delete this file.\n');
  }

  Future<void> about() async {
    final a = await (await provider()).about();
    account
      ..used = a.used
      ..total = a.total;
    if (a.who != null) account.email = a.who!;
  }

  // ------------------------------------------------------------ from the cloud

  /// Asks what's in one folder of the cloud now, and takes over what changed there.
  Future<void> refresh(String dir) => _alone(() async {
    if (closed || !await _rootOk()) return;
    try {
      await _refresh(dir);
      problem = null;
    } on CloudCanceled {
      return;
    } catch (e) {
      _trouble(e);
      if (e is CloudError && e.signIn) disconnect();
      rethrow;
    } finally {
      service.changed();
    }
  });

  Future<List<String>> _refresh(String dir) async {
    final l = await (await provider()).list(dir);
    final dirs = <String>[], seen = <String>{}, lower = <String>{};
    for (final it in l) {
      final enc = !it.isDir && it.path.endsWith(cryptEnding), rel = enc ? it.path.substring(0, it.path.length - cryptEnding.length) : it.path;
      if (account.ignores(rel, dir: it.isDir)) continue;
      // Windows can't have every name the cloud can.
      if (FileOps.checkName(rel.substring(rel.lastIndexOf('/') + 1)) != null) continue;
      // Elsewhere "A.txt" and "a.txt" are one file; the first one shows.
      if (!Platform.isLinux && !lower.add(rel.toLowerCase())) continue;
      if (!seen.add(rel)) continue;
      final e = index[rel];
      if (it.isDir) {
        dirs.add(rel);
        if (e != null && !e.dir) await _dropLocal(rel, e);
        index[rel] = e != null && e.dir ? e : CloudEntry(dir: true);
        if (account.mode != KeepMode.upload) await Directory(abs(rel)).create(recursive: true);
        continue;
      }
      final here = await File(abs(rel)).stat();
      final there = here.type != FileSystemEntityType.notFound;
      if (e == null || e.dir) {
        // A file of the same name that never went up waits for the upload to compare them.
        if (!there) index[rel] = CloudEntry.of(it, enc: enc);
      } else if (e.tag != it.tag || e.enc != enc) {
        if (!e.local) {
          index[rel] = CloudEntry.of(it, enc: enc)..pin = e.pin;
        } else if (account.mode != KeepMode.upload) {
          final same = there && here.size == e.lsize && here.modified.millisecondsSinceEpoch == e.lmod;
          service._queue(this, rel, up: !same);
        }
      }
      final now = index[rel];
      if (now != null && !now.local && !now.webOnly && !there && (now.pin || account.mode == KeepMode.mirror)) service._queue(this, rel, up: false);
    }
    if (account.mode != KeepMode.upload) {
      final gone = [for (final k in index.keys) if (parentRel(k) == dir && !seen.contains(k) && !account.ignores(k, dir: index[k]!.dir)) k];
      for (final k in gone) {
        await _goneThere(k);
      }
    }
    _listed.add(dir);
    _touch();
    return dirs;
  }

  /// Something was deleted in the cloud: the copy here goes to the Trash, unless it was
  /// changed since, which keeps it (and uploads it again).
  Future<void> _goneThere(String rel) async {
    final under = [for (final k in index.keys) if (k == rel || k.startsWith('$rel/')) k]..sort((a, b) => b.length.compareTo(a.length));
    for (final k in under) {
      final e = index.remove(k)!;
      if (e.dir) {
        try {
          await Directory(abs(k)).delete(); // only when empty
        } catch (_) {}
      } else {
        await _dropLocal(k, e);
      }
    }
  }

  Future<void> _dropLocal(String rel, CloudEntry e) async {
    final f = File(abs(rel)), st = await f.stat();
    if (!e.local || st.type == FileSystemEntityType.notFound) return;
    if (st.size == e.lsize && st.modified.millisecondsSinceEpoch == e.lmod) await service.toTrash(f.path);
  }

  /// Asks about every folder: for keeping a full copy, and "Check all files".
  Future<void> refreshAll() async {
    final wait = [''];
    while (wait.isNotEmpty && !closed) {
      final dir = wait.removeLast();
      await _alone(() async {
        if (!await _rootOk()) throw problem!;
        try {
          wait.addAll(await _refresh(dir));
          problem = null;
        } catch (e) {
          _trouble(e);
          if (e is CloudError && e.signIn) disconnect();
          rethrow;
        }
      });
    }
    service.changed();
  }

  // ------------------------------------------------------------ from here

  /// Looks at the files here for what's new, changed or deleted since the last time.
  Future<void> scan() => _alone(() async {
    if (closed || !await _rootOk()) return;
    scanning = true;
    try {
      final all = await _walkHere(account.root);
      final now = DateTime.now().millisecondsSinceEpoch;
      final seen = <String>{};
      for (final f in all) {
        if (account.ignores(f.rel, dir: f.dir)) continue;
        seen.add(f.rel);
        final e = index[f.rel];
        if (f.dir) {
          if (e == null) {
            await (await provider()).mkdir(f.rel);
            index[f.rel] = CloudEntry(dir: true);
            _touch();
          }
        } else if (e == null || !e.local || f.size != e.lsize || f.mod != e.lmod) {
          // Just written, so maybe not finished: the next look takes it.
          final off = service._off['${account.id}/${f.rel}'] == f.mod;
          if (!off && !service._busy(this, f.rel) && (now - f.mod > 2000 || f.mod > now)) service._queue(this, f.rel, up: true);
        }
      }
      await _missing(seen);
      if (problem?.later ?? false) problem = null;
    } catch (e) {
      _trouble(e);
      if (e is CloudError && e.signIn) disconnect();
    } finally {
      scanning = false;
      service.changed();
    }
  });

  /// What was here and isn't any more was deleted by the person, so it's deleted there too.
  Future<void> _missing(Set<String> seen) async {
    final gone = <String>[];
    var had = 0;
    for (final MapEntry(key: k, value: e) in index.entries) {
      if (e.dir || !e.local || account.ignores(k)) continue;
      had++;
      if (!seen.contains(k) && !service._busy(this, k) && !await File(abs(k)).exists()) gone.add(k);
    }
    // Never on a hunch: "upload only" keeps everything, and most of it at once is asked about.
    if (account.mode == KeepMode.upload) {
      for (final k in gone) {
        index[k]!.local = false;
      }
      if (gone.isNotEmpty) _touch();
      return;
    }
    final fresh = gone.where((k) => !_heldOk.contains(k)).toList();
    if (fresh.length > 20 && fresh.length > had / 2) {
      held = fresh;
      return;
    }
    held = const [];
    if (gone.isNotEmpty) {
      final prov = await provider();
      for (final k in gone) {
        final e = index[k]!;
        final st = await prov.stat(remotePath(k, e));
        // Changed there since: that version is wanted, and shows as online-only.
        if (st != null && st.tag != e.tag) {
          index[k] = CloudEntry.of(st, enc: e.enc);
          continue;
        }
        if (st != null) await _removeThere(prov, remotePath(k, e), dir: false);
        index.remove(k);
        _heldOk.remove(k);
        _touch();
      }
    }
    // Folders deleted here go there too once nothing is left in them.
    final dirs = [for (final e in index.entries) if (e.value.dir && !seen.contains(e.key) && !account.ignores(e.key, dir: true)) e.key]..sort((a, b) => b.length.compareTo(a.length));
    for (final k in dirs) {
      if (await Directory(abs(k)).exists()) continue;
      final prov = await provider();
      if (index.keys.any((x) => x.startsWith('$k/')) || (await prov.stat(k) != null && (await prov.list(k)).isNotEmpty)) {
        await Directory(abs(k)).create(recursive: true);
        continue;
      }
      await prov.delete(k, dir: true);
      index.remove(k);
      _touch();
    }
  }

  /// The answer to [held]: delete them in the cloud too, or bring them back.
  Future<void> answerHeld({required bool delete}) async {
    if (delete) {
      _heldOk.addAll(held);
    } else {
      for (final k in held) {
        final e = index[k];
        if (e != null) {
          e.local = false;
          if (account.mode == KeepMode.mirror || e.pin) service._queue(this, k, up: false);
        }
      }
      _touch();
    }
    held = const [];
    service.changed();
    if (delete) await scan();
  }

  static String _stamp(DateTime t) => t.toIso8601String().replaceAll(RegExp('[-:]'), '').substring(0, 15);

  /// Deletes in the cloud, or puts it with the old versions when those are kept.
  Future<void> _removeThere(CloudProvider prov, String path, {required bool dir}) async {
    if (account.versions == 'service') return prov.delete(path, dir: dir);
    await prov.move(path, '${CloudAccount.versionsDir}/$path~${_stamp(DateTime.now())}', dir: dir);
  }

  /// Removes versions older than 30 days.
  Future<void> cleanVersions() async {
    if (account.versions != '30') return;
    final prov = await provider(), old = DateTime.now().subtract(const Duration(days: 30));
    if (await prov.stat(CloudAccount.versionsDir) == null) return;
    final wait = [CloudAccount.versionsDir];
    while (wait.isNotEmpty) {
      for (final i in await prov.list(wait.removeLast())) {
        final m = RegExp(r'~(\d{8})T(\d{6})$').firstMatch(i.path);
        final at = m == null ? null : DateTime.tryParse('${m[1]}T${m[2]}');
        if (at != null && at.isBefore(old)) {
          await prov.delete(i.path, dir: i.isDir);
        } else if (i.isDir && at == null) {
          wait.add(i.path);
        }
      }
    }
  }

  // ------------------------------------------------------------ commands

  /// Whether the cloud was asked what's in this folder.
  bool knows(String rel) => _listed.contains(rel) || index.keys.any((k) => parentRel(k) == rel);

  CloudState? stateOf(String rel) {
    final e = index[rel];
    if (rel.isEmpty || account.ignores(rel, dir: e?.dir ?? false)) return null;
    if (service._busy(this, rel)) return CloudState.busy;
    if (e == null) return CloudState.waiting;
    if (e.dir) return null;
    return !e.local ? CloudState.online : e.pin || account.mode == KeepMode.mirror ? CloudState.pinned : CloudState.local;
  }

  /// Files below [rel] (or [rel] itself) that are only in the cloud.
  List<String> onlineUnder(String rel) => [for (final e in index.entries) if (!e.value.dir && !e.value.local && !e.value.webOnly && (e.key == rel || rel.isEmpty || e.key.startsWith('$rel/'))) e.key];

  /// Makes a file online-only: only when the cloud surely has this very version.
  Future<bool> free(String rel) => _alone(() async {
    final e = index[rel];
    if (e == null || e.dir || !e.local || service._busy(this, rel)) return false;
    final f = File(abs(rel)), st = await f.stat();
    if (st.type == FileSystemEntityType.notFound || st.size != e.lsize || st.modified.millisecondsSinceEpoch != e.lmod) return false;
    final there = await (await provider()).stat(remotePath(rel, e));
    if (there == null || there.tag != e.tag || there.size != e.size) return false;
    e
      ..local = false
      ..pin = false;
    // Written down first: a missing file the index calls local would be deleted there.
    await save();
    try {
      await f.delete();
    } catch (_) {
      e.local = true;
      _touch();
      return false;
    }
    return true;
  });

  void pin(String rel) {
    for (final MapEntry(key: k, value: e) in index.entries.toList()) {
      if (e.dir || e.webOnly || !(k == rel || k.startsWith('$rel/'))) continue;
      e.pin = true;
      if (!e.local) service._queue(this, k, up: false);
    }
    _touch();
  }

  /// Renames in the cloud and in the index. The copy here was renamed already, if there is one.
  Future<void> renamed(String from, String to) => _alone(() async {
    final e = index[from];
    if (e == null) return;
    await (await provider()).move(remotePath(from, e), remotePath(to, e), dir: e.dir);
    for (final k in [for (final k in index.keys) if (k == from || k.startsWith('$from/')) k]) {
      index['$to${k.substring(from.length)}'] = index.remove(k)!;
    }
    // Some services say it's another version now.
    if (!e.dir) {
      final now = await (await provider()).stat(remotePath(to, e));
      if (now != null) e.tag = now.tag;
    }
    await save();
  });

  /// Deletes in the cloud what isn't here (or a folder that holds such things).
  Future<void> deleteThere(String rel) => _alone(() async {
    final e = index[rel];
    if (e == null) return;
    await _removeThere(await provider(), remotePath(rel, e), dir: e.dir);
    index.removeWhere((k, _) => k == rel || k.startsWith('$rel/'));
    await save();
  });

  /// After "Folders to sync" changed: takes away what's no longer wanted here.
  Future<void> dropSkipped() => _alone(() async {
    for (final top in account.skipFolders) {
      final under = [for (final k in index.keys) if (k == top || k.startsWith('$top/')) k]..sort((a, b) => b.length.compareTo(a.length));
      for (final k in under) {
        final e = index.remove(k)!, at = abs(k);
        try {
          if (e.dir) {
            await Directory(at).delete();
          } else if (e.local) {
            final st = await File(at).stat();
            if (st.size == e.lsize && st.modified.millisecondsSinceEpoch == e.lmod) await service.toTrash(at);
          }
        } catch (_) {}
      }
    }
    await save();
  });
}
