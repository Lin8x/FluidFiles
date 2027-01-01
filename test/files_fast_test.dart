import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:fluidtransfer/files/bulk.dart';
import 'package:fluidtransfer/files/copier.dart';
import 'package:fluidtransfer/files/extras.dart';
import 'package:fluidtransfer/files/fastio.dart';
import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/ops.dart';
import 'package:fluidtransfer/files/recycle_bin.dart';
import 'package:fluidtransfer/files/search.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// The quick file engine, on the real file system of whichever computer runs this.
void main() {
  late Directory tmp;
  late String a, b;
  setUp(() {
    // Resolved, as a Mac's temporary folder is behind a link.
    tmp = Directory(Directory.systemTemp.createTempSync('ff-fast').resolveSymbolicLinksSync());
    a = p.join(tmp.path, 'a');
    b = p.join(tmp.path, 'b');
    Directory(a).createSync();
    Directory(b).createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String path, [String text = 'x']) => (File(path)..parent.createSync(recursive: true)).writeAsStringSync(text);
  Future<ConflictAnswer?> never(Conflict c, int left) async => fail('no conflict expected');

  test('a folder is listed with names, sizes and dates', () {
    write(p.join(a, 'ünï ☂.txt'), 'hello');
    write(p.join(a, 'empty'), '');
    Directory(p.join(a, 'Sub')).createSync();
    final when = DateTime(2024, 1, 2, 3, 4, 6);
    File(p.join(a, 'ünï ☂.txt')).setLastModifiedSync(when);
    final l = {for (final e in listRaw(a)) e.name: e};
    expect(l.keys, unorderedEquals(['ünï ☂.txt', 'empty', 'Sub']));
    expect(l['ünï ☂.txt']!.size, 5);
    expect(DateTime.fromMicrosecondsSinceEpoch(l['ünï ☂.txt']!.modified), when);
    expect(l['Sub']!.isDir, isTrue);
    expect(l['empty']!.isDir, isFalse);
    expect(() => listRaw(p.join(a, 'nothing')), throwsA(isA<FileSystemException>()));
    write(p.join(a, '.secret'));
    expect(countRaw(a), 3);
  });

  test('a big folder is whole', () async {
    for (var i = 0; i < 3000; i++) {
      File(p.join(a, 'a rather long file name to fill the buffer $i.txt')).createSync();
    }
    expect(listRaw(a).length, 3000);
    final l = await listFolder(a);
    expect(l.first.name, endsWith(' 0.txt'));
    expect(l.last.name, endsWith(' 2999.txt'), reason: 'numbers count as numbers');
  });

  test('names sort by their numbers, the same way whatever is compared', () {
    const right = ['1.txt', '2.txt', '10.txt', '10a.txt', 'a', 'A1', 'a2', 'a02', 'a10', 'b', 'é'];
    for (var i = 0; i < right.length; i++) {
      for (var j = 0; j < right.length; j++) {
        expect(naturalCompare(right[i], right[j]).sign, (i - j).sign, reason: '${right[i]} and ${right[j]}');
      }
    }
    final rnd = Random(3), names = [for (var i = 0; i < 400; i++) String.fromCharCodes([for (var k = 0; k < 1 + rnd.nextInt(6); k++) '019aBz. -_'.codeUnitAt(rnd.nextInt(10))])];
    names.sort(naturalCompare);
    for (var i = 1; i < names.length; i++) {
      expect(naturalCompare(names[i - 1], names[i]), lessThanOrEqualTo(0));
    }
  });

  test('copies a tree with everything in it, dates and all', () async {
    final rnd = Random(1);
    for (var i = 0; i < 300; i++) {
      File(p.join(a, 'tree', 'd${i % 7}', 'f$i'))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([for (var k = 0; k < rnd.nextInt(5000); k++) rnd.nextInt(256)]);
    }
    Directory(p.join(a, 'tree', 'empty')).createSync();
    final old = DateTime(2023, 5, 6, 7, 8, 10);
    File(p.join(a, 'tree', 'd0', 'f0')).setLastModifiedSync(old);
    final ops = FileOps(Trash(p.join(tmp.path, 'Trash')));
    await ops.transfer([p.join(a, 'tree')], b, move: false, ask: never);
    for (var i = 0; i < 300; i++) {
      final rel = p.join('tree', 'd${i % 7}', 'f$i');
      expect(File(p.join(b, rel)).readAsBytesSync(), File(p.join(a, rel)).readAsBytesSync());
    }
    expect(Directory(p.join(b, 'tree', 'empty')).existsSync(), isTrue);
    expect(File(p.join(b, 'tree', 'd0', 'f0')).lastModifiedSync(), old);
    expect(Directory(b).listSync(recursive: true).where((e) => e.path.endsWith('.ftpart')), isEmpty);
  });

  test('a copy can be paused, and stopped without leaving half a file', () async {
    final big = File(p.join(a, 'big.bin')), out = big.openSync(mode: FileMode.write);
    final block = List.generate(1 << 20, (i) => i * 31 & 255);
    for (var i = 0; i < 24; i++) {
      out.writeFromSync(block);
    }
    out.closeSync();
    final ctl = CopyControl(2)..limit = 8 << 20;
    final run = copyTree([(src: big.path, dst: p.join(b, 'big.bin'), isDir: false, isLink: false)], ctl, ready: (n) async {
      expect(n, 24 << 20);
      return true;
    }, trouble: (_, _) async => 'stop');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    ctl.paused = true;
    ctl.stop();
    final r = await run;
    expect(r.done, isEmpty);
    expect(Directory(b).listSync(), isEmpty);
    ctl.free();
  }, skip: Platform.isMacOS ? 'a Mac copies this in one go' : null);

  test('what can’t be copied is asked about, and skipping goes on with the rest', () async {
    for (var i = 0; i < 60; i++) {
      write(p.join(a, 't', 'f${i.toString().padLeft(2, '0')}'), '$i');
    }
    // A folder in the way of a file.
    Directory(p.join(b, 't', 'f05', 'x')).createSync(recursive: true);
    final asked = <String>[], ctl = CopyControl(3);
    final r = await copyTree([(src: p.join(a, 't'), dst: p.join(b, 't'), isDir: true, isLink: false)], ctl, ready: (_) async => true, trouble: (x, _) async {
      asked.add(p.basename(x));
      return 'skip';
    });
    expect(asked, ['f05']);
    expect(r.failed.map(p.basename), ['f05']);
    expect(r.done, {0});
    expect(File(p.join(b, 't', 'f59')).readAsStringSync(), '59');
    ctl.free();
  });

  test('many things go to the Trash at once and come back', () async {
    final trash = Trash(p.join(tmp.path, 'Trash')), ops = FileOps(trash);
    for (var i = 0; i < 50; i++) {
      write(p.join(a, 'n$i.txt'), '$i');
    }
    write(p.join(b, 'n1.txt'), 'another');
    await ops.moveToTrash([for (var i = 0; i < 50; i++) p.join(a, 'n$i.txt')]);
    await ops.moveToTrash([p.join(b, 'n1.txt')]);
    expect(Directory(a).listSync(), isEmpty);
    expect(await trash.count(), 51);
    await ops.undo();
    await ops.undo();
    expect(File(p.join(a, 'n1.txt')).readAsStringSync(), '1');
    expect(File(p.join(b, 'n1.txt')).readAsStringSync(), 'another');
    expect(await trash.count(), 0);
    expect((await sizeMany([a])).$2, 50);
  });

  test('the notes of the Recycle Bin', () {
    final when = DateTime.fromMicrosecondsSinceEpoch(1735787045123456);
    expect(readInfo(writeInfo(r'C:\Users\demo\Ünï ☂.txt', 42, when)), (r'C:\Users\demo\Ünï ☂.txt', when));
    expect(readInfo(Uint8List(3)), isNull);
  });

  test('deleting on Windows uses the Recycle Bin', () async {
    final trash = Trash.forThisDevice(appData: p.join(tmp.path, 'data')), ops = FileOps(trash);
    write(p.join(a, 'one.txt'), '1');
    write(p.join(a, 'Folder', 'two.txt'), '2');
    final recs = await ops.moveToTrash([p.join(a, 'one.txt'), p.join(a, 'Folder')]);
    if (await RecycleBin.on(a) != null) expect(recs.first.trashedPath, contains(r'$Recycle.Bin'));
    expect(Directory(a).listSync(), isEmpty);
    final mine = [for (final r in await trash.list()) if (p.isWithin(a, r.originalPath)) r];
    expect(mine.map((r) => r.name), unorderedEquals(['one.txt', 'Folder']));
    await ops.undo();
    expect(File(p.join(a, 'one.txt')).readAsStringSync(), '1');
    expect(File(p.join(a, 'Folder', 'two.txt')).readAsStringSync(), '2');
  }, skip: !Platform.isWindows);

  test('names each system refuses', () {
    for (final n in ['a:b', 'what?', 'CON', 'nul.txt', 'end.']) {
      expect(FileOps.checkName(n, os: 'windows'), isNotNull, reason: n);
      expect(FileOps.checkName(n, os: 'linux'), isNull, reason: n);
    }
    expect(FileOps.checkName('a:b', os: 'android'), isNotNull);
    expect(FileOps.checkName('Console.txt', os: 'windows'), isNull);
    expect(FileOps.checkName('ü' * 200, os: 'linux'), isNotNull);
    expect(FileOps.checkName('ü' * 200, os: 'macos'), isNull);
  });

  test('search words', () {
    expect(nameTest('ext:jpg,png')('Trip.JPG'), isTrue);
    expect(nameTest('ext:jpg')('Trip.txt'), isFalse);
    expect(nameTest('-ext:jpg')('Trip.jpg'), isFalse);
    expect(nameTest('trip -old')('Trip old.jpg'), isFalse);
    expect(nameTest('trip -old')('Trip new.jpg'), isTrue);
    expect(nameTest('kind:video')('a.mp4'), isTrue);
    expect(nameTest('kind:video')('a.mp3'), isFalse);
    expect(nameTest(r're:^\d+\.txt$')('12.txt'), isTrue);
    expect(nameTest('re:[')('x'), isFalse, reason: 'not finished typing');
    expect(nameTest('-old')('-old.txt'), isTrue, reason: 'a dash on its own is only a dash');
  });

  test('search finds names and text, again after something changed', () async {
    write(p.join(a, 'one', 'Letter to Sam.txt'), 'nothing here');
    write(p.join(a, 'one', 'two', 'notes.txt'), 'Buy a LETTER opener');
    write(p.join(a, '.hidden', 'letter.txt'));
    Future<List<String>> look(String q, {bool inside = false}) async {
      final got = <FsItem>[], done = Completer<bool>();
      DeepSearch(a, q, const FindFilter(), hidden: false, inside: inside, onFound: got.addAll, onDone: done.complete);
      await done.future.timeout(const Duration(seconds: 20));
      return got.map((i) => i.name).toList()..sort();
    }

    expect(await look('letter'), ['Letter to Sam.txt']);
    expect(await look('letter', inside: true), ['Letter to Sam.txt', 'notes.txt']);
    write(p.join(a, 'one', 'two', 'new letter.txt'));
    expect(await look('letter'), ['Letter to Sam.txt', 'new letter.txt']);
    File(p.join(a, 'one', 'Letter to Sam.txt')).deleteSync();
    expect(await look('letter'), ['new letter.txt']);
  });

  test('duplicates are found by content', () async {
    write(p.join(a, 'one.txt'), 'the same');
    write(p.join(a, 'deep', 'two.txt'), 'the same');
    write(p.join(a, 'three.txt'), 'the sAme');
    write(p.join(a, '.git', 'four.txt'), 'the same');
    final l = await findSame(a);
    expect(l.single.files.map((f) => p.basename(f.path)), unorderedEquals(['one.txt', 'two.txt']));
    expect(l.single.spare, 8);
  });

  test('files come out of folders, and go back in one step', () async {
    write(p.join(a, 'x', 'y', '1.txt'));
    write(p.join(a, 'x', '2.txt'));
    write(p.join(a, '3.txt'));
    final ops = FileOps(Trash(p.join(tmp.path, 'Trash')));
    await ops.asOne('Flatten', () async {
      final (files, folders) = await insideFolders(a);
      expect(folders, [p.join(a, 'x')]);
      await ops.transfer(files, a, move: true, ask: never);
      expect(onlyFolders(p.join(a, 'x')), isTrue);
      await ops.moveToTrash(folders);
    });
    expect(Directory(a).listSync().map((e) => p.basename(e.path)), unorderedEquals(['1.txt', '2.txt', '3.txt']));
    expect(ops.undoStack.length, 1);
    await ops.undo();
    expect(File(p.join(a, 'x', 'y', '1.txt')).existsSync(), isTrue);
    expect(File(p.join(a, '1.txt')).existsSync(), isFalse);
    await ops.redo();
    expect(File(p.join(a, '1.txt')).existsSync(), isTrue);
  });

  test('sums, paths with variables, tables and differences', () {
    expect(calculate('2+3*4'), '14');
    expect(calculate('(1+2)^2 / 3'), '3');
    expect(calculate('0.1+0.2'), '0.3');
    expect(calculate('-3*-2'), '6');
    for (final no in ['2026', '1/0', '2+', 'a+b', '12-', '(1+2']) {
      expect(calculate(no), isNull, reason: no);
    }
    const env = {'AppData': r'C:\Data', 'HOME': '/home/demo'};
    expect(expandVars(r'%APPDATA%\x', env), r'C:\Data\x');
    expect(expandVars(r'$HOME/x ${HOME} $NOPE %NOPE%', env), r'/home/demo/x /home/demo $NOPE %NOPE%');
    expect(readTable('a;b\n"x;1";"say ""hi"""\n'), [['a', 'b'], ['x;1', 'say "hi"']]);
    expect(diffLines(['a', 'b', 'c'], ['a', 'x', 'c']), [(0, 'a'), (-1, 'b'), (1, 'x'), (0, 'c')]);
    expect(diffLines([], ['x']), [(1, 'x')]);
  });
}
