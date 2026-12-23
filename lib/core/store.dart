import 'dart:convert';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'look.dart';
import 'util.dart';

export 'look.dart' show ThemeSettings;

/// This device: a random id and a self-signed TLS certificate. Other devices pin the
/// certificate's SHA-256 once the 6-digit code has been checked.
class Identity {
  final String id;
  final String certPem;
  final String keyPem;
  late final String fingerprint = sha256.convert(CryptoUtils.getBytesFromPEMString(certPem)).toString();

  Identity(this.id, this.certPem, this.keyPem);

  static Identity create() {
    final kp = CryptoUtils.generateEcKeyPair(curve: 'prime256v1');
    final priv = kp.privateKey as ECPrivateKey, pub = kp.publicKey as ECPublicKey;
    final csr = X509Utils.generateEccCsrPem({'CN': 'FluidTransfer'}, priv, pub);
    final cert = X509Utils.generateSelfSignedCertificate(priv, csr, 36500);
    return Identity(randomId(), cert, CryptoUtils.encodeEcPrivateKeyToPem(priv));
  }

  Map<String, dynamic> toJson() => {'id': id, 'cert': certPem, 'key': keyPem};
  static Identity fromJson(Map j) => Identity(j['id'], j['cert'], j['key']);
}

/// A device this one has checked a code with. Both sides keep the same shared key.
class Peer {
  String id;
  String name;
  String kind; // phone | computer
  String os;
  String fingerprint;
  String secret;
  int port;
  List<String> addresses;
  DateTime? lastSeen;
  List<String>? lastPicks; // category ids picked last time for this device

  Peer({required this.id, required this.name, required this.kind, required this.os, required this.fingerprint, required this.secret, this.port = 47821, List<String>? addresses, this.lastSeen, this.lastPicks})
      : addresses = addresses ?? [];

  Map<String, dynamic> toJson() => {
        'id': id, 'name': name, 'kind': kind, 'os': os, 'fp': fingerprint, 'secret': secret, 'port': port,
        'addresses': addresses, 'lastSeen': lastSeen?.toIso8601String(), 'lastPicks': lastPicks,
      };
  static Peer fromJson(Map j) => Peer(
        id: j['id'], name: j['name'], kind: j['kind'] ?? 'computer', os: j['os'] ?? '', fingerprint: j['fp'], secret: j['secret'],
        port: j['port'] ?? 47821, addresses: List<String>.from(j['addresses'] ?? const []),
        lastSeen: j['lastSeen'] == null ? null : DateTime.tryParse(j['lastSeen']),
        lastPicks: j['lastPicks'] == null ? null : List<String>.from(j['lastPicks']),
      );
}

class HistoryEntry {
  final String title;
  final bool outgoing;
  final String peerId;
  final String peerName;
  final DateTime when;
  final int bytes;
  final int total;
  final String status; // done | canceled | failed
  final bool backup;
  final List<String> paths; // what was sent (for Resend), outgoing only

  HistoryEntry({required this.title, required this.outgoing, required this.peerId, required this.peerName, required this.when, required this.bytes, required this.total, required this.status, this.backup = false, this.paths = const []});

  Map<String, dynamic> toJson() => {
        'title': title, 'out': outgoing, 'peerId': peerId, 'peerName': peerName, 'when': when.toIso8601String(),
        'bytes': bytes, 'total': total, 'status': status, 'backup': backup, 'paths': paths,
      };
  static HistoryEntry fromJson(Map j) => HistoryEntry(
        title: j['title'], outgoing: j['out'], peerId: j['peerId'] ?? '', peerName: j['peerName'] ?? '', when: DateTime.parse(j['when']),
        bytes: j['bytes'] ?? 0, total: j['total'] ?? 0, status: j['status'] ?? 'done', backup: j['backup'] ?? false,
        paths: List<String>.from(j['paths'] ?? const []),
      );
}

/// Where backups go: a linked device, or a folder (a USB drive, an SD card, a network share).
class BackupPlace {
  final String type; // device | folder
  final String id; // peer id or folder path
  final String name;
  BackupPlace(this.type, this.id, this.name);
  Map<String, dynamic> toJson() => {'type': type, 'id': id, 'name': name};
  static BackupPlace fromJson(Map j) => BackupPlace(j['type'], j['id'], j['name']);
}

class Settings {
  String deviceName = '';
  bool onboarded = false;
  String method = 'ask'; // ask | auto | wifi | usb | tether | manual
  bool discoverable = true;
  bool autoAccept = true;
  String dup = 'ask'; // ask | skip | both | replace
  bool verify = true;
  bool keepDates = true;
  bool freeUp = false;
  String save = 'sort'; // sort | one
  String? saveFolder;
  bool autoBackup = true;
  List<BackupPlace> backupPlaces = [];
  List<String>? backupCats;
  DateTime? lastBackup;
  String? lastBackupError;
  ThemeSettings theme = ThemeSettings();
  bool notifyProgress = true;
  bool notifyDone = true;

  /// New versions: ask before downloading, download first and then ask, or don't look.
  String updates = 'ask'; // ask | auto | off
  String? updateAsked; // the version last asked about
  String? updatingTo; // set while installing, looked at on the next start
  DateTime? lastUpdateCheck;
  Set<String> checklist = {};

  /// Folders backed up besides the categories: "Back up this folder" in the Details pane.
  List<String> backupFolders = [];

  /// What a right-click opens: the app's menu, or the system's.
  String rightClick = 'app'; // app | system
  String winMenu = 'auto'; // auto | new | classic, on Windows 11
  String propsOpens = 'app'; // app | system

  /// Archives open like folders; and what happens after Extract all.
  bool arcFolders = true;
  String arcAfter = 'open'; // open | stay | trash

  /// Drives and network places: look by themselves, show new drives, connect again at start.
  bool driveAuto = true, driveOpen = false, netAuto = true, netReconnect = true;

  /// Drives added by hand (see `DrivePin`).
  List<Map<String, dynamic>> drives = [];

  /// Network places kept in the sidebar (see `NetPlace`); passwords are in the keychain.
  List<Map<String, dynamic>> places = [];

  /// Cloud accounts and upload settings (see `CloudService`); passwords are in the keychain.
  Map<String, dynamic> cloud = {};

  /// Remembered "Open with" choices, by file, extension and kind (see `OpenChoices`).
  Map<String, dynamic> openWith = {};

  /// Folders that keep themselves organized (see `OrganizeRule`).
  List<Map<String, dynamic>> organize = [];

  /// Features turned off in Settings › Features: send, backup, cloud, auto, osmenu.
  Set<String> featuresOff = {};

  /// The file manager's view choices: view, sort, hidden files, details pane, icon size.
  Map<String, dynamic> fm = {};

  bool feature(String id) => !featuresOff.contains(id);

  Map<String, dynamic> toJson() => {
        'deviceName': deviceName, 'onboarded': onboarded, 'method': method, 'discoverable': discoverable, 'autoAccept': autoAccept,
        'dup': dup, 'verify': verify, 'keepDates': keepDates, 'freeUp': freeUp, 'save': save, 'saveFolder': saveFolder,
        'autoBackup': autoBackup, 'backupPlaces': backupPlaces.map((b) => b.toJson()).toList(), 'backupCats': backupCats,
        'lastBackup': lastBackup?.toIso8601String(), 'lastBackupError': lastBackupError, 'theme': theme.toJson(),
        'notifyProgress': notifyProgress, 'notifyDone': notifyDone, 'updates': updates, 'updateAsked': updateAsked, 'updatingTo': updatingTo,
        'lastUpdateCheck': lastUpdateCheck?.toIso8601String(), 'checklist': checklist.toList(),
        'featuresOff': featuresOff.toList(), 'fm': fm, 'backupFolders': backupFolders, 'rightClick': rightClick, 'winMenu': winMenu,
        'propsOpens': propsOpens, 'arcFolders': arcFolders, 'arcAfter': arcAfter, 'openWith': openWith, 'organize': organize,
        'driveAuto': driveAuto, 'driveOpen': driveOpen, 'netAuto': netAuto, 'netReconnect': netReconnect, 'places': places, 'drives': drives, 'cloud': cloud,
      };

  static Settings fromJson(Map j) {
    final s = Settings();
    s.deviceName = j['deviceName'] ?? '';
    s.onboarded = j['onboarded'] ?? false;
    s.method = j['method'] ?? 'ask';
    s.discoverable = j['discoverable'] ?? true;
    s.autoAccept = j['autoAccept'] ?? true;
    s.dup = j['dup'] ?? 'ask';
    s.verify = j['verify'] ?? true;
    s.keepDates = j['keepDates'] ?? true;
    s.freeUp = j['freeUp'] ?? false;
    s.save = j['save'] ?? 'sort';
    s.saveFolder = j['saveFolder'];
    s.autoBackup = j['autoBackup'] ?? true;
    s.backupPlaces = [for (final b in (j['backupPlaces'] as List? ?? const [])) BackupPlace.fromJson(b)];
    s.backupCats = j['backupCats'] == null ? null : List<String>.from(j['backupCats']);
    s.lastBackup = j['lastBackup'] == null ? null : DateTime.tryParse(j['lastBackup']);
    s.lastBackupError = j['lastBackupError'];
    s.theme = ThemeSettings.fromJson(j['theme'] ?? const {});
    s.notifyProgress = j['notifyProgress'] ?? true;
    s.notifyDone = j['notifyDone'] ?? true;
    s.updates = j['updates'] ?? 'ask';
    s.updateAsked = j['updateAsked'];
    s.updatingTo = j['updatingTo'];
    s.lastUpdateCheck = j['lastUpdateCheck'] == null ? null : DateTime.tryParse(j['lastUpdateCheck']);
    s.checklist = Set<String>.from(j['checklist'] ?? const ['connect']);
    s.featuresOff = Set<String>.from(j['featuresOff'] ?? const []);
    s.fm = Map<String, dynamic>.from(j['fm'] ?? const {});
    s.backupFolders = List<String>.from(j['backupFolders'] ?? const []);
    s.rightClick = j['rightClick'] ?? 'app';
    s.winMenu = j['winMenu'] ?? 'auto';
    s.propsOpens = j['propsOpens'] ?? 'app';
    s.arcFolders = j['arcFolders'] ?? true;
    s.arcAfter = j['arcAfter'] ?? 'open';
    s.openWith = Map<String, dynamic>.from(j['openWith'] ?? const {});
    s.driveAuto = j['driveAuto'] ?? true;
    s.driveOpen = j['driveOpen'] ?? false;
    s.netAuto = j['netAuto'] ?? true;
    s.netReconnect = j['netReconnect'] ?? true;
    s.places = [for (final r in j['places'] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
    s.cloud = Map<String, dynamic>.from(j['cloud'] ?? const {});
    s.drives = [for (final r in j['drives'] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
    s.organize = [for (final r in j['organize'] as List? ?? const []) Map<String, dynamic>.from(r as Map)];
    return s;
  }
}

/// Everything FluidFiles keeps on disk, as small JSON files in the app's own folder.
class Store {
  late final Directory dir;
  late Identity identity;
  late Settings settings;
  final Map<String, Peer> peers = {};
  final List<HistoryEntry> history = [];

  /// [override] puts the state somewhere else (used by tests).
  Future<void> load({String? override}) async {
    dir = Directory(override ?? p.join((await getApplicationSupportDirectory()).path, 'state'));
    await dir.create(recursive: true);
    final idFile = File(p.join(dir.path, 'identity.json'));
    if (await idFile.exists()) {
      identity = Identity.fromJson(jsonDecode(await idFile.readAsString()));
    } else {
      identity = Identity.create();
      await _writePrivate(idFile, jsonEncode(identity.toJson()));
    }
    settings = Settings.fromJson(await _read('settings.json') ?? const {});
    for (final j in (await _read('peers.json') as List? ?? const [])) {
      final peer = Peer.fromJson(j);
      peers[peer.id] = peer;
    }
    for (final j in (await _read('history.json') as List? ?? const [])) {
      history.add(HistoryEntry.fromJson(j));
    }
  }

  Future<dynamic> _read(String name) async {
    try {
      final f = File(p.join(dir.path, name));
      if (!await f.exists()) return null;
      return jsonDecode(await f.readAsString());
    } catch (_) {
      return null;
    }
  }

  /// Per file: what's waiting to be written, and the write that will do it. Two saves of one
  /// file never overlap, and many quick saves (a slider) become one.
  final _waiting = <String, String>{};
  final _writing = <String, Future<void>>{};
  final _next = <String, Future<void>>{};

  Future<void> _writePrivate(File f, String text) {
    final path = f.path, queued = _waiting.containsKey(path);
    _waiting[path] = text;
    if (queued) return _next[path]!;
    Future<void> run(Future<void>? before) async {
      if (before != null) await before.catchError((_) {});
      final now = _write(f, _waiting.remove(path)!);
      _writing[path] = now;
      try {
        await now;
      } finally {
        if (_writing[path] == now) _writing.remove(path);
      }
    }

    return _next[path] = run(_writing[path]);
  }

  Future<void> _write(File f, String text) async {
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    if (!Platform.isWindows) {
      try {
        await Process.run('chmod', ['600', tmp.path]);
      } catch (_) {}
    }
    await tmp.rename(f.path);
  }

  Future<void> saveSettings() => _writePrivate(File(p.join(dir.path, 'settings.json')), jsonEncode(settings.toJson()));
  Future<void> savePeers() => _writePrivate(File(p.join(dir.path, 'peers.json')), jsonEncode(peers.values.map((e) => e.toJson()).toList()));
  Future<void> saveHistory() {
    if (history.length > 300) history.removeRange(300, history.length);
    return _writePrivate(File(p.join(dir.path, 'history.json')), jsonEncode(history.map((e) => e.toJson()).toList()));
  }
}
