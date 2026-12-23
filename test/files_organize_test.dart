import 'dart:io';

import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/notes.dart';
import 'package:fluidtransfer/files/ops.dart';
import 'package:fluidtransfer/files/organize.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late FileOps ops;
  late FileNotes notes;
  late String dir;
  String at(String n) => p.join(dir, n);
  List<String> names([String sub = '']) => Directory(p.join(dir, sub)).listSync().map((e) => p.basename(e.path)).toList()..sort();

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ft-org');
    dir = p.join(tmp.path, 'Downloads');
    await Directory(at('Keep')).create(recursive: true);
    for (final (n, y) in [('a.jpg', 2024), ('b.png', 2025), ('Song.mp3', 2025), ('Report.pdf', 2025), ('zoo', 2025), ('half.crdownload', 2025), ('.hidden', 2025)]) {
      await File(at(n)).writeAsString(n);
      await File(at(n)).setLastModified(DateTime(y, 3, 4));
    }
    notes = FileNotes(tmp.path, xattr: false);
    ops = FileOps(Trash(p.join(tmp.path, 'trash')), notes: notes);
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<Map<String, List<String>>> plan(OrganizeBy by) async =>
      (await organizePlan(await listFolder(dir), by, notes)).map((k, v) => MapEntry(k, v.map(p.basename).toList()..sort()));

  test('every way to sort', () async {
    expect(await plan(OrganizeBy.kind), {'Pictures': ['a.jpg', 'b.png'], 'Documents': ['Report.pdf'], 'Music': ['Song.mp3'], 'Other': ['zoo']});
    expect((await plan(OrganizeBy.ext)).keys, unorderedEquals(['JPG', 'PNG', 'MP3', 'PDF', 'No extension']));
    expect((await plan(OrganizeBy.month)).keys, ['2025-03', '2024-03']);
    expect((await plan(OrganizeBy.year)).keys, ['2025', '2024']);
    expect((await plan(OrganizeBy.size)).keys, ['Small (under 1 MB)']);
    expect(await plan(OrganizeBy.letter), {'A–F': ['a.jpg', 'b.png'], 'N–S': ['Report.pdf', 'Song.mp3'], 'T–Z': ['zoo']});
    await notes.setTag(at('a.jpg'), 'red');
    expect((await plan(OrganizeBy.tag))['Red'], ['a.jpg']);
    await notes.setFrom(at('b.png'), 'Pixel Demo');
    expect((await plan(OrganizeBy.source))['Pixel Demo'], ['b.png']);
  });

  test('organizes in one go; tags follow; one Undo puts it all back', () async {
    await notes.setTag(at('a.jpg'), 'red');
    final before = names();
    expect(await ops.organize(dir, await organizePlan(await listFolder(dir), OrganizeBy.kind, notes)), 5);
    expect(names('Pictures'), ['a.jpg', 'b.png']);
    expect(names(), ['.hidden', 'Documents', 'Keep', 'Music', 'Other', 'Pictures', 'half.crdownload'], reason: 'folders, hidden and unfinished files stay');
    expect(notes.of(at('Pictures/a.jpg')).tag, 'red');
    await ops.undo();
    expect(names(), before);
    expect(notes.of(at('a.jpg')).tag, 'red');
  });

  test('a rule sorts new files only', () async {
    final w = OrganizeWatcher(ops.organize, notes: notes, settle: const Duration(milliseconds: 200))..update([OrganizeRule(dir, OrganizeBy.kind)]);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await File(at('new.jpg')).writeAsString('x');
    for (var i = 0; i < 100 && !File(at('Pictures/new.jpg')).existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    w.dispose();
    expect(names('Pictures'), ['new.jpg']);
    expect(names(), contains('a.jpg'), reason: 'what was there before is left alone');
  });

  test('comments and tags on the file itself (Linux)', () async {
    final n = FileNotes(tmp.path);
    await n.setComment(at('Report.pdf'), ' Final version ');
    await n.setTag(at('Report.pdf'), 'blue');
    expect(n.of(at('Report.pdf')).comment, 'Final version');
    expect(n.of(at('Report.pdf')).tag, 'blue');
    await File(at('Report.pdf')).rename(at('R.pdf'));
    await n.moved(at('Report.pdf'), at('R.pdf'));
    expect(FileNotes(tmp.path).of(at('R.pdf')).comment, 'Final version');
    await n.setComment(at('R.pdf'), '');
    await n.setTag(at('R.pdf'), null);
    expect(n.of(at('R.pdf')).isEmpty, isTrue);
  });
}
