import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'hidden.dart';
import 'kinds.dart';

/// One file or folder as the file manager shows it.
class FsItem {
  final String path;
  final String name;
  final bool isDir;
  final bool isLink;
  final int size; // bytes; 0 for folders
  final DateTime modified;

  /// Set when this is inside an archive: the archive, and the path inside it.
  final String? archive;
  final String? inner;
  /// In a cloud folder, and not on this device.
  final bool online;
  final bool _hiddenAttr; // the Hidden attribute on Windows

  FsItem({required this.path, required this.name, required this.isDir, this.isLink = false, required this.size, required this.modified, this.archive, this.inner, this.online = false, this._hiddenAttr = false});

  bool get hidden => name.startsWith('.') || (name.endsWith('~') && !isDir) || _hiddenAttr;
  Kind get kind => kindOfName(name, dir: isDir);
  String get ext => isDir ? '' : extOf(name);
  String get parent => p.dirname(path);

  /// Reads one path. Links show what they point to (a link to a folder opens like a folder).
  static Future<FsItem?> stat(String path) async {
    try {
      // The hidden folder itself can be seen, just not opened.
      if (HiddenFolders.covers(path) && !HiddenFolders.isTop(path)) return await HiddenFolders.stat(path);
      final link = await FileSystemEntity.isLink(path);
      final st = await FileStat.stat(path);
      if (st.type == FileSystemEntityType.notFound && !link) return null;
      final dir = st.type == FileSystemEntityType.directory;
      return FsItem(path: path, name: p.basename(path), isDir: dir, isLink: link, size: dir ? 0 : st.size, modified: st.modified, hiddenAttr: Platform.isWindows && winAttributes(path) & 2 != 0);
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is FsItem && other.path == path && other.modified == modified && other.size == size && other.online == online;
  @override
  int get hashCode => path.hashCode;
  @override
  String toString() => 'FsItem($path)';
}

/// Lists a folder. Throws [FileSystemException] when it can't be read.
Future<List<FsItem>> listFolder(String dir) async {
  if (HiddenFolders.covers(dir)) return HiddenFolders.list(dir);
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
    if (HiddenFolders.covers(dir)) return await HiddenFolders.count(dir);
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

final int Function(Pointer<Utf16>) _getAttr = DynamicLibrary.open('kernel32.dll').lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetFileAttributesW');

/// Windows file attributes (1 read-only, 2 hidden), or 0 when they can't be read.
int winAttributes(String path) {
  final c = path.toNativeUtf16();
  try {
    final a = _getAttr(c);
    return a == 0xFFFFFFFF ? 0 : a;
  } finally {
    malloc.free(c);
  }
}
