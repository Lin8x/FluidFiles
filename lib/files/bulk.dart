import 'dart:io';
import 'dart:isolate';

import 'fastio.dart';

// Renaming and deleting many things in one go on a background isolate. Not for hidden Android
// folders, which only the helper can touch.

/// Another drive: the error of a rename that has to be a copy instead.
bool crossDevice(FileSystemException e) =>
    e.osError?.errorCode == (Platform.isWindows ? 17 : 18) || (e.osError?.message.toLowerCase().contains('cross-device') ?? false);

void renameNow(String from, String to) {
  switch (FileSystemEntity.typeSync(from, followLinks: false)) {
    case FileSystemEntityType.link:
      Link(from).renameSync(to);
    case FileSystemEntityType.directory:
      Directory(from).renameSync(to);
    case FileSystemEntityType.notFound:
      throw FileSystemException('It isn’t there any more', from, const OSError('No such file or directory', 2));
    default:
      File(from).renameSync(to);
  }
}

/// Renames in order and stops at the first problem. Pairs on different drives are left for a
/// copy. Returns which of them are done, and the problem.
Future<(List<bool> done, FileSystemException? error)> renameMany(List<(String from, String to)> pairs) => Isolate.run(() {
  final done = List.filled(pairs.length, false);
  for (final (i, (from, to)) in pairs.indexed) {
    try {
      renameNow(from, to);
      done[i] = true;
    } on FileSystemException catch (e) {
      if (!crossDevice(e)) return (done, e);
    }
  }
  return (done, null);
});

/// False when there was nothing.
bool deleteNowAt(String path) {
  switch (FileSystemEntity.typeSync(path, followLinks: false)) {
    case FileSystemEntityType.notFound:
      return false;
    case FileSystemEntityType.link:
      Link(path).deleteSync();
    case FileSystemEntityType.directory:
      Directory(path).deleteSync(recursive: true);
    default:
      File(path).deleteSync();
  }
  return true;
}

/// Deletes for good. Stops at the first problem unless [calm]. Returns how many are gone.
Future<(int, FileSystemException?)> deleteMany(List<String> paths, {bool calm = false}) => Isolate.run(() {
  var n = 0;
  for (final x in paths) {
    try {
      if (deleteNowAt(x)) n++;
    } on FileSystemException catch (e) {
      if (!calm) return (n, e);
    }
  }
  return (n, null);
});

/// The bytes and files in [paths], everything inside included. What can't be read counts as nothing.
Future<(int bytes, int files)> sizeMany(List<String> paths) => Isolate.run(() {
  var bytes = 0, files = 0;
  final stack = <String>[];
  for (final x in paths) {
    switch (FileSystemEntity.typeSync(x, followLinks: false)) {
      case FileSystemEntityType.directory:
        stack.add(x);
      case FileSystemEntityType.file:
        files++;
        bytes += FileStat.statSync(x).size;
      default:
    }
  }
  while (stack.isNotEmpty) {
    final dir = stack.removeLast();
    try {
      for (final e in listRaw(dir)) {
        if (e.isLink) continue;
        if (e.isDir) {
          stack.add('$dir${Platform.pathSeparator}${e.name}');
        } else {
          files++;
          bytes += e.size;
        }
      }
    } catch (_) {}
  }
  return (bytes, files);
});
