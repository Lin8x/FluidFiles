import 'package:path/path.dart' as p;

import 'item.dart';

enum NameCase { keep, lower, upper }

/// The new names for renaming many files at once, by path. [find] is replaced first, then the
/// name is put in [pattern], which can have {name}, {n} (a number from [start]) and {date} (when
/// the file was changed). The extension always stays.
Map<String, String> renamePlan(List<FsItem> items, {String find = '', String replace = '', String pattern = '{name}', int start = 1, NameCase letters = NameCase.keep}) {
  final wide = '${start + items.length - 1}'.length, out = <String, String>{};
  String two(int n) => '$n'.padLeft(2, '0');
  for (final (i, it) in items.indexed) {
    final dot = it.isDir ? -1 : it.name.lastIndexOf('.');
    final ext = dot > 0 ? it.name.substring(dot) : '';
    var base = dot > 0 ? it.name.substring(0, dot) : it.name;
    if (find.isNotEmpty) base = base.replaceAll(find, replace);
    final d = it.modified;
    // All at once, so a file that's called "{n}" isn't filled in twice.
    base = (pattern.trim().isEmpty ? '{name}' : pattern).replaceAllMapped(
      RegExp(r'\{(name|n|date)\}'),
      (m) => switch (m[1]) {
        'name' => base,
        'n' => '${start + i}'.padLeft(wide < 2 ? 2 : wide, '0'),
        _ => '${d.year}-${two(d.month)}-${two(d.day)}',
      },
    );
    base = switch (letters) {
      NameCase.keep => base,
      NameCase.lower => base.toLowerCase(),
      NameCase.upper => base.toUpperCase(),
    };
    out[it.path] = '$base$ext';
  }
  return out;
}

/// Paths whose new name is also given to another one in the same folder.
Set<String> renameTwins(Map<String, String> plan) {
  final seen = <String, String>{}, twins = <String>{};
  for (final MapEntry(key: path, value: name) in plan.entries) {
    final to = p.join(p.dirname(path), name).toLowerCase(), other = seen[to];
    if (other != null) twins.addAll([other, path]);
    seen[to] = path;
  }
  return twins;
}
