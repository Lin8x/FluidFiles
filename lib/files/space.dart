import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'kinds.dart';
import 'ntfs.dart';

/// A folder or file in the Space view.
class SpaceNode {
  final String name;
  final SpaceNode? parent;
  final bool isDir;
  int size; // with everything inside
  int files; // how many are inside (1 for a file)
  final Map<String, SpaceNode> kids = {};

  /// Files too small to list one by one.
  int smallSize = 0, smallFiles = 0;
  SpaceNode(this.name, this.parent, {this.isDir = true, this.size = 0, this.files = 0});

  String get path => parent == null ? name : p.join(parent!.path, name);

  List<SpaceNode>? _sorted;

  /// Biggest first.
  List<SpaceNode> get sorted => _sorted ??= kids.values.toList()..sort((a, b) => b.size.compareTo(a.size));

  void _add(int bytes, int count) {
    for (SpaceNode? n = this; n != null; n = n.parent) {
      n
        ..size += bytes
        ..files += count
        .._sorted = null;
    }
  }
}

/// How much one file type takes up.
class ExtUse {
  final String ext;
  int files = 0, bytes = 0;
  ExtUse(this.ext);
}

/// Files at least this big are listed one by one; smaller ones are counted with their folder.
/// That keeps millions of files from filling the memory.
const _listed = 64 << 10;

/// Scans a folder or drive for what takes space. Results come in while it scans. Folders are
/// read by several isolates at once; on Windows, an NTFS drive's file table is read directly
/// when the app may (as administrator), which takes seconds.
class SpaceScan extends ChangeNotifier {
  final String root;
  late SpaceNode tree = SpaceNode(root, null);
  final Map<String, ExtUse> exts = {};
  final List<SpaceNode> largest = [];
  bool scanning = false;

  /// 0 to 1 when it's known how far it is.
  double? progress;
  Duration took = Duration.zero;
  bool usedTable = false;

  /// Folders that couldn't be read (they belong to the system or someone else).
  int denied = 0;
  String? error;
  final int workers;
  SpaceScan(this.root, {int? workers}) : workers = workers ?? math.max(2, math.min(8, Platform.numberOfProcessors - 1));

  final _isolates = <Isolate>[];
  Timer? _tick;
  Completer<void>? _done;

  Future<void> start() async {
    stop();
    tree = SpaceNode(root, null);
    exts.clear();
    largest.clear();
    denied = 0;
    error = null;
    progress = null;
    scanning = true;
    usedTable = false;
    final clock = Stopwatch()..start();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => notifyListeners());
    notifyListeners();
    final done = _done = Completer<void>();
    try {
      if (!Directory(root).existsSync()) throw const FileSystemException('It isn’t there any more.');
      if (!(Platform.isWindows && RegExp(r'^[A-Za-z]:\\?$').hasMatch(root) && await _table(done))) await _walk(done);
    } on FileSystemException catch (e) {
      error = e.message;
    }
    if (_done != done) return; // stopped or started again
    took = clock.elapsed;
    _finish();
  }

  void _finish() {
    _tick?.cancel();
    for (final i in _isolates) {
      i.kill(priority: Isolate.immediate);
    }
    _isolates.clear();
    scanning = false;
    progress = null;
    notifyListeners();
  }

  void stop() {
    final d = _done;
    _done = null;
    if (d != null && !d.isCompleted) d.complete();
    if (scanning) _finish();
  }

  /// Takes in one folder's worth of results.
  void _take(SpaceNode dir, List<(String, int)> files, int small, int smallCount, List<(String, int, int)> types) {
    var bytes = small, count = smallCount;
    dir
      ..smallSize += small
      ..smallFiles += smallCount;
    for (final (name, size) in files) {
      final n = SpaceNode(name, dir, isDir: false, size: size, files: 1);
      dir.kids[name] = n;
      bytes += size;
      count++;
      _rank(n);
    }
    if (count > 0) dir._add(bytes, count);
    for (final (e, n, b) in types) {
      (exts[e] ??= ExtUse(e))
        ..files += n
        ..bytes += b;
    }
  }

  void _rank(SpaceNode n) {
    const keep = 200;
    if (largest.length >= keep && n.size <= largest.last.size) return;
    var lo = 0, hi = largest.length;
    while (lo < hi) {
      final m = (lo + hi) >> 1;
      largest[m].size >= n.size ? lo = m + 1 : hi = m;
    }
    largest.insert(lo, n);
    if (largest.length > keep) largest.removeLast();
  }

  Future<void> _walk(Completer<void> done) async {
    final skip = _otherMounts(root);
    final queue = <SpaceNode>[tree], idle = <SendPort>[];
    final busy = <int, List<SpaceNode>>{};
    var job = 0;
    final rx = ReceivePort();
    void feed() {
      while (idle.isNotEmpty && queue.isNotEmpty) {
        final n = math.min(queue.length, math.max(1, math.min(64, queue.length ~/ workers)));
        final part = queue.sublist(queue.length - n);
        queue.length -= n;
        busy[++job] = part;
        idle.removeLast().send((job, [for (final d in part) d.path]));
      }
      if (queue.isEmpty && busy.isEmpty && !done.isCompleted) done.complete();
    }

    rx.listen((m) {
      if (_done != done) return;
      switch (m) {
        case final SendPort s:
          idle.add(s);
          feed();
        case (final int id, final List<_DirResult?> results, final SendPort s):
          final dirs = busy.remove(id)!;
          for (final (i, r) in results.indexed) {
            final d = dirs[i];
            if (r == null) {
              denied++;
              continue;
            }
            _take(d, r.files, r.small, r.smallCount, r.types);
            for (final name in r.dirs) {
              final k = SpaceNode(name, d);
              if (skip.contains(k.path)) continue;
              d.kids[name] = k;
              queue.add(k);
            }
          }
          idle.add(s);
          feed();
      }
    });
    for (var i = 0; i < workers && _done == done; i++) {
      final iso = await Isolate.spawn(_worker, rx.sendPort);
      _done == done ? _isolates.add(iso) : iso.kill(priority: Isolate.immediate);
    }
    await done.future;
    rx.close();
  }

  /// Reads an NTFS drive's file table. False when that isn't allowed or it isn't NTFS.
  Future<bool> _table(Completer<void> done) async {
    final rx = ReceivePort();
    final ok = Completer<bool>();
    final all = <int, MftEntry>{};
    rx.listen((m) {
      if (m is (List<MftEntry>, double)) {
        for (final e in m.$1) {
          all[e.id] = e;
        }
        progress = m.$2;
      } else if (!ok.isCompleted) {
        ok.complete(m == true);
      }
    });
    _isolates.add(await Isolate.spawn(_tableMain, (rx.sendPort, root.substring(0, 2)), onExit: rx.sendPort));
    final good = await Future.any([ok.future, done.future.then((_) => false)]);
    rx.close();
    if (!good || _done != done) return false;
    usedTable = true;
    takeTable(all);
    return true;
  }

  /// Puts the file table's entries together into the tree.
  @visibleForTesting
  void takeTable(Map<int, MftEntry> all) {
    final nodes = <int, SpaceNode?>{mftRoot: tree};
    SpaceNode? dir(int id, [int depth = 0]) {
      if (nodes.containsKey(id)) return nodes[id];
      final e = all[id];
      if (e == null || !e.isDir || depth > 200) return null;
      nodes[id] = null; // a loop ends here
      final up = dir(e.parent, depth + 1);
      return nodes[id] = up == null ? null : up.kids[e.name] ??= SpaceNode(e.name, up);
    }

    final by = <SpaceNode, _DirResult>{};
    for (final e in all.values) {
      if (e.isDir) {
        if (e.id != mftRoot) dir(e.id);
        continue;
      }
      final d = dir(e.parent);
      if (d != null) (by[d] ??= _DirResult()).add(e.name, e.size);
    }
    for (final MapEntry(key: d, value: r) in by.entries) {
      _take(d, r.files, r.small, r.smallCount, r.types);
    }
  }

  /// Takes something out after it was moved to the Trash.
  void removed(SpaceNode n) {
    if (n.parent?.kids.remove(n.name) == null) return;
    n.parent!._add(-n.size, -n.files);
    bool inside(SpaceNode? x) {
      for (; x != null; x = x.parent) {
        if (x == n) return true;
      }
      return false;
    }

    for (final x in largest.where(inside)) {
      final e = exts[extOf(x.name)];
      if (e != null) {
        e
          ..files -= 1
          ..bytes -= x.size;
      }
    }
    largest.removeWhere(inside);
    notifyListeners();
  }

  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

/// Other drives and system folders inside [root], which aren't part of what it takes up.
Set<String> _otherMounts(String root) {
  if (!Platform.isLinux && !Platform.isMacOS) return const {};
  final out = <String>{if (root == '/') ...['/proc', '/sys', '/dev', '/run', if (Platform.isMacOS) ...['/Volumes', '/System/Volumes']]};
  try {
    for (final l in File('/proc/mounts').readAsLinesSync()) {
      final m = l.split(' ')[1].replaceAll(r'\040', ' ');
      if (m != root && p.isWithin(root, m)) out.add(m);
    }
  } catch (_) {}
  return out;
}

class _DirResult {
  final dirs = <String>[];
  final files = <(String, int)>[];
  int small = 0, smallCount = 0;
  final _types = <String, (int, int)>{};
  List<(String, int, int)> get types => [for (final e in _types.entries) (e.key, e.value.$1, e.value.$2)];

  void add(String name, int size) {
    if (size >= _listed) {
      files.add((name, size));
    } else {
      small += size;
      smallCount++;
    }
    final e = extOf(name), t = _types[e] ?? (0, 0);
    _types[e] = (t.$1 + 1, t.$2 + size);
  }
}

void _worker(SendPort out) {
  final rx = ReceivePort();
  out.send(rx.sendPort);
  rx.listen((m) {
    final (int id, List<String> dirs) = m as (int, List<String>);
    out.send((
      id,
      [
        for (final d in dirs)
          () {
            final r = _DirResult();
            try {
              for (final e in Directory(d).listSync(followLinks: false)) {
                final name = p.basename(e.path);
                if (e is Directory) {
                  r.dirs.add(name);
                } else if (e is File) {
                  final s = e.statSync();
                  if (s.type == FileSystemEntityType.file) r.add(name, s.size);
                }
              }
              return r;
            } on FileSystemException {
              return null;
            }
          }(),
      ],
      rx.sendPort,
    ));
  });
}

void _tableMain((SendPort, String) a) {
  final (out, letter) = a;
  final r = VolumeReader.open(letter);
  if (r == null) return out.send(false);
  try {
    readMft(r, (b, done) => out.send((b, done)));
    out.send(true);
  } catch (_) {
    out.send(false);
  } finally {
    r.close();
  }
}

/// One box of the treemap.
class SpaceBox {
  final SpaceNode node;
  final Rect rect;
  final int depth;
  const SpaceBox(this.node, this.rect, this.depth);
}

/// Lays [root] out as a squarified treemap (Bruls, Huizing and van Wijk): areas match sizes
/// and boxes are as square as they can be. [head] is the room for a top folder's name.
List<SpaceBox> treemap(SpaceNode root, Rect area, {int maxDepth = 6, double head = 16, double min = 3}) {
  final out = <SpaceBox>[];
  void fill(SpaceNode dir, Rect r, int depth) {
    final items = dir.sorted.where((n) => n.size > 0).toList();
    if (items.isEmpty || r.width < min || r.height < min || dir.size <= 0) return;
    // Small files share the space that's left, unlabelled.
    final scale = r.width * r.height / dir.size;
    var box = r, i = 0;
    while (i < items.length && box.width >= 1 && box.height >= 1) {
      final side = math.min(box.width, box.height);
      if (items[i].size * scale < min * min) break; // the rest would be specks
      var sum = 0.0, worst = double.infinity, n = i;
      final biggest = items[i].size * scale;
      while (n < items.length) {
        final a = items[n].size * scale, s = sum + a;
        final w = math.max(side * side * biggest / (s * s), s * s / (side * side * a));
        if (w > worst) break;
        worst = w;
        sum = s;
        n++;
      }
      final thick = math.min(sum / side, math.max(box.width, box.height));
      final wide = box.width >= box.height;
      var at = wide ? box.top : box.left;
      for (; i < n; i++) {
        final len = items[i].size * scale / thick;
        final b = wide ? Rect.fromLTWH(box.left, at, thick, math.min(len, box.bottom - at)) : Rect.fromLTWH(at, box.top, math.min(len, box.right - at), thick);
        at += len;
        final node = items[i];
        out.add(SpaceBox(node, b, depth));
        if (node.isDir && depth < maxDepth && b.width > 8 && b.height > 8) {
          final top = depth == 0 && b.height > head * 2 && b.width > 40 ? head : 1.0;
          fill(node, Rect.fromLTRB(b.left + 1, b.top + top, b.right - 1, b.bottom - 1), depth + 1);
        }
      }
      box = wide ? Rect.fromLTRB(box.left + thick, box.top, box.right, box.bottom) : Rect.fromLTRB(box.left, box.top + thick, box.right, box.bottom);
    }
  }

  fill(root, area, 0);
  return out;
}
