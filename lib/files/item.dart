import 'dart:io';

import 'package:path/path.dart' as p;

import 'kinds.dart';

/// One file or folder as the file manager shows it.
class FsItem {
  final String path;
  final String name;
  final bool isDir;
  final bool isLink;
  final int size; // bytes; 0 for folders
  final DateTime modified;

  FsItem({required this.path, required this.name, required this.isDir, this.isLink = false, required this.size, required this.modified});

  bool get hidden => name.startsWith('.') || (name.endsWith('~') && !isDir);
  Kind get kind => kindOfName(name, dir: isDir);
  String get ext => isDir ? '' : extOf(name);
  String get parent => p.dirname(path);

  /// Reads one path. Links show what they point to (a link to a folder opens like a folder).
  static Future<FsItem?> stat(String path) async {
    try {
      final link = await FileSystemEntity.isLink(path);
      final st = await FileStat.stat(path);
      if (st.type == FileSystemEntityType.notFound && !link) return null;
      final dir = st.type == FileSystemEntityType.directory;
      return FsItem(path: path, name: p.basename(path), isDir: dir, isLink: link, size: dir ? 0 : st.size, modified: st.modified);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is FsItem && other.path == path && other.modified == modified && other.size == size;
  @override
  int get hashCode => path.hashCode;
  @override
  String toString() => 'FsItem($path)';
}

/// Lists a folder. Throws [FileSystemException] when it can't be read.
Future<List<FsItem>> listFolder(String dir) async {
  final out = <FsItem>[];
  final ents = await Directory(dir).list(followLinks: false).toList();
  await Future.wait([
    for (final e in ents)
      FsItem.stat(e.path).then((it) {
        if (it != null) out.add(it);
      }),
  ]);
  return out;
}

/// How many things a folder holds (shown as "12 items"), or null when it can't be read.
Future<int?> countItems(String dir, {int cap = 10000}) async {
  try {
    var n = 0;
    await for (final e in Directory(dir).list(followLinks: false)) {
      if (!p.basename(e.path).startsWith('.')) n++;
      if (n >= cap) break;
    }
    return n;
  } catch (_) {
    return null;
  }
}

enum SortKey { name, date, size, kind, status }

/// Folders first, then by [key]. Names compare like people expect: "File 2" before "File 10".
void sortItems(List<FsItem> items, SortKey key, bool ascending) {
  int byName(FsItem a, FsItem b) => naturalCompare(a.name, b.name);
  items.sort((a, b) {
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    final c = switch (key) {
      SortKey.name || SortKey.status => byName(a, b),
      SortKey.date => a.modified.compareTo(b.modified),
      SortKey.size => a.size.compareTo(b.size),
      SortKey.kind => a.kind.label.compareTo(b.kind.label),
    };
    final r = c != 0 ? c : byName(a, b);
    return ascending ? r : -r;
  });
}

final _digits = RegExp(r'(\d+)|(\D+)');

int naturalCompare(String a, String b) {
  final x = _digits.allMatches(a.toLowerCase()).toList(), y = _digits.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final s = x[i].group(0)!, t = y[i].group(0)!;
    final ns = x[i].group(1), nt = y[i].group(1);
    int c;
    if (ns != null && nt != null) {
      c = BigInt.parse(ns).compareTo(BigInt.parse(nt));
      if (c == 0) c = ns.length.compareTo(nt.length);
    } else {
      c = s.compareTo(t);
    }
    if (c != 0) return c;
  }
  final c = x.length.compareTo(y.length);
  return c != 0 ? c : a.compareTo(b);
}
