import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import '../core/categories.dart' show androidStorage;
import '../core/platform.dart';
import 'item.dart';

/// What's still missing before `Android/data` can be opened.
enum HiddenState {
  /// Android doesn't hide the folders here (Android 10 and older, and every computer).
  open,
  ready,

  /// Shizuku isn't installed, isn't running, or is too old.
  missing,
  stopped,
  old,

  /// Shizuku runs, but FluidFiles isn't allowed to use it yet; or it was refused for good.
  ask,
  denied,

  /// Shizuku runs and allows it, but the helper it starts for FluidFiles didn't start or stopped.
  failed,

  /// Not one of the hidden folders: everything is allowed, yet Android refuses this one.
  blocked,

  /// Only the phone's main user can have these opened: adb, and so Shizuku, can't see other users' storage.
  otherUser,
}

/// Runs one piece of file work somewhere that may touch the hidden folders. Replaced in tests.
abstract class HiddenBackend {
  Future<HiddenState> state();
  Future<void> ask();
  Future<void> openManager();

  /// The rows and the text of the answer. Throws [FileSystemException].
  Future<(List<List<Object?>> rows, String text)> run(String op, List<String> args, {void Function(int bytes, String name)? onProgress, void Function(void Function(String what) control)? onStart});
}

/// `Android/data` and `Android/obb`, where Android keeps every app's files. Since Android 11 no
/// app may look in there, even with all files allowed. The one way in that Android leaves open is a
/// helper with the rights of `adb`, which the Shizuku app starts when the person allows it
/// (`FileHelper.kt`). File work goes through here when [covers] says so.
class HiddenFolders {
  static HiddenBackend backend = _ChannelBackend();

  /// Which paths need the helper.
  static bool Function(String path) covers = _covers;

  /// The error code when the helper is gone; no real errno is negative.
  static const helperGone = -1;

  static bool _on = false;
  static final changed = ValueNotifier(0);

  static final _place = RegExp(r'^/(storage/(emulated/\d+|[^/]+)|sdcard)/Android/(data|obb)(/|$)', caseSensitive: false);
  static bool _covers(String path) => _on && _place.hasMatch(p.normalize(path)) && !(_own != null && (p.equals(_own!, path) || p.isWithin(_own!, path)));

  /// The app's own folder in there, which it may always use.
  static String? _own;

  /// `Android/data` or `Android/obb` itself. It's never moved, renamed or deleted: every app needs it.
  static bool isTop(String path) => covers(path) && !covers(p.dirname(path));

  static void _notTop(String path) {
    if (isTop(path)) throw FileSystemException('Android needs this folder', path, const OSError('', 1));
  }

  /// For tests of what counts as hidden.
  @visibleForTesting
  static bool matches(String path) => _place.hasMatch(p.normalize(path));

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    outside = p.join(androidStorage, '.FluidFiles', 'Open');
    _own = await Sys.ownFolder();
    try {
      _on = await backend.state() != HiddenState.open;
    } catch (_) {}
  }

  static Future<HiddenState> state() => backend.state();

  static Future<List<FsItem>> list(String dir) async {
    final (rows, _) = await backend.run('list', [dir]);
    return [for (final r in rows) _item(p.join(dir, r[0] as String), r)];
  }

  static Future<FsItem?> stat(String path) async {
    final (_, t) = await backend.run('stat', [path]);
    return t.isEmpty ? null : _item(path, jsonDecode(t) as List);
  }

  static Future<int> count(String dir) async => int.parse((await backend.run('count', [dir])).$2);

  static Future<List<FsItem>> find(String root, String q, bool hidden) async {
    final (rows, _) = await backend.run('find', [root, q, '$hidden']);
    return [for (final r in rows) _item(r[4] as String, r)];
  }

  static Future<(int bytes, int files)> size(List<String> paths) async {
    final n = (await backend.run('size', paths)).$2.split(' ');
    return (int.parse(n[0]), int.parse(n[1]));
  }

  static Future<void> _do(String op, List<String> args) async {
    if (op != 'mkdir') args.forEach(_notTop);
    await backend.run(op, args);
  }

  static Future<void> mkdir(String path) => _do('mkdir', [path]);
  static Future<void> create(String path) => _do('create', [path]);
  static Future<void> delete(String path) => _do('delete', [path]);

  /// Fails with errno 18 when the two are on different drives; [move] copies then.
  static Future<void> rename(String from, String to) => _do('rename', [from, to]);
  static Future<void> move(String from, String to) => _do('move', [from, to]);

  static Future<void> copy(String from, String to, {void Function(int bytes, String name)? onProgress, void Function(void Function(String what) control)? onStart}) =>
      backend.run('copy', [from, to], onProgress: onProgress, onStart: onStart);

  static FsItem _item(String path, List r) {
    final dir = r[1] as bool;
    return FsItem(path: path, name: p.basename(path), isDir: dir, size: dir ? 0 : (r[2] as num).toInt(), modified: DateTime.fromMillisecondsSinceEpoch((r[3] as num).toInt()));
  }

  // ------------------------------------------------------------ copies other code can read

  /// Where copies go that other apps, sending and archives read. On shared storage, because the
  /// helper can't write in the app's own folder.
  static String outside = '/storage/emulated/0/.FluidFiles/Open';
  static var _n = 0;
  static final _copies = <String, (DateTime when, int size, String copy)>{};

  /// A new empty folder for such copies.
  static Future<Directory> box() => Directory(p.join(outside, '${DateTime.now().microsecondsSinceEpoch}-${_n++}')).create(recursive: true);

  /// [path] itself, or a copy of it when it's in a hidden folder.
  static Future<String> readable(String path) async {
    if (!covers(path)) return path;
    final it = await stat(path);
    if (it == null) throw FileSystemException('It isn’t there any more', path, const OSError('', 2));
    if (_copies[path] case (final t, final s, final c) when !it.isDir && t == it.modified && s == it.size && await File(c).exists()) return c;
    final to = p.join((await box()).path, it.name);
    await copy(path, to);
    _copies[path] = (it.modified, it.size, to);
    return to;
  }

  static Future<List<String>> readableAll(List<String> paths) async => [for (final x in paths) await readable(x)];

  /// Copies from an earlier run aren't needed any more.
  static Future<void> clearCopies() async {
    if (!_on) return;
    try {
      await Directory(outside).delete(recursive: true);
    } on FileSystemException {
      // There were none.
    }
  }
}

class _ChannelBackend implements HiddenBackend {
  static const _ch = MethodChannel('fluidtransfer/hidden');
  static var _next = 0;
  final _progress = <int, void Function(int, String)>{};
  var _listening = false;

  void _listen() {
    if (_listening) return;
    _listening = true;
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'changed') HiddenFolders.changed.value++;
      if (c.method == 'progress') {
        final a = c.arguments as Map;
        _progress[a['id']]?.call(a['bytes'] as int, a['name'] as String);
      }
    });
  }

  @override
  Future<HiddenState> state() async {
    _listen();
    return HiddenState.values.byName(await _ch.invokeMethod<String>('state') ?? 'open');
  }

  @override
  Future<void> ask() => _ch.invokeMethod('ask');

  @override
  Future<void> openManager() => _ch.invokeMethod('manager');

  @override
  Future<(List<List<Object?>>, String)> run(String op, List<String> args, {void Function(int bytes, String name)? onProgress, void Function(void Function(String what) control)? onStart}) async {
    _listen();
    final id = _next++;
    if (onProgress != null) _progress[id] = onProgress;
    try {
      final f = _ch.invokeMapMethod<String, Object?>('run', {'id': id, 'op': op, 'args': args});
      onStart?.call((what) => unawaited(_ch.invokeMethod('control', {'id': id, 'what': what})));
      final r = (await f)!;
      return ([for (final part in r['rows'] as List) for (final row in jsonDecode(part as String) as List) (row as List).cast<Object?>()], r['text'] as String);
    } on PlatformException catch (e) {
      throw FileSystemException('Couldn’t $op', args.first, OSError(e.message ?? '', int.tryParse(e.code) ?? 5));
    } finally {
      _progress.remove(id);
    }
  }
}
