import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'fastio.dart';

/// Files with the same content, the newest first.
class SameFiles {
  final int size;
  final List<({String path, int modified})> files;
  const SameFiles(this.size, this.files);

  /// What deleting all but one would free.
  int get spare => size * (files.length - 1);
}

/// Files under [root] that are exactly the same, whatever they're called; the ones that take
/// the most space first. Hidden folders are left out: apps need their copies.
Future<List<SameFiles>> findSame(String root) => Isolate.run(() {
  final bySize = <int, List<({String path, int modified})>>{}, sep = Platform.pathSeparator;
  final stack = [root];
  while (stack.isNotEmpty) {
    final dir = stack.removeLast(), at = dir.endsWith(sep) ? dir : '$dir$sep';
    try {
      for (final e in listRaw(dir)) {
        if (e.isLink || e.hidden || e.name.startsWith('.')) continue;
        if (e.isDir) {
          stack.add('$at${e.name}');
        } else if (e.size > 0) {
          (bySize[e.size] ??= []).add((path: '$at${e.name}', modified: e.modified));
        }
      }
    } catch (_) {
      // Can't be read.
    }
  }
  final out = <SameFiles>[];
  for (final MapEntry(key: size, value: l) in bySize.entries) {
    if (l.length < 2) continue;
    // The start and end tell most files apart; the rest are read whole.
    final byEnds = <int, List<({String path, int modified})>>{};
    for (final f in l) {
      if (_ends(f.path, size) case final h?) (byEnds[h] ??= []).add(f);
    }
    for (final likely in byEnds.values.where((x) => x.length > 1)) {
      final groups = <List<({String path, int modified})>>[];
      for (final f in likely) {
        try {
          final g = groups.where((g) => sameContent(g.first.path, f.path)).firstOrNull;
          g == null ? groups.add([f]) : g.add(f);
        } catch (_) {}
      }
      for (final g in groups.where((g) => g.length > 1)) {
        out.add(SameFiles(size, g..sort((a, b) => b.modified.compareTo(a.modified))));
      }
    }
  }
  return out..sort((a, b) => b.spare.compareTo(a.spare));
});

int? _ends(String path, int size) {
  try {
    final f = File(path).openSync();
    try {
      var h = 0xcbf29ce4;
      void mix(Uint8List b) {
        for (final x in b) {
          h = ((h ^ x) * 0x01000193) & 0xffffffff;
        }
      }

      mix(f.readSync(math.min(size, 4096)));
      if (size > 8192) {
        f.setPositionSync(size - 4096);
        mix(f.readSync(4096));
      }
      return h;
    } finally {
      f.closeSync();
    }
  } catch (_) {
    return null;
  }
}

/// Every file inside the folders of [dir], and those folders.
Future<(List<String> files, List<String> folders)> insideFolders(String dir) => Isolate.run(() {
  final files = <String>[], folders = <String>[];
  void walk(String d) {
    for (final e in listRaw(d, details: false)) {
      final path = p.join(d, e.name);
      if (e.isDir && !e.isLink) {
        if (d == dir) folders.add(path);
        walk(path);
      } else if (d != dir) {
        files.add(path);
      }
    }
  }

  walk(dir);
  return (files, folders);
});

/// Whether there's no file left anywhere in [dir].
bool onlyFolders(String dir) {
  try {
    return listRaw(dir, details: false).every((e) => e.isDir && !e.isLink && onlyFolders(p.join(dir, e.name)));
  } catch (_) {
    return false;
  }
}

/// `%APPDATA%` and `$HOME` in a typed path, as their values. Unknown ones stay as typed.
String expandVars(String text, [Map<String, String>? env]) {
  final e = env ?? Platform.environment;
  String? of(String name) => e[name] ?? e.entries.where((x) => x.key.toLowerCase() == name.toLowerCase()).firstOrNull?.value;
  return text
      .replaceAllMapped(RegExp(r'%([A-Za-z_][\w()]*)%'), (m) => of(m[1]!) ?? m[0]!)
      .replaceAllMapped(RegExp(r'\$(?:\{(\w+)\}|([A-Za-z_]\w*))'), (m) => e[m[1] ?? m[2]] ?? m[0]!);
}

/// The answer to a sum like `3*(4+5)`, or null when it isn't one.
String? calculate(String text) {
  final t = text.replaceAll(' ', '').replaceAll('×', '*').replaceAll('÷', '/').replaceAll(',', '.');
  if (!RegExp(r'^[\d.()+\-*/%^]+$').hasMatch(t) || !RegExp(r'[\d)][+\-*/%^]').hasMatch(t)) return null;
  var i = 0;
  late double Function() sum;
  double one() {
    if (i < t.length && (t[i] == '-' || t[i] == '+')) return t[i++] == '-' ? -one() : one();
    if (i < t.length && t[i] == '(') {
      i++;
      final v = sum();
      if (i >= t.length || t[i++] != ')') throw const FormatException();
      return v;
    }
    final from = i;
    while (i < t.length && RegExp(r'[\d.]').hasMatch(t[i])) {
      i++;
    }
    return double.parse(t.substring(from, i));
  }

  double power() {
    final v = one();
    if (i >= t.length || t[i] != '^') return v;
    i++;
    return math.pow(v, power()).toDouble();
  }

  double product() {
    var v = power();
    while (i < t.length && '*/%'.contains(t[i])) {
      final op = t[i++], w = power();
      v = op == '*' ? v * w : op == '/' ? v / w : v % w;
    }
    return v;
  }

  sum = () {
    var v = product();
    while (i < t.length && '+-'.contains(t[i])) {
      v = t[i++] == '+' ? v + product() : v - product();
    }
    return v;
  };
  try {
    final v = sum();
    if (i != t.length || !v.isFinite) return null;
    if (v == v.roundToDouble() && v.abs() < 1e15) return '${v.round()}';
    return double.parse(v.toStringAsPrecision(12)).toString();
  } catch (_) {
    return null;
  }
}

/// One line of two compared texts: in both (0), only in the first (-1) or the second (1).
typedef DiffLine = (int side, String text);

/// What's different between two texts, line by line.
List<DiffLine> diffLines(List<String> a, List<String> b) {
  var top = 0, end = 0;
  while (top < a.length && top < b.length && a[top] == b[top]) {
    top++;
  }
  while (end < a.length - top && end < b.length - top && a[a.length - 1 - end] == b[b.length - 1 - end]) {
    end++;
  }
  final x = a.sublist(top, a.length - end), y = b.sublist(top, b.length - end), mid = <DiffLine>[];
  if (x.length * y.length > 4000000) {
    // Too different to line up.
    mid.addAll([for (final l in x) (-1, l), for (final l in y) (1, l)]);
  } else {
    final w = y.length + 1, best = Int32List((x.length + 1) * w);
    for (var i = x.length - 1; i >= 0; i--) {
      for (var j = y.length - 1; j >= 0; j--) {
        best[i * w + j] = x[i] == y[j] ? best[(i + 1) * w + j + 1] + 1 : math.max(best[(i + 1) * w + j], best[i * w + j + 1]);
      }
    }
    var i = 0, j = 0;
    while (i < x.length || j < y.length) {
      if (i < x.length && j < y.length && x[i] == y[j]) {
        mid.add((0, x[i++]));
        j++;
      } else if (j >= y.length || i < x.length && best[(i + 1) * w + j] >= best[i * w + j + 1]) {
        mid.add((-1, x[i++]));
      } else {
        mid.add((1, y[j++]));
      }
    }
  }
  return [for (final l in a.take(top)) (0, l), ...mid, for (final l in a.skip(a.length - end)) (0, l)];
}

/// Bytes as a hex dump, 16 to a line.
String hexDump(Uint8List b) {
  final out = StringBuffer();
  for (var i = 0; i < b.length; i += 16) {
    final row = b.sublist(i, math.min(i + 16, b.length));
    out
      ..write(i.toRadixString(16).padLeft(8, '0'))
      ..write('  ')
      ..write([for (final x in row) x.toRadixString(16).padLeft(2, '0')].join(' ').padRight(47))
      ..write('  ')
      ..writeln(String.fromCharCodes([for (final x in row) x >= 32 && x < 127 ? x : 0x2e]));
  }
  return out.toString();
}

/// The rows of a CSV or TSV file.
List<List<String>> readTable(String text, {int max = 500}) {
  final first = text.split('\n').first;
  var sep = ',';
  for (final s in ['\t', ';']) {
    if (s.allMatches(first).length > sep.allMatches(first).length) sep = s;
  }
  final rows = <List<String>>[];
  var row = <String>[], cell = StringBuffer(), quoted = false;
  void endRow() {
    row.add(cell.toString());
    cell.clear();
    if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    row = [];
  }

  for (var i = 0; i < text.length && rows.length < max; i++) {
    final c = text[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < text.length && text[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"' && cell.isEmpty) {
      quoted = true;
    } else if (c == sep) {
      row.add(cell.toString());
      cell.clear();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (rows.length < max && (cell.isNotEmpty || row.isNotEmpty)) endRow();
  return rows;
}
