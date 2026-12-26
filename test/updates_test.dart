import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart' show Ed25519, SimpleKeyPair;
import 'package:flutter_test/flutter_test.dart';
import 'package:fluidtransfer/core/pgp.dart';
import 'package:fluidtransfer/core/store.dart';
import 'package:fluidtransfer/core/update_install.dart';
import 'package:fluidtransfer/core/updates.dart';
import 'package:path/path.dart' as p;

/// A throwaway release key that writes the same packets gpg does.
class _Key {
  final SimpleKeyPair pair;
  final List<int> public;
  _Key(this.pair, this.public);
  static Future<_Key> make() async {
    final k = await Ed25519().newKeyPair();
    return _Key(k, (await k.extractPublicKey()).bytes);
  }

  static String _armor(String kind, int tag, List<int> body) => '-----BEGIN PGP $kind-----\n\n${base64.encode([0x80 | tag << 2, body.length, ...body])}\n=AAAA\n-----END PGP $kind-----\n';
  static List<int> _number(List<int> b) {
    final n = b.skipWhile((x) => x == 0).toList(), bits = n.isEmpty ? 0 : (n.length - 1) * 8 + n.first.bitLength;
    return [bits >> 8, bits & 255, ...n];
  }

  String get armored => _armor('PUBLIC KEY BLOCK', 6, [4, 0, 0, 0, 0, 22, 9, 0x2b, 6, 1, 4, 1, 0xda, 0x47, 0x0f, 1, ..._number([0x40, ...public])]);

  Future<String> sign(List<int> data) async {
    const head = [4, 0, 22, 8, 0, 0];
    final digest = sha256.convert([...data, ...head, 4, 0xff, 0, 0, 0, 6]).bytes;
    final s = (await Ed25519().sign(digest, keyPair: pair)).bytes;
    return _armor('SIGNATURE', 2, [...head, 0, 0, digest[0], digest[1], ..._number(s.sublist(0, 32)), ..._number(s.sublist(32))]);
  }
}

void main() {
  // The test framework answers 400 to everything otherwise. The server here is a local one.
  setUpAll(() => HttpOverrides.global = null);
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ft-update'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('signatures', () {
    final sums = File('test/fixtures/SHA256SUMS').readAsBytesSync(), signature = File('test/fixtures/SHA256SUMS.asc').readAsStringSync();

    test('the built-in key is the published one', () {
      String plain(String s) => s.trim().replaceAll('\r', '');
      expect(plain(releaseKey), plain(File('docs/release-signing-key.asc').readAsStringSync()));
    });
    test('accepts what gpg signed for 0.3.0', () async => expect(await pgpVerify(key: releaseKey, signature: signature, data: sums), isTrue));
    test('refuses a changed list, another key, and nonsense', () async {
      expect(await pgpVerify(key: releaseKey, signature: signature, data: [...sums]..[0] ^= 1), isFalse);
      expect(await pgpVerify(key: (await _Key.make()).armored, signature: signature, data: sums), isFalse);
      expect(await pgpVerify(key: releaseKey, signature: 'Not found', data: sums), isFalse);
      expect(await pgpVerify(key: releaseKey, signature: signature.replaceRange(60, 90, ''), data: sums), isFalse);
    });
    test('signatures whose numbers start with zeros', () async {
      final k = await _Key.make();
      for (var i = 0; i < 600; i++) {
        final d = utf8.encode('file $i');
        expect(await pgpVerify(key: k.armored, signature: await k.sign(d), data: d), isTrue);
      }
    });
  });

  test('versions and notes', () {
    expect(isNewer('0.3.1', '0.3.0'), isTrue);
    expect(isNewer('0.10.0', '0.9.9'), isTrue);
    expect(isNewer('0.3.0', '0.3.0'), isFalse);
    expect(isNewer('0.2.9', '0.3.0'), isFalse);
    expect(notesOf('Hello\n\n- **Tabs**: open\n  many.\n- `Fast`\n\n### Which file to download\n- no'), ['Tabs: open many.', 'Fast']);
  });

  group('download', () {
    late HttpServer server;
    late _Key key;
    late Map<String, List<int>> files;
    late Settings settings;
    const name = 'FluidFiles_0.4.0_linux-x64.tar.gz';
    final content = List.generate(3 << 20, (i) => i * 7 & 255);

    setUp(() async {
      key = await _Key.make();
      settings = Settings();
      final sums = utf8.encode('${sha256.convert(content)}  $name\n');
      files = {
        '/latest': utf8.encode(jsonEncode({'tag_name': 'v0.4.0', 'body': '- New things'})),
        '/dl/v0.4.0/SHA256SUMS': sums,
        '/dl/v0.4.0/SHA256SUMS.asc': utf8.encode(await key.sign(sums)),
        '/dl/v0.4.0/$name': content,
      };
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen((rq) async {
        final b = files[rq.uri.path];
        if (rq.uri.path == '/page') {
          await rq.response.redirect(Uri.parse('http://127.0.0.1:${server.port}/releases/tag/v0.4.0'));
          return;
        }
        rq.response.statusCode = b == null ? 404 : 200;
        if (b != null) rq.response.contentLength = b.length;
        rq.response.add(b ?? const []);
        await rq.response.close().catchError((_) {});
      });
    });
    tearDown(() => server.close(force: true));

    Future<Updates> make({String version = '0.3.0', InstallKind kind = InstallKind.tarball}) async {
      final base = 'http://127.0.0.1:${server.port}';
      final u = Updates(version: version, api: '$base/latest', page: '$base/page', files: '$base/dl', key: key.armored);
      await u.start(settings: settings, save: () async {}, install: Install(kind, p.join(tmp.path, 'app', 'fluidtransfer'), p.join(tmp.path, 'app')), dir: Directory(p.join(tmp.path, 'dl')), run: false);
      return u;
    }

    test('finds, downloads and checks a new version', () async {
      final u = await make();
      await u.check();
      expect(u.stage, UpdateStage.available);
      expect(u.release!.notes, ['New things']);
      expect(u.shouldAsk, isTrue);
      expect(await u.download(), isTrue);
      expect(u.stage, UpdateStage.ready);
      expect(File(p.join(tmp.path, 'dl', name)).readAsBytesSync(), content);
      // It's kept: a second time needs only the signed list.
      files.remove('/dl/v0.4.0/$name');
      expect(await u.download(), isTrue);
      await u.later();
      expect(u.shouldAsk, isFalse);
    });

    test('finds the version without GitHub’s API, as on a VPN', () async {
      files.remove('/latest');
      final u = await make();
      await u.check();
      expect(u.release?.version, '0.4.0');
      expect(await u.download(), isTrue);
    });

    test('Check for updates asks again after Later, and when updates are off', () async {
      final u = await make();
      settings
        ..updates = 'off'
        ..updateAsked = '0.4.0';
      await u.check();
      expect(u.shouldAsk, isTrue);
      await u.later();
      expect(u.shouldAsk, isFalse);
    });

    test('nothing to do when it’s the latest', () async {
      final u = await make(version: '0.4.0');
      await u.check();
      expect(u.stage, UpdateStage.latest);
      expect(settings.lastUpdateCheck, isNotNull);
    });

    test('refuses a file that isn’t the signed one', () async {
      files['/dl/v0.4.0/$name'] = [...content]..[5] ^= 1;
      final u = await make();
      await u.check();
      expect(await u.download(), isFalse);
      expect(u.stage, UpdateStage.failed);
      expect(u.error, contains('damaged'));
      expect(Directory(p.join(tmp.path, 'dl')).listSync(), isEmpty);
    });

    test('refuses a list signed by someone else', () async {
      files['/dl/v0.4.0/SHA256SUMS.asc'] = utf8.encode(await (await _Key.make()).sign(files['/dl/v0.4.0/SHA256SUMS']!));
      final u = await make();
      await u.check();
      expect(await u.download(), isFalse);
      expect(u.error, contains('isn’t signed'));
    });

    test('says so when there’s no file for this device', () async {
      final u = await make(kind: InstallKind.mac);
      await u.check();
      expect(await u.download(), isFalse);
      expect(u.error, contains('for this device'));
    });

    test('off means off, and every few hours is enough', () async {
      final u = await make();
      settings.updates = 'off';
      await u.checkIfDue();
      expect(u.stage, UpdateStage.idle);
      settings
        ..updates = 'auto'
        ..lastUpdateCheck = DateTime.now().subtract(const Duration(hours: 3));
      await u.checkIfDue();
      expect(u.stage, UpdateStage.idle);
      settings.lastUpdateCheck = DateTime.now().subtract(const Duration(days: 2));
      await u.checkIfDue();
      expect(u.stage, UpdateStage.ready, reason: 'auto downloads it too');
    });

    test('doesn’t close the app while something is running', () async {
      final u = await make();
      await u.check();
      await u.download();
      u.busy = () => 'Copying';
      await u.installNow(() async => fail('closed'));
      expect(u.stage, UpdateStage.ready);
      expect(u.error, 'Copying');
    });

    test('the next start knows whether it worked', () async {
      settings.updatingTo = '0.4.0';
      expect((await make(version: '0.4.0')).updated, '0.4.0');
      expect(settings.updatingTo, isNull);
      settings.updatingTo = '0.4.0';
      expect((await make(version: '0.3.0')).notUpdated, '0.4.0');
    });
  });

  /// The helper that swaps the files once the app is closed, as it really runs on this system.
  group('swapping the files', () {
    final win = Platform.isWindows;
    late Directory app, work;
    late File exe, ran;

    setUp(() {
      app = Directory(p.join(tmp.path, 'my app'))..createSync();
      work = Directory(p.join(app.path, '.fluidfiles-update'));
      exe = File(p.join(app.path, win ? 'run.cmd' : 'run.sh'));
      ran = File(p.join(tmp.path, 'ran.txt'));
    });

    void program(String at, String says) {
      File(at).writeAsStringSync(win ? '@echo $says> "${ran.path}"\r\n' : '#!/bin/sh\necho $says > "${ran.path}"\n');
      if (!win) Process.runSync('chmod', ['755', at]);
    }

    void put(String dir, String says) {
      Directory(p.join(dir, 'data')).createSync(recursive: true);
      File(p.join(dir, 'data', 'x.txt')).writeAsStringSync(says);
      program(p.join(dir, p.basename(exe.path)), says);
    }

    Future<void> help(Install i, {bool fails = false}) async {
      // A process that's already gone stands for the closed app.
      final gone = await Process.start(win ? 'cmd.exe' : 'true', win ? ['/c', 'exit'] : []);
      await gone.exitCode;
      final env = i.helperEnvironment(gone.pid, '');
      final r = win ? await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', windowsHelper], environment: env) : await Process.run('/bin/sh', ['-c', unixHelper], environment: env);
      if (!fails) expect('${r.stderr}', isEmpty);
      for (var n = 0; n < 100 && !ran.existsSync(); n++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }

    final kind = win ? InstallKind.winZip : InstallKind.tarball;

    test('puts the new files in, keeps the user’s own, and starts the app', () async {
      put(app.path, 'old');
      File(p.join(app.path, 'mine.txt')).writeAsStringSync('mine');
      put(p.join(work.path, 'new'), 'new');
      File(p.join(work.path, 'new', 'extra.txt')).writeAsStringSync('extra');
      await help(Install(kind, exe.path, app.path));
      expect(ran.readAsStringSync().trim(), 'new');
      expect(File(p.join(app.path, 'data', 'x.txt')).readAsStringSync(), 'new');
      expect(File(p.join(app.path, 'mine.txt')).readAsStringSync(), 'mine');
      expect(File(p.join(app.path, 'extra.txt')).existsSync(), isTrue);
      expect(work.existsSync(), isFalse);
    });

    test('puts everything back when it can’t', () async {
      put(app.path, 'old');
      put(p.join(work.path, 'new'), 'new');
      // The last one can't be moved: a file in use on Windows, a folder without write access elsewhere.
      RandomAccessFile? open;
      final last = Directory(p.join(work.path, 'new', 'zz'));
      if (win) {
        File(p.join(work.path, 'new', 'zz')).writeAsStringSync('new');
        open = (File(p.join(app.path, 'zz'))..writeAsStringSync('old')).openSync(mode: FileMode.append);
      } else {
        last.createSync();
        Process.runSync('chmod', ['555', last.path]);
      }
      await help(Install(kind, exe.path, app.path), fails: true);
      open?.closeSync();
      expect(ran.readAsStringSync().trim(), 'old');
      expect(File(p.join(app.path, 'data', 'x.txt')).readAsStringSync(), 'old');
      expect(work.existsSync(), isFalse);
    });

    test('unpacks a real download and swaps it in', () async {
      put(app.path, 'old');
      final src = p.join(tmp.path, 'pack', 'FluidFiles_0.4.0');
      put(src, 'new');
      final file = p.join(tmp.path, win ? 'new.zip' : 'new.tar.gz');
      final tar = win ? r'C:\Windows\System32\tar.exe' : 'tar';
      expect(Process.runSync(tar, [win ? '-acf' : '-czf', file, '-C', p.dirname(src), p.basename(src)]).exitCode, 0);
      final i = Install(kind, exe.path, app.path);
      expect(await i.install(file), Installed.restart);
      expect(File(p.join(app.path, 'data', 'x.txt')).readAsStringSync(), 'old', reason: 'nothing changes while the app runs');
      await help(i);
      expect(ran.readAsStringSync().trim(), 'new');
      expect(work.existsSync(), isFalse);
    });

    test('an AppImage is replaced in place', () async {
      program(exe.path, 'old');
      final file = File(p.join(tmp.path, 'new.AppImage'));
      program(file.path, 'new');
      Process.runSync('chmod', ['644', file.path]);
      final i = Install(InstallKind.appImage, exe.path, app.path);
      expect(await i.install(file.path), Installed.restart);
      await help(i);
      expect(ran.readAsStringSync().trim(), 'new');
      expect(app.listSync(), hasLength(1));
    }, skip: !Platform.isLinux);

    // The release workflow sets these to what it just built.
    final setup = Platform.environment['FF_TEST_SETUP'], dmg = Platform.environment['FF_TEST_DMG'];

    test('the Windows installer updates an installed copy and opens it', () async {
      expect((await Process.run(setup!, ['/VERYSILENT', '/ALLUSERS', '/SUPPRESSMSGBOXES', '/NORESTART'])).exitCode, 0);
      final dir = p.join(Platform.environment['ProgramFiles']!, 'FluidFiles'), name = 'fluidtransfer.exe';
      expect(File(p.join(dir, 'unins000.exe')).existsSync(), isTrue, reason: 'how the app knows it was installed');
      final lib = File(p.join(dir, 'data', 'app.so'))..deleteSync();
      final env = Install(InstallKind.winSetup, p.join(dir, name), dir).helperEnvironment(999999, setup);
      await Process.run('powershell.exe', ['-NoProfile', '-NonInteractive', '-Command', windowsHelper], environment: env);
      expect(lib.existsSync(), isTrue);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect('${Process.runSync('tasklist', ['/FI', 'IMAGENAME eq $name']).stdout}', contains(name));
      Process.runSync('taskkill', ['/F', '/IM', name]);
    }, skip: setup == null, timeout: const Timeout(Duration(minutes: 3)));

    test('the real Mac disk image unpacks into a signed app', () async {
      final i = Install(InstallKind.mac, p.join(app.path, 'FluidFiles.app'), app.path);
      expect(await i.install(dmg!), Installed.restart);
      expect(File(p.join(work.path, 'new', 'FluidFiles.app', 'Contents', 'MacOS', 'FluidFiles')).existsSync(), isTrue);
    }, skip: dmg == null, timeout: const Timeout(Duration(minutes: 3)));

    test('a Mac app comes out of its disk image and is swapped in', () async {
      Future<void> bundle(String at, String says) async {
        Directory(p.join(at, 'Contents', 'MacOS')).createSync(recursive: true);
        File(p.join(at, 'Contents', 'Info.plist')).writeAsStringSync(
          '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleExecutable</key><string>FluidFiles</string><key>CFBundleIdentifier</key><string>test.fluidfiles</string><key>CFBundlePackageType</key><string>APPL</string></dict></plist>',
        );
        program(p.join(at, 'Contents', 'MacOS', 'FluidFiles'), says);
        expect(Process.runSync('codesign', ['--force', '--deep', '--sign', '-', at]).exitCode, 0);
      }

      final mine = p.join(app.path, 'FluidFiles.app');
      await bundle(mine, 'old');
      await bundle(p.join(tmp.path, 'image', 'FluidFiles.app'), 'new');
      final dmg = p.join(tmp.path, 'new.dmg');
      expect(Process.runSync('hdiutil', ['create', '-srcfolder', p.join(tmp.path, 'image'), '-format', 'UDZO', dmg]).exitCode, 0);
      final i = Install(InstallKind.mac, mine, app.path);
      expect(await i.install(dmg), Installed.restart);
      await help(i);
      expect(File(p.join(mine, 'Contents', 'MacOS', 'FluidFiles')).readAsStringSync(), contains('echo new'));
      expect(app.listSync(), hasLength(1));
    }, skip: !Platform.isMacOS);
  });
}
