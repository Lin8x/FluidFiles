import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'fastio.dart';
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

/// What was typed, taken apart: words and patterns, and what a name must have before it's worth
/// a closer look.
class NameQuery {
  final List<bool Function(String name, String lower)> _tests = [];

  /// Small letters that every name that fits has in it.
  final List<String> needs = [];

  NameQuery(String typed) {
    final q = typed.trim().toLowerCase();
    if (q.startsWith('re:')) {
      try {
        final re = RegExp(typed.trim().substring(3), caseSensitive: false, unicode: true);
        _tests.add((n, _) => re.hasMatch(n));
      } on FormatException {
        _tests.add((_, _) => false); // not finished typing it
      }
      return;
    }
    final plain = <String>[];
    for (final w in q.split(RegExp(r'\s+'))) {
      final m = RegExp(r'^(-?)(ext|kind):(.*)$').firstMatch(w);
      if (m != null) {
        final not = m[1] == '-', any = m[3]!.split(',').where((x) => x.isNotEmpty).toSet();
        if (any.isEmpty) continue;
        _tests.add(m[2] == 'ext' ? (n, _) => any.contains(extOf(n)) != not : (n, _) => _kindWords(kindOfName(n)).any((x) => any.any(x.startsWith)) != not);
      } else if (w.length > 1 && w.startsWith('-') && q != w) {
        final out = w.substring(1);
        _tests.add((_, l) => !l.contains(out));
      } else if (w.isNotEmpty) {
        plain.add(w);
      }
    }
    if (plain.isEmpty) return;
    final text = plain.length == 1 ? plain.first : q.split(RegExp(r'\s+')).length == plain.length ? q : plain.join(' ');
    if (text.contains('*') || text.contains('?')) {
      final re = RegExp('^${text.split('').map((c) => c == '*' ? '.*' : c == '?' ? '.' : RegExp.escape(c)).join()}\$', caseSensitive: false, dotAll: true);
      needs.addAll(text.split(RegExp(r'[*?]+')).where((x) => x.isNotEmpty));
      _tests.add((n, _) => re.hasMatch(n));
      return;
    }
    needs.addAll(plain);
    if (plain.length == 1) {
      _tests.add((_, l) => l.contains(text));
      return;
    }
    // Several words fit in any order, each from the start of a word in the name.
    final words = [for (final w in plain) RegExp('(^|[^\\p{L}\\p{N}])${RegExp.escape(w)}', unicode: true)];
    _tests.add((_, l) => l.contains(text) || words.every((w) => w.hasMatch(l)));
  }

  static List<String> _kindWords(Kind k) => [k.name, k.label.toLowerCase(), if (k == Kind.image) ...['photo', 'picture'], if (k == Kind.audio) 'music'];

  bool fits(String name) {
    if (_tests.isEmpty) return true;
    final l = name.toLowerCase();
    for (final t in _tests) {
      if (!t(name, l)) return false;
    }
    return true;
  }
}

/// Whether a name fits what was typed: a part of it, every word when there are several, or a
/// pattern with * and ?. `ext:jpg,png`, `kind:video`, `-word` and `re:` narrow it further.
bool Function(String name) nameTest(String typed) => NameQuery(typed).fits;

/// Files whose text is looked in, up to this size.
const _textMax = 4 << 20;
const _textKinds = {Kind.text, Kind.code, Kind.data, Kind.doc, Kind.other};

/// A search through a folder and everything in it. [onFound] gets results as they turn up,
/// [onDone] whether there were more than [max].
///
/// One isolate does them all. It remembers the names in every folder it went through, so the
/// next search only reads the folders that changed since.
class DeepSearch {
  static const max = 5000;
  final void Function(List<FsItem> found) onFound;
  final void Function(bool more) onDone;
  bool _over = false;
  late final int _id = ++_last;

  static int _last = 0;
  static final _live = <int, DeepSearch>{};
  static Future<SendPort>? _finder;

  /// The numbers of searches that were called off, where the isolate can see them.
  static final Pointer<Int64> _off = calloc<Int64>(64);

  /// [inside] also looks at the text in files.
  DeepSearch(String root, String typed, FindFilter filter, {required bool hidden, bool inside = false, required void Function(List<FsItem> found) onFound, required void Function(bool more) onDone})
    // The isolate is shared, so what it sends goes back to where this search was asked for.
    : onFound = Zone.current.bindUnaryCallback(onFound),
      onDone = Zone.current.bindUnaryCallback(onDone) {
    _live[_id] = this;
    unawaited(Zone.root.run(() => _send((_id, root, typed, filter, hidden, inside))));
  }

  static Future<void> _send(Object ask) async => (await (_finder ??= _start())).send(ask);

  static Future<SendPort> _start() async {
    final rx = ReceivePort(), up = Completer<SendPort>();
    rx.listen((m) {
      switch (m) {
        case final SendPort p:
          up.complete(p);
        case (final int id, final List<FsItem> l):
          _live[id]?.onFound(l);
        case (final int id, final bool more):
          _live.remove(id)?._done(more);
        case null:
          // Not used for a while, so it let its memory go.
          _finder = null;
          rx.close();
          for (final s in _live.values.toList()) {
            s._done(false);
          }
          _live.clear();
      }
    });
    await Isolate.spawn(_findMain, (rx.sendPort, _off.address), onExit: rx.sendPort);
    return up.future;
  }

  void _done(bool more) {
    if (_over) return;
    _over = true;
    onDone(more);
  }

  void cancel() {
    if (_over) return;
    _over = true;
    _live.remove(_id);
    _off[_id % 64] = _id;
  }
}

/// The names in one folder, as one text: each has a sign for folder (d), link (l) or file (f) in
/// front, and "/" between them, which no name has.
class _Names {
  final int changed; // the folder's date then; -1 when it can't be trusted
  final String text;
  late final List<String> dirs = [for (final e in text.split('/')) if (e.startsWith('d')) e.substring(1)];
  _Names(this.changed, this.text);
}

void _findMain((SendPort, int) a) {
  final (port, address) = a;
  final off = Pointer<Int64>.fromAddress(address), rx = ReceivePort();
  final known = <String, _Names>{};
  Timer? idle;
  void rest() {
    idle?.cancel();
    idle = Timer(const Duration(minutes: 4), () {
      rx.close();
      Isolate.exit();
    });
  }

  port.send(rx.sendPort);
  rest();
  var busy = Future<void>.value();
  rx.listen((m) {
    final (id, root, typed, filter, hidden, inside) = m as (int, String, String, FindFilter, bool, bool);
    // One after the other; one that was called off is over at once.
    busy = busy.then((_) async {
      idle?.cancel();
      var more = false;
      try {
        more = await _find(known, root, typed, filter, hidden, inside, () => off[id % 64] == id, (l) => port.send((id, l)));
      } catch (_) {}
      port.send((id, more));
      rest();
    });
  });
}

/// The folder's names, from memory when it hasn't changed.
_Names? _namesIn(Map<String, _Names> known, String dir) {
  final was = known[dir], now = FileStat.statSync(dir).modified.microsecondsSinceEpoch;
  if (was != null && was.changed == now) return was;
  try {
    final text = [for (final e in listRaw(dir, details: false)) '${e.isLink ? 'l' : e.isDir ? 'd' : 'f'}${e.name}'].join('/');
    // Something may still be added in the same moment, with the same date.
    final fresh = DateTime.now().microsecondsSinceEpoch - now < 2000000;
    final n = _Names(fresh ? -1 : now, text);
    if (known.length < 400000) known[dir] = n;
    return n;
  } catch (_) {
    known.remove(dir);
    return null;
  }
}

Future<bool> _find(Map<String, _Names> known, String root, String typed, FindFilter filter, bool hidden, bool inside, bool Function() over, void Function(List<FsItem>) found) async {
  final query = NameQuery(typed), text = typed.trim().toLowerCase(), now = DateTime.now(), sep = p.separator;
  var batch = <FsItem>[], count = 0;
  final clock = Stopwatch()..start();
  void flush() {
    clock.reset();
    if (batch.isEmpty) return;
    found(batch);
    batch = [];
  }

  bool add(FsItem it) {
    if (!filter.fits(it, now: now)) return false;
    batch.add(it);
    return ++count >= DeepSearch.max;
  }

  final readers = <Future<void>>{};
  var toRead = <String>[], full = false;
  void read() {
    if (toRead.isEmpty) return;
    final l = toRead;
    toRead = [];
    late final Future<void> f;
    f = _holding(l, text).then((hit) {
      for (final x in hit) {
        if (full) break;
        if (statNow(x) case final it?) full = add(it);
      }
      if (clock.elapsedMilliseconds > 120) flush();
      readers.remove(f);
    });
    readers.add(f);
  }

  // Nearest folders first: what's looked for is seldom deep down.
  var level = [root];
  while (level.isNotEmpty) {
    final next = <String>[];
    for (final dir in level) {
      if (over()) return false;
      final n = _namesIn(known, dir);
      if (n == null || n.text.isEmpty) continue;
      final at = dir.endsWith(sep) ? dir : '$dir$sep';
      for (final d in n.dirs) {
        final path = '$at$d';
        // The system's own made-up files never end.
        if ((hidden || !d.startsWith('.')) && !const {'/proc', '/sys', '/dev'}.contains(path)) next.add(path);
      }
      if (!inside && query.needs.isNotEmpty) {
        final low = n.text.toLowerCase();
        if (!query.needs.every(low.contains)) continue;
      }
      for (final e in n.text.split('/')) {
        final name = e.substring(1), isDir = e.startsWith('d');
        if (!hidden && name.startsWith('.')) continue;
        final path = '$at$name';
        if (!query.fits(name)) {
          if (!inside || !e.startsWith('f') || !_textKinds.contains(kindOfName(name))) continue;
          toRead.add(path);
          if (toRead.length < 128) continue;
          read();
          while (readers.length >= 4) {
            await Future.any(readers);
          }
          if (full || over()) break;
          continue;
        }
        // The kind is known from the name, without looking at the file.
        if (!e.startsWith('l') && !filter.kind.fits(FsItem(path: path, name: name, isDir: isDir, size: 0, modified: now))) continue;
        if (statNow(path) case final it?) full = add(it);
        if (full) break;
      }
      if (full) {
        flush();
        return true;
      }
      if (clock.elapsedMilliseconds > 120) flush();
    }
    level = next;
  }
  read();
  while (readers.isNotEmpty) {
    if (over()) return false;
    await Future.any(readers);
  }
  flush();
  return full;
}

/// Those of [paths] that have [text] in them.
Future<List<String>> _holding(List<String> paths, String text) => Isolate.run(() => [for (final x in paths) if (_holds(x, text)) x]);

bool _holds(String path, String text) {
  if (text.isEmpty) return false;
  try {
    final f = File(path), size = f.lengthSync();
    if (size == 0 || size > _textMax) return false;
    final bytes = f.readAsBytesSync();
    if (bytes.take(1024).contains(0)) return false; // not text
    if (text.codeUnits.every((c) => c < 0x80)) return String.fromCharCodes(bytes).toLowerCase().contains(text);
    return utf8.decode(bytes, allowMalformed: true).toLowerCase().contains(text) || String.fromCharCodes(bytes).toLowerCase().contains(text);
  } catch (_) {
    return false;
  }
}
