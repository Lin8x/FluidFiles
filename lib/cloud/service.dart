import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/backup.dart';
import '../files/ops.dart' show FileOps;
import '../files/places.dart' show homePath;
import 'account.dart';
import 'crypt.dart';
import 'power.dart';
import 'provider.dart';
import 'secrets.dart';

export 'account.dart';
export 'provider.dart' show CloudCanceled, CloudError;

part 'cloud_backup.dart';
part 'sync.dart';

enum JobState { running, waiting, paused, failed, asking, done }

/// One file on its way up or down.
class CloudJob {
  final int id;
  final String account, rel;
  final bool up;
  JobState state = JobState.waiting;
  int size = 0, bytes = 0, tries = 0;
  String? why;
  DateTime? when, _notBefore;
  Wire? _wire;

  /// The person's answer when both sides changed.
  ConflictRule? _rule;
  final _done = Completer<void>();
  CloudJob(this.id, this.account, this.rel, {required this.up});

  String get name => rel.substring(rel.lastIndexOf('/') + 1);
  double get fraction => size <= 0 ? 0 : (bytes / size).clamp(0, 1);
  bool get live => state == JobState.running || state == JobState.waiting || state == JobState.paused;
}

/// Settings for every account, kept in the app's own settings under "cloud".
class CloudSettings {
  final Map<String, dynamic> _m;
  CloudSettings(this._m);
  int get parallel => _m['parallel'] ?? 3;
  set parallel(int v) => _m['parallel'] = v;
  int get limit => _m['limit'] ?? 0; // bytes per second
  set limit(int v) => _m['limit'] = v;
  bool get battery => _m['battery'] ?? false;
  set battery(bool v) => _m['battery'] = v;
  bool get freeOld => _m['freeOld'] ?? false;
  set freeOld(bool v) => _m['freeOld'] = v;
  bool get paused => _m['paused'] ?? false;
  set paused(bool v) => _m['paused'] = v;
}

/// Every cloud account, and one queue for all that goes up and down. Backups to a cloud
/// account go through the same limits.
class CloudService extends ChangeNotifier {
  late String dir;
  late CloudSettings settings;
  late Map<String, dynamic> _store;
  late Future<void> Function() _save;
  Secrets secrets;
  final accounts = <CloudAccount>[];
  final _syncs = <String, AccountSync>{};
  final jobs = <CloudJob>[];

  /// Makes the connection of an account; tests bring their own.
  late Future<CloudProvider> Function(CloudAccount a) connector = (a) => a.connect(secrets, dir);

  /// Puts a file in the Trash.
  Future<void> Function(String path) toTrash = (x) => File(x).delete();
  String deviceName = 'this computer';
  bool started = false;

  /// Why uploads wait: on battery, a metered network, another copy of the app.
  String? waitingFor;
  int _nextId = 1;
  Timer? _tick;
  bool _battery = false, _metered = false;

  CloudService({Secrets? secrets}) : secrets = secrets ?? Secrets();

  AccountSync? syncOf(String id) => _syncs[id];
  CloudAccount? account(String id) => accounts.where((a) => a.id == id).firstOrNull;

  bool _gone = false;
  Timer? _soon;
  void changed() {
    if (_gone) return;
    _soon ??= Timer(const Duration(milliseconds: 80), () {
      _soon = null;
      if (!_gone) notifyListeners();
    });
  }

  /// This copy of the app does the syncing.
  bool get mine => _lock != null;

  RandomAccessFile? _lock;

  /// [store] is the "cloud" part of the app's settings; [save] writes it down.
  Future<void> start({required String stateDir, required Map<String, dynamic> store, required Future<void> Function() save, bool run = true}) async {
    dir = p.join(stateDir, 'cloud');
    _store = store;
    _save = save;
    settings = CloudSettings(store);
    accounts
      ..clear()
      ..addAll([for (final j in store['accounts'] as List? ?? const []) ?CloudAccount.fromJson(j as Map)]);
    started = true;
    if (!run) return;
    await Directory(dir).create(recursive: true);
    if (!Platform.isWindows) await Process.run('chmod', ['700', dir]);
    await _begin();
  }

  Future<void> _begin() async {
    // Two copies of the app must never sync the same folder.
    try {
      final f = await File(p.join(dir, 'lock')).open(mode: FileMode.write);
      await f.lock(FileLock.exclusive);
      _lock = f;
    } catch (_) {
      waitingFor = 'FluidFiles is open twice. The other window syncs.';
      _tick = Timer(const Duration(seconds: 30), () => unawaited(_begin()));
      return;
    }
    waitingFor = null;
    try {
      await Directory(p.join(dir, 'parts')).delete(recursive: true);
    } catch (_) {}
    for (final a in accounts) {
      final s = _syncs[a.id] = AccountSync(this, a);
      await s.load();
    }
    _loop();
    changed();
  }

  int _round = 0;
  final _watch = <String, StreamSubscription<FileSystemEvent>>{};
  final _dirty = <String>{};

  void _loop() {
    unawaited(_beat());
    _tick = Timer.periodic(const Duration(seconds: 5), (_) => unawaited(_beat()));
  }

  bool _beating = false;

  /// Every 5 seconds: looks for changes here every 20, in the cloud every 5 minutes.
  Future<void> _beat() async {
    if (_beating || _gone) return;
    _beating = true;
    try {
      final n = _round++;
      if (n % 6 == 0 && accounts.isNotEmpty) await _conditions();
      final asked = File(p.join(dir, 'sync-now'));
      final now = accounts.isNotEmpty && asked.existsSync();
      if (now) asked.deleteSync();
      await Future.wait([
        for (final s in _syncs.values.toList())
          if (!s.account.paused && !settings.paused) _look(s, here: now || n % 4 == 0 || _dirty.remove(s.account.id), there: now || n % 60 == 0, all: now || n % 180 == 0),
      ]);
    } catch (e) {
      debugPrint('FluidFiles cloud: $e');
    } finally {
      _beating = false;
      _pump();
    }
  }

  Future<void> _look(AccountSync s, {required bool here, required bool there, required bool all}) async {
    if (s.problem?.signIn ?? false) return;
    _watchRoot(s);
    if (here) await s.scan();
    if (!there) return;
    try {
      await s.about();
      if (all && s.account.mode == KeepMode.mirror) {
        await s.refreshAll();
      } else {
        for (final d in {'', ...s._listed}) {
          // A folder may be gone since; its parent says so.
          if (d.isEmpty || s.index.containsKey(d)) await s.refresh(d);
        }
      }
      if (all) {
        await s.cleanVersions();
        if (settings.freeOld) await _freeOld(s);
      }
    } on CloudError catch (e) {
      s.problem = e;
      if (e.signIn) s.disconnect();
      changed();
    } catch (_) {}
  }

  /// Windows and macOS tell when something in the folder changes; elsewhere we look.
  void _watchRoot(AccountSync s) {
    if (Platform.isLinux || Platform.isAndroid || _watch.containsKey(s.account.id)) return;
    try {
      _watch[s.account.id] = Directory(s.account.root).watch(recursive: true).listen((_) => _dirty.add(s.account.id), onError: (_) => _watch.remove(s.account.id));
    } catch (_) {}
  }

  Future<void> _conditions() async {
    if (settings.battery) _battery = await onBattery();
    if (knowsMetered) _metered = await onMetered();
  }

  /// The app changed something in one of these folders: look soon.
  void touched(Iterable<String> paths) {
    var any = false;
    for (final s in _syncs.values) {
      if (paths.any((x) => s.relOf(x) != null)) any = _dirty.add(s.account.id) || any;
    }
    if (any) Timer(const Duration(milliseconds: 2500), () => unawaited(_beat()));
  }

  /// Files not opened for 30 days become online-only.
  Future<void> _freeOld(AccountSync s) async {
    if (s.account.mode != KeepMode.opened) return;
    final old = DateTime.now().subtract(const Duration(days: 30));
    for (final MapEntry(key: k, value: e) in s.index.entries.toList()) {
      if (e.dir || !e.local || e.pin) continue;
      final st = await File(s.abs(k)).stat();
      if (st.accessed.isBefore(old) && st.changed.isBefore(old)) await s.free(k);
    }
  }

  Future<void> save() async {
    _store['accounts'] = [for (final a in accounts) a.toJson()];
    changed();
    await _save();
    _pump();
  }

  // ------------------------------------------------------------ accounts

  /// Adds an account after checking that it works. [secret] goes to the keychain; the answer
  /// says whether it could be kept there.
  Future<bool> add(CloudAccount a, String secret) async {
    final kept = await secrets.save(a.id, secret);
    final CloudAbout who;
    CloudProvider? prov;
    try {
      prov = await connector(a);
      who = await prov.about();
    } catch (_) {
      prov?.close();
      await secrets.forget(a.id);
      rethrow;
    }
    a
      ..email = who.who ?? a.email
      ..used = who.used
      ..total = who.total;
    if (accounts.any((x) => x.kind == a.kind && x.email == a.email && mapEquals({...x.at}, {...a.at}))) {
      prov.close();
      await secrets.forget(a.id);
      throw const CloudError('That account is here already.');
    }
    if (a.root.isEmpty) a.root = _freeRoot(a);
    final s = AccountSync(this, a).._provider = prov;
    await s.makeRoot();
    accounts.add(a);
    _syncs[a.id] = s;
    await save();
    unawaited(s.refresh('').then((_) {}, onError: (_) {}));
    return kept;
  }

  static String _freeRoot(CloudAccount a) {
    final base = p.join(homePath, 'FluidFiles Cloud');
    final name = '${a.kind.short} - ${a.email}'.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1f]'), '_').replaceAll(RegExp(r'[. ]+$'), '');
    var at = p.join(base, name);
    for (var n = 2; FileSystemEntity.typeSync(at) != FileSystemEntityType.notFound; n++) {
      at = p.join(base, '$name ($n)');
    }
    return at;
  }

  /// A new password or sign-in for an account that needs one.
  Future<void> signInAgain(CloudAccount a, String secret) async {
    await secrets.save(a.id, secret);
    final s = _syncs[a.id]!..disconnect();
    final who = await (await s.provider()).about();
    if (a.kind.signIn != null && a.email.isNotEmpty && who.who != null && who.who != a.email) {
      s.disconnect();
      await secrets.forget(a.id);
      throw CloudError('That’s ${who.who}. This account is ${a.email}.', signIn: true);
    }
    s.problem = null;
    changed();
    unawaited(_beat());
  }

  /// Forgets an account. Files stay in the cloud, and what's here stays here.
  Future<void> signOut(CloudAccount a) async {
    for (final j in jobs.where((j) => j.account == a.id).toList()) {
      cancel(j);
    }
    final s = _syncs.remove(a.id);
    accounts.remove(a);
    jobs.removeWhere((j) => j.account == a.id);
    unawaited(_watch.remove(a.id)?.cancel() ?? Future.value());
    if (s != null) {
      s.closed = true;
      s._saveSoon?.cancel();
      s.disconnect();
      try {
        await s._file.delete();
      } catch (_) {}
      try {
        await File(p.join(a.root, CloudAccount.marker)).delete();
      } catch (_) {}
    }
    await secrets.forget(a.id);
    await secrets.forget('${a.id}-key');
    await save();
  }

  /// "Always on this computer" fetches everything; the others need nothing at once.
  Future<void> setMode(CloudAccount a, KeepMode m) async {
    a.mode = m;
    await save();
    if (m == KeepMode.mirror) unawaited(_syncs[a.id]?.refreshAll().then((_) {}, onError: (_) {}));
  }

  Future<void> setSkipped(CloudAccount a, Set<String> folders) async {
    final back = a.skipFolders.difference(folders).isNotEmpty;
    a.skipFolders = folders;
    await save();
    final s = _syncs[a.id];
    await s?.dropSkipped();
    if (back) await s?.refresh('');
  }

  /// Turns on encryption with a password; without one it's turned off. Files that are there
  /// already stay as they are until they change.
  Future<void> setEncryption(CloudAccount a, String? password) async {
    if (password == null) {
      a.encrypt = false;
    } else {
      a.salt = base64.encode(newSalt());
      _keys.remove(a.id);
      await secrets.save('${a.id}-key', password);
      a.encrypt = true;
    }
    await save();
  }

  final _keys = <String, Uint8List>{};
  Future<(String, Uint8List, Uint8List)> _key(CloudAccount a) async {
    final pw = await secrets.find('${a.id}-key');
    if (pw == null || pw.isEmpty) throw const CloudError('The encryption password isn’t in the keychain. Set it again in the account’s Advanced settings.');
    final salt = base64.decode(a.salt ??= base64.encode(newSalt()));
    return (pw, _keys[a.id] ??= await deriveKey(pw, salt), salt);
  }

  // ------------------------------------------------------------ files

  /// The account a path belongs to, and its place there.
  (AccountSync, String)? find(String path) {
    for (final s in _syncs.values) {
      if (s.relOf(path) case final rel?) return (s, rel);
    }
    return null;
  }

  CloudState? stateOf(String path) {
    if (_syncs.isEmpty) return null;
    final at = find(path);
    return at?.$1.stateOf(at.$2);
  }

  /// The files of a folder that are only in the cloud: name, size, date.
  List<(String name, int size, DateTime modified)> onlineIn(String dir) {
    final at = _syncs.isEmpty ? null : find(dir);
    if (at == null) return const [];
    final (s, rel) = at;
    return [
      for (final e in s.index.entries)
        if (!e.value.dir && !e.value.local && parentRel(e.key) == rel && !s.account.ignores(e.key)) (e.key.substring(e.key.lastIndexOf('/') + 1), e.value.size, DateTime.fromMillisecondsSinceEpoch(e.value.mod)),
    ];
  }

  /// Asks the cloud about a folder that was opened.
  Future<void> visit(String dir) async {
    final at = find(dir);
    if (at == null || at.$1.account.paused) return;
    try {
      await at.$1.refresh(at.$2);
    } catch (_) {}
  }

  /// Fetches what isn't here yet of [paths], folders whole. Throws when one can't be.
  Future<void> fetch(List<String> paths) async {
    final wait = <Future<void>>[];
    for (final x in paths) {
      final at = find(x);
      if (at == null) continue;
      final (s, rel) = at;
      final e = s.index[rel];
      if (e?.webOnly ?? false) throw const CloudError('That’s a web document. Open it in the browser.');
      if (e == null && rel.isNotEmpty) continue;
      if (e == null || e.dir) await _deep(s, rel);
      for (final k in s.onlineUnder(rel)) {
        wait.add(_queue(s, k, up: false, now: true)._done.future);
      }
    }
    await Future.wait(wait);
  }

  /// Makes sure every folder below [rel] was asked about.
  Future<void> _deep(AccountSync s, String rel) async {
    await s.refresh(rel);
    for (final k in [for (final e in s.index.entries) if (e.value.dir && parentRel(e.key) == rel) e.key]) {
      await _deep(s, k);
    }
  }

  // ------------------------------------------------------------ the queue

  bool _busy(AccountSync s, String rel) => jobs.any((j) => j.state == JobState.running && j.rel == rel && j.account == s.account.id);

  CloudJob _queue(AccountSync s, String rel, {required bool up, bool now = false}) {
    final had = jobs.where((j) => j.account == s.account.id && j.rel == rel && j.up == up && j.state != JobState.done).firstOrNull;
    if (had != null) {
      if (now) {
        had._notBefore = null;
        _first.add(had.id);
        if (had.state != JobState.running) had.state = JobState.waiting;
        _pump();
      } else if (had.state == JobState.failed && DateTime.now().difference(had.when ?? DateTime(0)) > const Duration(minutes: 10)) {
        // Whatever was in the way may be gone by now.
        retry(had);
      }
      return had;
    }
    final j = CloudJob(_nextId++, s.account.id, rel, up: up)..size = up ? _sizeHere(s, rel) : s.index[rel]?.size ?? 0;
    j._done.future.ignore();
    if (now) _first.add(j.id);
    jobs.add(j);
    final old = jobs.where((x) => x.state == JobState.done).toList();
    if (old.length > 200) jobs.remove(old.first);
    changed();
    _pump();
    return j;
  }

  static int _sizeHere(AccountSync s, String rel) {
    try {
      return File(s.abs(rel)).lengthSync();
    } catch (_) {
      return 0;
    }
  }

  /// Someone waits for these: they go before everything, paused or not.
  final _first = <int>{};

  late final _global = Throttle(() => settings.limit);
  final _limits = <String, (Throttle, Throttle)>{};
  (Throttle, Throttle) _limitsOf(CloudAccount a) => _limits[a.id] ??= (Throttle(() => a.upLimit), Throttle(() => a.downLimit));

  // Speed over the last seconds.
  final _samples = <(DateTime, int)>[];
  int get speed {
    final now = DateTime.now();
    _samples.removeWhere((s) => now.difference(s.$1) > const Duration(seconds: 5));
    if (_samples.length < 2) return 0;
    final secs = now.difference(_samples.first.$1).inMilliseconds / 1000;
    return secs < .3 ? 0 : (_samples.fold(0, (a, s) => a + s.$2) / secs).round();
  }

  String? _hold(CloudJob j) {
    if (_first.contains(j.id)) return null;
    final a = account(j.account);
    if (a == null || settings.paused) return 'Paused';
    if (a.paused) return 'Paused';
    if (settings.battery && _battery) return 'Waiting until it’s plugged in';
    if (_metered && (a.metered == 'pause' || a.metered == 'small' && j.size > 5 << 20)) return 'Waiting for a network that isn’t metered';
    final hour = DateTime.now().hour;
    if (j.up && a.nightOnly && hour >= 6 && hour < 22) return 'Waiting for the night (10 PM to 6 AM)';
    return null;
  }

  /// Why a waiting job waits, for its row.
  String? holdOf(CloudJob j) => j.state == JobState.waiting ? _hold(j) : null;

  void _pump() {
    if (_gone) return;
    var running = jobs.where((j) => j.state == JobState.running).length;
    final now = DateTime.now();
    final wait = [for (final j in jobs) if (j.state == JobState.waiting) j]..sort((a, b) => (_first.contains(a.id) ? 0 : 1) - (_first.contains(b.id) ? 0 : 1));
    for (final j in wait) {
      final first = _first.contains(j.id);
      if (running >= settings.parallel + (first ? 2 : 0)) continue;
      if (j._notBefore?.isAfter(now) ?? false) continue;
      if (_hold(j) != null || _syncs[j.account] == null) continue;
      // A file never goes up and down at once.
      if (jobs.any((x) => x != j && x.state == JobState.running && x.account == j.account && x.rel == j.rel)) continue;
      running++;
      unawaited(_run(j));
    }
  }

  Future<void> _run(CloudJob j) async {
    final s = _syncs[j.account]!;
    final (up, down) = _limitsOf(s.account);
    j
      ..state = JobState.running
      ..bytes = 0
      ..why = null;
    final w = j._wire = Wire(
      limits: [if (j.up) _global, j.up ? up : down],
      onBytes: (n) {
        j.bytes += n;
        _samples.add((DateTime.now(), n));
        changed();
      },
    );
    changed();
    try {
      if (!await s._rootOk()) throw s.problem!;
      await (j.up ? _upload(s, j, w) : _download(s, j, w));
      j
        ..state = JobState.done
        ..bytes = j.size
        ..when = DateTime.now();
      if (!j._done.isCompleted) j._done.complete();
    } on CloudCanceled {
      jobs.remove(j);
      if (!j._done.isCompleted) j._done.completeError(const CloudCanceled());
    } on _Ask {
      j
        ..state = JobState.asking
        ..why = 'Changed here and in the cloud';
    } catch (e) {
      final ce = e is CloudError
          ? e
          : CloudError(
              e is FileSystemException
                  ? switch (e.osError?.errorCode) {
                      28 || 112 => 'This drive is full.',
                      32 || 33 => 'It’s open in another app.',
                      13 || 5 => 'This device doesn’t let FluidFiles read or write it.',
                      _ => 'It couldn’t be read or written here.',
                    }
                  : '$e',
            );
      if (ce.signIn) {
        s.problem = ce;
        s.disconnect();
      }
      // A bad connection gets three more goes, further and further apart.
      if (ce.later && ++j.tries <= 3) {
        j
          ..state = JobState.waiting
          ..why = ce.message
          .._notBefore = DateTime.now().add(Duration(seconds: 5 * math.pow(3, j.tries).toInt()));
      } else {
        j
          ..state = JobState.failed
          ..when = DateTime.now()
          ..why = ce.message;
        if (!j._done.isCompleted) j._done.completeError(ce);
      }
    } finally {
      _first.removeWhere((id) => id == j.id && !j.live);
      j._wire = null;
      changed();
      if (!_gone) _pump();
    }
  }

  Future<File> _temp(AccountSync s, String rel) async {
    final d = Directory(p.join(dir, 'parts'));
    await d.create(recursive: true);
    return File(p.join(d.path, '${s.account.id}-${rel.hashCode.toUnsigned(32).toRadixString(16)}-${_nextId++}'));
  }

  Future<void> _upload(AccountSync s, CloudJob j, Wire w) async {
    final a = s.account, f = File(s.abs(j.rel)), st = await f.stat();
    if (st.type != FileSystemEntityType.file) throw const CloudCanceled();
    j.size = st.size;
    final e = s.index[j.rel], enc = a.encrypt;
    if (e != null && e.local && st.size == e.lsize && st.modified.millisecondsSinceEpoch == e.lmod) return;
    final prov = await s.provider();
    final to = enc ? '${j.rel}$cryptEnding' : j.rel;
    final now = await prov.stat(e == null ? to : s.remotePath(j.rel, e));
    if (now != null && now.isDir) throw const CloudError('There’s a folder with this name in the cloud.');
    if (now != null && !(e != null && e.local && now.tag == e.tag)) {
      final same = !enc && !(e?.enc ?? false) && now.size == st.size && now.modified.difference(st.modified).inSeconds.abs() < 2;
      if (same) return _matched(s, j.rel, now, st, enc: false, pin: e?.pin ?? false);
      final rule = j._rule ?? a.conflict;
      final mine = switch (rule) {
        ConflictRule.local => true,
        ConflictRule.cloud => false,
        ConflictRule.newest => st.modified.isAfter(now.modified),
        ConflictRule.ask => throw _Ask(),
        ConflictRule.both => null,
      };
      if (mine != true) {
        if (mine == null) {
          // Both stay: ours gets its own name and goes up as a new file.
          final ext = p.extension(j.rel), base = j.rel.substring(0, j.rel.length - ext.length), name = '$deviceName’s copy'.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
          var copy = '$base ($name)$ext';
          for (var n = 2; await File(s.abs(copy)).exists() || s.index.containsKey(copy); n++) {
            copy = '$base ($name $n)$ext';
          }
          await f.rename(s.abs(copy));
        } else {
          await toTrash(f.path);
        }
        s.index[j.rel] = CloudEntry.of(now, enc: e?.enc ?? enc)..pin = e?.pin ?? false;
        await s.save();
        _queue(s, j.rel, up: false);
        _dirty.add(a.id);
        return;
      }
    }
    // The version there makes way: kept when old versions are.
    if (now != null && a.versions != 'service') await s._removeThere(prov, now.path, dir: false);
    final RemoteItem done;
    if (enc) {
      final (_, key, salt) = await _key(a);
      final tmp = await _temp(s, j.rel);
      try {
        await sealFile(f.path, tmp.path, key, salt);
        j.size = await tmp.length();
        done = await prov.upload(to, tmp, w, modified: st.modified);
      } finally {
        if (await tmp.exists()) await tmp.delete();
      }
    } else {
      done = await prov.upload(to, f, w, modified: st.modified);
    }
    if (now != null && now.path != to && a.versions == 'service') await prov.delete(now.path, dir: false);
    // [st] is from before: a change while it went up is seen as one, and goes up next.
    await _matched(s, j.rel, done, st, enc: enc, pin: e?.pin ?? false);
  }

  Future<void> _matched(AccountSync s, String rel, RemoteItem there, FileStat here, {required bool enc, required bool pin}) async {
    s.index[rel] = CloudEntry.of(there, enc: enc)
      ..local = true
      ..lsize = here.size
      ..lmod = here.modified.millisecondsSinceEpoch
      ..pin = pin;
    s._touch();
  }

  Future<void> _download(AccountSync s, CloudJob j, Wire w) async {
    final e = s.index[j.rel];
    if (e == null) throw const CloudCanceled();
    final prov = await s.provider(), now = await prov.stat(s.remotePath(j.rel, e));
    if (now == null) throw const CloudError('It isn’t in the cloud any more.');
    if (now.webOnly) throw const CloudError('That’s a web document. Open it in the browser.');
    j.size = now.size;
    final to = File(s.abs(j.rel));
    Future<bool> changedHere() async {
      final st = await to.stat();
      return st.type != FileSystemEntityType.notFound && (!e.local || st.size != e.lsize || st.modified.millisecondsSinceEpoch != e.lmod);
    }

    if (await changedHere()) {
      _queue(s, j.rel, up: true);
      return;
    }
    await to.parent.create(recursive: true);
    final part = File(p.join(to.parent.path, '.${p.basename(to.path)}${CloudAccount.partEnd}'));
    try {
      if (e.enc) {
        final tmp = await _temp(s, j.rel);
        try {
          await prov.download(now, tmp, w);
          if (await tmp.length() != now.size) throw const CloudError('Not all of it arrived.', later: true);
          final (pw, key, salt) = await _key(s.account);
          await openSealed(tmp.path, part.path, password: pw, key: key, salt: salt);
        } finally {
          if (await tmp.exists()) await tmp.delete();
        }
      } else {
        await prov.download(now, part, w);
        if (await part.length() != now.size) throw const CloudError('Not all of it arrived.', later: true);
      }
      if (now.modified.year > 1971) await part.setLastModified(now.modified);
      // It may have been changed here while the download ran.
      if (await changedHere()) {
        _queue(s, j.rel, up: true);
        return;
      }
      await part.rename(to.path);
    } finally {
      if (await part.exists()) await part.delete();
    }
    await _matched(s, j.rel, now, await to.stat(), enc: e.enc, pin: e.pin);
    await s.save();
  }

  // ------------------------------------------------------------ buttons

  /// Canceled uploads, and the date of the file then.
  final _off = <String, int>{};

  Iterable<CloudJob> get live => jobs.where((j) => j.live);
  Iterable<CloudJob> get stuck => jobs.where((j) => j.state == JobState.failed || j.state == JobState.asking);
  int get left => live.fold(0, (a, j) => a + math.max(0, j.size - j.bytes));

  Future<void> pauseAll(bool v) async {
    settings.paused = v;
    for (final j in jobs.where((j) => j.state == JobState.running && !_first.contains(j.id)).toList()) {
      v ? j._wire?.pause() : j._wire?.resume();
    }
    await save();
    if (!v) unawaited(_beat());
  }

  void pause(CloudJob j) {
    j._wire?.cancel();
    if (j.state == JobState.waiting) j.state = JobState.paused;
    if (j.state == JobState.running) {
      // It starts again from the beginning; services keep half a file only for a while.
      unawaited(j._done.future.then((_) {}, onError: (_) {}));
      final again = CloudJob(_nextId++, j.account, j.rel, up: j.up)
        ..size = j.size
        ..state = JobState.paused;
      again._done.future.ignore();
      jobs.insert(jobs.indexOf(j), again);
    }
    changed();
  }

  void resume(CloudJob j) {
    j
      ..state = JobState.waiting
      .._notBefore = null;
    changed();
    _pump();
  }

  void retry(CloudJob j, [ConflictRule? rule]) {
    j
      ..tries = 0
      .._rule = rule;
    resume(j);
  }

  void retryAll() {
    for (final j in jobs.where((j) => j.state == JobState.failed).toList()) {
      retry(j);
    }
  }

  /// This one next, whatever waits.
  void next(CloudJob j) {
    _first.add(j.id);
    resume(j);
  }

  void cancel(CloudJob j) {
    // The next look would find it again; it stays off until the file changes.
    final s = _syncs[j.account];
    if (j.up && s != null) {
      try {
        _off['${j.account}/${j.rel}'] = File(s.abs(j.rel)).lastModifiedSync().millisecondsSinceEpoch;
      } catch (_) {}
    }
    if (j.state == JobState.running) {
      j._wire?.cancel();
    } else {
      jobs.remove(j);
      if (!j._done.isCompleted) j._done.completeError(const CloudCanceled());
    }
    changed();
  }

  void clearDone() {
    jobs.removeWhere((j) => j.state == JobState.done);
    changed();
  }

  /// "Check all files": compares everything, and says what it found.
  Future<String> check(CloudAccount a) async {
    final s = _syncs[a.id]!;
    await s.scan();
    await s.refreshAll();
    final files = s.index.values.where((e) => !e.dir).length, todo = jobs.where((j) => j.account == a.id && j.live).length;
    return todo == 0 ? 'All $files files match.' : '${files - math.min(files, todo)} files match. $todo ${todo == 1 ? 'is' : 'are'} being synced.';
  }

  /// Looks at everything now.
  Future<void> syncNow([String? id]) async {
    for (final s in _syncs.values.where((s) => id == null || s.account.id == id).toList()) {
      s.problem = null;
      await _look(s, here: true, there: true, all: true);
    }
    _pump();
  }

  Future<void> stop() async {
    _gone = true;
    _tick?.cancel();
    _soon?.cancel();
    for (final w in _watch.values) {
      await w.cancel();
    }
    for (final j in jobs) {
      j._wire?.cancel();
    }
    for (final s in _syncs.values) {
      if (s._saveSoon != null) await s.save();
      s.closed = true;
      s.disconnect();
    }
    await _lock?.close();
  }

  @override
  void dispose() {
    unawaited(stop());
    super.dispose();
  }
}

class _Ask implements Exception {}
