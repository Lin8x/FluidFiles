import 'dart:io';

import 'package:fluidtransfer/files/hidden.dart';
import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/ops.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Android/data and Android/obb, with a stand-in for the helper that Shizuku runs. Like the
/// real one, it says "another drive" when something moves in or out.
class FakeHelper implements HiddenBackend {
  final String root;
  FakeHelper(this.root);
  HiddenState now = HiddenState.ready;
  final ops = <String>[];
  int asked = 0;

  @override
  Future<HiddenState> state() async => now;
  @override
  Future<void> ask() async => asked++;
  @override
  Future<void> openManager() async {}

  List<Object?> _row(FileSystemEntity e) {
    final s = e.statSync();
    return [p.basename(e.path), s.type == FileSystemEntityType.directory, s.size, s.modified.millisecondsSinceEpoch, e.path];
  }

  void _copy(String from, String to) {
    if (FileSystemEntity.isDirectorySync(from)) {
      Directory(to).createSync(recursive: true);
      for (final e in Directory(from).listSync()) {
        _copy(e.path, p.join(to, p.basename(e.path)));
      }
    } else {
      File(from).copySync(to);
    }
  }

  void _move(String from, String to) => FileSystemEntity.isDirectorySync(from) ? Directory(from).renameSync(to) : File(from).renameSync(to);

  @override
  Future<(List<List<Object?>>, String)> run(String op, List<String> a, {void Function(int, String)? onProgress, void Function(void Function(String) control)? onStart}) async {
    if (now != HiddenState.ready) throw FileSystemException('no', a.first, const OSError('', 13));
    ops.add(op);
    onStart?.call((_) {});
    switch (op) {
      case 'list':
        return ([for (final e in Directory(a[0]).listSync()) _row(e)], '');
      case 'count':
        return (<List<Object?>>[], '${Directory(a[0]).listSync().length}');
      case 'stat':
        final t = FileSystemEntity.typeSync(a[0]);
        if (t == FileSystemEntityType.notFound) return (<List<Object?>>[], '');
        final s = FileStat.statSync(a[0]);
        return (<List<Object?>>[], '["x",${t == FileSystemEntityType.directory},${s.size},${s.modified.millisecondsSinceEpoch}]');
      case 'size':
        return (<List<Object?>>[], '3 1');
      case 'find':
        return ([for (final e in Directory(a[0]).listSync(recursive: true)) if (p.basename(e.path).contains(a[1])) _row(e)], '');
      case 'mkdir':
        Directory(a[0]).createSync(recursive: true);
      case 'create':
        File(a[0]).createSync(exclusive: true);
      case 'delete':
        File(a[0]).deleteSync(recursive: true);
      case 'copy':
        _copy(a[0], a[1]);
        onProgress?.call(3, p.basename(a[0]));
      case 'move':
        _move(a[0], a[1]);
      case 'rename':
        if (p.isWithin(root, a[0]) != p.isWithin(root, a[1])) throw FileSystemException('Couldn’t rename', a[0], const OSError('cross-device', 18));
        _move(a[0], a[1]);
    }
    return (<List<Object?>>[], '');
  }
}

void main() {
  late Directory tmp;
  late String data, game, out;
  late FakeHelper helper;
  late FileOps ops;
  final realBackend = HiddenFolders.backend, realCovers = HiddenFolders.covers;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ft-hidden');
    data = p.join(tmp.path, 'Android', 'data');
    game = p.join(data, 'com.example.game');
    out = p.join(tmp.path, 'Download');
    Directory(game).createSync(recursive: true);
    Directory(out).createSync();
    File(p.join(game, 'save.txt')).writeAsStringSync('abc');
    HiddenFolders.backend = helper = FakeHelper(data);
    HiddenFolders.covers = (x) => p.equals(x, data) || p.isWithin(data, x);
    HiddenFolders.outside = p.join(tmp.path, 'open');
    ops = FileOps(Trash(p.join(tmp.path, 'Trash')));
  });
  tearDown(() async {
    HiddenFolders.backend = realBackend;
    HiddenFolders.covers = realCovers;
    await tmp.delete(recursive: true);
  });

  Future<ConflictAnswer?> never(Conflict c, int left) async => fail('no conflict expected');

  test('knows which folders Android hides', () {
    for (final x in ['/storage/emulated/0/Android/data', '/storage/emulated/0/Android/data/com.a/files', '/storage/emulated/10/Android/obb', '/storage/1A2B-3C4D/Android/data/x', '/sdcard/Android/data', '/storage/emulated/0/Download/../Android/data', '/storage/emulated/0/android/Data']) {
      expect(HiddenFolders.matches(x), isTrue, reason: x);
    }
    for (final x in ['/storage/emulated/0/Android', '/storage/emulated/0/Android/media/com.a', '/storage/emulated/0/Android/database', '/storage/emulated/0/Download/Android/data', '/home/me/Android/data']) {
      expect(HiddenFolders.matches(x), isFalse, reason: x);
    }
  });

  test('lists, copies out and in, and moves with undo', () async {
    expect((await listFolder(game)).single.size, 3);
    expect(await countItems(data), 1);
    await ops.transfer([p.join(game, 'save.txt')], out, move: false, ask: never);
    expect(File(p.join(out, 'save.txt')).readAsStringSync(), 'abc');

    await ops.transfer([p.join(game, 'save.txt')], p.join(out), move: true, ask: (c, _) async => const ConflictAnswer(ConflictChoice.replace));
    expect(File(p.join(game, 'save.txt')).existsSync(), isFalse, reason: 'moved out by copying, then removing');
    expect(helper.ops, contains('rename'), reason: 'a quick move is tried first');
    await ops.undo();
    expect(File(p.join(game, 'save.txt')).readAsStringSync(), 'abc');
  });

  test('renames, makes and trashes in there', () async {
    await ops.rename(p.join(game, 'save.txt'), 'old.txt');
    await ops.newFolder(game);
    await ops.newFile(game);
    expect({for (final i in await listFolder(game)) i.name}, {'old.txt', 'New folder', 'New document.txt'});
    await ops.moveToTrash([p.join(game, 'old.txt')]);
    expect((await ops.trash.list()).single.name, 'old.txt');
    await ops.undo();
    expect(File(p.join(game, 'old.txt')).existsSync(), isTrue);
  });

  test('Android’s own folder is never moved or deleted', () async {
    await expectLater(ops.moveToTrash([data]), throwsA(isA<FileSystemException>()));
    await expectLater(ops.rename(data, 'data2'), throwsA(isA<FileSystemException>()));
    await expectLater(ops.transfer([data], out, move: true, ask: never), throwsA(isA<FileSystemException>()));
    expect(Directory(game).existsSync(), isTrue);
  });

  test('other apps get a copy, made again only after a change', () async {
    final f = p.join(game, 'save.txt');
    final a = await HiddenFolders.readable(f);
    expect(a, isNot(f));
    expect(await HiddenFolders.readable(f), a);
    File(f).writeAsStringSync('changed');
    expect(File(await HiddenFolders.readable(f)).readAsStringSync(), 'changed');
    expect(await HiddenFolders.readable(p.join(out, 'x')), p.join(out, 'x'));
  });

  test('without Shizuku the folder is still seen, and says what it needs until it opens', () async {
    helper.now = HiddenState.stopped;
    expect({for (final i in await listFolder(p.dirname(data))) i.name}, {'data'});
    final c = FmController(ops: ops, home: tmp.path, start: Loc.dir(data));
    addTearDown(c.dispose);
    await c.load(c.pane);
    expect(c.pane.needs, HiddenState.stopped);
    expect(c.pane.error, contains('hides'));
    helper.now = HiddenState.ready;
    await c.load(c.pane);
    expect(c.pane.needs, isNull);
    expect(c.pane.visible.single.name, 'com.example.game');
  });

  test('Home is made of the folders that open when Android refuses the storage itself', () async {
    HiddenFolders.covers = realCovers;
    final home = p.join(tmp.path, 'storage'), own = p.join(tmp.path, 'own');
    Directory(own).createSync();
    for (final d in ['DCIM', 'Download', 'Mine', 'Other']) {
      Directory(p.join(home, d)).createSync(recursive: true);
    }
    expect({for (final i in await homeParts(home, added: [p.join(home, 'Mine')])) i.name}, {'DCIM', 'Download', 'Mine'});
    expect((await homeParts(p.join(tmp.path, 'gone'), own: () async => own)).single.path, own);

    // No folder at all behaves like a refused one: both throw when they're listed.
    final c = FmController(ops: ops, home: p.join(tmp.path, 'gone'));
    addTearDown(c.dispose);
    var told = 0;
    c
      ..homeInstead = (() => homeParts(home))
      ..onHomeInstead = () => told++;
    await c.load(c.pane);
    await c.load(c.pane);
    expect(c.pane.error, isNull);
    expect({for (final i in c.pane.visible) i.name}, {'DCIM', 'Download'});
    expect(told, 1);
  });
}
