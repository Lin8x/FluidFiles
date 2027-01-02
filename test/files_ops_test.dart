import 'dart:convert';
import 'dart:io';

import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/kinds.dart';
import 'package:fluidtransfer/files/ops.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Real file operations in a temporary folder: copy, move, conflicts, trash and undo.
void main() {
  late Directory tmp;
  late FileOps ops;
  late String a, b;

  Future<void> write(String path, String text) async {
    await File(path).parent.create(recursive: true);
    await File(path).writeAsString(text);
  }

  String read(String path) => File(path).readAsStringSync();
  bool exists(String path) => FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ft-files');
    a = p.join(tmp.path, 'a');
    b = p.join(tmp.path, 'b');
    await Directory(a).create();
    await Directory(b).create();
    ops = FileOps(Trash(p.join(tmp.path, 'Trash')));
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<ConflictAnswer?> never(Conflict c, int left) async => fail('no conflict expected');

  test('makes folders from a list, in one step to undo', () async {
    await Directory(p.join(a, 'Receipts')).create();
    expect(await ops.newFolders(a, ['2027/January', '2027/February', 'Receipts']), 3);
    expect(exists(p.join(a, '2027', 'February')), isTrue);
    await expectLater(ops.newFolders(a, ['fine', 'x/..']), throwsA(isA<FileOpError>()));
    expect(exists(p.join(a, 'fine')), isFalse, reason: 'nothing is made when a name is wrong');
    await ops.undo();
    expect(exists(p.join(a, '2027')), isFalse);
    expect(exists(p.join(a, 'Receipts')), isTrue);
  });

  test('copies files and folders into another folder, keeping dates', () async {
    await write(p.join(a, 'notes.txt'), 'hello');
    await write(p.join(a, 'Trip', 'day1', 'photo.jpg'), 'jpg');
    final old = DateTime(2024, 1, 2, 3, 4, 5);
    await File(p.join(a, 'notes.txt')).setLastModified(old);
    final r = await ops.transfer([p.join(a, 'notes.txt'), p.join(a, 'Trip')], b, move: false, ask: never);
    expect(r.created.map(p.basename), ['notes.txt', 'Trip']);
    expect(read(p.join(b, 'notes.txt')), 'hello');
    expect(read(p.join(b, 'Trip', 'day1', 'photo.jpg')), 'jpg');
    expect(File(p.join(b, 'notes.txt')).lastModifiedSync(), old);
    expect(exists(p.join(a, 'notes.txt')), isTrue, reason: 'a copy leaves the original');
  });

  test('a copy that was cut off goes on, without doing the whole files again', () async {
    final dir = ops.notesDir = p.join(tmp.path, 'copies');
    for (final n in ['one', 'two', 'three']) {
      await write(p.join(a, 'Trip', '$n.txt'), n);
    }
    // As the app leaves it when it's killed: one file whole, one halfway, one not begun.
    await ops.transfer([p.join(a, 'Trip', 'one.txt')], p.join(b), move: false, ask: never);
    await Directory(p.join(b, 'Trip')).create();
    final whole = await File(p.join(b, 'one.txt')).rename(p.join(b, 'Trip', 'one.txt'));
    await write(p.join(b, 'Trip', 'two.txt.ftpart'), 't');
    await write(p.join(dir, '1-1.json'), jsonEncode({'dest': b, 'move': true, 'items': [[p.join(a, 'Trip'), p.join(b, 'Trip')]], 'merged': []}));
    final before = whole.statSync().changed;
    final left = ops.cutOff();
    expect(left, hasLength(1));
    expect(ops.cutOff(), isEmpty, reason: 'it’s being looked after');
    final r = await ops.goOn(left.single);
    expect(r!.created.map(p.basename), ['Trip']);
    expect(whole.statSync().changed, before, reason: 'not copied again');
    expect(read(p.join(b, 'Trip', 'two.txt')), 'two');
    expect(read(p.join(b, 'Trip', 'three.txt')), 'three');
    expect(exists(p.join(b, 'Trip', 'two.txt.ftpart')), isFalse);
    expect(exists(p.join(a, 'Trip')), isFalse, reason: 'it was a move');
    expect(Directory(dir).listSync(), isEmpty);
  });

  test('a cut off copy whose drive is away is kept for later', () async {
    final dir = ops.notesDir = p.join(tmp.path, 'copies');
    await write(p.join(a, 'x.txt'), 'x');
    await write(p.join(dir, '1-1.json'), jsonEncode({'dest': p.join(tmp.path, 'usb'), 'move': false, 'items': [[p.join(a, 'x.txt'), p.join(tmp.path, 'usb', 'x.txt')]], 'merged': []}));
    expect(await ops.goOn(ops.cutOff().single), isNull);
    await Directory(p.join(tmp.path, 'usb')).create();
    expect((await ops.goOn(ops.cutOff().single))!.created, hasLength(1));
    expect(Directory(dir).listSync(), isEmpty);
  });

  test('copies one after another, checked and with a speed limit', () async {
    ops.rules = () => const CopyRules(check: true, limit: 4 << 20, inTurn: true);
    for (final n in ['1', '2']) {
      await File(p.join(a, n)).writeAsBytes(List.filled(2 << 20, 7));
    }
    var most = 0, waited = false;
    ops.addListener(() {
      final going = ops.jobs.where((j) => !j.waiting && j.total > 0).length;
      if (going > most) most = going;
      for (final j in ops.jobs) {
        j.addListener(() => waited = waited || j.waiting);
      }
    });
    final clock = Stopwatch()..start();
    await Future.wait([for (final n in ['1', '2']) ops.transfer([p.join(a, n)], b, move: false, ask: never)]);
    expect(waited, isTrue);
    expect(most, lessThanOrEqualTo(1));
    expect(clock.elapsedMilliseconds, greaterThan(600));
    expect(File(p.join(b, '2')).lengthSync(), 2 << 20);
  });

  test('copying into the same folder keeps both', () async {
    await write(p.join(a, 'Report.pdf'), 'x');
    final r = await ops.transfer([p.join(a, 'Report.pdf')], a, move: false, ask: never);
    expect(p.basename(r.created.single), 'Report (2).pdf');
  });

  test('moves, and undo puts things back', () async {
    await write(p.join(a, 'one.txt'), '1');
    await ops.transfer([p.join(a, 'one.txt')], b, move: true, ask: never);
    expect(exists(p.join(a, 'one.txt')), isFalse);
    expect(read(p.join(b, 'one.txt')), '1');
    expect(ops.undoLabel, contains('Move'));
    await ops.undo();
    expect(read(p.join(a, 'one.txt')), '1');
    expect(exists(p.join(b, 'one.txt')), isFalse);
  });

  test('a folder can’t be moved inside itself', () async {
    await Directory(p.join(a, 'inner')).create();
    expect(ops.transfer([a], p.join(a, 'inner'), move: true, ask: never), throwsA(isA<FileOpError>()));
  });

  group('name clashes', () {
    setUp(() async {
      await write(p.join(a, 'same.txt'), 'new');
      await write(p.join(b, 'same.txt'), 'old');
    });

    test('skip leaves the one already there', () async {
      final r = await ops.transfer(
        [p.join(a, 'same.txt')],
        b,
        move: false,
        ask: (c, _) async {
          expect(c.existing.path, p.join(b, 'same.txt'));
          return const ConflictAnswer(ConflictChoice.skip);
        },
      );
      expect(r.skipped, 1);
      expect(read(p.join(b, 'same.txt')), 'old');
    });

    test('keep both numbers the new one', () async {
      await ops.transfer([p.join(a, 'same.txt')], b, move: false, ask: (_, _) async => const ConflictAnswer(ConflictChoice.keepBoth));
      expect(read(p.join(b, 'same.txt')), 'old');
      expect(read(p.join(b, 'same (2).txt')), 'new');
    });

    test('replace moves the old one to the trash, and undo brings it back', () async {
      await ops.transfer([p.join(a, 'same.txt')], b, move: false, ask: (_, _) async => const ConflictAnswer(ConflictChoice.replace));
      expect(read(p.join(b, 'same.txt')), 'new');
      expect((await ops.trash.list()).single.name, 'same.txt');
      await ops.undo();
      expect(read(p.join(b, 'same.txt')), 'old');
    });

    test('“do this for all” asks once', () async {
      await write(p.join(a, 'two.txt'), 'n2');
      await write(p.join(b, 'two.txt'), 'o2');
      var asked = 0;
      await ops.transfer(
        [p.join(a, 'same.txt'), p.join(a, 'two.txt')],
        b,
        move: false,
        ask: (_, left) async {
          asked++;
          expect(left, 2);
          return const ConflictAnswer(ConflictChoice.skip, forAll: true);
        },
      );
      expect(asked, 1);
    });

    test('cancel changes nothing', () async {
      final r = await ops.transfer([p.join(a, 'same.txt')], b, move: true, ask: (_, _) async => null);
      expect(r.canceled, isTrue);
      expect(read(p.join(a, 'same.txt')), 'new');
    });
  });

  test('trash: move, list, restore, undo and empty', () async {
    await write(p.join(a, 'old.txt'), 'bye');
    await Directory(p.join(a, 'Folder')).create();
    await ops.moveToTrash([p.join(a, 'old.txt'), p.join(a, 'Folder')]);
    expect(exists(p.join(a, 'old.txt')), isFalse);
    final list = await ops.trash.list();
    expect(list.map((r) => r.originalPath).toSet(), {p.join(a, 'old.txt'), p.join(a, 'Folder')});
    final info = File(list.first.infoPath).readAsStringSync();
    expect(info, startsWith('[Trash Info]\nPath='), reason: 'freedesktop.org trash format');
    await ops.undo();
    expect(read(p.join(a, 'old.txt')), 'bye');
    expect(await ops.trash.list(), isEmpty);
    await ops.moveToTrash([p.join(a, 'old.txt')]);
    expect(await ops.emptyTrash(), 1);
    expect(await ops.trash.list(), isEmpty);
  });

  test('rename checks the name, and undo renames back', () async {
    await write(p.join(a, 'x.txt'), 'x');
    await write(p.join(a, 'taken.txt'), 't');
    expect(ops.rename(p.join(a, 'x.txt'), 'taken.txt'), throwsA(isA<FileOpError>()));
    expect(ops.rename(p.join(a, 'x.txt'), 'a/b'), throwsA(isA<FileOpError>()));
    final to = await ops.rename(p.join(a, 'x.txt'), 'y.txt');
    expect(p.basename(to), 'y.txt');
    await ops.undo();
    expect(exists(p.join(a, 'x.txt')), isTrue);
  });

  test('new folders are numbered and can be undone', () async {
    final f1 = await ops.newFolder(a);
    final f2 = await ops.newFolder(a);
    expect([p.basename(f1), p.basename(f2)], ['New folder', 'New folder (2)']);
    await ops.undo();
    expect(exists(f2), isFalse);
  });

  test('a canceled copy leaves nothing half done', () async {
    await write(p.join(a, 'big.bin'), 'x' * 4000000);
    final job = FileJob('Copying', move: false)..cancel();
    final r = await ops.transfer([p.join(a, 'big.bin')], b, move: false, ask: never, job: job);
    expect(r.canceled, isTrue);
    expect(Directory(b).listSync(), isEmpty);
  });

  group('merging folders', () {
    setUp(() async {
      await write(p.join(a, 'Trip', 'same.txt'), 'new');
      await write(p.join(a, 'Trip', 'only-a.txt'), 'a');
      await write(p.join(a, 'Trip', 'deep', 'x.txt'), 'x');
      await write(p.join(b, 'Trip', 'same.txt'), 'old');
      await write(p.join(b, 'Trip', 'only-b.txt'), 'b');
      await Directory(p.join(b, 'Trip', 'deep')).create();
    });
    Future<ConflictAnswer?> merge(Conflict c, int left) async => c.folders ? const ConflictAnswer(ConflictChoice.merge, forAll: true) : const ConflictAnswer(ConflictChoice.replace);

    test('a copy puts both together; undo and redo', () async {
      final r = await ops.transfer([p.join(a, 'Trip')], b, move: false, ask: merge);
      expect(r.created, [p.join(b, 'Trip')], reason: 'shown as one folder');
      expect(read(p.join(b, 'Trip', 'same.txt')), 'new');
      expect(read(p.join(b, 'Trip', 'only-b.txt')), 'b');
      expect(read(p.join(b, 'Trip', 'deep', 'x.txt')), 'x');
      expect(exists(p.join(a, 'Trip', 'same.txt')), isTrue);
      await ops.undo();
      expect(read(p.join(b, 'Trip', 'same.txt')), 'old');
      expect(exists(p.join(b, 'Trip', 'only-a.txt')), isFalse);
      expect(read(p.join(b, 'Trip', 'only-b.txt')), 'b');
      await ops.redo();
      expect(read(p.join(b, 'Trip', 'same.txt')), 'new');
      expect(read(p.join(b, 'Trip', 'only-a.txt')), 'a');
    });

    test('a move leaves no empty folder behind, and undo puts all of it back', () async {
      await ops.transfer([p.join(a, 'Trip')], b, move: true, ask: merge);
      expect(exists(p.join(a, 'Trip')), isFalse);
      expect(read(p.join(b, 'Trip', 'only-a.txt')), 'a');
      await ops.undo();
      expect(read(p.join(a, 'Trip', 'same.txt')), 'new');
      expect(read(p.join(a, 'Trip', 'deep', 'x.txt')), 'x');
      expect(read(p.join(b, 'Trip', 'same.txt')), 'old');
      await ops.redo();
      expect(exists(p.join(a, 'Trip')), isFalse);
      expect(read(p.join(b, 'Trip', 'same.txt')), 'new');
    });

    test('what’s skipped inside stays where it was', () async {
      final r = await ops.transfer([p.join(a, 'Trip')], b, move: true, ask: (c, _) async => ConflictAnswer(c.folders ? ConflictChoice.merge : ConflictChoice.skip));
      expect(r.skipped, 1);
      expect(read(p.join(a, 'Trip', 'same.txt')), 'new');
      expect(exists(p.join(a, 'Trip', 'only-a.txt')), isFalse);
    });
  });

  test('a copy keeps permissions, so programs still run', () async {
    await write(p.join(a, 'tool', 'run.sh'), '#!/bin/sh');
    await Process.run('chmod', ['755', p.join(a, 'tool', 'run.sh')]);
    await Process.run('chmod', ['555', p.join(a, 'tool')]);
    await ops.transfer([p.join(a, 'tool')], b, move: false, ask: never);
    expect(File(p.join(b, 'tool', 'run.sh')).statSync().mode & 0x1ff, 0x1ed);
    expect(File(p.join(b, 'tool')).statSync().mode & 0x1ff, 0x16d);
    await Process.run('chmod', ['755', p.join(a, 'tool'), p.join(b, 'tool')]);
  }, skip: Platform.isWindows);

  group('a file that can’t be read', () {
    setUp(() async {
      await write(p.join(a, '1.txt'), '1');
      await write(p.join(a, '2.txt'), '2');
      await write(p.join(a, '3.txt'), '3');
      await Process.run('chmod', ['000', p.join(a, '2.txt')]);
    });
    List<String> all() => [for (final n in ['1.txt', '2.txt', '3.txt']) p.join(a, n)];

    test('can be skipped; the rest is copied', () async {
      final asked = <String>[];
      ops.onTrouble = (x, _) async {
        asked.add(p.basename(x));
        return TroubleChoice.skip;
      };
      final r = await ops.transfer(all(), b, move: false, ask: never);
      expect(asked, ['2.txt']);
      expect(r.created.map(p.basename), ['1.txt', '3.txt']);
      expect(r.failed, 1);
      expect(Directory(b).listSync().length, 2, reason: 'nothing half done');
    });

    test('can be tried again', () async {
      ops.onTrouble = (x, _) async {
        await Process.run('chmod', ['644', x]);
        return TroubleChoice.retry;
      };
      final r = await ops.transfer(all(), b, move: false, ask: never);
      expect(r.created.length, 3);
      expect(r.failed, 0);
    });

    test('stopping keeps what was done, and puts back what would have been replaced', () async {
      await write(p.join(b, '2.txt'), 'old');
      await expectLater(ops.transfer(all(), b, move: false, ask: (_, _) async => const ConflictAnswer(ConflictChoice.replace)), throwsA(isA<FileOpError>()));
      expect(read(p.join(b, '2.txt')), 'old');
      expect(await ops.trash.list(), isEmpty);
      expect(read(p.join(b, '1.txt')), '1');
      await ops.undo();
      expect(exists(p.join(b, '1.txt')), isFalse);
    });
  }, skip: Platform.isWindows || Platform.environment['USER'] == 'root');

  test('redo does the undone change again, until something else changes', () async {
    await write(p.join(a, 'x.txt'), 'x');
    await ops.rename(p.join(a, 'x.txt'), 'y.txt');
    await ops.moveToTrash([p.join(a, 'y.txt')]);
    await ops.undo();
    await ops.undo();
    expect(exists(p.join(a, 'x.txt')), isTrue);
    await ops.redo();
    expect(exists(p.join(a, 'y.txt')), isTrue);
    await ops.redo();
    expect(exists(p.join(a, 'y.txt')), isFalse);
    expect(await ops.redo(), isNull);
    await ops.undo();
    await ops.newFolder(a);
    expect(ops.redoLabel, isNull);
  });

  test('renames many at once, also when names swap', () async {
    await write(p.join(a, '1.txt'), 'one');
    await write(p.join(a, '2.txt'), 'two');
    await write(p.join(a, 'taken.txt'), 't');
    await ops.renameAll({p.join(a, '1.txt'): '2.txt', p.join(a, '2.txt'): '1.txt'});
    expect(read(p.join(a, '2.txt')), 'one');
    expect(read(p.join(a, '1.txt')), 'two');
    await ops.undo();
    expect(read(p.join(a, '1.txt')), 'one');
    await expectLater(ops.renameAll({p.join(a, '1.txt'): 'taken.txt', p.join(a, '2.txt'): 'z.txt'}), throwsA(isA<FileOpError>()));
    await expectLater(ops.renameAll({p.join(a, '1.txt'): 'z.txt', p.join(a, '2.txt'): 'z.txt'}), throwsA(isA<FileOpError>()));
    expect(Directory(a).listSync().map((e) => p.basename(e.path)).toSet(), {'1.txt', '2.txt', 'taken.txt'});
  });

  test('links, and deleting for good', () async {
    await write(p.join(a, 'x.txt'), 'x');
    final l = await ops.link(p.join(a, 'x.txt'), a);
    expect(p.basename(l), 'x link.txt');
    expect(read(l), 'x');
    expect(await ops.deleteNow([l]), 1);
    expect(read(p.join(a, 'x.txt')), 'x', reason: 'only the link is gone');
    expect(await ops.trash.list(), isEmpty);
  }, skip: Platform.isWindows);

  test('a job works out its speed and the time left', () {
    final j = FileJob('Copying', move: false)..total = 10000000;
    j.tick(1000000, 'x', ms: 1000);
    expect(j.speed, 1000000);
    expect(j.left, const Duration(seconds: 9));
  });

  group('names, sizes and sorting', () {
    test('kinds by extension', () {
      expect(kindOfName('IMG_1.JPG'), Kind.image);
      expect(kindOfName('a.tar.gz'), Kind.archive);
      expect(kindOfName('.bashrc'), Kind.other);
      expect(kindOfName('x', dir: true), Kind.folder);
      expect(kindText('song.flac'), 'Audio');
      expect(kindText('thing.xyz'), 'XYZ file');
    });

    test('sizes and dates read like the mockup', () {
      expect(fileSize(0), 'Zero KB');
      expect(fileSize(500), '1 KB');
      expect(fileSize(12 * 1024), '12 KB');
      expect(fileSize((4.1 * 1024 * 1024).round()), '4.1 MB');
      expect(fileSize(612 * 1024 * 1024 * 1024), '612 GB');
      final now = DateTime(2026, 12, 15, 12);
      expect(fileDate(DateTime(2026, 12, 15, 9, 41), now: now), 'Today 9:41 AM');
      expect(fileDate(DateTime(2026, 12, 14, 18, 2), now: now), 'Yesterday 6:02 PM');
      expect(fileDate(DateTime(2026, 12, 3), now: now), 'Dec 3');
      expect(fileDate(DateTime(2023, 3, 4), now: now), 'Mar 4, 2023');
    });

    test('folders first, natural number order', () {
      FsItem f(String n, {bool dir = false}) => FsItem(path: '/x/$n', name: n, isDir: dir, size: 0, modified: DateTime(2020));
      final items = [f('File 10.txt'), f('b', dir: true), f('File 2.txt'), f('A', dir: true)];
      sortItems(items, SortKey.name, true);
      expect(items.map((e) => e.name), ['A', 'b', 'File 2.txt', 'File 10.txt']);
      sortItems(items, SortKey.name, false);
      expect(items.first.isDir, isTrue, reason: 'folders stay first either way');
    });
  });
}
