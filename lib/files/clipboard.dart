import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

import 'apps.dart' show shellChannel;

/// Files on the clipboard, and whether they're to be moved.
typedef ClipFiles = ({List<String> paths, bool cut});

/// The system's clipboard for files, shared with every other file manager. Android's can't
/// hold files, so there the app keeps its own.
class FileClipboard {
  static FileClipboard instance = FileClipboard();
  static const _linux = MethodChannel('fluidtransfer/clipboard');

  /// Puts files there. False when the system can't.
  Future<bool> write(List<String> paths, {required bool cut}) async {
    try {
      if (Platform.isLinux) return await _linux.invokeMethod<bool>('write', {'paths': paths, 'cut': cut}) ?? false;
      // Finder has no "cut": the app remembers that itself.
      if (Platform.isMacOS) return await shellChannel.invokeMethod<bool>('clipWrite', {'paths': paths}) ?? false;
      if (Platform.isWindows) return _Win.write(paths, cut: cut);
    } catch (_) {}
    return false;
  }

  /// The files there: none when something else was copied, null when the system can't say.
  Future<ClipFiles?> read() async {
    try {
      if (Platform.isLinux) {
        final r = await _linux.invokeMethod<Map>('read').timeout(const Duration(seconds: 3));
        return r == null ? null : (paths: (r['paths'] as List).cast<String>(), cut: r['cut'] == true);
      }
      if (Platform.isMacOS) {
        final r = await shellChannel.invokeMethod<List>('clipRead');
        return r == null ? null : (paths: r.cast<String>(), cut: false);
      }
      if (Platform.isWindows) return _Win.read();
    } catch (_) {}
    return null;
  }

  /// Brings the window to the front (Linux; the others do it themselves).
  Future<void> raise([String? pass]) async {
    try {
      if (Platform.isLinux) await _linux.invokeMethod<void>('raise', pass);
    } catch (_) {}
  }

  /// Empties it, once cut files were pasted.
  Future<void> clear() async {
    try {
      if (Platform.isLinux) await _linux.invokeMethod<void>('clear');
      if (Platform.isMacOS) await shellChannel.invokeMethod<bool>('clipWrite', {'paths': const <String>[]});
      if (Platform.isWindows) _Win.clear();
    } catch (_) {}
  }
}

/// CF_HDROP and "Preferred DropEffect", as Explorer writes and reads them.
abstract final class _Win {
  static final _user = DynamicLibrary.open('user32.dll'), _kernel = DynamicLibrary.open('kernel32.dll'), _shell = DynamicLibrary.open('shell32.dll');
  static final _open = _user.lookupFunction<Int32 Function(IntPtr), int Function(int)>('OpenClipboard');
  static final _close = _user.lookupFunction<Int32 Function(), int Function()>('CloseClipboard');
  static final _empty = _user.lookupFunction<Int32 Function(), int Function()>('EmptyClipboard');
  static final _set = _user.lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('SetClipboardData');
  static final _get = _user.lookupFunction<IntPtr Function(Uint32), int Function(int)>('GetClipboardData');
  static final _front = _user.lookupFunction<IntPtr Function(), int Function()>('GetForegroundWindow');
  static final _format = _user.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('RegisterClipboardFormatW');
  static final _alloc = _kernel.lookupFunction<IntPtr Function(Uint32, IntPtr), int Function(int, int)>('GlobalAlloc');
  static final _free = _kernel.lookupFunction<IntPtr Function(IntPtr), int Function(int)>('GlobalFree');
  static final _lock = _kernel.lookupFunction<Pointer<Uint8> Function(IntPtr), Pointer<Uint8> Function(int)>('GlobalLock');
  static final _unlock = _kernel.lookupFunction<Int32 Function(IntPtr), int Function(int)>('GlobalUnlock');
  static final _query = _shell.lookupFunction<Uint32 Function(IntPtr, Uint32, Pointer<Utf16>, Uint32), int Function(int, int, Pointer<Utf16>, int)>('DragQueryFileW');

  static const _hdrop = 15;
  static final int _effect = using((a) => _format('Preferred DropEffect'.toNativeUtf16(allocator: a)));

  /// Another app may have it open for a moment.
  static bool _opened() {
    for (var i = 0; i < 10; i++) {
      if (_open(_front()) != 0) return true;
      sleep(const Duration(milliseconds: 10));
    }
    return false;
  }

  static bool _put(int format, Uint8List bytes) {
    final h = _alloc(0x42, bytes.length); // movable, zeroed
    if (h == 0) return false;
    _lock(h).asTypedList(bytes.length).setAll(0, bytes);
    _unlock(h);
    if (_set(format, h) != 0) return true;
    _free(h);
    return false;
  }

  static bool write(List<String> paths, {required bool cut}) {
    if (!_opened()) return false;
    try {
      _empty();
      return _put(_hdrop, dropFiles(paths)) && _put(_effect, Uint8List.fromList([cut ? 2 : 5, 0, 0, 0]));
    } finally {
      _close();
    }
  }

  static ClipFiles? read() {
    if (!_opened()) return null;
    try {
      final h = _get(_hdrop);
      if (h == 0) return (paths: const [], cut: false);
      final paths = <String>[];
      for (var i = 0, n = _query(h, 0xFFFFFFFF, nullptr, 0); i < n; i++) {
        final len = _query(h, i, nullptr, 0) + 1;
        using((a) {
          final buf = a<Uint16>(len).cast<Utf16>();
          _query(h, i, buf, len);
          paths.add(buf.toDartString());
        });
      }
      var cut = false;
      final e = _get(_effect);
      if (e != 0) {
        final at = _lock(e);
        if (at != nullptr) cut = at.value & 2 != 0 && at.value & 1 == 0;
        _unlock(e);
      }
      return (paths: paths, cut: cut);
    } finally {
      _close();
    }
  }

  static void clear() {
    if (!_opened()) return;
    _empty();
    _close();
  }
}

/// A DROPFILES structure: a 20 byte header, then every path in UTF-16, each ended by a zero and
/// all of them by one more.
Uint8List dropFiles(List<String> paths) {
  final units = [for (final x in paths) ...[...x.codeUnits, 0], 0];
  final d = ByteData(20 + units.length * 2)
    ..setUint32(0, 20, Endian.little)
    ..setUint32(16, 1, Endian.little);
  for (final (i, u) in units.indexed) {
    d.setUint16(20 + i * 2, u, Endian.little);
  }
  return d.buffer.asUint8List();
}
