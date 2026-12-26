import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'pgp.dart';
import 'store.dart';
import 'update_install.dart';

export 'update_install.dart' show Install, InstallKind, Installed, UpdateError;

/// The public half of the key releases are signed with (docs/release-signing-key.asc).
const releaseKey = '''
-----BEGIN PGP PUBLIC KEY BLOCK-----

mDMEax66lhYJKwYBBAHaRw8BAQdAVHK5IgdkpYeCQ5jtR+95Lb+UaRrxbW5HR3Br
aGXF90C0NkZsdWlkVHJhbnNmZXIgcmVsZWFzZSBzaWduaW5nIDxsaW44eC5naXRo
dWJAZ21haWwuY29tPoiQBBMWCgA4FiEEOKevm7OPIQw1NLVjK8WujUTC+3AFAmse
upYCGwMFCwkIBwIGFQoJCAsCBBYCAwECHgECF4AACgkQK8WujUTC+3Bj/QD9HqdH
6fVgfkauclrZg+A1X9cWuxo4KhjMN0pPeG8KmhkA/1zphupCvCaTU081ZE0Net8M
0UMew8i/IzNU81OzEYAM
=qxvn
-----END PGP PUBLIC KEY BLOCK-----
''';

const releasesPage = 'https://github.com/Lin8x/FluidFiles/releases';

/// Whether version [a] is newer than [b].
bool isNewer(String a, String b) {
  List<int> parts(String s) => [for (final x in s.split(RegExp('[.+-]')).take(3)) int.tryParse(x) ?? 0];
  final x = parts(a), y = parts(b);
  for (var i = 0; i < 3; i++) {
    final m = i < x.length ? x[i] : 0, n = i < y.length ? y[i] : 0;
    if (m != n) return m > n;
  }
  return false;
}

/// The release notes as short plain lines, without the table of downloads.
List<String> notesOf(String body) {
  final out = <String>[];
  for (final raw in const LineSplitter().convert(body)) {
    if (raw.startsWith('#')) break;
    final line = raw.trim().replaceAll('**', '').replaceAll('`', '');
    if (raw.startsWith('- ') || raw.startsWith('* ')) {
      out.add(line.substring(2));
    } else if (line.isNotEmpty && raw.startsWith(' ') && out.isNotEmpty) {
      out.last = '${out.last} $line';
    }
  }
  return out;
}

class Release {
  final String version, page;
  final List<String> notes;
  const Release(this.version, this.page, this.notes);
}

enum UpdateStage { idle, checking, latest, available, downloading, ready, installing, permission, failed }

/// Updates from inside the app: looks for a new release, downloads the file for this copy,
/// checks it against the signed SHA256SUMS, and installs it.
class Updates extends ChangeNotifier {
  Updates({
    required this.version,
    this.api = 'https://api.github.com/repos/Lin8x/FluidFiles/releases/latest',
    this.page = '$releasesPage/latest',
    this.files = '$releasesPage/download',
    this.key = releaseKey,
  });

  final String version, api, page, files, key;

  Settings _settings = Settings();
  Future<void> Function() _save = () async {};
  Install install = const Install(InstallKind.none, '', '');
  Directory? _dir;

  UpdateStage stage = UpdateStage.idle;
  Release? release;

  /// 0 to 1 while downloading.
  double progress = 0;
  String? error;

  /// The checked download, while [stage] is ready.
  String? _file;

  /// The version this start came from an update to: it worked, or it didn't.
  String? updated, notUpdated;

  /// Says why now is a bad time to close the app, if it is.
  String? Function() busy = () => null;

  /// Whether downloads should wait for a better network.
  Future<bool> Function() metered = () async => false;

  Timer? _timer;

  bool get canInstall => install.kind != InstallKind.none;

  /// Someone pressed Check for updates, so the answer opens the window whatever was said before.
  bool _pressed = false;

  /// Whether to ask about [release] now: once for each version, or when someone asked to look.
  bool get shouldAsk => (_pressed || _settings.updates != 'off') && (stage == UpdateStage.available || stage == UpdateStage.ready) && _settings.updateAsked != release?.version;

  void _to(UpdateStage s, [String? e]) {
    stage = s;
    error = e;
    notifyListeners();
  }

  /// [dir] is where downloads wait. With [run], looks for updates at the start and while it's open.
  Future<void> start({required Settings settings, required Future<void> Function() save, Install? install, Directory? dir, bool run = true}) async {
    _settings = settings;
    _save = save;
    this.install = install ?? await Install.find();
    // On Android only the app's cache can be handed to the installer.
    final d = _dir = dir ?? Directory(p.join((Platform.isAndroid ? await getTemporaryDirectory() : await getApplicationSupportDirectory()).path, 'update'));
    final to = settings.updatingTo;
    if (to != null) {
      isNewer(to, version) ? notUpdated = to : updated = to;
      settings.updatingTo = null;
      // It didn't get installed (closed Android's window, say): offer it again.
      if (notUpdated != null) settings.updateAsked = null;
      await save();
    }
    if (notUpdated == null && await d.exists()) await d.delete(recursive: true).catchError((_) => d);
    if (!run) return;
    // Not while the app is still opening.
    _timer = Timer(const Duration(seconds: 5), () {
      unawaited(checkIfDue(const Duration(minutes: 10)));
      _timer = Timer.periodic(const Duration(hours: 1), (_) => checkIfDue());
    });
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stop?.call();
    super.dispose();
  }

  /// Looks again if the last look was longer ago than [every].
  Future<void> checkIfDue([Duration every = const Duration(hours: 6)]) async {
    final last = _settings.lastUpdateCheck;
    if (_dir == null) return; // not started
    if (_settings.updates == 'off' || last != null && DateTime.now().difference(last).abs() < every) return;
    if (stage == UpdateStage.checking || stage.index >= UpdateStage.downloading.index && stage != UpdateStage.failed) return;
    await check(quiet: true);
    if (stage == UpdateStage.available && _settings.updates == 'auto' && canInstall && !await metered()) await download(quiet: true);
  }

  /// Asks GitHub for the newest release. [quiet] doesn't show that it couldn't.
  Future<void> check({bool quiet = false}) async {
    if (!quiet) {
      _pressed = true;
      _settings.updateAsked = null;
    }
    _to(UpdateStage.checking);
    final c = _client();
    try {
      var tag = '', body = '';
      try {
        final j = jsonDecode(utf8.decode(await _get(c, api, 4 << 20))) as Map;
        (tag, body) = ('${j['tag_name'] ?? ''}', '${j['body'] ?? ''}');
      } catch (_) {
        // GitHub allows few of these for each address, and a VPN shares its address with many
        // people. The release page has no such limit; its redirect says the version.
        tag = await _latestTag(c, page);
      }
      final v = tag.replaceFirst('v', '');
      if (!RegExp(r'^\d+\.\d+\.\d+$').hasMatch(v)) throw const FormatException('No version');
      _settings.lastUpdateCheck = DateTime.now();
      await _save();
      if (isNewer(v, version)) {
        release = Release(v, '$releasesPage/tag/v$v', notesOf(body));
        _to(UpdateStage.available);
      } else {
        release = null;
        _to(UpdateStage.latest);
      }
    } catch (_) {
      release = null;
      quiet ? _to(UpdateStage.idle) : _to(UpdateStage.failed, 'Couldn’t check right now. Are you online?');
    } finally {
      c.close(force: true);
    }
  }

  /// Don't ask about this version again. It stays in Settings.
  Future<void> later() async {
    _pressed = false;
    _settings.updateAsked = release?.version;
    await _save();
    notifyListeners();
  }

  void Function()? _stop;

  /// Downloads and checks [release] on a background isolate. True when it's ready to install.
  Future<bool> download({bool quiet = false}) async {
    final r = release, name = r == null ? null : install.asset(r.version), dir = _dir;
    if (r == null || name == null || dir == null) return false;
    progress = 0;
    _to(UpdateStage.downloading);
    final port = ReceivePort();
    final done = Completer<String?>();
    Isolate? worker;
    var stopped = false;
    _stop = () {
      stopped = true;
      worker?.kill(priority: Isolate.immediate);
      if (!done.isCompleted) done.complete(null);
    };
    port.listen((m) {
      if (done.isCompleted) return;
      switch (m) {
        case double x:
          progress = x;
          notifyListeners();
        case (ok: final String file):
          done.complete(file);
        case (no: final String why):
          done.completeError(UpdateError(why));
        case _: // it ended without an answer
          done.completeError(const UpdateError('The download stopped. Try again.'));
      }
    });
    try {
      worker = await Isolate.spawn(_fetch, (port.sendPort, '$files/v${r.version}', name, dir.path, key), onExit: port.sendPort, onError: port.sendPort);
      if (stopped) worker.kill(priority: Isolate.immediate);
      _file = await done.future;
      _to(_file == null ? UpdateStage.available : UpdateStage.ready);
      return _file != null;
    } on UpdateError catch (e) {
      quiet ? _to(UpdateStage.available) : _to(UpdateStage.failed, e.message);
      return false;
    } finally {
      _stop = null;
      port.close();
    }
  }

  void cancel() => _stop?.call();

  /// Installs what [download] got. On a computer the app then closes and opens again as the
  /// new version ([quit] closes it).
  Future<void> installNow(Future<void> Function() quit) async {
    final file = _file, r = release;
    if (file == null || r == null) return;
    // Android asks before it closes the app; elsewhere it closes right away.
    final why = install.kind == InstallKind.android ? null : busy();
    if (why != null) return _to(UpdateStage.ready, why);
    _to(UpdateStage.installing);
    try {
      _settings.updatingTo = r.version;
      _settings.updateAsked = r.version;
      await _save();
      switch (await install.install(file)) {
        case Installed.restart:
          await install.restart(file);
          await quit();
        case Installed.handedOver:
          _to(UpdateStage.ready);
        case Installed.needsPermission:
          // Some Android versions close the app when it's allowed: the next start offers it again.
          _settings.updatingTo = _settings.updateAsked = null;
          await _save();
          _to(UpdateStage.permission);
      }
    } catch (e) {
      _settings.updatingTo = null;
      await _save();
      _to(UpdateStage.failed, e is UpdateError ? e.message : 'Installing didn’t work: $e');
    }
  }
}

HttpClient _client() => HttpClient()
  ..userAgent = 'FluidFiles'
  ..connectionTimeout = const Duration(seconds: 15);

const _stall = Duration(seconds: 30);

Future<HttpClientResponse> _open(HttpClient c, String url) async {
  final rs = await (await c.getUrl(Uri.parse(url))).close().timeout(_stall);
  if (rs.statusCode != 200) throw HttpException('${rs.statusCode}');
  return rs;
}

/// The version the "latest release" page leads to.
Future<String> _latestTag(HttpClient c, String page) async {
  final rq = await c.getUrl(Uri.parse(page));
  rq.followRedirects = false;
  final rs = await rq.close().timeout(_stall);
  await rs.drain<void>();
  final to = Uri.parse(rs.headers.value(HttpHeaders.locationHeader) ?? '').pathSegments;
  if (to.length < 2 || to[to.length - 2] != 'tag') throw const FormatException('No version');
  return to.last;
}

/// A small file; more than [max] bytes is refused.
Future<List<int>> _get(HttpClient c, String url, int max) async {
  final out = BytesBuilder(copy: false);
  await for (final b in (await _open(c, url)).timeout(_stall)) {
    out.add(b);
    if (out.length > max) throw const FormatException('Too big');
  }
  return out.takeBytes();
}

/// On its own isolate: gets the signed list of checksums, then the file, and answers with the
/// file's path only if it's exactly what was signed. The file's name has the version in it, so
/// an older signed release can't pass for a new one.
Future<void> _fetch((SendPort, String, String, String, String) job) async {
  final (port, base, name, dir, key) = job;
  final c = _client();
  try {
    final sums = await _get(c, '$base/SHA256SUMS', 1 << 20);
    final signature = utf8.decode(await _get(c, '$base/SHA256SUMS.asc', 1 << 20), allowMalformed: true);
    if (!await pgpVerify(key: key, signature: signature, data: sums)) {
      return port.send((no: 'This update isn’t signed with the FluidFiles key, so it wasn’t installed.'));
    }
    String? want;
    for (final l in const LineSplitter().convert(utf8.decode(sums))) {
      final m = RegExp(r'^([0-9a-f]{64}) [ *](.+)$').firstMatch(l);
      if (m != null && m[2] == name) want = m[1];
    }
    if (want == null) return port.send((no: 'This version doesn’t have a download for this device yet.'));

    final file = File(p.join(dir, name));
    if (await file.exists() && '${await sha256.bind(file.openRead()).first}' == want) return port.send((ok: file.path));
    if (await Directory(dir).exists()) await Directory(dir).delete(recursive: true);
    await Directory(dir).create(recursive: true);

    final rs = await _open(c, '$base/$name');
    final part = File('${file.path}.part'), out = part.openWrite();
    var got = 0, said = 0;
    Stream<List<int>> counted() async* {
      await for (final b in rs.timeout(_stall)) {
        out.add(b);
        got += b.length;
        // Keep pace with the disk, and don't redraw for every packet.
        if (got - said > 1 << 18) {
          said = got;
          await out.flush();
          if (rs.contentLength > 0) port.send(got / rs.contentLength);
        }
        yield b;
      }
    }

    final String sum;
    try {
      sum = '${await sha256.bind(counted()).first}';
    } finally {
      await out.close();
    }
    if (sum != want) {
      await part.delete();
      return port.send((no: 'The download was damaged on the way, so it wasn’t installed. Try again.'));
    }
    await part.rename(file.path);
    port.send((ok: file.path));
  } on FileSystemException catch (e) {
    port.send((no: 'Couldn’t save the download: ${e.osError?.message ?? e.message}'));
  } catch (_) {
    port.send((no: 'The download stopped. Check your connection and try again.'));
  } finally {
    c.close(force: true);
  }
}
