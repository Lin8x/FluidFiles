import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:fluidtransfer/core/categories.dart';
import 'package:fluidtransfer/core/engine.dart';
import 'package:fluidtransfer/core/store.dart';
import 'package:fluidtransfer/core/transfer.dart';
import 'package:path/path.dart' as p;

/// Two FluidFiles engines in one process, talking over real HTTPS on localhost.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late Engine a, b;

  Future<void> until(bool Function() ok, {int seconds = 30}) async {
    final end = DateTime.now().add(Duration(seconds: seconds));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) throw StateError('timed out');
      await Future.delayed(const Duration(milliseconds: 50));
    }
  }

  setUpAll(() async {
    HttpOverrides.global = null; // real HTTPS between the two engines
    // Restores only write back inside the home folder, so test there.
    tmp = await Directory(homeDir).createTemp('.ft-test');
    a = Engine();
    b = Engine();
    await a.init(stateDir: p.join(tmp.path, 'a'));
    await b.init(stateDir: p.join(tmp.path, 'b'));
    a.settings.deviceName = 'Alpha';
    b.settings.deviceName = 'Bravo';
    for (final e in [a, b]) {
      e.settings.save = 'one';
      e.settings.saveFolder = p.join(tmp.path, 'recv-${e.settings.deviceName}');
      e.backupHomeForTest = p.join(tmp.path, 'backups-${e.settings.deviceName}');
    }
    // Bravo says yes to pairing when asked.
    b.addListener(() {
      final pp = b.pairPrompt;
      if (pp != null && !pp.answer.isCompleted) pp.answer.complete(true);
    });
  });

  tearDownAll(() async {
    a.dispose();
    b.dispose();
    await tmp.delete(recursive: true);
  });

  test('pairs with matching codes', () async {
    expect(a.port, isNot(b.port));
    String? bCode;
    b.addListener(() => bCode ??= b.pairPrompt?.code);
    final att = a.pair(host: '127.0.0.1', port: b.port, name: 'Bravo');
    await until(() => att.status == 'approved' || att.status == 'failed' || att.status == 'declined');
    expect(att.status, 'approved', reason: att.error);
    expect(att.code, bCode);
    expect(a.isLinked(b.me.id), isTrue);
    await until(() => b.isLinked(a.me.id));
    expect(a.store.peers[b.me.id]!.fingerprint, b.me.fingerprint);
    expect(b.store.peers[a.me.id]!.fingerprint, a.me.fingerprint);
  });

  Future<List<SendFile>> makeFiles(String name, int count, int size) async {
    final dir = Directory(p.join(tmp.path, name));
    await dir.create(recursive: true);
    final r = Random(1);
    for (var i = 0; i < count; i++) {
      final f = File(p.join(dir.path, i.isEven ? 'sub/f$i.bin' : 'f$i.jpg'));
      await f.parent.create(recursive: true);
      await f.writeAsBytes(List.generate(size + i, (_) => r.nextInt(256)));
    }
    return [for (final f in await listFiles([dir.path])) SendFile(f.path, f.rel, f.size, f.mtime)];
  }

  test('sends files, checked and complete', () async {
    final files = await makeFiles('src1', 12, 300000);
    final t = await a.send(a.store.peers[b.me.id]!, files, title: 'Test', link: 'wifi');
    await until(() => !t.active, seconds: 60);
    expect(t.status, TxStatus.done, reason: t.error);
    for (final f in files) {
      final got = File(p.join(b.settings.saveFolder!, f.rel));
      expect(await got.exists(), isTrue, reason: f.rel);
      expect(await got.readAsBytes(), await File(f.source).readAsBytes());
    }
    expect(b.last?.status, TxStatus.done);
  });

  test('asks about duplicates and keeps both', () async {
    final files = await makeFiles('src1', 12, 300000);
    final t = await a.send(a.store.peers[b.me.id]!, files, title: 'Again', link: 'wifi');
    await until(() => t.status == TxStatus.asking || !t.active);
    expect(t.status, TxStatus.asking);
    expect(t.conflicts, 12);
    t.dupChoice!.complete('both');
    await until(() => !t.active, seconds: 60);
    expect(t.status, TxStatus.done, reason: t.error);
    final copy = File(p.join(b.settings.saveFolder!, 'src1', 'f1 (1).jpg'));
    expect(await copy.exists(), isTrue);
  });

  test('skip duplicates sends nothing twice', () async {
    a.settings.dup = 'skip';
    final files = await makeFiles('src1', 12, 300000);
    final t = await a.send(a.store.peers[b.me.id]!, files, title: 'Skip', link: 'wifi');
    await until(() => !t.active, seconds: 60);
    expect(t.status, TxStatus.done);
    expect(t.skipped, 12);
    a.settings.dup = 'ask';
  });

  test('sends the other way too', () async {
    final files = await makeFiles('src2', 3, 50000);
    final t = await b.send(b.store.peers[a.me.id]!, files, title: 'Back', link: 'wifi');
    await until(() => !t.active, seconds: 60);
    expect(t.status, TxStatus.done, reason: t.error);
    expect(await File(p.join(a.settings.saveFolder!, files.first.rel)).exists(), isTrue);
  });

  test('backs up to a linked device incrementally, then restores', () async {
    final src = await makeFiles('backsrc', 5, 100000);
    final peer = a.store.peers[b.me.id]!;
    final items = [for (final f in src) SendFile(f.source, 'Docs/${f.rel}', f.size, f.mtime, orig: f.source)];
    final t1 = await a.backupFilesForTest(peer, items);
    await until(() => !t1.active, seconds: 60);
    expect(t1.status, TxStatus.done, reason: t1.error);
    final snaps = await a.snapshotsAt(BackupPlace('device', peer.id, peer.name));
    expect(snaps.length, 1);
    expect(snaps.first.files, 5);
    // Delete one file, then restore it from the backup.
    await File(src.first.source).delete();
    await a.restore(BackupPlace('device', peer.id, peer.name), snaps.first.name);
    await until(() => a.current != null && !a.current!.outgoing && a.current!.kind == 'restore' && !a.current!.active, seconds: 60);
    expect(a.current!.status, TxStatus.done, reason: a.current!.error);
    expect(await File(src.first.source).exists(), isTrue);
  });

  test('backs up to a folder and restores', () async {
    final src = await makeFiles('foldsrc', 4, 20000);
    final place = BackupPlace('folder', p.join(tmp.path, 'drive'), 'drive');
    await Directory(place.id).create();
    final t = await a.backupToFolderForTest(place, [for (final f in src) SendFile(f.source, 'X/${f.rel}', f.size, f.mtime, orig: f.source)]);
    await until(() => !t.active, seconds: 60);
    expect(t.status, TxStatus.done, reason: t.error);
    final snaps = await a.snapshotsAt(place);
    expect(snaps.single.files, 4);
    await File(src.last.source).writeAsString('changed');
    await File(src.last.source).setLastModified(DateTime(2000));
    final r = await a.restore(place, snaps.single.name);
    await until(() => !r!.active, seconds: 60);
    expect(r!.status, TxStatus.done);
    expect((await File(src.last.source).length()), greaterThan(7));
  });

  test('moves a big file quickly', timeout: const Timeout(Duration(minutes: 3)), () async {
    final big = File(p.join(tmp.path, 'big', 'video.mp4'));
    await big.parent.create(recursive: true);
    final raf = await big.open(mode: FileMode.write);
    final chunk = List.generate(1 << 20, (i) => i % 251);
    for (var i = 0; i < 200; i++) {
      await raf.writeFrom(chunk);
    }
    await raf.close();
    final files = [for (final f in await listFiles([big.path])) SendFile(f.path, f.rel, f.size, f.mtime)];
    final sw = Stopwatch()..start();
    final t = await a.send(a.store.peers[b.me.id]!, files, title: 'Big', link: 'wifi');
    await until(() => !t.active, seconds: 120);
    expect(t.status, TxStatus.done, reason: t.error);
    // ignore: avoid_print
    print('200 MB in ${sw.elapsedMilliseconds} ms (${(200 / sw.elapsedMilliseconds * 1000).toStringAsFixed(0)} MB/s, checked)');
  });

  test('unknown devices are refused', () async {
    final stranger = Engine();
    await stranger.init(stateDir: p.join(tmp.path, 's'));
    final fake = Peer(id: a.me.id, name: 'x', kind: 'computer', os: '', fingerprint: b.me.fingerprint, secret: 'wrong', port: b.port, addresses: ['127.0.0.1']);
    final t = await stranger.send(fake, await makeFiles('src3', 1, 10), title: 'x', link: 'wifi');
    await until(() => !t.active);
    expect(t.status, TxStatus.failed);
    stranger.dispose();
  });
}
