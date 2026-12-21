import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

/// Pictures Flutter can draw itself, as their own thumbnail.
const drawable = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'wbmp'};

/// Pictures bigger than this get an icon instead (decoding them would take too long).
const maxThumbSource = 64 << 20;

/// Thumbnails other apps already made, in the freedesktop.org thumbnail cache
/// (`~/.cache/thumbnails/*/<md5 of the file URI>.png`). Used for videos, PDFs and pictures
/// Flutter can't decode. Never writes to the cache.
class ThumbCache {
  static final Map<String, String?> _found = {};

  static String? _root() {
    if (!Platform.isLinux) return null;
    final env = Platform.environment;
    final cache = env['XDG_CACHE_HOME'];
    final home = env['HOME'];
    if ((cache == null || cache.isEmpty) && home == null) return null;
    return p.join(cache != null && cache.isNotEmpty ? cache : p.join(home!, '.cache'), 'thumbnails');
  }

  static String uriKey(String path) => md5.convert(utf8.encode(Uri.file(path).toString())).toString();

  /// The cached thumbnail for [path], if one exists and is newer than the file.
  static Future<String?> find(String path, DateTime modified) async {
    final key = '$path|${modified.millisecondsSinceEpoch}';
    if (_found.containsKey(key)) return _found[key];
    final root = _root();
    String? hit;
    if (root != null) {
      final name = '${uriKey(path)}.png';
      for (final size in ['large', 'x-large', 'normal', 'xx-large']) {
        final f = File(p.join(root, size, name));
        try {
          final st = await f.stat();
          if (st.type == FileSystemEntityType.file && !st.modified.isBefore(modified)) {
            hit = f.path;
            break;
          }
        } catch (_) {}
      }
    }
    return _found[key] = hit;
  }
}
