import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'bulk.dart';

/// The Recycle Bin of Windows, in the layout Explorer uses: `X:\$Recycle.Bin\<user>\` holds a
/// `$R…` (the file or folder itself) and a `$I…` (where it was and when) for each thing.
///
/// Files are moved in by name, never through the shell's "delete": that one deletes for good,
/// without asking, on network drives and sticks that have no Recycle Bin.
class RecycleBin {
  final String folder;
  const RecycleBin(this.folder);

  static String? _user;

  /// This user's part of the bin on the drive [path] is on, or null when it has none.
  static Future<RecycleBin?> on(String path) async {
    final root = p.rootPrefix(path);
    if (!RegExp(r'^[A-Za-z]:\\$').hasMatch(root)) return null; // a network folder
    final user = await _me();
    if (user == null) return null;
    final dir = p.join(root, r'$Recycle.Bin', user);
    return await Directory(dir).exists() ? RecycleBin(dir) : null;
  }

  /// The ones on every drive.
  static Future<List<RecycleBin>> all() async => [for (var c = 65; c <= 90; c++) ?await on('${String.fromCharCode(c)}:\\')];

  /// The user's number, which names their folder.
  static Future<String?> _me() async {
    if (_user != null) return _user;
    try {
      final r = await Process.run('whoami', ['/user', '/fo', 'csv', '/nh']);
      return _user = RegExp(r'S-1-[0-9-]+').firstMatch('${r.stdout}')?.group(0);
    } catch (_) {
      return null;
    }
  }

  /// Moves [path] in. Returns the two files. Throws [FileSystemException] when it can't be moved.
  Future<(String file, String info)> add(String path, {required bool isDir, required int size, required DateTime when}) async {
    final ext = isDir ? '' : p.extension(path);
    String file, info;
    do {
      final id = _id();
      file = p.join(folder, '\$R$id$ext');
      info = p.join(folder, '\$I$id$ext');
    } while (await FileSystemEntity.type(file) != FileSystemEntityType.notFound || await File(info).exists());
    // The note first, so a crash never loses where it came from.
    await File(info).writeAsBytes(writeInfo(path, size, when), flush: true);
    try {
      renameNow(path, file);
    } catch (_) {
      await File(info).delete();
      rethrow;
    }
    return (file, info);
  }

  static final _rnd = Random.secure();
  static String _id() => [for (var i = 0; i < 6; i++) '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'[_rnd.nextInt(36)]].join();

  /// What's in it: the file, its note, where it was, and when it was deleted.
  Future<List<(String file, String info, String from, DateTime when, bool isDir)>> list() {
    final folder = this.folder;
    return Isolate.run(() {
      final out = <(String, String, String, DateTime, bool)>[];
      try {
        for (final e in Directory(folder).listSync(followLinks: false)) {
          final name = p.basename(e.path);
          if (e is! File || !name.startsWith(r'$I')) continue;
          try {
            final file = p.join(folder, '\$R${name.substring(2)}'), type = FileSystemEntity.typeSync(file, followLinks: false);
            final m = readInfo(e.readAsBytesSync());
            if (m == null || type == FileSystemEntityType.notFound) continue;
            out.add((file, e.path, m.$1, m.$2, type == FileSystemEntityType.directory));
          } on FileSystemException {
            continue;
          }
        }
      } on FileSystemException {
        // No Recycle Bin here any more.
      }
      return out;
    });
  }
}

// Windows counts in tenths of a microsecond since 1601.
const _since1601 = 11644473600000000;

/// A `$I` file, as Windows 10 and 11 write it.
Uint8List writeInfo(String path, int size, DateTime when) {
  final units = [...path.codeUnits, 0];
  final b = ByteData(28 + units.length * 2)
    ..setInt64(0, 2, Endian.little)
    ..setInt64(8, size, Endian.little)
    ..setInt64(16, (when.microsecondsSinceEpoch + _since1601) * 10, Endian.little)
    ..setInt32(24, units.length, Endian.little);
  for (final (i, u) in units.indexed) {
    b.setUint16(28 + i * 2, u, Endian.little);
  }
  return b.buffer.asUint8List();
}

/// Where it was and when it was deleted, from a `$I` file of any Windows since Vista.
(String, DateTime)? readInfo(Uint8List bytes) {
  if (bytes.length < 28) return null;
  final b = ByteData.sublistView(bytes), version = b.getInt64(0, Endian.little);
  final start = switch (version) { 1 => 24, 2 => 28, _ => -1 };
  if (start < 0) return null;
  final units = <int>[];
  for (var i = start; i + 1 < bytes.length; i += 2) {
    final u = b.getUint16(i, Endian.little);
    if (u == 0) break;
    units.add(u);
  }
  if (units.isEmpty) return null;
  return (String.fromCharCodes(units), DateTime.fromMicrosecondsSinceEpoch(b.getInt64(16, Endian.little) ~/ 10 - _since1601));
}
