import 'dart:io';
import 'dart:ui';

import 'package:fluidtransfer/files/ntfs.dart';
import 'package:fluidtransfer/files/space.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// "See what takes space": the scan, the treemap, and reading an NTFS drive's file table.
void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ft-space'));
  tearDown(() => tmp.deleteSync(recursive: true));
  void file(String rel, int size) => File(p.join(tmp.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(List.filled(size, 1));

  test('adds up folders, lists the largest files and types', () async {
    file('Videos/a.mp4', 900 << 10);
    file('Videos/old/b.mp4', 300 << 10);
    file('Pictures/c.jpg', 200 << 10);
    file('Pictures/tiny.jpg', 1000);
    file('note.txt', 10);
    Directory(p.join(tmp.path, 'Empty')).createSync();
    Link(p.join(tmp.path, 'loop')).createSync(tmp.path);
    final s = SpaceScan(tmp.path, workers: 3);
    await s.start();
    expect(s.scanning, isFalse);
    expect(s.tree.size, (1400 << 10) + 1010);
    expect(s.tree.files, 5);
    expect(s.tree.sorted.map((n) => n.name), ['Videos', 'Pictures', 'Empty']);
    expect(s.tree.kids['Videos']!.kids['old']!.size, 300 << 10);
    expect(s.tree.kids['Pictures']!.smallFiles, 1, reason: 'small files are only counted');
    expect(s.largest.map((n) => n.name), ['a.mp4', 'b.mp4', 'c.jpg']);
    expect(s.largest[1].path, p.join(tmp.path, 'Videos/old/b.mp4'));
    expect((s.exts['mp4']!.files, s.exts['mp4']!.bytes), (2, 1200 << 10));
    expect((s.exts['jpg']!.files, s.exts['txt']!.files), (2, 1));
    s.removed(s.tree.kids['Videos']!.kids['old']!);
    expect(s.tree.size, (1100 << 10) + 1010);
    expect(s.largest.map((n) => n.name), ['a.mp4', 'c.jpg']);
    s.dispose();
  });

  test('a folder that can’t be read is counted, not fatal', () async {
    file('ok/x.bin', 70 << 10);
    file('no/y.bin', 70 << 10);
    Process.runSync('chmod', ['000', p.join(tmp.path, 'no')]);
    final s = SpaceScan(tmp.path);
    await s.start();
    Process.runSync('chmod', ['755', p.join(tmp.path, 'no')]);
    expect(s.tree.size, 70 << 10);
    expect(s.denied, 1);
    s.dispose();
  }, skip: Platform.environment['USER'] == 'root');

  test('stopping ends it', () async {
    for (var i = 0; i < 200; i++) {
      file('d$i/x', 10);
    }
    final s = SpaceScan(tmp.path);
    final f = s.start();
    s.stop();
    await f;
    expect(s.scanning, isFalse);
    s.dispose();
  });

  test('treemap: areas match sizes, nothing overlaps or sticks out', () {
    final root = SpaceNode('/', null, size: 600, files: 6);
    for (final (n, z) in [('a', 300), ('b', 150), ('c', 80), ('d', 40), ('e', 20), ('f', 10)]) {
      root.kids[n] = SpaceNode(n, root, isDir: false, size: z, files: 1);
    }
    const area = Rect.fromLTWH(0, 0, 400, 300);
    final boxes = treemap(root, area);
    expect(boxes.length, 6);
    for (final b in boxes) {
      expect(b.rect.width * b.rect.height, closeTo(b.node.size / 600 * 400 * 300, 1), reason: b.node.name);
      expect(area.inflate(.01).contains(b.rect.topLeft) && area.inflate(.01).contains(b.rect.bottomRight), isTrue, reason: b.node.name);
      expect(b.rect.longestSide / b.rect.shortestSide, lessThan(4), reason: '${b.node.name} is a sliver');
      for (final o in boxes) {
        if (o != b) expect(b.rect.deflate(.01).overlaps(o.rect.deflate(.01)), isFalse, reason: '${b.node.name} and ${o.node.name}');
      }
    }
    expect(treemap(root, const Rect.fromLTWH(0, 0, 0, 0)), isEmpty);
  });

  final ntfs = ['/usr/sbin/mkntfs', '/usr/sbin/ntfscp'].every((x) => File(x).existsSync());
  test('reads a real NTFS file table', skip: ntfs ? false : 'no NTFS tools here', () async {
    final img = p.join(tmp.path, 'disk.img');
    File(img).openSync(mode: FileMode.write)
      ..truncateSync(24 << 20)
      ..closeSync();
    expect(Process.runSync('/usr/sbin/mkntfs', ['-F', '-Q', '-q', img]).exitCode, 0);
    file('src/Big Vidéo.mp4', 3 << 20);
    file('src/small.txt', 300); // lives inside the table itself
    file('src/mid.zip', 100 << 10);
    for (final n in ['Big Vidéo.mp4', 'small.txt', 'mid.zip']) {
      final r = Process.runSync('/usr/sbin/ntfscp', [img, p.join(tmp.path, 'src', n), n]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    final all = <int, MftEntry>{};
    final r = ImageReader(img);
    readMft(r, (b, _) => all.addEntries([for (final e in b) MapEntry(e.id, e)]));
    r.close();
    final s = SpaceScan(r'C:\')..takeTable(all);
    expect({for (final n in s.tree.kids.values) if (!n.isDir) n.name: n.size}, {'Big Vidéo.mp4': 3 << 20, 'mid.zip': 100 << 10});
    expect(s.exts['txt']!.bytes, 300);
    expect(s.tree.size, greaterThanOrEqualTo((3 << 20) + (100 << 10) + 300));
    s.dispose();
  });

  test('something that isn’t NTFS is refused', () {
    file('x.img', 8192);
    expect(() => readMft(ImageReader(p.join(tmp.path, 'x.img')), (_, _) {}), throwsFormatException);
  });
}
