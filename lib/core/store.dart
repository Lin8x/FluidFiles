import 'dart:convert';
import 'dart:io';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'util.dart';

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

class ThemeSettings {
  String wall; // black | dark | light | system
  String preset; // fluid | aurora | ... | custom
  int primary;
  int second;
  int corners; // 0 square, 1 soft, 2 round
  int textScale; // percent
  bool calm;

  ThemeSettings({this.wall = 'black', this.preset = 'fluid', this.primary = 0xFF0A84FF, this.second = 0xFF64D2FF, this.corners = 2, this.textScale = 100, this.calm = false});

  Map<String, dynamic> toJson() => {'wall': wall, 'preset': preset, 'p': primary, 'aq': second, 'corners': corners, 'text': textScale, 'calm': calm};
  static ThemeSettings fromJson(Map j) => ThemeSettings(
      wall: j['wall'] ?? 'black', preset: j['preset'] ?? 'fluid', primary: j['p'] ?? 0xFF0A84FF, second: j['aq'] ?? 0xFF64D2FF,
      corners: j['corners'] ?? 2, textScale: j['text'] ?? 100, calm: j['calm'] ?? false);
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
  bool checkUpdates = true;
  DateTime? lastUpdateCheck;
  Set<String> checklist = {};

  /// Computers open in the file manager (the approved mockup in `mockups/files/`).
  bool fileManager = true;

  /// Features turned off in Settings › Features: send, convert, backup, encrypt, auto.
  Set<String> featuresOff = {};

  /// The file manager's view choices: view, sort, hidden files, details pane, icon size.
  Map<String, dynamic> fm = {};

  bool feature(String id) => !featuresOff.contains(id);

  Map<String, dynamic> toJson() => {
        'deviceName': deviceName, 'onboarded': onboarded, 'method': method, 'discoverable': discoverable, 'autoAccept': autoAccept,
        'dup': dup, 'verify': verify, 'keepDates': keepDates, 'freeUp': freeUp, 'save': save, 'saveFolder': saveFolder,
        'autoBackup': autoBackup, 'backupPlaces': backupPlaces.map((b) => b.toJson()).toList(), 'backupCats': backupCats,
        'lastBackup': lastBackup?.toIso8601String(), 'lastBackupError': lastBackupError, 'theme': theme.toJson(),
        'notifyProgress': notifyProgress, 'notifyDone': notifyDone, 'checkUpdates': checkUpdates,
        'lastUpdateCheck': lastUpdateCheck?.toIso8601String(), 'checklist': checklist.toList(),
        'fileManager': fileManager, 'featuresOff': featuresOff.toList(), 'fm': fm,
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
    s.checkUpdates = j['checkUpdates'] ?? true;
    s.lastUpdateCheck = j['lastUpdateCheck'] == null ? null : DateTime.tryParse(j['lastUpdateCheck']);
    s.checklist = Set<String>.from(j['checklist'] ?? const ['connect']);
    s.fileManager = j['fileManager'] ?? true;
    s.featuresOff = Set<String>.from(j['featuresOff'] ?? const []);
    s.fm = Map<String, dynamic>.from(j['fm'] ?? const {});
    return s;
  }
}

/// Everything FluidTransfer keeps on disk, as small JSON files in the app's own folder.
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

  Future<void> _writePrivate(File f, String text) async {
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
