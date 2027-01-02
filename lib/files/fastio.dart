import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

// Listing folders and copying files with as few system calls as each system allows. Everything
// here blocks, so it only runs on background isolates. Nothing in it needs Flutter, so
// `tool/bench.dart` can time it on its own.

/// One entry of a folder. Links show what they point to.
class RawEntry {
  final String name;
  final bool isDir, isLink;

  /// The Hidden attribute on Windows.
  final bool hidden;
  final int size; // 0 for folders
  final int modified; // microseconds since 1970
  const RawEntry(this.name, {required this.isDir, this.isLink = false, this.hidden = false, this.size = 0, this.modified = 0});
}

/// What's in [dir], with sizes and dates when [details]. Throws [FileSystemException] when it
/// can't be read.
List<RawEntry> listRaw(String dir, {bool details = true}) {
  final fast = _linux != null
      ? _linux!.list(dir, details)
      : Platform.isWindows
      ? _windows.list(dir)
      : null;
  return fast ?? _listPlain(dir, details);
}

/// The same through Dart's own calls: for macOS, 32-bit phones, and to get a proper error.
List<RawEntry> _listPlain(String dir, bool details) => [
  for (final e in Directory(dir).listSync(followLinks: false)) _plain(e, details),
];

RawEntry _plain(FileSystemEntity e, bool details) {
  final name = e.path.substring(_nameAt(e.path)), link = e is Link;
  if (!details && !link) return RawEntry(name, isDir: e is Directory);
  final st = FileStat.statSync(e.path), isDir = st.type == FileSystemEntityType.directory;
  return RawEntry(name, isDir: isDir, isLink: link, size: isDir || st.size < 0 ? 0 : st.size, modified: st.modified.microsecondsSinceEpoch);
}

int _nameAt(String path) {
  final a = path.lastIndexOf('/');
  if (!Platform.isWindows) return a + 1;
  final b = path.lastIndexOf(r'\');
  return (a > b ? a : b) + 1;
}

/// How many entries of [dir] don't start with a dot.
int countRaw(String dir) {
  var n = 0;
  for (final e in listRaw(dir, details: false)) {
    if (!e.name.startsWith('.')) n++;
  }
  return n;
}

// ------------------------------------------------------------------ Linux and Android

typedef _SyscallC = IntPtr Function(IntPtr, VarArgs<(IntPtr, Pointer<Uint8>, IntPtr)>);
typedef _Syscall = int Function(int, int, Pointer<Uint8>, int);
typedef _StatxC = Int32 Function(Int32, Pointer<Uint8>, Int32, Uint32, Pointer<Uint8>);
typedef _Statx = int Function(int, Pointer<Uint8>, int, int, Pointer<Uint8>);
typedef _OpenC = Int32 Function(Pointer<Uint8>, Int32, VarArgs<(Int32,)>);
typedef _Open = int Function(Pointer<Uint8>, int, int);
typedef _CfrC = IntPtr Function(Int32, Pointer<Void>, Int32, Pointer<Void>, IntPtr, Uint32);
typedef _Cfr = int Function(int, Pointer<Void>, int, Pointer<Void>, int, int);
typedef _SendfileC = IntPtr Function(Int32, Int32, Pointer<Void>, IntPtr);
typedef _Sendfile = int Function(int, int, Pointer<Void>, int);

final _Linux? _linux = _Linux.find();

/// Straight to the kernel, on 64-bit systems whose C library has `statx` (Android 11 and later:
/// older ones stop an app that calls what they don't know).
class _Linux {
  final _Syscall _syscall;
  final int _getdents;
  final _Statx _statx;
  final _Open _open;
  final int Function(int) _close;
  final int Function(int, int) _fchmod;
  final int Function(int, Pointer<Int64>) _futimens;
  final _Cfr? _cfr;
  final _Sendfile _sendfile;

  _Linux._(DynamicLibrary c, this._getdents)
    : _syscall = c.lookupFunction<_SyscallC, _Syscall>('syscall'),
      _statx = c.lookupFunction<_StatxC, _Statx>('statx'),
      _open = c.lookupFunction<_OpenC, _Open>('open'),
      _close = c.lookupFunction<Int32 Function(Int32), int Function(int)>('close'),
      _fchmod = c.lookupFunction<Int32 Function(Int32, Uint32), int Function(int, int)>('fchmod'),
      _futimens = c.lookupFunction<Int32 Function(Int32, Pointer<Int64>), int Function(int, Pointer<Int64>)>('futimens'),
      _sendfile = c.lookupFunction<_SendfileC, _Sendfile>('sendfile'),
      _cfr = c.providesSymbol('copy_file_range') ? c.lookupFunction<_CfrC, _Cfr>('copy_file_range') : null;

  static _Linux? find() {
    if (!Platform.isLinux && !Platform.isAndroid) return null;
    final n = switch (Abi.current()) {
      Abi.linuxX64 || Abi.androidX64 => 217,
      Abi.linuxArm64 || Abi.androidArm64 => 61,
      _ => null,
    };
    if (n == null) return null;
    try {
      final c = DynamicLibrary.process();
      return c.providesSymbol('statx') ? _Linux._(c, n) : null;
    } catch (_) {
      return null;
    }
  }

  static const _room = 256 << 10;
  static const _cloexec = 0x80000;
  final Pointer<Uint8> _buf = malloc<Uint8>(_room);
  late final Uint8List _bytes = _buf.asTypedList(_room);
  late final ByteData _data = ByteData.sublistView(_bytes);
  final Pointer<Uint8> _st = malloc<Uint8>(256);
  late final ByteData _stat = ByteData.sublistView(_st.asTypedList(256));

  Pointer<Uint8> _c(String s) => s.toNativeUtf8(allocator: malloc).cast();

  /// Null when it couldn't be read this way.
  List<RawEntry>? list(String dir, bool details) {
    final path = _c(dir);
    final fd = _open(path, _cloexec, 0);
    malloc.free(path);
    if (fd < 0) return null;
    final out = <RawEntry>[];
    try {
      while (true) {
        final n = _syscall(_getdents, fd, _buf, _room);
        if (n < 0) return null;
        if (n == 0) return out;
        for (var at = 0; at < n;) {
          // ino 8, offset 8, length 2, type 1, then the name with a zero after it.
          final len = _data.getUint16(at + 16, Endian.host), type = _bytes[at + 18], from = at + 19;
          var to = from, plain = true;
          for (int b; (b = _bytes[to]) != 0; to++) {
            if (b > 0x7f) plain = false;
          }
          at += len;
          if (_bytes[from] == 0x2e && (to - from == 1 || to - from == 2 && _bytes[from + 1] == 0x2e)) continue; // . and ..
          final name = plain ? String.fromCharCodes(_bytes, from, to) : utf8.decode(Uint8List.sublistView(_bytes, from, to), allowMalformed: true);
          final link = type == 10;
          if (!details && type != 0 && !link) {
            out.add(RawEntry(name, isDir: type == 4));
            continue;
          }
          // A link that points nowhere is shown as it is itself.
          if (_statx(fd, _buf + from, 0, 0x243, _st) != 0 && _statx(fd, _buf + from, 0x100, 0x243, _st) != 0) continue; // gone since
          final isDir = _stat.getUint16(28, Endian.host) & 0xf000 == 0x4000;
          out.add(
            RawEntry(
              name,
              isDir: isDir,
              isLink: link || type == 0 && Link('$dir/$name').existsSync(),
              size: isDir ? 0 : _stat.getInt64(40, Endian.host),
              modified: _stat.getInt64(112, Endian.host) * 1000000 + _stat.getUint32(120, Endian.host) ~/ 1000,
            ),
          );
        }
      }
    } finally {
      _close(fd);
    }
  }

  late final _fsync = DynamicLibrary.process().lookupFunction<Int32 Function(Int32), int Function(int)>('fsync');
  late final _advise = DynamicLibrary.process().lookupFunction<Int32 Function(Int32, Int64, Int64, Int32), int Function(int, int, int, int)>('posix_fadvise64');

  /// Writes a file out and forgets it, so reading it again really comes from the drive.
  void settle(String path) {
    final c = _c(path), fd = _open(c, _cloexec, 0);
    malloc.free(c);
    if (fd < 0) return;
    try {
      _fsync(fd);
      _advise(fd, 0, 0, 4);
    } on ArgumentError {
      // Not in this system's library: it's compared all the same.
    } finally {
      _close(fd);
    }
  }

  final Pointer<Uint8> _empty = calloc<Uint8>();
  final Pointer<Int64> _times = malloc<Int64>(4);

  /// Copies inside the kernel, which shares the data instead where the drive can (btrfs, XFS).
  /// Null when it can't be done this way; false when [ctl] stopped it.
  bool? copy(String src, String dst, CopyControl ctl, int slot) {
    final from = _c(src), to = _c(dst);
    final a = _open(from, _cloexec, 0);
    // Write only, new, emptied.
    final b = a < 0 ? -1 : _open(to, _cloexec | 1 | 0x40 | 0x200, 0x1b6);
    malloc.free(from);
    malloc.free(to);
    try {
      if (a < 0 || b < 0 || _statx(a, _empty, 0x1000, 0x263, _st) != 0) return null;
      final size = _stat.getInt64(40, Endian.host), mode = _stat.getUint16(28, Endian.host);
      // The system's made-up files say they're empty and aren't.
      if (mode & 0xf000 != 0x8000 || size == 0) return null;
      _times[0] = _stat.getInt64(64, Endian.host);
      _times[1] = _stat.getUint32(72, Endian.host);
      _times[2] = _stat.getInt64(112, Endian.host);
      _times[3] = _stat.getUint32(120, Endian.host);
      var done = 0, range = _cfr != null;
      while (true) {
        if (!ctl.go()) return false;
        // Small enough steps to show progress and to stop soon.
        final want = ctl.step(slot, done, size);
        final n = range ? _cfr!(a, nullptr, b, nullptr, want, 0) : _sendfile(b, a, nullptr, want);
        if (n <= 0) {
          if (!range) return null;
          range = false; // not between these two drives
          continue;
        }
        done += n;
        ctl.add(slot, n);
        if (done >= size) break;
      }
      // Drives without permissions or exact dates just don't take them.
      _fchmod(b, mode & 0x1ff);
      _futimens(b, _times);
      return true;
    } finally {
      if (a >= 0) _close(a);
      if (b >= 0) _close(b);
    }
  }
}

// ------------------------------------------------------------------ Windows

final _windows = _Windows();

/// `FindFirstFileEx` gives size and date with each name, so no file has to be looked at again.
class _Windows {
  final _first = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<IntPtr Function(Pointer<Utf16>, Int32, Pointer<Uint8>, Int32, Pointer<Void>, Uint32), int Function(Pointer<Utf16>, int, Pointer<Uint8>, int, Pointer<Void>, int)>('FindFirstFileExW');
  final _next = DynamicLibrary.open('kernel32.dll').lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>), int Function(int, Pointer<Uint8>)>('FindNextFileW');
  final _close = DynamicLibrary.open('kernel32.dll').lookupFunction<Int32 Function(IntPtr), int Function(int)>('FindClose');
  final Pointer<Uint8> _buf = malloc<Uint8>(600);
  late final ByteData _d = ByteData.sublistView(_buf.asTypedList(600));
  late final Uint16List _name = (_buf + 44).cast<Uint16>().asTypedList(260);

  List<RawEntry>? list(String dir) {
    var full = dir.replaceAll('/', r'\');
    if (!full.endsWith(r'\')) full = '$full\\';
    // Past the old limit of 260 letters only this form works.
    if (full.length > 240 && !full.startsWith(r'\\')) full = r'\\?\' + full;
    final pattern = '$full*'.toNativeUtf16();
    final h = _first(pattern, 1, _buf, 0, nullptr, 2);
    malloc.free(pattern);
    if (h == -1) return null;
    final out = <RawEntry>[];
    do {
      var end = 0;
      while (end < 260 && _name[end] != 0) {
        end++;
      }
      final name = String.fromCharCodes(_name, 0, end), a = _d.getUint32(0, Endian.little);
      if (name == '.' || name == '..') continue;
      var isDir = a & 0x10 != 0, size = _d.getUint32(28, Endian.little) << 32 | _d.getUint32(32, Endian.little);
      // Since 1601, in tenths of a microsecond.
      var modified = (_d.getUint32(24, Endian.little) << 32 | _d.getUint32(20, Endian.little)) ~/ 10 - 11644473600000000;
      var link = false;
      if (a & 0x400 != 0) {
        // Links, but also files that OneDrive keeps online.
        link = FileSystemEntity.isLinkSync('$full$name');
        if (link) {
          final st = FileStat.statSync('$full$name');
          if (st.type != FileSystemEntityType.notFound) {
            isDir = st.type == FileSystemEntityType.directory;
            size = st.size;
            modified = st.modified.microsecondsSinceEpoch;
          }
        }
      }
      out.add(RawEntry(name, isDir: isDir, isLink: link, hidden: a & 2 != 0, size: isDir ? 0 : size, modified: modified));
    } while (_next(h, _buf) != 0);
    _close(h);
    return out;
  }
}

// ------------------------------------------------------------------ copying

/// Pause, stop and progress of a copy, in memory that all its isolates see.
class CopyControl {
  /// [0] stop, [1] pause, [2] bytes a second at most (0: no limit), then bytes done per slot.
  final Pointer<Int64> _p;
  final int slots;
  CopyControl(this.slots) : _p = calloc<Int64>(3 + slots);
  CopyControl.at(int address, this.slots) : _p = Pointer.fromAddress(address);
  int get address => _p.address;
  void free() => calloc.free(_p);

  bool get stopped => _p[0] != 0;
  void stop() => _p[0] = 1;
  set paused(bool on) => _p[1] = on ? 1 : 0;
  set limit(int bytes) => _p[2] = bytes;
  int get limit => _p[2];

  int get done {
    var n = 0;
    for (var i = 0; i < slots; i++) {
      n += _p[3 + i];
    }
    return n;
  }

  int of(int slot) => _p[3 + slot];
  void set(int slot, int bytes) => _p[3 + slot] = bytes;

  final _clock = Stopwatch()..start();
  int _sent = 0;

  /// Counts what didn't have to be copied, which takes no time.
  void skip(int slot, int bytes) => _p[3 + slot] += bytes;

  void add(int slot, int bytes) {
    _p[3 + slot] += bytes;
    final max = _p[2];
    if (max <= 0) return;
    // Everyone gets the same share.
    _sent += bytes;
    final due = _sent * 1000 * slots ~/ max, now = _clock.elapsedMilliseconds;
    if (due > now) sleep(Duration(milliseconds: due - now > 500 ? 500 : due - now));
    if (now > 4000) {
      _clock.reset();
      _sent = 0;
    }
  }

  /// Waits while paused. False once it's stopped.
  bool go() {
    while (_p[1] != 0 && _p[0] == 0) {
      sleep(const Duration(milliseconds: 40));
    }
    return _p[0] == 0;
  }

  int step(int slot, int done, int size) {
    final want = _p[2] > 0 ? 256 << 10 : 16 << 20;
    return size > done && size - done < want ? size - done : want;
  }
}

final int Function(Pointer<Uint8>, Pointer<Uint8>, int)? _clone = () {
  if (!Platform.isMacOS) return null;
  try {
    return DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Uint32), int Function(Pointer<Uint8>, Pointer<Uint8>, int)>('clonefile');
  } catch (_) {
    return null;
  }
}();

/// Copies one file with its date and permissions, through a `.ftpart` file beside it so there's
/// never half a file with the real name. False when it was stopped. Throws what went wrong.
///
/// With [again] it goes on with a copy that was cut off: a file that's there with the same size
/// and date is whole, as it only got its name once it was.
bool copyOne(String src, String dst, CopyControl ctl, int slot, {bool verify = false, bool again = false}) {
  if (again) {
    final a = FileStat.statSync(src), b = FileStat.statSync(dst);
    // Some drives keep dates in steps of two seconds.
    if (b.type == FileSystemEntityType.file && a.size == b.size && a.modified.difference(b.modified).inSeconds.abs() <= 2) {
      if (!ctl.go()) return false;
      ctl.skip(slot, a.size);
      return true;
    }
  }
  final tmp = '$dst.ftpart', before = ctl.of(slot);
  var whole = false;
  try {
    var r = _linux?.copy(src, tmp, ctl, slot);
    if (r == null) {
      ctl.set(slot, before);
      r = _copyPlain(src, tmp, ctl, slot);
    }
    if (!r) return false;
    if (verify) _linux?.settle(tmp);
    if (verify && !sameContent(src, tmp, ctl)) {
      if (ctl.stopped) return false;
      throw FileSystemException('The copy isn’t the same as the original', src);
    }
    File(tmp).renameSync(dst);
    return whole = true;
  } finally {
    if (!whole) {
      ctl.set(slot, before);
      try {
        File(tmp).deleteSync();
      } catch (_) {}
    }
  }
}

/// Files up to this size go through the system's own copy, which can't be stopped halfway.
const _wholeMax = 32 << 20;

bool _copyPlain(String src, String tmp, CopyControl ctl, int slot) {
  if (!ctl.go()) return false;
  final from = File(src), size = from.lengthSync();
  if (_clone case final f?) {
    // On the same drive a Mac shares the data: done at once, dates and permissions included.
    final a = src.toNativeUtf8(allocator: malloc).cast<Uint8>(), b = tmp.toNativeUtf8(allocator: malloc).cast<Uint8>();
    final ok = f(a, b, 0) == 0;
    malloc.free(a);
    malloc.free(b);
    if (ok) {
      ctl.add(slot, size);
      return true;
    }
  }
  if (size <= _wholeMax && ctl.limit == 0 && !Platform.isLinux && !Platform.isAndroid) {
    from.copySync(tmp);
    ctl.add(slot, size);
  } else {
    final a = from.openSync();
    try {
      final b = File(tmp).openSync(mode: FileMode.writeOnly);
      try {
        final buf = Uint8List(1 << 20);
        for (int n; (n = a.readIntoSync(buf)) > 0;) {
          if (!ctl.go()) return false;
          b.writeFromSync(buf, 0, n);
          ctl.add(slot, n);
        }
      } finally {
        b.closeSync();
      }
    } finally {
      a.closeSync();
    }
  }
  try {
    File(tmp).setLastModifiedSync(from.lastModifiedSync());
  } catch (_) {}
  try {
    copyMode(src, tmp);
  } catch (_) {}
  return true;
}

/// Whether two files hold the same.
bool sameContent(String a, String b, [CopyControl? ctl]) {
  final x = File(a).openSync();
  try {
    final y = File(b).openSync();
    try {
      if (x.lengthSync() != y.lengthSync()) return false;
      final p = Uint8List(1 << 20), q = Uint8List(1 << 20);
      while (true) {
        if (ctl != null && !ctl.go()) return false;
        final n = x.readIntoSync(p), m = y.readIntoSync(q);
        if (n != m) return false;
        if (n <= 0) return true;
        // Eight at a time.
        final whole = n >> 3, u = p.buffer.asUint64List(0, whole), v = q.buffer.asUint64List(0, whole);
        for (var i = 0; i < whole; i++) {
          if (u[i] != v[i]) return false;
        }
        for (var i = whole << 3; i < n; i++) {
          if (p[i] != q[i]) return false;
        }
      }
    } finally {
      y.closeSync();
    }
  } finally {
    x.closeSync();
  }
}

final int Function(Pointer<Utf8>, int)? _chmod = () {
  if (Platform.isWindows) return null;
  try {
    return DynamicLibrary.process().lookupFunction<Int32 Function(Pointer<Utf8>, Uint32), int Function(Pointer<Utf8>, int)>('chmod');
  } catch (_) {
    return null;
  }
}();

/// Gives the copy the original's permissions, so programs still run. Drives without
/// permissions (USB sticks, Android's storage) just don't take them.
void copyMode(String src, String dst) {
  final f = _chmod;
  if (f == null) return;
  final mode = FileStat.statSync(src).mode & 0x1ff;
  if (mode == 0 || FileStat.statSync(dst).mode & 0x1ff == mode) return;
  final c = dst.toNativeUtf8();
  f(c, mode);
  malloc.free(c);
}

// ------------------------------------------------------------------ names

/// A form of [name] whose plain order is the one people expect: "File 2" before "File 10".
/// Numbers become a sign below every letter, their length, their digits and how many zeros
/// stood in front.
String sortKeyOf(String name) {
  final s = name.toLowerCase();
  final out = StringBuffer();
  var i = 0, from = 0;
  while (i < s.length) {
    final c = s.codeUnitAt(i);
    if (c < 0x30 || c > 0x39) {
      i++;
      continue;
    }
    if (i > from) out.write(s.substring(from, i));
    final start = i;
    while (i < s.length && s.codeUnitAt(i) == 0x30) {
      i++;
    }
    final digits = i;
    while (i < s.length && s.codeUnitAt(i) >= 0x30 && s.codeUnitAt(i) <= 0x39) {
      i++;
    }
    // At the start of a name a number is compared with letters, so it keeps a digit's place.
    out
      ..writeCharCode(start == 0 ? 0x30 : 0)
      ..writeCharCode(i - digits + 1)
      ..write(s.substring(digits, i))
      ..writeCharCode(digits - start + 1);
    from = i;
  }
  if (from == 0) return s;
  if (from < s.length) out.write(s.substring(from));
  return out.toString();
}
