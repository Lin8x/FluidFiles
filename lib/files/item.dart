import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'fastio.dart';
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
  late final Kind kind = kindOfName(name, dir: isDir);
  late final String ext = isDir ? '' : extOf(name);

  /// What names are ordered by, see [sortKeyOf].
  late final String sortName = sortKeyOf(name);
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
  return Isolate.run(() {
    // In the order of their names already, which is what's wanted most.
    final l = listRaw(dir).map((e) => _fromRaw(dir, e)).toList();
    return l..sort(_byName);
  });
}

FsItem _fromRaw(String dir, RawEntry e) =>
    FsItem(path: p.join(dir, e.name), name: e.name, isDir: e.isDir, isLink: e.isLink, size: e.size, modified: DateTime.fromMicrosecondsSinceEpoch(e.modified), hiddenAttr: e.hidden);

int _byName(FsItem a, FsItem b) {
  final c = a.sortName.compareTo(b.sortName);
  return c != 0 ? c : a.name.compareTo(b.name);
}

/// [FsItem.stat] of many paths at once, null where nothing is.
Future<List<FsItem?>> statAll(List<String> paths) async {
  if (paths.length < 8 || paths.any(HiddenFolders.covers)) return [for (final x in paths) await FsItem.stat(x)];
  return Isolate.run(() => paths.map(statNow).toList());
}

/// [FsItem.stat] for background isolates; not for hidden folders.
FsItem? statNow(String path) {
  try {
    final link = FileSystemEntity.isLinkSync(path), st = FileStat.statSync(path);
    if (st.type == FileSystemEntityType.notFound && !link) return null;
    final dir = st.type == FileSystemEntityType.directory;
    return FsItem(path: path, name: p.basename(path), isDir: dir, isLink: link, size: dir || st.size < 0 ? 0 : st.size, modified: st.modified, hiddenAttr: Platform.isWindows && winAttributes(path) & 2 != 0);
  } catch (_) {
    return null;
  }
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

/// Counts what's in many folders on one background isolate; [onCount] gets each one, null when
/// it can't be read.
Future<void> countAll(List<String> dirs, void Function(String dir, int? n) onCount) async {
  final rest = <String>[];
  for (final d in dirs) {
    HiddenFolders.covers(d) ? unawaited(countItems(d).then((n) => onCount(d, n))) : rest.add(d);
  }
  if (rest.isEmpty) return;
  final rx = ReceivePort();
  await Isolate.spawn(_countMain, (rx.sendPort, rest), onExit: rx.sendPort);
  await for (final m in rx) {
    if (m == null) break;
    for (final (d, n) in m as List<(String, int?)>) {
      onCount(d, n);
    }
  }
  rx.close();
}

void _countMain((SendPort, List<String>) a) {
  var out = <(String, int?)>[], sent = DateTime.now();
  for (final d in a.$2) {
    int? n;
    try {
      n = countRaw(d);
    } catch (_) {}
    out.add((d, n));
    if (DateTime.now().difference(sent).inMilliseconds < 60) continue;
    a.$1.send(out);
    out = [];
    sent = DateTime.now();
  }
  if (out.isNotEmpty) a.$1.send(out);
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
  day('Day'),
  month('Month'),
  year('Year'),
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
      case day:
        final t = it.modified;
        return (-(t.year * 10000 + t.month * 100 + t.day), '${t.day} ${_months[t.month - 1]} ${t.year}');
      case month:
        final t = it.modified;
        return (-(t.year * 100 + t.month), '${_months[t.month - 1]} ${t.year}');
      case year:
        return (-it.modified.year, '${it.modified.year}');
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
        return _letter.hasMatch(c) ? (1, c) : (0, '0 to 9 and signs');
    }
  }
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
final _letter = RegExp(r'\p{L}', unicode: true);

/// Folders first unless [mixed], then by [key]. Names compare like people expect: "File 2" before "File 10".
/// [sizeOf] knows the size of folders, when those were counted.
void sortItems(List<FsItem> items, SortKey key, bool ascending, {GroupKey group = GroupKey.none, int? Function(FsItem it)? sizeOf, DateTime? now, bool mixed = false}) {
  int size(FsItem it) => it.isDir ? sizeOf?.call(it) ?? 0 : it.size;
  final today = now ?? DateTime.now();
  final groups = group == GroupKey.none ? null : {for (final it in items) it: group.of(it, today)};
  int compare(FsItem a, FsItem b) {
    if (groups != null) {
      final x = groups[a]!, y = groups[b]!;
      final g = x.$1 != y.$1 ? x.$1.compareTo(y.$1) : naturalCompare(x.$2, y.$2);
      if (g != 0) return g;
    }
    if (!mixed && a.isDir != b.isDir) return a.isDir ? -1 : 1;
    final c = switch (key) {
      SortKey.name || SortKey.status => _byName(a, b),
      SortKey.date => a.modified.compareTo(b.modified),
      SortKey.size => size(a).compareTo(size(b)),
      SortKey.kind => a.kind.label.compareTo(b.kind.label),
    };
    final r = c != 0 ? c : _byName(a, b);
    return ascending ? r : -r;
  }

  // Often it's in order already.
  for (var i = 1; i < items.length; i++) {
    if (compare(items[i - 1], items[i]) > 0) return items.sort(compare);
  }
}

int naturalCompare(String a, String b) {
  final c = sortKeyOf(a).compareTo(sortKeyOf(b));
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
