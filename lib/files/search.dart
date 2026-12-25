import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'item.dart';
import 'kinds.dart';

enum FindKind {
  any('Any kind'),
  folder('Folders'),
  image('Images'),
  video('Videos'),
  audio('Music'),
  document('Documents'),
  archive('Archives');

  final String label;
  const FindKind(this.label);

  bool fits(FsItem it) => switch (this) {
    any => true,
    folder => it.isDir,
    image => it.kind == Kind.image,
    video => it.kind == Kind.video,
    audio => it.kind == Kind.audio,
    document => const {Kind.doc, Kind.pdf, Kind.sheet, Kind.slides, Kind.ebook, Kind.text}.contains(it.kind),
    archive => it.kind == Kind.archive,
  };
}

enum FindDate {
  any('Any date', 0),
  today('Today', 1),
  week('This week', 7),
  month('This month', 31),
  year('This year', 365);

  final String label;
  final int days;
  const FindDate(this.label, this.days);

  bool fits(DateTime t, DateTime now) => this == any || !t.isBefore(DateTime(now.year, now.month, now.day - days + 1));
}

enum FindSize {
  any('Any size', 0),
  mb('Over 1 MB', 1 << 20),
  big('Over 100 MB', 100 << 20),
  huge('Over 1 GB', 1 << 30);

  final String label;
  final int bytes;
  const FindSize(this.label, this.bytes);
}

/// What to look for, besides the name.
class FindFilter {
  final FindKind kind;
  final FindDate date;
  final FindSize size;
  const FindFilter({this.kind = FindKind.any, this.date = FindDate.any, this.size = FindSize.any});

  bool get isEmpty => kind == FindKind.any && date == FindDate.any && size == FindSize.any;
  FindFilter copyWith({FindKind? kind, FindDate? date, FindSize? size}) => FindFilter(kind: kind ?? this.kind, date: date ?? this.date, size: size ?? this.size);

  bool fits(FsItem it, {DateTime? now}) => kind.fits(it) && date.fits(it.modified, now ?? DateTime.now()) && (size == FindSize.any || !it.isDir && it.size >= size.bytes);
}

/// Whether a name fits what was typed: a part of it, every word when there are several, or a
/// pattern with * and ?.
bool Function(String name) nameTest(String typed) {
  final q = typed.trim().toLowerCase();
  if (q.isEmpty) return (_) => true;
  if (q.contains('*') || q.contains('?')) {
    final re = RegExp('^${q.split('').map((c) => c == '*' ? '.*' : c == '?' ? '.' : RegExp.escape(c)).join()}\$', caseSensitive: false, dotAll: true);
    return (n) => re.hasMatch(n);
  }
  // Several words fit in any order, each from the start of a word in the name.
  final words = [for (final w in q.split(RegExp(r'\s+'))) RegExp('(^|[^\\p{L}\\p{N}])${RegExp.escape(w)}', unicode: true)];
  return (n) {
    final l = n.toLowerCase();
    return l.contains(q) || words.length > 1 && words.every((w) => w.hasMatch(l));
  };
}

/// Files whose text is looked in, up to this size.
const _textMax = 4 << 20;
const _textKinds = {Kind.text, Kind.code, Kind.data, Kind.doc, Kind.other};

/// A search through a folder and everything in it, on its own isolate. [onFound] gets results
/// as they turn up, [onDone] whether there were more than [max].
class DeepSearch {
  static const max = 5000;
  final void Function(List<FsItem> found) onFound;
  final void Function(bool more) onDone;
  final _rx = ReceivePort();
  Isolate? _iso;
  bool _over = false;

  /// [inside] also looks at the text in files.
  DeepSearch(String root, String typed, FindFilter filter, {required bool hidden, bool inside = false, required this.onFound, required this.onDone}) {
    _rx.listen((m) {
      if (_over) return;
      if (m is List<FsItem>) return onFound(m);
      cancel();
      onDone(m == true);
    });
    unawaited(
      Isolate.spawn(_searchMain, (_rx.sendPort, root, typed, filter, hidden, inside), onExit: _rx.sendPort).then((i) {
        _iso = i;
        if (_over) i.kill(priority: Isolate.immediate);
      }),
    );
  }

  void cancel() {
    if (_over) return;
    _over = true;
    _iso?.kill(priority: Isolate.immediate);
    _rx.close();
  }
}

void _searchMain((SendPort, String, String, FindFilter, bool, bool) a) {
  final (port, root, typed, filter, hidden, inside) = a;
  final fits = nameTest(typed), text = typed.trim().toLowerCase(), now = DateTime.now();
  var batch = <FsItem>[], count = 0, sent = DateTime.now();
  void flush() {
    if (batch.isEmpty) return;
    port.send(batch);
    batch = [];
    sent = DateTime.now();
  }

  // Nearest folders first: what's looked for is seldom deep down.
  var level = [root];
  while (level.isNotEmpty) {
    final next = <String>[];
    for (final dir in level) {
      List<FileSystemEntity> kids;
      try {
        kids = Directory(dir).listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final e in kids) {
        final name = p.basename(e.path);
        if (!hidden && name.startsWith('.')) continue;
        final isDir = e is Directory;
        // The system's own made-up files never end.
        if (isDir && !const {'/proc', '/sys', '/dev'}.contains(e.path)) next.add(e.path);
        final named = fits(name);
        if (!named && !(inside && e is File && _textKinds.contains(kindOfName(name)))) continue;
        final st = FileStat.statSync(e.path);
        final it = FsItem(path: e.path, name: name, isDir: st.type == FileSystemEntityType.directory, isLink: e is Link, size: isDir ? 0 : st.size, modified: st.modified);
        if (!filter.fits(it, now: now) || !named && !_holds(it, text)) continue;
        batch.add(it);
        if (++count >= DeepSearch.max) {
          flush();
          port.send(true);
          return;
        }
      }
      if (DateTime.now().difference(sent).inMilliseconds > 200) flush();
    }
    level = next;
  }
  flush();
  port.send(false);
}

bool _holds(FsItem it, String text) {
  if (text.isEmpty || it.size == 0 || it.size > _textMax) return false;
  try {
    final bytes = File(it.path).readAsBytesSync();
    if (bytes.take(1024).contains(0)) return false; // not text
    return String.fromCharCodes(bytes).toLowerCase().contains(text) || systemEncoding.decode(bytes).toLowerCase().contains(text);
  } catch (_) {
    return false;
  }
}
