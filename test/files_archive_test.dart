import 'dart:io';

import 'package:archive/archive_io.dart' as dz;
import 'package:fluidtransfer/files/archives.dart';
import 'package:fluidtransfer/files/ops.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Archives on real files: listing, extracting, password, cancel, Undo, and unsafe entries.
/// On a Mac, 7-Zip writes an accent as a sign of its own after the letter.
String whole(String s) => s.replaceAll('E\u0301', 'É').replaceAll('e\u0301', 'é').replaceAll('u\u0308', 'ü');

void main() {
  late Directory tmp;
  late FileOps ops;
  late String src;
  final has7z = ['7zz', '7z', '7za'].any((x) => Process.runSync('which', [x]).exitCode == 0);

  String at(String rel) => p.join(tmp.path, rel);
  Future<ConflictAnswer?> keepBoth(Conflict c, int n) async => const ConflictAnswer(ConflictChoice.keepBoth);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ft-arc');
    ops = FileOps(Trash(at('trash')));
    src = at('Trip');
    await Directory(p.join(src, 'Édité')).create(recursive: true);
    await File(p.join(src, 'notes.txt')).writeAsString('hello');
    await File(p.join(src, 'Édité', 'ü.txt')).writeAsString('unicode');
    await File(p.join(src, 'run.sh')).writeAsString('#!/bin/sh\n');
    Process.runSync('chmod', ['755', p.join(src, 'run.sh')]);
  });
  tearDown(() async {
    ArcTemp.clear();
    await tmp.delete(recursive: true);
  });

  test('names and extensions', () {
    expect(arcExt('Photos.TAR.GZ'), 'tar.gz');
    expect(arcExt('a.7z'), '7z');
    expect(arcExt('notes.txt'), isNull);
    expect(arcExt('.zip'), isNull);
    expect(arcBaseName('Photos.tar.gz'), 'Photos');
    expect(arcBaseName('Disk.part1.rar'), 'Disk');
    expect(arcBaseName('Movie.7z.001'), 'Movie');
  });

  test('entry paths are made safe', () {
    expect(cleanEntryPath('../../etc/passwd'), isNull);
    expect(cleanEntryPath('/abs/x'), 'abs/x');
    expect(cleanEntryPath(r'C:\win\x'), 'win/x');
    expect(cleanEntryPath('./a//b/'), 'a/b');
  });

  test('folders that are only implied are listed', () {
    final l = ArcListing(const [ArcEntry('a/b/c.txt', size: 3), ArcEntry('a/d.txt', size: 4)]);
    expect(l.children('').single.name, 'a');
    expect(l.children('a').map((e) => e.name), unorderedEquals(['b', 'd.txt']));
    expect(l.children('a/b').single.size, 3);
    expect(l.bytesOf({'a/b'}), 3);
  });

  for (final f in ['zip', 'tar', 'tar.gz', '7z']) {
    test('make, list and extract .$f, then Undo', skip: f == '7z' && !has7z ? 'no 7-Zip here' : false, () async {
      final out = await ops.compress([src], tmp.path, 'Trip', f);
      expect(p.basename(out!), 'Trip.$f');
      final l = await listArchive(out);
      expect(l.children('').map((e) => e.name), ['Trip']);
      expect(l.children('Trip').map((e) => whole(e.name)), containsAll(['notes.txt', 'run.sh', 'Édité']));
      final dir = await ops.extractAll(out);
      expect(p.basename(dir!), 'Trip (2)', reason: 'Trip is still there; one folder, not Trip/Trip');
      expect(File(p.join(dir, 'notes.txt')).readAsStringSync(), 'hello');
      expect(File(p.join(dir, 'Édité', 'ü.txt')).readAsStringSync(), 'unicode');
      if (!Platform.isWindows) expect(File(p.join(dir, 'run.sh')).statSync().mode & 0x40, isNot(0), reason: 'still runnable');
      await ops.undo();
      expect(Directory(dir).existsSync(), isFalse);
      expect(tmp.listSync().where((e) => p.basename(e.path).startsWith('.')), isEmpty, reason: 'nothing left behind');
    });
  }

  // Formats made with the system's own tools, read through package:archive or libarchive.
  for (final (ext, make) in [
    ('tar.bz2', ['tar', '-cjf']),
    ('tar.xz', ['tar', '-cJf']),
    ('tar.zst', ['tar', '--zstd', '-cf']),
  ]) {
    test('reads .$ext', () async {
      final out = at('x.$ext');
      final r = Process.runSync(make.first, [...make.skip(1), out, '-C', tmp.path, 'Trip']);
      if (r.exitCode != 0) return markTestSkipped('${make.first} can’t make .$ext here');
      expect((await listArchive(out)).children('Trip').length, 3);
      final dir = await ops.extractAll(out);
      expect(File(p.join(dir!, 'Trip', 'notes.txt')).readAsStringSync(), 'hello');
    });
  }

  test('a bare .gz is one file', () async {
    File(at('log.txt.gz')).writeAsBytesSync(gzip.encode('line'.codeUnits));
    expect((await listArchive(at('log.txt.gz'))).entries.single.path, 'log.txt');
    final f = await ops.extractTemp(at('log.txt.gz'), 'log.txt');
    expect(File(f!).readAsStringSync(), 'line');
  });

  test('take one file out; name clashes are asked about', () async {
    final z = (await ops.compress([src], tmp.path, 'Trip', 'zip'))!;
    await Directory(at('out')).create();
    await File(at('out/notes.txt')).writeAsString('mine');
    final r = await ops.extractSome(z, {'Trip/notes.txt', 'Trip/Édité'}, at('out'), ask: keepBoth);
    expect(r.created.map(p.basename), unorderedEquals(['notes (2).txt', 'Édité']));
    expect(File(at('out/notes.txt')).readAsStringSync(), 'mine');
    await ops.undo();
    expect(Directory(at('out')).listSync().map((e) => p.basename(e.path)), ['notes.txt']);
  });

  for (final f in ['zip', 'tar.gz', '7z']) {
    test('files go in and out of a .$f, and Undo brings the old one back', skip: f == '7z' && !has7z ? 'no 7-Zip here' : false, () async {
      final a = (await ops.compress([src], tmp.path, 'x', f))!;
      await File(at('new.txt')).writeAsString('new');
      expect(await ops.changeArchive(a, add: [at('new.txt')], inner: 'Trip', remove: {'Trip/notes.txt'}), isTrue);
      Set<String> files(ArcListing l) => {for (final e in l.entries) if (!e.isDir) whole(e.path)};
      expect(files(await listArchive(a)), {'Trip/Édité/ü.txt', 'Trip/run.sh', 'Trip/new.txt'});
      expect(Directory(tmp.path).listSync().where((x) => p.basename(x.path).startsWith('.fluidfiles')), isEmpty);
      await ops.undo();
      expect(files(await listArchive(a)), {'Trip/Édité/ü.txt', 'Trip/run.sh', 'Trip/notes.txt'});
    });
  }

  test('a changed archive keeps its password', () async {
    final a = (await ops.compress([src], tmp.path, 'x', 'zip', password: 'pw'))!;
    await expectLater(ops.changeArchive(a, remove: {'Trip/notes.txt'}), throwsA(isA<ArchiveError>()));
    expect(await ops.changeArchive(a, remove: {'Trip/notes.txt'}, password: 'pw'), isTrue);
    expect((await listArchive(a, password: 'pw')).encrypted, isTrue);
  });

  test('a password is asked for, and a wrong one refused', () async {
    final z = (await ops.compress([p.join(src, 'notes.txt')], tmp.path, 'secret', 'zip', password: 'pw'))!;
    expect((await listArchive(z)).encrypted, isTrue);
    Matcher asks() => throwsA(isA<ArchiveError>().having((e) => e.needsPassword, 'needsPassword', isTrue));
    await expectLater(ops.extractAll(z), asks());
    await expectLater(ops.extractAll(z, password: 'no'), asks());
    final dir = await ops.extractAll(z, password: 'pw');
    expect(File(p.join(dir!, 'notes.txt')).readAsStringSync(), 'hello');
  });

  test('nothing is written outside the folder', () async {
    final a = dz.Archive()
      ..add(dz.ArchiveFile.string('../escape.txt', 'bad'))
      ..add(dz.ArchiveFile.symlink('link', '/etc'))
      ..add(dz.ArchiveFile.string('link/owned.txt', 'bad'))
      ..add(dz.ArchiveFile.string('ok.txt', 'good'));
    File(at('evil.tar')).writeAsBytesSync(dz.TarEncoder().encodeBytes(a));
    final dir = (await ops.extractAll(at('evil.tar')))!;
    expect(File(at('escape.txt')).existsSync(), isFalse);
    expect(File('/etc/owned.txt').existsSync(), isFalse);
    expect(FileSystemEntity.isLinkSync(p.join(dir, 'link')), isFalse);
    expect(File(p.join(dir, 'ok.txt')).readAsStringSync(), 'good');
  });

  test('a file that only looks like an archive says so', () async {
    File(at('fake.zip')).writeAsStringSync('not a zip at all, just some words');
    await expectLater(listArchive(at('fake.zip')), throwsA(isA<ArchiveError>().having((e) => e.message, 'message', contains('damaged'))));
  });

  test('cancel while a file is taken out leaves nothing behind', () async {
    await File(at('big.bin')).writeAsBytes(List.filled(60 << 20, 7));
    final z = (await ops.compress([at('big.bin')], tmp.path, 'big', 'tar.gz'))!;
    await Directory(at('out')).create();
    final f = ops.extractSome(z, {'big.bin'}, at('out'), ask: keepBoth);
    while (ops.jobs.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    ops.jobs.single.cancel();
    expect((await f).created, isEmpty);
    expect(Directory(at('out')).listSync(), isEmpty);
    await File(z).delete(); // and nothing keeps the archive open
  });

  test('cancel leaves nothing behind', () async {
    final big = File(at('big.bin'))..writeAsBytesSync(List.filled(30 << 20, 7));
    final f = ops.compress([big.path], tmp.path, 'big', 'tar.gz');
    while (ops.jobs.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    ops.jobs.single.cancel();
    expect(await f, isNull);
    expect(tmp.listSync().map((e) => p.basename(e.path)), unorderedEquals(['Trip', 'big.bin']));
  });

  test('canceled at any moment, no file stays open', () async {
    final big = File(at('big.bin'))..writeAsBytesSync(List.filled(4 << 20, 7));
    for (var n = 0; n < 24; n++) {
      final f = ops.compress([big.path], tmp.path, 'big', n.isEven ? 'tar.gz' : 'zip');
      while (ops.jobs.isEmpty) {
        await Future<void>.delayed(Duration.zero);
      }
      await Future<void>.delayed(Duration(milliseconds: n * 2));
      if (ops.jobs.isNotEmpty) ops.jobs.single.cancel();
      final made = await f;
      if (made != null) File(made).deleteSync();
      // Windows renames no file that's open.
      big.renameSync(at('other.bin'));
      File(at('other.bin')).renameSync(big.path);
      expect(tmp.listSync().map((e) => p.basename(e.path)), unorderedEquals(['Trip', 'big.bin']));
    }
  });
}
