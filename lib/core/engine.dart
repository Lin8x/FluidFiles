import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../cloud/provider.dart' show Wire;
import '../cloud/service.dart';
import 'backup.dart';
import 'categories.dart';
import 'client.dart';
import 'discovery.dart';
import 'names.dart';
import 'notify.dart';
import 'platform.dart';
import 'store.dart';
import 'transfer.dart';
import 'usb.dart';
import 'util.dart';
import 'worker.dart';

const kVersion = String.fromEnvironment('FT_VERSION', defaultValue: '0.5.0');

/// Someone wants to link with this device; shown as "Connect X?" with the code.
class PairPrompt {
  final String pairId;
  final String name;
  final String kind;
  final String code;
  final Completer<bool> answer = Completer();
  PairPrompt(this.pairId, this.name, this.kind, this.code);
}

/// A linked device wants to send something and this device asks first.
class OfferPrompt {
  final String peerName;
  final String title;
  final int bytes;
  final int files;
  final int free;
  final Completer<bool> answer = Completer();
  OfferPrompt(this.peerName, this.title, this.bytes, this.files, this.free);
}

/// Pairing from this side: shows the code until the other device says yes or no.
class PairAttempt extends ChangeNotifier {
  String name;
  String kind;
  String? code;
  String status = 'connecting'; // connecting | waiting | approved | declined | failed
  String? error;
  Peer? peer;
  PairAttempt(this.name, this.kind);
  void set(String s, [String? e]) {
    status = s;
    error = e;
    notifyListeners();
  }
}

class _PairSession {
  final String id;
  final Map req;
  final String nonce;
  final String remote;
  String? code;
  String status = 'pending';
  final Completer<void> decided = Completer();
  _PairSession(this.id, this.req, this.nonce, this.remote);
}

/// Receiving side of one transfer.
class _Incoming {
  final Transfer t;
  final Peer peer;
  final List<Map> items;
  final List<String> dests;
  final String dupPolicy;
  final BackupRepo? repo;
  final bool keepDates;
  final List<String> written = [];
  _Incoming(this.t, this.peer, this.items, this.dests, this.dupPolicy, this.repo, this.keepDates);
}

/// Where a device can be reached right now.
class PeerRoute {
  final String host;
  final int port;
  final String link;
  PeerRoute(this.host, this.port, this.link);
}

/// One earlier version of a file, kept in a backup.
class FileVersion {
  final DateTime when;
  final String place;
  final String object; // where the backup keeps its content
  final int size;
  const FileVersion(this.when, this.place, this.object, this.size);
}

/// FluidFiles itself: finds devices, links them, and moves files between them.
class Engine extends ChangeNotifier {
  final store = Store();
  late Discovery discovery;
  final usb = UsbLink();
  final notifier = Notifier();
  late final HashCache hashes;
  late NetWorker net;
  final Map<String, Transfer> _jobs = {}; // worker job id -> transfer
  int port = kPort;
  String? serverError;

  Transfer? current; // what this device is sending or receiving now
  Transfer? last; // the last one that finished, for the Done screen
  final Map<String, _Incoming> _incoming = {};
  final Map<String, _PairSession> _pairs = {};
  final Set<String> _expectRestore = {};
  PairPrompt? pairPrompt;
  OfferPrompt? offerPrompt;
  bool usbFlash = false;
  String? usbPeerId; // the linked phone or computer reachable over the cable
  Timer? _backupTimer;
  bool backingUp = false;

  Identity get me => store.identity;
  /// Cloud accounts, once they're started: backups can go there too.
  CloudService? cloud;
  CloudBackup? _cloudAt(BackupPlace pl) {
    final a = pl.type == 'cloud' ? cloud?.account(pl.id) : null;
    return a == null ? null : CloudBackup(cloud!, a, me.id);
  }

  Settings get settings => store.settings;
  String get kind => isPhone ? 'phone' : 'computer';

  Future<void> init({String? stateDir}) async {
    await store.load(override: stateDir);
    if (settings.deviceName.isEmpty) {
      settings.deviceName = await Sys.deviceName();
      await store.saveSettings();
    }
    hashes = HashCache(store.dir.path);
    await hashes.load();
    await notifier.init();
    await _startServer();
    discovery = Discovery(hello: _hello, selfId: me.id)..visible = settings.discoverable;
    discovery.addListener(notifyListeners);
    await Sys.multicastLock(true);
    await discovery.start();
    usb.addListener(_onUsb);
    await usb.start(port);
    if (Platform.isAndroid) _watchUsbFromPhone();
    _backupTimer = Timer.periodic(const Duration(minutes: 15), (_) => maybeAutoBackup());
    Future.delayed(const Duration(seconds: 20), maybeAutoBackup);
  }

  /// Loads the saved state only: no server, no finding devices, no timers. For screen tests.
  @visibleForTesting
  Future<void> initForScreens({required String stateDir}) async {
    await store.load(override: stateDir);
    discovery = Discovery(hello: _hello, selfId: me.id);
  }

  Map<String, dynamic> _hello() => {'ft': 1, 't': 'hello', 'id': me.id, 'name': settings.deviceName, 'kind': kind, 'os': osName, 'port': port, 'fp': me.fingerprint};

  /// Shows changed settings at once, then writes them down.
  Future<void> save() async {
    discovery.visible = settings.discoverable;
    notifyListeners();
    await store.saveSettings();
  }

  // ---------------------------------------------------------------- devices

  List<Peer> get linked => store.peers.values.toList()..sort((a, b) => (b.lastSeen ?? DateTime(0)).compareTo(a.lastSeen ?? DateTime(0)));
  bool isLinked(String id) => store.peers.containsKey(id);
  Nearby? nearby(String id) => discovery.devices[id];
  bool isOnline(String id) => discovery.devices.containsKey(id) || usbPeerId == id;

  void _onUsb() async {
    if (!usb.plugged) {
      usbPeerId = null;
      notifyListeners();
      return;
    }
    // Ask the phone on the other end of the cable who it is.
    final c = PeerClient(host: '127.0.0.1', port: kUsbToPhone, selfId: me.id);
    try {
      final info = await c.get('/v1/info', timeout: const Duration(seconds: 4)) as Map;
      final id = info['id'] as String;
      final peer = store.peers[id];
      if (peer != null && peer.fingerprint == c.seenFingerprint) {
        usbPeerId = id;
        usbFlash = true;
        notifyListeners();
        Future.delayed(const Duration(milliseconds: 4500), () {
          usbFlash = false;
          notifyListeners();
        });
      }
    } catch (_) {
    } finally {
      c.close();
    }
  }

  /// On a phone: checks now and then whether a computer is reachable through the cable.
  void _watchUsbFromPhone() {
    Timer.periodic(const Duration(seconds: 5), (_) async {
      final c = PeerClient(host: '127.0.0.1', port: kUsbToComputer, selfId: me.id);
      String? found;
      try {
        final info = await c.get('/v1/info', timeout: const Duration(seconds: 2)) as Map;
        final peer = store.peers[info['id']];
        if (peer != null && peer.fingerprint == c.seenFingerprint) found = peer.id;
      } catch (_) {
      } finally {
        c.close();
      }
      if (found != usbPeerId) {
        usbPeerId = found;
        if (found != null) {
          usbFlash = true;
          Future.delayed(const Duration(milliseconds: 4500), () {
            usbFlash = false;
            notifyListeners();
          });
        }
        notifyListeners();
      }
    });
  }

  /// Ways to reach a linked device, best first, for the chosen connection.
  List<PeerRoute> routes(Peer peer, String link) {
    final out = <PeerRoute>[];
    final viaUsb = PeerRoute('127.0.0.1', isPhone ? kUsbToComputer : kUsbToPhone, 'usb');
    if ((link == 'usb' || link == 'auto') && usbPeerId == peer.id) out.add(viaUsb);
    if (link == 'usb' && out.isEmpty) out.add(viaUsb);
    final n = discovery.devices[peer.id];
    if (n != null) out.add(PeerRoute(n.address, n.port, link == 'tether' ? 'tether' : 'wifi'));
    for (final a in peer.addresses.reversed) {
      if (!out.any((r) => r.host == a)) out.add(PeerRoute(a, peer.port, link == 'manual' ? 'manual' : 'wifi'));
    }
    return out;
  }

  PeerClient _client(Peer peer, PeerRoute r) => PeerClient(host: r.host, port: r.port, expectFingerprint: peer.fingerprint, selfId: me.id, secret: peer.secret);

  /// Tries every route at once and keeps the first that answers as the same device that was linked.
  Future<(PeerClient, PeerRoute)> connect(Peer peer, String link) async {
    final rs = routes(peer, link);
    final done = Completer<(PeerClient, PeerRoute)>();
    var left = rs.length;
    Object? lastErr;
    for (final r in rs) {
      final c = _client(peer, r);
      c.get('/v1/info', timeout: const Duration(seconds: 5)).then((info) {
        if ((info as Map)['id'] != peer.id) throw PeerError('A different device answered');
        if (done.isCompleted) {
          c.close();
        } else {
          done.complete((c, r));
        }
      }).catchError((Object e) {
        lastErr = e;
        c.close();
        if (--left == 0 && !done.isCompleted) done.completeError(e);
      });
    }
    if (rs.isEmpty) done.completeError(PeerError('No address'));
    try {
      return await done.future;
    } catch (_) {
      if (link == 'usb') throw PeerError('Couldn’t reach ${peer.name} over the cable. Plug it in, and turn on USB debugging on the phone.');
      final e = lastErr;
      throw PeerError(e is PeerError && e.status != null ? e.message : '${peer.name} isn’t reachable. Is FluidFiles open on it?');
    }
  }

  Future<Map?> peerInfo(Peer peer) async {
    try {
      final (c, _) = await connect(peer, 'auto');
      try {
        return await c.get('/v1/info') as Map;
      } finally {
        c.close();
      }
    } catch (_) {
      return null;
    }
  }

  Future<void> rename(Peer peer, String name) async {
    peer.name = name;
    await store.savePeers();
    notifyListeners();
  }

  Future<void> unlink(Peer peer) async {
    try {
      final (c, _) = await connect(peer, 'auto').timeout(const Duration(seconds: 4));
      try {
        await c.post('/v1/unlink', {});
      } finally {
        c.close();
      }
    } catch (_) {}
    store.peers.remove(peer.id);
    await store.savePeers();
    notifyListeners();
  }

  // ---------------------------------------------------------------- pairing (this side asks)

  /// Links with a device found nearby or typed by address. Both screens then show the same six digits.
  PairAttempt pair({required String host, required int port, String? fingerprint, String name = 'the other device', String kind = 'computer'}) {
    final a = PairAttempt(name, kind);
    () async {
      final c = PeerClient(host: host, port: port, expectFingerprint: fingerprint, selfId: me.id);
      try {
        final info = await c.get('/v1/info') as Map;
        final theirFp = c.seenFingerprint!;
        a.name = '${info['name'] ?? a.name}';
        a.kind = '${info['kind'] ?? a.kind}';
        a.notifyListeners();
        final nonce = randomId(), secret = randomId(32);
        final start = await c.post('/v1/pair/start', {..._hello(), 'commit': commitOf(nonce)}) as Map;
        a.code = pairCode(me.fingerprint, theirFp, nonce, start['nonce']);
        await c.post('/v1/pair/reveal', {'pairId': start['pairId'], 'nonce': nonce, 'secret': secret});
        a.set('waiting');
        final until = DateTime.now().add(const Duration(minutes: 3));
        while (DateTime.now().isBefore(until) && a.status == 'waiting') {
          final w = await c.get('/v1/pair/wait', q: {'pairId': start['pairId']}, timeout: const Duration(seconds: 40)) as Map;
          if (w['status'] == 'approved') {
            final peer = Peer(id: info['id'], name: '${info['name']}', kind: '${info['kind']}', os: '${info['os']}', fingerprint: theirFp, secret: secret, port: (info['port'] as num?)?.toInt() ?? port, addresses: [host], lastSeen: DateTime.now());
            store.peers[peer.id] = peer;
            await store.savePeers();
            settings.checklist.add('connect');
            a.peer = peer;
            a.set('approved');
            notifyListeners();
            return;
          }
          if (w['status'] == 'declined') {
            a.set('declined');
            return;
          }
        }
        if (a.status == 'waiting') a.set('failed', 'No answer from ${a.name}.');
      } catch (e) {
        a.set('failed', e is PeerError ? e.message : 'Couldn’t reach that device. Check the address and that FluidFiles is open on it.');
      } finally {
        c.close();
      }
    }();
    return a;
  }

  // ---------------------------------------------------------------- server

  Future<void> _startServer() async {
    net = await NetWorker.start(me.certPem, me.keyPem, kPort);
    port = net.port == 0 ? kPort : net.port;
    serverError = net.port == 0 ? (net.error ?? 'Couldn’t listen') : null;
    net.onRequest = _onRequest;
    net.onProgress = (job, bytes) => _jobs[job]?.progress(bytes);
  }

  Map _ok(Object? body, [int status = 200]) => {'status': status, 'body': body};

  /// The linked device making this request, or null.
  Peer? _auth(Map m) {
    final id = m['id'] as String?, key = m['key'] as String?;
    final peer = id == null ? null : store.peers[id];
    if (peer == null || key == null) return null;
    final a = sha256.convert(utf8.encode(key)).bytes, b = sha256.convert(utf8.encode(peer.secret)).bytes;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    if (diff != 0) return null;
    final addr = m['remote'] as String?;
    if (addr != null && !peer.addresses.contains(addr)) {
      peer.addresses.add(addr);
      if (peer.addresses.length > 4) peer.addresses.removeAt(0);
    }
    peer.lastSeen = DateTime.now();
    return peer;
  }

  Future<Map> _onRequest(Map m) async {
    final path = m['path'] as String, method = m['method'] as String;
    final q = Map<String, String>.from(m['q'] as Map);
    Map body() {
      final t = m['body'] as String? ?? '';
      return t.isEmpty ? {} : jsonDecode(t) as Map;
    }

    if (m['kind'] == 'req') {
      switch ((method, path)) {
        case ('GET', '/v1/info'):
          return _ok({..._hello(), 'version': kVersion, 'free': await Sys.freeSpace(await _receiveBase('other'))});
        case ('POST', '/v1/pair/start'):
          final b = body();
          if (_pairs.length > 20) _pairs.clear();
          final s = _PairSession(randomId(), b, randomId(), m['remote'] as String? ?? '');
          _pairs[s.id] = s;
          return _ok({'pairId': s.id, 'nonce': s.nonce});
        case ('POST', '/v1/pair/reveal'):
          return _reveal(body());
        case ('GET', '/v1/pair/wait'):
          final s = _pairs[q['pairId']];
          if (s == null) return _ok({'status': 'declined'});
          await Future.any([s.decided.future, Future.delayed(const Duration(seconds: 25))]);
          if (s.status != 'pending') _pairs.remove(s.id);
          return _ok({'status': s.status});
      }
    }

    final peer = _auth(m);
    if (peer == null) return _ok({'error': 'This device isn’t linked. Connect it again.'}, 401);
    if (m['kind'] == 'plan') return _plan(peer, q);
    if (m['kind'] == 'got') return _got(peer, Map.from(m['plan'] as Map), m['sha'] as String?, m['size'] as int, q);

    switch ((method, path)) {
      case ('POST', '/v1/unlink'):
        store.peers.remove(peer.id);
        await store.savePeers();
        notifyListeners();
        return _ok({'ok': true});
      case ('POST', '/v1/offer'):
        return _onOffer(peer, body());
      case ('GET', '/v1/file'):
        final inc = _incoming[q['t']];
        if (inc == null) return _ok({'error': 'Unknown transfer'}, 404);
        final part = File(_partPath(inc, int.parse(q['i']!)));
        return _ok({'have': part.existsSync() ? part.lengthSync() : 0});
      case ('POST', '/v1/end'):
        return _onEnd(peer, q['t'] ?? '', q['status'] ?? 'done');
      case ('GET', '/v1/backups'):
        final repo = BackupRepo(await _backupHome(), peer.id);
        return _ok([for (final s in await repo.snapshots()) s.toJson()]);
      case ('GET', '/v1/backup-groups'):
        final repo = BackupRepo(await _backupHome(), peer.id);
        final g = <String, int>{};
        for (final it in await repo.items(q['snapshot']!)) {
          final top = it.rel.split('/').first;
          g[top] = (g[top] ?? 0) + it.size;
        }
        return _ok(g);
      case ('POST', '/v1/restore'):
        final b = body();
        final repo = BackupRepo(await _backupHome(), peer.id);
        final items = await repo.items('${b['snapshot']}');
        final only = b['groups'] == null ? null : Set<String>.from(b['groups']);
        final files = [
          for (final it in items)
            if (only == null || only.contains(it.rel.split('/').first)) SendFile(repo.object(it.sha).path, it.rel, it.size, it.mtime, sha: it.sha, orig: it.orig)
        ];
        // Answer first; the files follow as their own transfer.
        Future.delayed(const Duration(milliseconds: 300), () => _send(peer, files, kind: 'restore', title: 'Restore', link: 'auto', dupOverride: 'replace'));
        return _ok({'ok': true, 'files': files.length});
    }
    return _ok({'error': 'Not found'}, 404);
  }

  Map _reveal(Map b) {
    final s = _pairs[b['pairId']];
    if (s == null || s.code != null || commitOf('${b['nonce']}') != s.req['commit']) return _ok({'error': 'Pairing failed'}, 400);
    s.code = pairCode(me.fingerprint, '${s.req['fp']}', '${b['nonce']}', s.nonce);
    final prompt = PairPrompt(s.id, '${s.req['name']}', '${s.req['kind']}', s.code!);
    pairPrompt = prompt;
    notifyListeners();
    prompt.answer.future.timeout(const Duration(minutes: 3), onTimeout: () => false).then((yes) async {
      if (pairPrompt == prompt) pairPrompt = null;
      if (yes) {
        final r = s.req;
        final peer = Peer(id: '${r['id']}', name: '${r['name']}', kind: '${r['kind']}', os: '${r['os']}', fingerprint: '${r['fp']}', secret: '${b['secret']}', port: (r['port'] as num?)?.toInt() ?? kPort, addresses: [if (s.remote.isNotEmpty) s.remote], lastSeen: DateTime.now());
        store.peers[peer.id] = peer;
        await store.savePeers();
        settings.checklist.add('connect');
      }
      s.status = yes ? 'approved' : 'declined';
      if (!s.decided.isCompleted) s.decided.complete();
      notifyListeners();
    });
    return _ok({'ok': true});
  }

  // ---------------------------------------------------------------- receiving

  Future<String> _downloads() async {
    if (Platform.isAndroid) return '$androidStorage/Download';
    final d = await getDownloadsDirectory();
    return d?.path ?? p.join(homeDir, 'Downloads');
  }

  /// The folder a received file of this kind goes to.
  Future<String> _receiveBase(String kindName) async {
    if (settings.save == 'one') return settings.saveFolder ?? receivedFolder(await _downloads());
    if (Platform.isAndroid) {
      final sub = {'image': 'Pictures', 'video': 'Movies', 'audio': 'Music'}[kindName] ?? 'Download';
      return receivedFolder('$androidStorage/$sub');
    }
    final cats = {for (final c in categoriesForThisDevice()) c.id: c.roots.first};
    final base = switch (kindName) {
      'image' => cats['pictures']!,
      'video' => cats['videos']!,
      'audio' => cats['music']!,
      _ => cats['documents']!,
    };
    return receivedFolder(base);
  }

  /// Where this device keeps backups that other devices send to it.
  /// Where tests keep other devices' backups, instead of the person's Documents.
  @visibleForTesting
  String? backupHomeForTest;

  Future<String> _backupHome() async {
    if (backupHomeForTest case final x?) return x;
    if (Platform.isAndroid) return androidStorage;
    return categoriesForThisDevice().firstWhere((c) => c.id == 'documents').roots.first;
  }

  String get backupHomeLabel => isPhone
      ? 'Internal storage › ${p.basename(backupsFolder(androidStorage))}'
      : 'Documents › ${p.basename(backupsFolder(categoriesForThisDevice().firstWhere((c) => c.id == 'documents').roots.first))}';

  String _destFor(Map item, String kindName, Map<String, String> bases) {
    final rel = safeRel('${item['rel']}');
    if (kindName == 'restore' && item['orig'] is String) {
      final orig = item['orig'] as String;
      final root = Platform.isAndroid ? androidStorage : homeDir;
      if (p.isAbsolute(orig) && p.isWithin(root, p.normalize(orig))) return p.normalize(orig);
    }
    return p.join(bases[kindOf(rel).name]!, rel);
  }

  String _partPath(_Incoming inc, int i) =>
      inc.repo != null ? p.join(inc.repo!.dir.path, 'incoming', '${inc.t.id}-$i.part') : '${inc.dests[i]}.ftpart';

  Future<Map> _onOffer(Peer peer, Map b) async {
    final kindName = '${b['kind']}';
    final items = List<Map>.from(b['items'] as List);
    final total = (b['total'] as num).toInt();
    if (current != null && current!.active && !current!.outgoing && current!.link != 'folder') {
      return _ok({'accepted': false, 'error': '${settings.deviceName} is busy with another transfer.'});
    }
    final t = Transfer(id: '${b['tid']}', outgoing: false, kind: kindName, peerId: peer.id, peerName: peer.name, title: '${b['title']}', link: '${b['link'] ?? 'wifi'}');
    t.setFiles([for (final it in items) SendFile('', '${it['rel']}', (it['size'] as num).toInt(), (it['mtime'] as num).toInt(), sha: it['sha'], orig: it['orig'])]);
    t.verify = b['verify'] == true;

    if (kindName == 'backup') {
      final repo = BackupRepo(await _backupHome(), peer.id);
      await repo.init(peer.name);
      Directory(p.join(repo.dir.path, 'incoming')).createSync(recursive: true);
      final need = <int>[];
      final seen = <String>{};
      for (var i = 0; i < items.length; i++) {
        final sha = '${items[i]['sha']}';
        if (!repo.object(sha).existsSync() && seen.add(sha)) need.add(i);
      }
      final free = await Sys.freeSpace(repo.dir.path);
      final needBytes = need.fold<int>(0, (a, i) => a + (items[i]['size'] as num).toInt());
      if (free >= 0 && needBytes > free) return _ok({'accepted': false, 'error': 'Not enough space on ${settings.deviceName}.', 'free': free});
      _incoming[t.id] = _Incoming(t, peer, items, List.filled(items.length, ''), 'skip', repo, false);
      t.savedTo = repo.dir.path;
      _startIncoming(t);
      return _ok({'accepted': true, 'need': need, 'free': free});
    }

    final bases = {for (final k in FileKind.values) k.name: await _receiveBase(k.name)};
    final dests = [for (final it in items) _destFor(it, kindName, bases)];
    final free = await Sys.freeSpace(bases['other']!);
    final ask = kindName == 'restore' ? !_expectRestore.contains(peer.id) : !settings.autoAccept;
    if (ask) {
      final prompt = OfferPrompt(peer.name, t.title, total, items.length, free);
      offerPrompt = prompt;
      notifyListeners();
      final yes = await prompt.answer.future.timeout(const Duration(minutes: 3), onTimeout: () => false);
      if (offerPrompt == prompt) offerPrompt = null;
      notifyListeners();
      if (!yes) return _ok({'accepted': false, 'error': '${settings.deviceName} said no.'});
    }
    _expectRestore.remove(peer.id);
    final conflicts = <int>[];
    for (var i = 0; i < dests.length; i++) {
      if (File(dests[i]).existsSync()) conflicts.add(i);
    }
    _incoming[t.id] = _Incoming(t, peer, items, dests, '${b['dup'] ?? 'ask'}', null, b['keepDates'] != false);
    t.savedTo = settings.save == 'one' ? bases['other'] : null;
    _startIncoming(t);
    return _ok({'accepted': true, 'conflicts': conflicts, 'free': free});
  }

  void _startIncoming(Transfer t) {
    current = t;
    _jobs[t.id] = t;
    t.set(TxStatus.sending);
    t.addListener(_progressNotification);
    notifyListeners();
  }

  /// Where an arriving file is written while it arrives.
  Map _plan(Peer peer, Map<String, String> q) {
    final inc = _incoming[q['t']];
    if (inc == null || inc.peer.id != peer.id) return _ok({'error': 'Unknown transfer'}, 404);
    if (inc.t.cancelRequested) return _ok({'error': 'Stopped'}, 410);
    final i = int.parse(q['i']!), offset = int.parse(q['offset'] ?? '0');
    final part = File(_partPath(inc, i));
    final have = part.existsSync() ? part.lengthSync() : 0;
    if (offset != 0 && offset != have) return _ok({'error': 'Resume from $have', 'have': have}, 409);
    if (inc.t.status != TxStatus.sending) inc.t.set(TxStatus.sending);
    return _ok({'part': part.path, 'offset': offset, 'job': inc.t.id, 'hash': inc.t.verify || inc.repo != null, 'i': i});
  }

  /// A file has fully arrived: check it, then put it where it belongs.
  Future<Map> _got(Peer peer, Map plan, String? streamed, int got, Map<String, String> q) async {
    final inc = _incoming[q['t']];
    if (inc == null) return _ok({'error': 'Unknown transfer'}, 404);
    final t = inc.t;
    final i = plan['i'] as int;
    final item = inc.items[i];
    final size = (item['size'] as num).toInt();
    final part = File(plan['part'] as String);
    if (got != size) return _ok({'error': 'Incomplete', 'have': got}, 409);
    final sha = t.verify || inc.repo != null ? (streamed ?? await hashFile(part.path)) : null;
    if (inc.repo != null) {
      if (sha != item['sha']) {
        part.deleteSync();
        return _ok({'error': 'Checksum mismatch'}, 422);
      }
      await inc.repo!.adopt(part, sha!);
      t.sentFiles++;
      return _ok({'ok': true, 'sha': sha});
    }
    var dest = inc.dests[i];
    final policy = q['dup'] ?? inc.dupPolicy;
    var skippedHere = false;
    final existing = File(dest);
    if (existing.existsSync()) {
      if (policy == 'both') {
        dest = _freeName(dest);
      } else if (policy == 'replace') {
        if (existing.lastModifiedSync().millisecondsSinceEpoch >= (item['mtime'] as num).toInt()) skippedHere = true;
      } else {
        skippedHere = true;
      }
    }
    if (skippedHere) {
      part.deleteSync();
      t.skipped++;
    } else {
      File(dest).parent.createSync(recursive: true);
      if (File(dest).existsSync()) File(dest).deleteSync();
      part.renameSync(dest);
      if (inc.keepDates) {
        try {
          File(dest).setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch((item['mtime'] as num).toInt()));
        } catch (_) {}
      }
      inc.written.add(dest);
      t.sentFiles++;
    }
    return _ok({'ok': true, 'sha': sha, 'skipped': skippedHere});
  }

  String _freeName(String path) {
    final dir = p.dirname(path), ext = p.extension(path), base = p.basenameWithoutExtension(path);
    for (var n = 1;; n++) {
      final c = p.join(dir, '$base ($n)$ext');
      if (!File(c).existsSync()) return c;
    }
  }

  Future<Map> _onEnd(Peer peer, String tid, String status) async {
    final inc = _incoming.remove(tid);
    if (inc == null) return _ok({'ok': true});
    final t = inc.t;
    if (inc.repo != null && status == 'done') {
      final items = [for (final it in inc.items) BackupItem('${it['rel']}', '${it['orig']}', (it['size'] as num).toInt(), (it['mtime'] as num).toInt(), '${it['sha']}')];
      final missing = items.where((it) => !inc.repo!.object(it.sha).existsSync()).length;
      if (missing > 0) {
        await _finish(t, TxStatus.failed, 'Some files didn’t arrive.');
        return _ok({'error': '$missing files missing'}, 409);
      }
      await inc.repo!.writeSnapshot(DateTime.now(), items);
      unawaited(inc.repo!.prune());
      try {
        Directory(p.join(inc.repo!.dir.path, 'incoming')).deleteSync(recursive: true);
      } catch (_) {}
    }
    if (status != 'done') {
      // Leave nothing half-written behind.
      for (var i = 0; i < inc.items.length; i++) {
        try {
          final f = File(_partPath(inc, i));
          if (f.existsSync()) f.deleteSync();
        } catch (_) {}
      }
    }
    await Sys.mediaScan(inc.written);
    if (inc.t.kind == 'send') onReceived?.call(inc.written, inc.t.peerName);
    await _finish(t, status == 'done' ? TxStatus.done : status == 'canceled' ? TxStatus.canceled : TxStatus.failed, status == 'failed' ? '${peer.name} stopped sending.' : null);
    return _ok({'ok': true});
  }

  // ---------------------------------------------------------------- sending

  /// Sends files to a linked device. Returns once it has started; follow [current].
  Future<Transfer> send(Peer peer, List<SendFile> files, {required String title, required String link, List<String> paths = const []}) {
    return _send(peer, files, kind: 'send', title: title, link: link, paths: paths);
  }

  Future<Transfer> _send(Peer peer, List<SendFile> files, {required String kind, required String title, required String link, String? dupOverride, List<String> paths = const []}) async {
    final t = Transfer(id: randomId(), outgoing: true, kind: kind, peerId: peer.id, peerName: peer.name, title: title, link: link);
    t.setFiles(files);
    t.verify = settings.verify || kind != 'send';
    t.onControl = (a) => a == 'pause' ? net.pause(t.id) : a == 'resume' ? net.resume(t.id) : net.cancel(t.id);
    current = t;
    _jobs[t.id] = t;
    t.addListener(_progressNotification);
    notifyListeners();
    unawaited(_runSend(t, peer, link, dupOverride, paths));
    return t;
  }

  Future<void> _runSend(Transfer t, Peer peer, String link, String? dupOverride, List<String> paths) async {
    PeerClient? c;
    PeerRoute? route;
    try {
      if (t.kind == 'backup') {
        t.set(TxStatus.preparing);
        await _hashAll(t);
      }
      (c, route) = await connect(peer, link);
      t.link = route.link;
      t.set(TxStatus.waiting);
      final offer = await c.post('/v1/offer', {
        'tid': t.id, 'kind': t.kind, 'title': t.title, 'total': t.total, 'verify': t.verify, 'link': t.link,
        'keepDates': settings.keepDates, 'dup': dupOverride ?? settings.dup,
        'items': [for (final f in t.files) f.toOffer()],
      }, timeout: const Duration(minutes: 4)) as Map;
      if (offer['accepted'] != true) throw PeerError('${offer['error'] ?? '${peer.name} said no.'}');
      if (t.cancelRequested) throw CanceledError();

      // Which files to send, and how to treat ones already there.
      var send = List<int>.generate(t.files.length, (i) => i);
      var dup = dupOverride ?? settings.dup;
      if (t.kind == 'backup') {
        send = List<int>.from(offer['need'] as List);
      } else {
        final conflicts = Set<int>.from(offer['conflicts'] as List? ?? const []);
        if (conflicts.isNotEmpty && dup == 'ask') {
          t.conflicts = conflicts.length;
          t.dupChoice = Completer();
          t.set(TxStatus.asking);
          dup = await t.dupChoice!.future;
          if (dup == 'cancel') throw CanceledError();
        }
        if (dup == 'skip') {
          send = send.where((i) => !conflicts.contains(i)).toList();
          t.skipped += conflicts.length;
        }
      }
      final sendSet = send.toSet();
      var already = 0;
      for (var i = 0; i < t.files.length; i++) {
        if (!sendSet.contains(i)) already += t.files[i].size;
      }
      t.done = 0;
      t.progress(already);
      t.set(TxStatus.sending);

      for (final i in send) {
        if (t.cancelRequested) throw CanceledError();
        route = await _sendOne(t, peer, link, route!, i, dup);
      }
      c.close();
      c = _client(peer, route!);
      await c.post('/v1/end', {}, q: {'t': t.id, 'status': 'done'}, timeout: const Duration(minutes: 5));
      if (settings.freeUp && t.kind == 'send' && t.verify) {
        for (final f in t.files) {
          try {
            File(f.source).deleteSync();
          } catch (_) {}
        }
      }
      if (t.kind == 'send' && paths.any((s) => p.basename(s) == 'DCIM' || p.basename(s) == 'Pictures')) settings.checklist.add('photos');
      await _finish(t, TxStatus.done, null, paths);
    } on CanceledError {
      try {
        final cc = c ?? (await connect(peer, link)).$1;
        await cc.post('/v1/end', {}, q: {'t': t.id, 'status': 'canceled'});
      } catch (_) {}
      await _finish(t, TxStatus.canceled, null, paths);
    } catch (e) {
      try {
        await c?.post('/v1/end', {}, q: {'t': t.id, 'status': 'failed'});
      } catch (_) {}
      await _finish(t, TxStatus.failed, e is PeerError ? e.message : 'Something went wrong: $e', paths);
    } finally {
      c?.close();
    }
  }

  /// Sends one file through the worker, carrying on from where it stopped if the connection drops.
  Future<PeerRoute> _sendOne(Transfer t, Peer peer, String link, PeerRoute route, int i, String dup) async {
    final f = t.files[i];
    var offset = 0;
    final startDone = t.done;
    final deadline = DateTime.now().add(const Duration(minutes: 10));
    var attempts = 0;
    while (true) {
      if (t.cancelRequested) throw CanceledError();
      final r = await net.upload(
        job: t.id, host: route.host, port: route.port, fingerprint: peer.fingerprint, selfId: me.id, secret: peer.secret,
        query: {'t': t.id, 'i': '$i', 'offset': '$offset', 'dup': dup}, path: f.source, offset: offset, length: f.size - offset,
        hash: t.verify && offset == 0 && t.kind == 'send',
      );
      if (r['canceled'] == true || t.cancelRequested) throw CanceledError();
      final status = r['status'] as int?;
      final body = r['body'] is Map ? r['body'] as Map : const {};
      if (status == 200) {
        if (t.verify && body['skipped'] != true && t.kind == 'send') {
          final mine = r['sha'] as String? ?? await hashFile(f.source);
          if (body['sha'] != mine) {
            if (++attempts > 2) throw PeerError('${p.basename(f.rel)} kept arriving damaged.');
            t.done = startDone;
            offset = 0;
            continue;
          }
        }
        if (body['skipped'] == true) t.skipped++;
        t.sentFiles++;
        if (t.status == TxStatus.reconnecting) t.set(TxStatus.sending);
        return route;
      }
      if (status == 409 || status == 422) {
        if (++attempts > 3) throw PeerError('${p.basename(f.rel)} couldn’t be sent.');
        final have = (body['have'] as num?)?.toInt() ?? 0;
        t.done = startDone + (status == 422 ? 0 : have);
        offset = status == 422 ? 0 : have;
        continue;
      }
      if (status == 410) throw PeerError('${peer.name} stopped the transfer.');
      if (status != null) throw PeerError('${body['error'] ?? 'The other device said no ($status)'}');
      // The connection dropped: find the device again and carry on.
      if (DateTime.now().isAfter(deadline)) throw PeerError('Lost the connection to ${peer.name}.');
      t.set(TxStatus.reconnecting);
      await Future.delayed(const Duration(seconds: 2));
      net.closeClients();
      try {
        final (c, r2) = await connect(peer, link);
        try {
          final have = ((await c.get('/v1/file', q: {'t': t.id, 'i': '$i'}) as Map)['have'] as num).toInt();
          t.done = startDone + have;
          offset = have;
        } finally {
          c.close();
        }
        route = r2;
        t.set(TxStatus.sending);
      } catch (_) {}
    }
  }

  Future<void> _hashAll(Transfer t) async {
    final todo = <SendFile>[];
    for (final f in t.files) {
      f.sha ??= hashes.lookup(f.source, f.size, f.mtime);
      if (f.sha == null) todo.add(f);
    }
    // Hash in batches so progress shows and it can be stopped.
    for (var s = 0; s < todo.length; s += 200) {
      if (t.cancelRequested) throw CanceledError();
      final batch = todo.sublist(s, (s + 200).clamp(0, todo.length));
      final r = await net.hash('${t.id}-hash', [for (final f in batch) f.source]);
      final shas = (r['shas'] as List).cast<String?>();
      for (var k = 0; k < batch.length; k++) {
        final sha = shas[k];
        if (sha == null) throw PeerError('Couldn’t read ${batch[k].source}.');
        batch[k].sha = sha;
        hashes.put(batch[k].source, batch[k].size, batch[k].mtime, sha);
      }
      t.ping();
    }
    await hashes.save();
  }

  void _progressNotification() {
    final t = current;
    if (t == null || !t.active || !settings.notifyProgress) return;
    final what = t.outgoing ? (t.kind == 'backup' ? 'Backing up to ${t.peerName}' : 'Sending to ${t.peerName}') : 'Receiving from ${t.peerName}';
    final left = t.secondsLeft;
    notifier.progress(what, '${t.percent}% · ${sizeText(t.done)} of ${sizeText(t.total)}${left == null ? '' : ' · about ${durationText(left)} left'}', t.percent);
  }

  Future<void> _finish(Transfer t, TxStatus s, [String? err, List<String> paths = const []]) async {
    if (!t.active) return;
    _jobs.remove(t.id);
    t.removeListener(_progressNotification);
    t.set(s, err);
    await notifier.endProgress();
    if (t.kind == 'backup' && t.outgoing) {
      settings.lastBackupError = s == TxStatus.done ? null : (err ?? 'The backup was stopped.');
      if (s == TxStatus.done) settings.lastBackup = DateTime.now();
      await store.saveSettings();
    }
    store.history.insert(
        0,
        HistoryEntry(
          title: t.title, outgoing: t.outgoing, peerId: t.peerId, peerName: t.peerName, when: DateTime.now(), bytes: t.done, total: t.total,
          status: s == TxStatus.done ? 'done' : s == TxStatus.canceled ? 'canceled' : 'failed', backup: t.kind == 'backup', paths: paths,
        ));
    await store.saveHistory();
    await store.savePeers();
    if (s == TxStatus.done) last = t;
    if (settings.notifyDone) {
      if (s == TxStatus.done) {
        await notifier.done(t.outgoing ? (t.kind == 'backup' ? 'Backed up' : 'All done · ${sizeText(t.total)} sent') : 'Received ${sizeText(t.total)}',
            t.outgoing ? 'Everything is on ${t.peerName}${t.verify ? ', every file checked' : ''}.' : 'From ${t.peerName}.');
      } else if (s == TxStatus.failed) {
        await notifier.done('Transfer stopped', err ?? 'Something went wrong.');
      }
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- backup

  List<String> get backupCatIds => settings.backupCats ?? [for (final c in categoriesForThisDevice()) if (c.id != 'music') c.id];

  Future<List<SendFile>> _backupFiles() async {
    final out = <SendFile>[];
    for (final c in categoriesForThisDevice().where((c) => backupCatIds.contains(c.id))) {
      for (final f in await listFiles(c.roots, only: c.only)) {
        out.add(SendFile(f.path, '${c.name}/${f.rel}', f.size, f.mtime, orig: f.path));
      }
    }
    final have = {for (final f in out) f.source};
    for (final f in await listFiles(settings.backupFolders)) {
      if (have.add(f.path)) out.add(SendFile(f.path, 'Folders/${f.rel}', f.size, f.mtime, orig: f.path));
    }
    return out;
  }

  /// Told about files that arrived, and which device sent them.
  void Function(List<String> paths, String from)? onReceived;

  /// Every folder backups cover.
  List<String> get backupRoots => [
        for (final c in categoriesForThisDevice())
          if (backupCatIds.contains(c.id)) ...c.roots,
        ...settings.backupFolders,
      ];

  /// The backed-up folder [dir] is (or is in), or null.
  String? backupRootOf(String dir) => backupRoots.where((r) => p.equals(r, dir) || p.isWithin(r, dir)).firstOrNull;

  /// "Back up this folder". A folder inside a backed-up one can't be left out on its own.
  Future<void> setFolderBackup(String dir, bool on) async {
    final s = settings;
    if (on) {
      final cat = categoriesForThisDevice().where((c) => c.only == null && c.roots.length == 1 && p.equals(c.roots.first, dir)).firstOrNull;
      s.backupFolders.removeWhere((f) => p.equals(f, dir) || p.isWithin(dir, f));
      if (cat != null) {
        s.backupCats = {...backupCatIds, cat.id}.toList();
      } else {
        s.backupFolders.add(dir);
      }
    } else {
      s.backupFolders.removeWhere((f) => p.equals(f, dir));
      final off = {for (final c in categoriesForThisDevice()) if (c.roots.any((r) => p.equals(r, dir))) c.id};
      if (off.isNotEmpty) s.backupCats = backupCatIds.where((c) => !off.contains(c)).toList();
    }
    await save();
  }

  /// Earlier versions of one file, from backups kept in folders and drives: newest first,
  /// one per change. Backups on other devices are restored from Settings › Backup.
  Future<List<FileVersion>> versionsOf(String path) async {
    final out = <FileVersion>[];
    final seen = <String>{};
    for (final pl in settings.backupPlaces.where((b) => b.type == 'folder')) {
      final repo = BackupRepo(pl.id, me.id);
      for (final snap in (await repo.snapshots()).reversed) {
        for (final i in await repo.items(snap.name)) {
          final o = repo.object(i.sha);
          if (p.equals(i.orig, path) && seen.add(i.sha) && await o.exists()) out.add(FileVersion(snap.when, pl.name, o.path, i.size));
        }
      }
    }
    return out..sort((a, b) => b.when.compareTo(a.when));
  }

  /// Backs up to the first place that works: a linked device or a folder.
  Future<Transfer?> backupNow({BackupPlace? place}) async {
    if (backingUp) return current;
    final places = place == null ? settings.backupPlaces : [place];
    if (places.isEmpty) return null;
    backingUp = true;
    notifyListeners();
    try {
      final files = await _backupFiles();
      for (final pl in places) {
        if (pl.type == 'device') {
          final peer = store.peers[pl.id];
          if (peer == null) continue;
          if (places.length > 1 && !isOnline(peer.id)) continue;
          return await _send(peer, files, kind: 'backup', title: 'Backup', link: 'auto');
        } else if (pl.type == 'cloud') {
          final at = _cloudAt(pl);
          if (at == null) continue;
          return _backupToCloud(pl, at, files);
        } else {
          if (places.length > 1 && !Directory(pl.id).existsSync()) continue;
          return await _backupToFolder(pl, files);
        }
      }
      settings.lastBackupError = places.length == 1 ? '${places.first.name} isn’t reachable.' : 'None of your backup places are reachable.';
      await store.saveSettings();
      return null;
    } finally {
      backingUp = false;
      notifyListeners();
    }
  }

  @visibleForTesting
  Future<Transfer> backupFilesForTest(Peer peer, List<SendFile> files) => _send(peer, files, kind: 'backup', title: 'Backup', link: 'auto');
  @visibleForTesting
  Future<Transfer> backupToFolderForTest(BackupPlace pl, List<SendFile> files) => _backupToFolder(pl, files);

  Transfer _localJob(String peerId, String peerName, String kind, bool outgoing, List<SendFile> files) {
    final t = Transfer(id: randomId(), outgoing: outgoing, kind: kind, peerId: peerId, peerName: peerName, title: kind == 'backup' ? 'Backup' : 'Restore', link: 'folder');
    t.setFiles(files);
    t.onControl = (a) => a == 'pause' ? net.pause(t.id) : a == 'resume' ? net.resume(t.id) : net.cancel(t.id);
    current = t;
    _jobs[t.id] = t;
    t.addListener(_progressNotification);
    notifyListeners();
    return t;
  }

  Transfer _backupToCloud(BackupPlace pl, CloudBackup at, List<SendFile> files) {
    final t = _localJob('cloud:${pl.id}', pl.name, 'backup', true, files)..onControl = (_) {};
    () async {
      try {
        t.set(TxStatus.preparing);
        await _hashAll(t);
        if (t.cancelRequested) throw CanceledError();
        t.set(TxStatus.sending);
        await at.run(
          [for (final f in t.files) BackupItem(f.rel, f.orig ?? f.source, f.size, f.mtime, f.sha!)],
          {for (final f in t.files) f.sha!: f.source},
          w: _cloudWire(t, at),
          onHad: t.progress,
          deviceName: settings.deviceName,
        );
        await _finish(t, TxStatus.done);
      } on CanceledError {
        await _finish(t, TxStatus.canceled);
      } on CloudCanceled {
        await _finish(t, TxStatus.canceled);
      } catch (e) {
        await _finish(t, TxStatus.failed, e is CloudError ? e.message : 'Backup failed: $e');
      }
    }();
    return t;
  }

  Wire _cloudWire(Transfer t, CloudBackup at) => at.wire(
    onBytes: t.progress,
    gate: () async {
      await t.gate();
      if (t.cancelRequested) throw const CloudCanceled();
    },
  );

  Future<Transfer> _backupToFolder(BackupPlace pl, List<SendFile> files) async {
    final t = _localJob('folder:${pl.id}', pl.name, 'backup', true, files);
    () async {
      try {
        if (!Directory(pl.id).existsSync()) throw PeerError('${pl.name} isn’t plugged in or can’t be opened.');
        final repo = BackupRepo(pl.id, me.id);
        await repo.init(settings.deviceName);
        t.set(TxStatus.preparing);
        await _hashAll(t);
        t.set(TxStatus.sending);
        final seen = <String>{};
        final copies = <Map>[];
        for (final f in t.files) {
          if (seen.add(f.sha!) && !repo.object(f.sha!).existsSync()) {
            copies.add({'src': f.source, 'dst': repo.object(f.sha!).path});
          } else {
            t.progress(f.size);
          }
        }
        final r = await net.copy(t.id, copies);
        if (r['canceled'] == true || t.cancelRequested) throw CanceledError();
        if (r['error'] != null) throw PeerError('Backup failed: ${r['error']}');
        await repo.writeSnapshot(DateTime.now(), [for (final f in t.files) BackupItem(f.rel, f.orig ?? f.source, f.size, f.mtime, f.sha!)]);
        await repo.prune();
        await _finish(t, TxStatus.done);
      } on CanceledError {
        await _finish(t, TxStatus.canceled);
      } catch (e) {
        await _finish(t, TxStatus.failed, e is PeerError ? e.message : 'Backup failed: $e');
      }
    }();
    return t;
  }

  /// Runs the daily automatic backup if it's due. Missed days catch up when the app opens.
  Future<void> maybeAutoBackup() async {
    if (!settings.autoBackup || settings.backupPlaces.isEmpty || backingUp) return;
    if (current != null && current!.active) return;
    final lastB = settings.lastBackup;
    if (lastB != null && DateTime.now().difference(lastB) < const Duration(hours: 22)) return;
    final reachable = settings.backupPlaces.any((pl) => pl.type == 'folder' ? Directory(pl.id).existsSync() : pl.type == 'cloud' ? _cloudAt(pl) != null : isOnline(pl.id));
    if (!reachable) return;
    await backupNow();
  }

  /// Lists the backups of this device kept at a place.
  Future<List<Snapshot>> snapshotsAt(BackupPlace pl) async {
    if (pl.type == 'folder') return BackupRepo(pl.id, me.id).snapshots();
    if (pl.type == 'cloud') return await _cloudAt(pl)?.snapshots() ?? const [];
    final peer = store.peers[pl.id];
    if (peer == null) return [];
    final (c, _) = await connect(peer, 'auto');
    try {
      return [for (final j in await c.get('/v1/backups') as List) Snapshot.fromJson(j)];
    } finally {
      c.close();
    }
  }

  Future<Map<String, int>> groupsAt(BackupPlace pl, String snapshot) async {
    if (pl.type != 'device') {
      final g = <String, int>{};
      for (final it in pl.type == 'cloud' ? await _cloudAt(pl)!.items(snapshot) : await BackupRepo(pl.id, me.id).items(snapshot)) {
        final top = it.rel.split('/').first;
        g[top] = (g[top] ?? 0) + it.size;
      }
      return g;
    }
    final peer = store.peers[pl.id]!;
    final (c, _) = await connect(peer, 'auto');
    try {
      return Map<String, int>.from((await c.get('/v1/backup-groups', q: {'snapshot': snapshot}) as Map).map((k, v) => MapEntry('$k', (v as num).toInt())));
    } finally {
      c.close();
    }
  }

  /// Puts a backup back. Files that are newer on this device are kept.
  Future<Transfer?> restore(BackupPlace pl, String snapshot, {Set<String>? groups}) async {
    if (pl.type == 'device') {
      final peer = store.peers[pl.id]!;
      _expectRestore.add(peer.id);
      final (c, _) = await connect(peer, 'auto');
      try {
        await c.post('/v1/restore', {'snapshot': snapshot, if (groups != null) 'groups': groups.toList()});
      } finally {
        c.close();
      }
      return null; // it arrives as an incoming transfer
    }
    if (pl.type == 'cloud') return _restoreFromCloud(pl, _cloudAt(pl)!, snapshot, groups);
    final repo = BackupRepo(pl.id, me.id);
    final items = (await repo.items(snapshot)).where((i) => groups == null || groups.contains(i.rel.split('/').first)).toList();
    final files = [for (final i in items) SendFile(repo.object(i.sha).path, i.rel, i.size, i.mtime, sha: i.sha, orig: i.orig)];
    final t = _localJob('folder:${pl.id}', pl.name, 'restore', false, files);
    t.set(TxStatus.sending);
    () async {
      try {
        final bases = {for (final k in FileKind.values) k.name: await _receiveBase(k.name)};
        final copies = [for (final f in files) {'src': f.source, 'dst': _destFor({'rel': f.rel, 'orig': f.orig}, 'restore', bases), 'mtime': f.mtime}];
        final r = await net.copy(t.id, copies, skipIfNewer: true);
        if (r['canceled'] == true || t.cancelRequested) throw CanceledError();
        if (r['error'] != null) throw PeerError('Restore failed: ${r['error']}');
        t.skipped = (r['skipped'] as List).length;
        await Sys.mediaScan([for (final i in (r['done'] as List).cast<int>()) copies[i]['dst'] as String]);
        await _finish(t, TxStatus.done);
      } on CanceledError {
        await _finish(t, TxStatus.canceled);
      } catch (e) {
        await _finish(t, TxStatus.failed, e is PeerError ? e.message : 'Restore failed: $e');
      }
    }();
    return t;
  }

  Future<Transfer> _restoreFromCloud(BackupPlace pl, CloudBackup at, String snapshot, Set<String>? groups) async {
    final items = (await at.items(snapshot)).where((i) => groups == null || groups.contains(i.rel.split('/').first)).toList();
    final t = _localJob('cloud:${pl.id}', pl.name, 'restore', false, [for (final i in items) SendFile('', i.rel, i.size, i.mtime, sha: i.sha, orig: i.orig)])..onControl = (_) {};
    t.set(TxStatus.sending);
    () async {
      try {
        final bases = {for (final k in FileKind.values) k.name: await _receiveBase(k.name)};
        final done = <String>[];
        for (final i in items) {
          final to = File(_destFor({'rel': i.rel, 'orig': i.orig}, 'restore', bases)), st = await to.stat();
          final there = st.type != FileSystemEntityType.notFound, mtime = DateTime.fromMillisecondsSinceEpoch(i.mtime);
          // What's newer here stays, and what's the same needs no download.
          if (there && (st.modified.isAfter(mtime) || st.size == i.size && st.modified.difference(mtime).inSeconds.abs() < 2)) {
            t.skipped++;
            t.progress(i.size);
            continue;
          }
          await to.parent.create(recursive: true);
          final part = File('${to.path}.ffpart');
          try {
            await at.fetch(i.sha, part, _cloudWire(t, at));
            if (await hashFile(part.path) != i.sha) throw const CloudError('A file of this backup arrived damaged.');
            await part.setLastModified(mtime);
            await part.rename(to.path);
          } finally {
            if (await part.exists()) await part.delete();
          }
          done.add(to.path);
        }
        await Sys.mediaScan(done);
        await _finish(t, TxStatus.done);
      } on CloudCanceled {
        await _finish(t, TxStatus.canceled);
      } catch (e) {
        await _finish(t, TxStatus.failed, e is CloudError ? e.message : 'Restore failed: $e');
      }
    }();
    return t;
  }

  /// Stops what's running. What already arrived is kept.
  Future<void> cancel(Transfer t) async {
    t.cancel();
    if (!t.outgoing && t.link != 'folder') {
      final inc = _incoming.remove(t.id);
      if (inc != null) {
        for (var i = 0; i < inc.items.length; i++) {
          try {
            final f = File(_partPath(inc, i));
            if (f.existsSync()) f.deleteSync();
          } catch (_) {}
        }
        await _finish(t, TxStatus.canceled);
      }
    }
  }

  void clearLast() {
    last = null;
    notifyListeners();
  }

  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _backupTimer?.cancel();
    discovery.goodbye();
    discovery.dispose();
    usb.dispose();
    super.dispose();
  }
}
