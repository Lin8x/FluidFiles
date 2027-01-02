part of 'ops.dart';

/// How copies go: what's chosen in Settings › Copying.
class CopyRules {
  /// Read each copy again and compare it.
  final bool check;

  /// Bytes a second at most, or 0.
  final int limit;

  /// One copy after another instead of at the same time.
  final bool inTurn;

  /// Go on with copies that were cut off, when the app starts again.
  final bool goOn;
  const CopyRules({this.check = false, this.limit = 0, this.inTurn = false, this.goOn = true});
  factory CopyRules.of(Map m) => CopyRules(
    check: m['copyCheck'] == true,
    limit: (m['copyLimit'] as num?)?.toInt() ?? 0,
    inTurn: m['copyInTurn'] == true,
    goOn: m['copyGoOn'] != false,
  );
}

/// A copy that was cut off when the app or the device stopped.
class CutOff {
  final String destDir;
  final bool move;
  final List<(String src, String dst)> items, merged;
  final _CopyNote _note;
  CutOff._(this._note, Map j)
    : destDir = j['dest'] as String,
      move = j['move'] == true,
      items = _pairs(j['items']),
      merged = _pairs(j['merged']);

  static List<(String, String)> _pairs(Object? l) => [for (final x in l as List) ((x as List)[0] as String, x[1] as String)];

  /// Forgets it.
  void drop() => _note.close();
}

/// Written down while a copy runs. The file stays locked by the app that copies, so another
/// FluidFiles window, or the next one, can tell whether anyone is still busy with it.
class _CopyNote {
  final File file;
  final RandomAccessFile _open;
  _CopyNote(this.file, this._open) {
    _mine.add(file.path);
  }

  /// This program's own: locks don't count within one program.
  static final _mine = <String>{};

  static _CopyNote? write(String dir, Map<String, Object?> what) {
    try {
      Directory(dir).createSync(recursive: true);
      final f = File(p.join(dir, '$pid-${DateTime.now().microsecondsSinceEpoch}.json'));
      final o = f.openSync(mode: FileMode.write);
      o.lockSync();
      o.writeStringSync(jsonEncode(what));
      o.flushSync();
      return _CopyNote(f, o);
    } on FileSystemException {
      return null; // it copies all the same
    }
  }

  void close() {
    try {
      _open.closeSync();
      file.deleteSync();
      _mine.remove(file.path);
    } on FileSystemException {
      // Read again next time, and then nothing is left to do.
    }
  }

  /// Keeps it for later, when its drive is there again.
  void keep() {
    _open.closeSync();
    _mine.remove(file.path);
  }

  /// The copies nobody is busy with any more.
  static List<CutOff> left(String dir) {
    final out = <CutOff>[];
    final List<File> files;
    try {
      files = Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList();
    } on FileSystemException {
      return out;
    }
    for (final f in files) {
      if (_mine.contains(f.path)) continue;
      RandomAccessFile? o;
      try {
        final old = DateTime.now().difference(f.lastModifiedSync()) > const Duration(days: 14);
        o = f.openSync(mode: FileMode.append);
        o.lockSync();
        o.setPositionSync(0);
        final note = _CopyNote(f, o);
        if (old) {
          note.close();
          continue;
        }
        try {
          out.add(CutOff._(note, jsonDecode(utf8.decode(o.readSync(o.lengthSync()))) as Map));
        } catch (_) {
          note.close(); // cut off while it was being written: nothing was copied yet
        }
      } on FileSystemException {
        o?.closeSync(); // another window's
      }
    }
    return out;
  }
}
