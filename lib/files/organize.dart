import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'item.dart';
import 'kinds.dart';
import 'notes.dart';

/// Ways to sort a folder's files into subfolders.
enum OrganizeBy {
  kind('Type', 'Pictures, Documents, Music…'),
  ext('Extension', 'JPG, PDF, ZIP…'),
  month('Month', '2026-12, 2026-11…'),
  year('Year', '2026, 2025…'),
  size('Size', 'Small, Medium, Large, Huge'),
  letter('First letter', 'A–F, G–M…'),
  tag('Colour tag', 'Red, Green, Untagged'),
  source('Where it came from', 'Your phone, a website…');

  final String label, example;
  const OrganizeBy(this.label, this.example);
}

/// The folder [it] goes to.
Future<String> organizeKey(FsItem it, OrganizeBy by, FileNotes? notes) async {
  switch (by) {
    case OrganizeBy.kind:
      return switch (it.kind) {
        Kind.image => 'Pictures',
        Kind.video => 'Videos',
        Kind.audio => 'Music',
        Kind.pdf || Kind.doc || Kind.sheet || Kind.slides || Kind.text => 'Documents',
        Kind.ebook => 'Books',
        Kind.archive => 'Archives',
        Kind.app => 'Apps',
        Kind.code || Kind.data => 'Code',
        _ => 'Other',
      };
    case OrganizeBy.ext:
      return it.ext.isEmpty ? 'No extension' : it.ext.toUpperCase();
    case OrganizeBy.month:
      return '${it.modified.year}-${it.modified.month.toString().padLeft(2, '0')}';
    case OrganizeBy.year:
      return '${it.modified.year}';
    case OrganizeBy.size:
      const mb = 1 << 20;
      return it.size < mb
          ? 'Small (under 1 MB)'
          : it.size < 100 * mb
          ? 'Medium (1 to 100 MB)'
          : it.size < 1024 * mb
          ? 'Large (100 MB to 1 GB)'
          : 'Huge (over 1 GB)';
    case OrganizeBy.letter:
      final c = it.name[0].toUpperCase();
      if (c.compareTo('A') < 0 || c.compareTo('Z') > 0) return '0–9 and other';
      return c.compareTo('G') < 0
          ? 'A–F'
          : c.compareTo('N') < 0
          ? 'G–M'
          : c.compareTo('T') < 0
          ? 'N–S'
          : 'T–Z';
    case OrganizeBy.tag:
      final t = notes?.of(it.path).tag;
      return t == null ? 'Untagged' : t[0].toUpperCase() + t.substring(1);
    case OrganizeBy.source:
      final s = await notes?.sourceOf(it.path);
      return s == null ? 'This device' : s.replaceAll(RegExp(r'[/\\:*?"<>|]'), '-');
  }
}

/// Which file goes where, biggest folder first. Folders and hidden files stay put.
Future<Map<String, List<String>>> organizePlan(Iterable<FsItem> items, OrganizeBy by, FileNotes? notes) async {
  final out = <String, List<String>>{};
  for (final it in items) {
    if (it.isDir || it.hidden || stillArriving(it.name)) continue;
    (out[await organizeKey(it, by, notes)] ??= []).add(it.path);
  }
  final keys = out.keys.toList()..sort((a, b) => out[b]!.length != out[a]!.length ? out[b]!.length.compareTo(out[a]!.length) : a.compareTo(b));
  return {for (final k in keys) k: out[k]!};
}

/// Files a browser or a transfer is still writing.
bool stillArriving(String name) => const {'part', 'crdownload', 'download', 'ftpart', 'tmp', 'partial', 'opdownload'}.contains(extOf(name));

/// "Keep doing this for new files" for one folder.
class OrganizeRule {
  final String dir;
  OrganizeBy by;
  bool on;
  OrganizeRule(this.dir, this.by, {this.on = true});
  Map<String, dynamic> toJson() => {'dir': dir, 'by': by.name, 'on': on};
  static OrganizeRule? fromJson(Map j) {
    final by = OrganizeBy.values.asNameMap()[j['by']];
    return by == null || j['dir'] is! String ? null : OrganizeRule(j['dir'], by, on: j['on'] ?? true);
  }
}

/// Sorts new files in the folders that have a rule, while the app is open. A file is moved
/// once it has stopped growing for [settle]; files that were there before are left alone.
class OrganizeWatcher {
  final Future<int> Function(String dir, Map<String, List<String>> plan) apply;
  final FileNotes? notes;
  final Duration settle;
  final _subs = <String, StreamSubscription<FileSystemEvent>>{};
  final _timers = <String, Timer>{};
  final _rules = <String, OrganizeRule>{};

  OrganizeWatcher(this.apply, {this.notes, this.settle = const Duration(seconds: 3)});

  void update(List<OrganizeRule> rules) {
    _rules
      ..clear()
      ..addEntries([for (final r in rules) if (r.on) MapEntry(r.dir, r)]);
    for (final d in _subs.keys.toList()) {
      if (!_rules.containsKey(d)) _subs.remove(d)!.cancel();
    }
    for (final d in _rules.keys) {
      if (_subs.containsKey(d) || !Directory(d).existsSync()) continue;
      try {
        _subs[d] = Directory(d).watch().listen((e) {
          // A file moved here arrives as a move; everything else as created or changed.
          final path = e is FileSystemMoveEvent ? e.destination : e.path;
          if (path == null || e is FileSystemDeleteEvent || !p.equals(p.dirname(path), d)) return;
          if (e is FileSystemModifyEvent && !_timers.containsKey(path)) return;
          _wait(d, path);
        }, onError: (_) {});
      } catch (_) {}
    }
  }

  void _wait(String dir, String path, [int? size]) {
    _timers[path]?.cancel();
    _timers[path] = Timer(settle, () async {
      _timers.remove(path);
      final r = _rules[dir];
      final it = await FsItem.stat(path);
      if (r == null || it == null || it.isDir) return;
      if (it.size != size && size != null || size == null && DateTime.now().difference(it.modified) < settle) return _wait(dir, path, it.size);
      final plan = await organizePlan([it], r.by, notes);
      if (plan.isNotEmpty) await apply(dir, plan).catchError((_) => 0);
    });
  }

  void dispose() {
    for (final s in _subs.values) {
      s.cancel();
    }
    for (final t in _timers.values) {
      t.cancel();
    }
  }
}
