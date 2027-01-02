import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:fluidtransfer/core/handover.dart';
import 'package:fluidtransfer/files/clipboard.dart';
import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/rename.dart';
import 'package:fluidtransfer/files/search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fluidtransfer/ui/files/fm_keys.dart';
import 'package:path/path.dart' as p;

FsItem f(String name, {bool dir = false, int size = 10, DateTime? at}) => FsItem(path: '/x/$name', name: name, isDir: dir, size: size, modified: at ?? DateTime(2025, 3, 4));

/// Names, patterns, filters, headings and the clipboard's formats.
void main() {
  test('new names from a pattern, with the extension kept', () {
    final items = [f('IMG_1.JPG'), f('IMG_2.tar.gz'), f('v1.2 notes', dir: true)];
    List<String> names(Map<String, String> m) => m.values.toList();
    expect(names(renamePlan(items, pattern: 'Trip {n}')), ['Trip 01.JPG', 'Trip 02.gz', 'Trip 03']);
    expect(names(renamePlan(items, find: 'IMG', replace: 'Foto')), ['Foto_1.JPG', 'Foto_2.tar.gz', 'v1.2 notes']);
    expect(names(renamePlan(items, pattern: '{date} {name}', letters: NameCase.upper)).first, '2025-03-04 IMG_1.JPG');
    expect(names(renamePlan(items, pattern: '{n}', start: 99)), ['099.JPG', '100.gz', '101']);
    expect(names(renamePlan([f('{n}.txt')], pattern: '{name}')), ['{n}.txt']);
    expect(renameTwins(renamePlan([f('a.txt'), f('b.txt'), f('c.md')], pattern: 'same')), {'/x/a.txt', '/x/b.txt'});
  });

  test('typed names: parts, words and patterns', () {
    expect(nameTest('trip')('My Trip.jpg'), isTrue);
    expect(nameTest('jpg trip')('My Trip.jpg'), isTrue);
    expect(nameTest('trip png')('My Trip.jpg'), isFalse);
    expect(nameTest('*.jpg')('My Trip.JPG'), isTrue);
    expect(nameTest('*.jpg')('jpg.txt'), isFalse);
    expect(nameTest('a?.txt')('ab.txt'), isTrue);
    expect(nameTest('(1)*')('(1) x'), isTrue, reason: 'signs are only signs');
  });

  test('filters', () {
    final now = DateTime(2026, 12, 25, 15);
    expect(FindDate.today.fits(DateTime(2026, 12, 25, 0, 1), now), isTrue);
    expect(FindDate.today.fits(DateTime(2026, 12, 24, 23), now), isFalse);
    expect(FindDate.week.fits(DateTime(2026, 12, 19, 1), now), isTrue);
    expect(const FindFilter(kind: FindKind.document).fits(f('a.pdf')), isTrue);
    expect(const FindFilter(size: FindSize.mb).fits(f('a', dir: true, size: 0)), isFalse);
    expect(const FindFilter(size: FindSize.mb).fits(f('a.pdf', size: 2 << 20)), isTrue);
  });

  test('headings by date, size and letter keep their order', () {
    final now = DateTime(2026, 12, 25, 15);
    final l = [f('old.txt', at: DateTime(2023, 1, 1)), f('new.txt', at: now), f('mid.txt', at: DateTime(2026, 12, 23))];
    sortItems(l, SortKey.name, true, group: GroupKey.date, now: now);
    expect([for (final i in l) GroupKey.date.of(i, now).$2], ['Today', 'Earlier this week', '2023']);
    expect(GroupKey.letter.of(f('émile'), now).$2, 'É');
    expect(GroupKey.letter.of(f('9 lives'), now).$2, '0 to 9 and signs');
    expect(GroupKey.size.of(f('x', size: 5 << 20), now).$2, '1 to 100 MB');
  });

  test('Windows’ list of files', () {
    final b = dropFiles([r'C:\a', 'D:\\é']);
    expect(b.sublist(0, 4), [20, 0, 0, 0]);
    expect(b[16], 1);
    final text = String.fromCharCodes(b.buffer.asUint16List(20));
    expect(text, 'C:\\a\x00D:\\é\x00\x00');
  });

  test('shortcuts as a Mac writes them', () {
    expect(macKeys('Ctrl+Shift+N'), '⇧⌘N');
    expect(macKeys('Ctrl+Alt+Backspace'), '⌥⌘⌫');
    expect(macKeys('Space'), 'Space');
    expect(macKeys('Ctrl+,'), '⌘,');
  });

  test('a second start hands its folder to the one that runs, with the right key only', () async {
    final dir = await Directory.systemTemp.createTemp('ft-hand');
    addTearDown(() => dir.delete(recursive: true));
    final got = Completer<List<String>>(), first = Handover(dir.path);
    expect(await Handover(dir.path).give(['/x']), isFalse, reason: 'nothing runs');
    await first.listen((paths, search, _) {
      expect(search, isTrue);
      got.complete(paths);
    });
    addTearDown(first.close);
    expect(await Handover(dir.path).give(['/home/demo/Folder with ü'], search: true), isTrue);
    expect(await got.future, ['/home/demo/Folder with ü']);
    final note = File(p.join(dir.path, 'window.json')), j = jsonDecode(note.readAsStringSync()) as Map;
    if (!Platform.isWindows) expect(note.statSync().mode & 0x3f, 0);
    note.writeAsStringSync(jsonEncode({...j, 'key': 'wrong'}));
    expect(await Handover(dir.path).give(['/y']), isFalse);
    expect(pathsIn(['--flag', 'file:///tmp/a%20b', '/tmp/c/']), ['/tmp/a b', '/tmp/c']);
  });
}
