import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// Colour tags, as in the mockup.
const tagColors = {'red': 0xFFFF5F57, 'orange': 0xFFFF9F0A, 'green': 0xFF30D158, 'blue': 0xFF0A84FF, 'purple': 0xFFBF5AF2};

/// What's written about one file.
class FileNote {
  final String? comment, tag, from;
  const FileNote({this.comment, this.tag, this.from});
  bool get isEmpty => comment == null && tag == null && from == null;
}

/// Comments, colour tags and where files came from.
///
/// On Linux they are stored on the file itself, in the same extended attributes other file
/// managers use (`user.xdg.comment`, `user.xdg.tags`), so Dolphin shows them too. Where a
/// drive can't store those, and on other systems, they're kept in a small file in the app's
/// data and follow the file when it's moved or renamed here.
class FileNotes {
  final File store;
  final bool xattr;
  Map<String, Map<String, String>> _m = {};

  FileNotes(String dir, {bool? xattr}) : store = File(p.join(dir, 'file-notes.json')), xattr = xattr ?? Platform.isLinux {
    try {
      _m = (jsonDecode(store.readAsStringSync()) as Map).map((k, v) => MapEntry('$k', Map<String, String>.from(v as Map)));
    } catch (_) {}
  }

  static const _attr = {'comment': 'user.xdg.comment', 'tag': 'user.xdg.tags', 'from': 'user.fluidfiles.from'};

  FileNote of(String path) {
    String? get(String k) {
      if (xattr) {
        var v = Xattr.get(path, _attr[k]!);
        // Dolphin keeps several tags; the first that is one of our colours counts.
        if (k == 'tag' && v != null) v = v.split(',').map((t) => t.trim().toLowerCase()).where(tagColors.containsKey).firstOrNull;
        if (v != null && v.isNotEmpty) return v;
      }
      return _m[path]?[k];
    }

    return FileNote(comment: get('comment'), tag: get('tag'), from: get('from'));
  }

  Future<void> setComment(String path, String? v) => _set(path, 'comment', v?.trim());
  Future<void> setFrom(String path, String? v) => _set(path, 'from', v);

  Future<void> setTag(String path, String? tag) async {
    var v = tag;
    if (xattr) {
      // Tags of someone's own stay.
      final other = (Xattr.get(path, _attr['tag']!) ?? '').split(',').map((t) => t.trim()).where((t) => t.isNotEmpty && !tagColors.containsKey(t.toLowerCase()));
      v = [if (tag != null) tag[0].toUpperCase() + tag.substring(1), ...other].join(',');
    }
    await _set(path, 'tag', v, plain: tag);
  }

  Future<void> _set(String path, String k, String? v, {String? plain}) async {
    final empty = v == null || v.isEmpty;
    if (xattr && Xattr.set(path, _attr[k]!, empty ? null : v)) {
      if (_m[path]?.remove(k) != null) await _save();
      return;
    }
    final keep = k == 'tag' ? plain : v;
    if (keep == null || keep.isEmpty) {
      _m[path]?.remove(k);
      if (_m[path]?.isEmpty ?? false) _m.remove(path);
    } else {
      (_m[path] ??= {})[k] = keep;
    }
    await _save();
  }

  /// Called after [from] became [to], so notes kept in the app follow it (and what's in it).
  Future<void> moved(String from, String to) async {
    if (_m.isEmpty) return;
    final hit = _m.keys.where((k) => k == from || p.isWithin(from, k)).toList();
    if (hit.isEmpty) return;
    for (final k in hit) {
      _m[k == from ? to : p.join(to, p.relative(k, from: from))] = _m.remove(k)!;
    }
    await _save();
  }

  Future<void> _save() async {
    final tmp = File('${store.path}.tmp');
    await tmp.writeAsString(jsonEncode(_m));
    await tmp.rename(store.path);
  }

  /// Where a file came from: the device that sent it, the website it was downloaded from
  /// (which browsers write on the file), or null.
  Future<String?> sourceOf(String path) async {
    final f = of(path).from;
    if (f != null) return f;
    String? url;
    if (Platform.isLinux) {
      url = Xattr.get(path, 'user.xdg.origin.url') ?? Xattr.get(path, 'user.xdg.referrer.url');
    } else if (Platform.isWindows) {
      try {
        final z = await File('$path:Zone.Identifier').readAsString();
        url = RegExp(r'^(?:ReferrerUrl|HostUrl)=(.+)$', multiLine: true).firstMatch(z)?.group(1)?.trim();
      } catch (_) {}
    } else if (Platform.isMacOS) {
      try {
        final r = await Process.run('mdls', ['-raw', '-name', 'kMDItemWhereFroms', path]);
        url = RegExp(r'"([a-z]+://[^"]+)"').firstMatch(r.stdout as String)?.group(1);
      } catch (_) {}
    }
    final host = url == null ? null : Uri.tryParse(url)?.host;
    return host == null || host.isEmpty ? null : host.replaceFirst('www.', '');
  }
}

/// Extended attributes on Linux.
abstract final class Xattr {
  static final _lib = DynamicLibrary.process();
  static final _get = _lib.lookupFunction<IntPtr Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, Size), int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, int)>('getxattr');
  static final _setx = _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, Size, Int32), int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Uint8>, int, int)>('setxattr');
  static final _remove = _lib.lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Utf8>), int Function(Pointer<Utf8>, Pointer<Utf8>)>('removexattr');

  static String? get(String path, String name) => using((a) {
    final f = path.toNativeUtf8(allocator: a), n = name.toNativeUtf8(allocator: a);
    const max = 1 << 16;
    final buf = a<Uint8>(max);
    final len = _get(f, n, buf, max);
    return len < 0 ? null : utf8.decode(buf.asTypedList(len), allowMalformed: true);
  });

  /// Writes [value] (null removes it). False when the drive can't store it.
  static bool set(String path, String name, String? value) => using((a) {
    final f = path.toNativeUtf8(allocator: a), n = name.toNativeUtf8(allocator: a);
    if (value == null) {
      if (_get(f, n, nullptr, 0) < 0) return false;
      return _remove(f, n) == 0;
    }
    final Uint8List b = utf8.encode(value);
    final buf = a<Uint8>(b.length + 1)..asTypedList(b.length).setAll(0, b);
    return _setx(f, n, buf, b.length, 0) == 0;
  });
}
