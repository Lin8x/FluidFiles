import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;

import 'util.dart';

/// One file to send, with its path relative to what was picked ("DCIM/Camera/IMG_1.jpg").
class FileEntry {
  final String path;
  final String rel;
  final int size;
  final int mtime; // ms since epoch
  FileEntry(this.path, this.rel, this.size, this.mtime);

  Map<String, dynamic> toJson() => {'path': path, 'rel': rel, 'size': size, 'mtime': mtime};
  static FileEntry fromJson(Map j) => FileEntry(j['path'], j['rel'], j['size'], j['mtime']);
}

/// A kind of thing to send: Photos, Documents... made of a few folders on this device.
class Category {
  final String id;
  final String name;
  final String icon;
  final List<String> roots;
  final Set<FileKind>? only;
  Category(this.id, this.name, this.icon, this.roots, {this.only});
}

/// What a category holds right now.
class CategoryScan {
  final int files;
  final int bytes;
  const CategoryScan(this.files, this.bytes);
}

/// Android's shared storage: what a person thinks of as the phone's files. Set when the app starts,
/// as a second user or a profile has another one, like /storage/emulated/10. Other isolates only see
/// this first value, so they get it passed.
String androidStorage = '/storage/emulated/0';

String get homeDir => Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? Directory.current.path;

String _xdg(String key, String fallback) {
  if (!Platform.isLinux) return p.join(homeDir, fallback);
  try {
    final r = Process.runSync('xdg-user-dir', [key]);
    final out = (r.stdout as String).trim();
    if (r.exitCode == 0 && out.isNotEmpty && out != homeDir) return out;
  } catch (_) {}
  return p.join(homeDir, fallback);
}

List<Category>? _cache;

List<Category> categoriesForThisDevice() {
  if (_cache != null) return _cache!;
  if (Platform.isAndroid) {
    final s = androidStorage;
    return _cache = [
      Category('photos', 'Photos', 'photo_library', ['$s/DCIM', '$s/Pictures'], only: {FileKind.image}),
      Category('videos', 'Videos', 'movie', ['$s/DCIM', '$s/Movies', '$s/Pictures'], only: {FileKind.video}),
      Category('music', 'Music', 'library_music', ['$s/Music', '$s/Podcasts', '$s/Audiobooks']),
      Category('files', 'Downloads', 'download', ['$s/Download']),
      Category('documents', 'Documents', 'description', ['$s/Documents']),
      Category('voice', 'Voice recordings', 'mic', ['$s/Recordings']),
    ];
  }
  return _cache = [
    Category('pictures', 'Pictures', 'photo_library', [_xdg('PICTURES', 'Pictures')]),
    Category('videos', 'Videos', 'movie', [_xdg('VIDEOS', Platform.isMacOS ? 'Movies' : 'Videos')]),
    Category('documents', 'Documents', 'description', [_xdg('DOCUMENTS', 'Documents')]),
    Category('desktop', 'Desktop', 'desktop', [_xdg('DESKTOP', 'Desktop')]),
    Category('downloads', 'Downloads', 'download', [_xdg('DOWNLOAD', 'Downloads')]),
    Category('music', 'Music', 'library_music', [_xdg('MUSIC', 'Music')]),
  ];
}

/// Folders that are never worth copying.
bool _skipDir(String name) =>
    name.startsWith('.') || name == 'node_modules' || name == '__pycache__' || name == '\$RECYCLE.BIN' || name == 'System Volume Information';

/// Lists every file under [roots] (skipping hidden folders), naming each by the root's folder name
/// and its path below it. Runs on a background isolate.
Future<List<FileEntry>> listFiles(List<String> roots, {Set<FileKind>? only}) {
  final skip = Platform.isAndroid ? '$androidStorage/Android' : null;
  return Isolate.run(() => _listSync(roots, only, skip));
}

List<FileEntry> _listSync(List<String> roots, Set<FileKind>? only, String? skip) {
  final out = <FileEntry>[];
  final seen = <String>{};
  for (final root in roots) {
    final type = FileSystemEntity.typeSync(root, followLinks: true);
    if (type == FileSystemEntityType.file) {
      final f = File(root);
      try {
        final st = f.statSync();
        if (only == null || only.contains(kindOf(root))) {
          out.add(FileEntry(root, p.basename(root), st.size, st.modified.millisecondsSinceEpoch));
        }
      } catch (_) {}
      continue;
    }
    if (type != FileSystemEntityType.directory) continue;
    final base = p.basename(root);
    final stack = <Directory>[Directory(root)];
    while (stack.isNotEmpty) {
      final d = stack.removeLast();
      List<FileSystemEntity> kids;
      try {
        kids = d.listSync(followLinks: false);
      } catch (_) {
        continue;
      }
      for (final e in kids) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (!_skipDir(name) && e.path != skip) stack.add(e);
        } else if (e is File) {
          if (name.startsWith('.')) continue;
          if (only != null && !only.contains(kindOf(name))) continue;
          if (!seen.add(e.path)) continue;
          try {
            final st = e.statSync();
            final rel = p.join(base, p.relative(e.path, from: root)).replaceAll('\\', '/');
            out.add(FileEntry(e.path, rel, st.size, st.modified.millisecondsSinceEpoch));
          } catch (_) {}
        }
      }
    }
  }
  return out;
}

/// Counts files and bytes in a category without keeping the list.
Future<CategoryScan> scanCategory(Category c) async {
  final files = await listFiles(c.roots, only: c.only);
  return CategoryScan(files.length, files.fold<int>(0, (a, f) => a + f.size));
}
