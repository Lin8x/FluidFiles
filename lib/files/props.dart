import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

import 'hidden.dart';
import 'item.dart';

/// What the Properties window shows about one file or folder beyond its name and size.
class FileFacts {
  final DateTime modified;
  final DateTime? opened;

  /// When it was made; null where the system doesn't say.
  final DateTime? created;

  /// Permission bits (rwxrwxrwx), or null on systems without them.
  final int? mode;
  final String? owner, group;
  final bool readOnly;
  final bool hidden;

  /// Whether this person may change its permissions.
  final bool mine;
  const FileFacts({required this.modified, this.opened, this.created, this.mode, this.owner, this.group, required this.readOnly, required this.hidden, this.mine = true});

  static Future<FileFacts> read(String path) async {
    final st = await FileStat.stat(path);
    if (st.type == FileSystemEntityType.notFound) throw FileSystemException('It isn’t there any more.', path);
    final name = p.basename(path);
    if (Platform.isWindows) {
      final a = winAttributes(path);
      // On Windows "changed" is when the file was created.
      return FileFacts(modified: st.modified, opened: st.accessed, created: st.changed, readOnly: a & 1 != 0, hidden: a & 2 != 0 || name.startsWith('.'));
    }
    String? owner, group;
    DateTime? born;
    var mine = true;
    try {
      final mac = Platform.isMacOS;
      final r = await Process.run('stat', mac ? ['-f', '%Su\t%Sg\t%B\t%u', path] : ['-c', '%U\t%G\t%W\t%u', path]);
      final f = (r.stdout as String).trim().split('\t');
      if (r.exitCode == 0 && f.length == 4) {
        owner = f[0];
        group = f[1];
        final b = int.tryParse(f[2]) ?? 0;
        if (b > 0) born = DateTime.fromMillisecondsSinceEpoch(b * 1000);
        final me = (await Process.run('id', ['-u'])).stdout.toString().trim();
        mine = me == f[3] || me == '0';
      }
    } catch (_) {}
    // Shared storage on Android has no permissions of its own.
    return FileFacts(modified: st.modified, opened: st.accessed, created: born, mode: Platform.isAndroid ? null : st.mode & 0x1ff, owner: owner, group: group, readOnly: st.mode & 0x92 == 0, hidden: name.startsWith('.'), mine: mine);
  }
}

/// "rw-r--r--"
String modeText(int m) => [for (var i = 8; i >= 0; i--) m & (1 << i) == 0 ? '-' : 'rwx'[(8 - i) % 3]].join();

/// Sets permission bits. With [deep], on everything inside too; there, "run" only goes to
/// folders and to files that already had it, so documents don't become programs.
Future<void> setMode(String path, int mode, {bool deep = false}) async {
  final r = await Process.run('chmod', [mode.toRadixString(8).padLeft(3, '0'), path]);
  if (r.exitCode != 0) throw FileSystemException(_plain(r.stderr), path);
  if (!deep) return;
  String who(int shift) {
    final b = mode >> shift & 7;
    return '${b & 4 != 0 ? 'r' : ''}${b & 2 != 0 ? 'w' : ''}${b & 1 != 0 ? 'X' : ''}';
  }

  final d = await Process.run('chmod', ['-R', 'u=${who(6)},g=${who(3)},o=${who(0)}', path]);
  if (d.exitCode != 0) throw FileSystemException(_plain(d.stderr), path);
}

String _plain(Object? err) {
  final l = '$err'.trim().split('\n').first;
  return l.toLowerCase().contains('not permitted') || l.toLowerCase().contains('denied') ? 'You don’t have permission to change this.' : l;
}

Future<void> setReadOnly(String path, bool on) async {
  if (Platform.isWindows) return _attrib(path, 'R', on);
  final r = await Process.run('chmod', [on ? 'a-w' : 'u+w', path]);
  if (r.exitCode != 0) throw FileSystemException(_plain(r.stderr), path);
}

/// Windows only: the Hidden attribute. Elsewhere a file is hidden by a dot in its name.
Future<void> setHiddenAttribute(String path, bool on) => _attrib(path, 'H', on);

Future<void> _attrib(String path, String a, bool on) async {
  final r = await Process.run('attrib', ['${on ? '+' : '-'}$a', path]);
  if (r.exitCode != 0 || '${r.stdout}'.trim().isNotEmpty) throw FileSystemException('Windows didn’t allow that.', path);
}

/// The size of a folder with everything in it, and how many files: counted off the UI thread.
Future<(int bytes, int files)> folderSize(String dir) => HiddenFolders.covers(dir) ? HiddenFolders.size([dir]).catchError((_) => (0, 0)) : Isolate.run(() {
  var bytes = 0, files = 0;
  final stack = [Directory(dir)];
  while (stack.isNotEmpty) {
    try {
      for (final e in stack.removeLast().listSync(followLinks: false)) {
        if (e is Directory) {
          stack.add(e);
        } else if (e is File) {
          files++;
          bytes += e.statSync().size;
        }
      }
    } catch (_) {}
  }
  return (bytes, files);
});

// ------------------------------------------------------------------ checksums

class Checksums {
  final String md5, sha1, sha256;
  const Checksums(this.md5, this.sha1, this.sha256);

  /// Which of them [text] is, or null when it matches none. Accepts "hash  name" lines.
  String? match(String text) {
    final t = text.trim().split(RegExp(r'\s+')).first.toLowerCase();
    return t == md5
        ? 'MD5'
        : t == sha1
        ? 'SHA-1'
        : t == sha256
        ? 'SHA-256'
        : null;
  }
}

/// All three in one read of the file, on a background isolate.
Future<Checksums> checksums(String path) => Isolate.run(() async {
  final out = <Digest>[];
  final sinks = [for (final h in [md5, sha1, sha256]) h.startChunkedConversion(ChunkedConversionSink.withCallback((l) => out.add(l.single)))];
  await for (final c in File(path).openRead()) {
    for (final s in sinks) {
      s.add(c);
    }
  }
  for (final s in sinks) {
    s.close();
  }
  return Checksums('${out[0]}', '${out[1]}', '${out[2]}');
});

// ------------------------------------------------------------------ what a photo says about itself

/// Pictures whose details can be read, edited and removed without touching the picture itself.
bool hasPhotoInfo(String name) => const {'jpg', 'jpeg', 'png'}.contains(p.extension(name).toLowerCase().replaceFirst('.', ''));

class PhotoInfo {
  final String title, author, copyright;
  final String? taken, camera, software;
  final double? latitude, longitude;

  /// PNG details can only be removed, not edited.
  final bool editable;
  const PhotoInfo({this.title = '', this.author = '', this.copyright = '', this.taken, this.camera, this.software, this.latitude, this.longitude, this.editable = true});
  bool get hasLocation => latitude != null && longitude != null;
  bool get isEmpty => title.isEmpty && author.isEmpty && copyright.isEmpty && taken == null && camera == null && software == null && !hasLocation;
}

const _title = 0x010e, _artist = 0x013b, _rights = 0x8298, _taken = 0x9003;

Future<PhotoInfo> readPhotoInfo(String path) => Isolate.run(() {
  final b = File(path).readAsBytesSync();
  if (_isPng(b)) {
    final t = <String, String>{};
    img.ExifData? x;
    for (final (type, from, len) in _pngChunks(b)) {
      if (type == 'tEXt') {
        final s = latin1.decode(b.sublist(from + 8, from + 8 + len)), i = s.indexOf('\x00');
        if (i > 0) t[s.substring(0, i).toLowerCase()] = s.substring(i + 1);
      } else if (type == 'eXIf') {
        x = img.ExifData.fromInputBuffer(img.InputBuffer(b.sublist(from + 8, from + 8 + len)));
      }
    }
    final e = x == null ? const PhotoInfo() : _fromExif(x);
    return PhotoInfo(title: t['title'] ?? t['description'] ?? e.title, author: t['author'] ?? e.author, copyright: t['copyright'] ?? e.copyright, taken: t['creation time'] ?? e.taken, camera: e.camera, software: t['software'] ?? e.software, latitude: e.latitude, longitude: e.longitude, editable: false);
  }
  final x = img.decodeJpgExif(b);
  return x == null ? const PhotoInfo() : _fromExif(x);
});

PhotoInfo _fromExif(img.ExifData x) {
  final i = x.imageIfd, g = x.gpsIfd;
  String s(img.IfdDirectory d, int tag) => (d[tag]?.toString() ?? '').replaceAll('\x00', '').trim();
  String? n(String v) => v.isEmpty ? null : v;
  double? deg(int tag, int ref, String neg) {
    final v = g[tag];
    if (v == null || v.length == 0) return null;
    // Cameras store degrees, minutes and seconds; some apps one number.
    final d = v.length < 3 ? v.toDouble() : v.toDouble(0) + v.toDouble(1) / 60 + v.toDouble(2) / 3600;
    return s(g, ref) == neg ? -d : d;
  }

  final make = s(i, 0x010f), model = s(i, 0x0110);
  return PhotoInfo(
    title: s(i, _title),
    author: s(i, _artist),
    copyright: s(i, _rights),
    taken: n(s(x.exifIfd, _taken)),
    camera: n(model.startsWith(make) ? model : '$make $model'.trim()),
    software: n(s(i, 0x0131)),
    latitude: deg(2, 1, 'S'),
    longitude: deg(4, 3, 'W'),
  );
}

/// Changes a photo's details in place. The picture data isn't re-encoded. [location] and [all]
/// remove; the texts replace (JPEG only). Returns the old bytes, for Undo.
Future<Uint8List> writePhotoInfo(String path, {String? title, String? author, String? copyright, bool location = false, bool all = false}) => Isolate.run(() {
  final f = File(path), old = f.readAsBytesSync(), when = f.lastModifiedSync();
  final Uint8List out;
  if (_isPng(old)) {
    out = _stripPng(old);
  } else if (all) {
    out = _stripJpeg(old);
  } else {
    final x = img.decodeJpgExif(old) ?? img.ExifData();
    final i = x.imageIfd;
    void put(int tag, String? v) {
      if (v == null) return;
      v.trim().isEmpty ? i.data.remove(tag) : i[tag] = v.trim();
    }

    put(_title, title);
    put(_artist, author);
    put(_rights, copyright);
    if (location) {
      i.sub.directories.remove('gps');
      i.data.remove(0x8825);
    }
    final made = img.injectJpgExif(old, x);
    if (made == null) throw const FileSystemException('This photo’s details can’t be changed.');
    out = made;
  }
  // Written beside it first, so a crash can't leave half a photo.
  final tmp = File('$path.ftpart')..writeAsBytesSync(out, flush: true);
  tmp.renameSync(path);
  f.setLastModifiedSync(when);
  return old;
});

bool _isPng(Uint8List b) => b.length > 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4e && b[3] == 0x47;

Iterable<(String type, int from, int length)> _pngChunks(Uint8List b) sync* {
  final d = ByteData.sublistView(b);
  var i = 8;
  while (i + 12 <= b.length) {
    final len = d.getUint32(i);
    if (i + 12 + len > b.length) return;
    yield (String.fromCharCodes(b, i + 4, i + 8), i, len);
    i += 12 + len;
  }
}

Uint8List _stripPng(Uint8List b) {
  final o = BytesBuilder()..add(b.sublist(0, 8));
  for (final (type, from, len) in _pngChunks(b)) {
    if (!const {'tEXt', 'iTXt', 'zTXt', 'eXIf', 'tIME'}.contains(type)) o.add(b.sublist(from, from + 12 + len));
  }
  return o.toBytes();
}

/// Drops EXIF, XMP, IPTC and comments; keeps the colour profile. If the photo was stored
/// turned, just that is kept, or it would show sideways.
Uint8List _stripJpeg(Uint8List b) {
  if (b.length < 4 || b[0] != 0xff || b[1] != 0xd8) throw const FileSystemException('This isn’t a JPEG photo.');
  final turn = img.decodeJpgExif(b)?.imageIfd.orientation;
  final o = BytesBuilder()..add([0xff, 0xd8]);
  var i = 2;
  while (i + 4 <= b.length && b[i] == 0xff) {
    final m = b[i + 1];
    if (m == 0xda) break; // the picture starts here
    if (m == 0xff) {
      i++;
      continue;
    }
    final len = b[i + 2] << 8 | b[i + 3];
    if (!(m == 0xe1 || m == 0xed || m == 0xfe)) o.add(b.sublist(i, i + 2 + len));
    i += 2 + len;
  }
  o.add(b.sublist(i));
  final out = o.toBytes();
  if (turn == null || turn == 1) return out;
  final x = img.ExifData()..imageIfd.orientation = turn;
  return img.injectJpgExif(out, x) ?? out;
}
