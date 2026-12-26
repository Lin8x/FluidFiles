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

/// The folders to show as Home when Android refuses [home] itself but not what's in it: the usual
/// ones and the [added] ones that open, else the app's [own] folder.
Future<List<FsItem>> homeParts(String home, {List<String> added = const [], Future<String?> Function()? own}) async {
  const usual = ['DCIM', 'Pictures', 'Download', 'Documents', 'Movies', 'Music', 'Recordings', 'Podcasts', 'Audiobooks', 'Ringtones', 'Notifications', 'Alarms'];
  Future<FsItem?> look(String path) async {
    try {
      await Directory(path).list(followLinks: false).take(1).drain<void>();
      return await FsItem.stat(path);
    } on FileSystemException {
      return null;
    }
  }

  final out = (await Future.wait([for (final x in {for (final n in usual) p.join(home, n), ...added}) look(x)])).nonNulls.toList();
  if (out.isEmpty) {
    if (await own?.call() case final x?) out.addAll([?await look(x)]);
  }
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

/// What files are put together by, under headings.
enum GroupKey {
  none('None'),
  kind('Kind'),
  date('Date modified'),
  size('Size'),
  letter('First letter');

  final String label;
  const GroupKey(this.label);

  /// The heading [it] goes under, with its place among the others.
  (int, String) of(FsItem it, DateTime now) {
    switch (this) {
      case none:
        return (0, '');
      case kind:
        return (it.isDir ? -1 : 0, it.isDir ? 'Folders' : it.kind.label);
      case date:
        final t = it.modified, days = DateTime(now.year, now.month, now.day).difference(DateTime(t.year, t.month, t.day)).inDays;
        if (days <= 0) return (0, 'Today');
        if (days == 1) return (1, 'Yesterday');
        if (days < 7) return (2, 'Earlier this week');
        if (days < 31) return (3, 'Earlier this month');
        if (t.year == now.year) return (4, 'Earlier this year');
        return (5 + now.year - t.year, '${t.year}');
      case size:
        if (it.isDir) return (-1, 'Folders');
        return it.size >= 1 << 30
            ? (0, 'Over 1 GB')
            : it.size >= 100 << 20
            ? (1, '100 MB to 1 GB')
            : it.size >= 1 << 20
            ? (2, '1 to 100 MB')
            : it.size > 0
            ? (3, 'Under 1 MB')
            : (4, 'Empty');
      case letter:
        final c = it.name.isEmpty ? '' : it.name[0].toUpperCase();
        return RegExp(r'\p{L}', unicode: true).hasMatch(c) ? (1, c) : (0, '0 to 9 and signs');
    }
  }
}

/// Folders first, then by [key]. Names compare like people expect: "File 2" before "File 10".
/// [sizeOf] knows the size of folders, when those were counted.
void sortItems(List<FsItem> items, SortKey key, bool ascending, {GroupKey group = GroupKey.none, int? Function(FsItem it)? sizeOf, DateTime? now}) {
  int byName(FsItem a, FsItem b) => naturalCompare(a.name, b.name);
  int size(FsItem it) => it.isDir ? sizeOf?.call(it) ?? 0 : it.size;
  final today = now ?? DateTime.now();
  final groups = group == GroupKey.none ? null : {for (final it in items) it: group.of(it, today)};
  items.sort((a, b) {
    if (groups != null) {
      final x = groups[a]!, y = groups[b]!;
      final g = x.$1 != y.$1 ? x.$1.compareTo(y.$1) : naturalCompare(x.$2, y.$2);
      if (g != 0) return g;
    }
    if (a.isDir != b.isDir) return a.isDir ? -1 : 1;
    final c = switch (key) {
      SortKey.name || SortKey.status => byName(a, b),
      SortKey.date => a.modified.compareTo(b.modified),
      SortKey.size => size(a).compareTo(size(b)),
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
