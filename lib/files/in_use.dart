import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// A program that has a file open.
class FileUser {
  final int pid;
  final String name;

  /// Whether it can be asked to close: not a part of the system.
  final bool canClose;
  const FileUser(this.pid, this.name, {this.canClose = true});
}

/// Whether [e] says that another program has the file.
bool isInUse(Object? e) {
  final code = switch (e) { FileSystemException(:final osError?) => osError.errorCode, _ => 0 };
  return Platform.isWindows ? code == 32 || code == 33 : code == 16 || code == 26; // busy, or a program that's running
}

/// The programs that have [path] open, or something inside it when it's a folder or a drive.
/// Other people's programs aren't visible, and then the list is empty.
Future<List<FileUser>> usersOf(String path) async {
  try {
    final mine = pid;
    if (Platform.isLinux) return await Isolate.run(() => _linux(path, mine));
    if (Platform.isWindows) return await Isolate.run(() => _windows(path, mine));
    if (Platform.isMacOS) return await _mac(path, mine);
  } catch (_) {}
  return const [];
}

/// Asks a program to close, as its own close button would, so it can still save. Whether it has
/// gone away since.
Future<bool> askToClose(FileUser u) async {
  if (Platform.isWindows) {
    final id = u.pid;
    return Isolate.run(() => _closeOnWindows(id));
  }
  if (!Process.killPid(u.pid)) return false;
  for (var i = 0; i < 25; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final there = Platform.isLinux ? Directory('/proc/${u.pid}').existsSync() : (await Process.run('ps', ['-p', '${u.pid}'])).exitCode == 0;
    if (!there) return true;
  }
  return false;
}

// ------------------------------------------------------------------ Linux

List<FileUser> _linux(String path, int mine) {
  final real = FileSystemEntity.isDirectorySync(path) ? Directory(path).resolveSymbolicLinksSync() : File(path).resolveSymbolicLinksSync();
  bool hit(String x) => x == real || p.isWithin(real, x);
  final out = <FileUser>[];
  for (final d in Directory('/proc').listSync(followLinks: false)) {
    final id = int.tryParse(p.basename(d.path));
    if (id == null || id == mine) continue;
    try {
      final links = [Link('${d.path}/cwd'), Link('${d.path}/exe'), ...Directory('${d.path}/fd').listSync(followLinks: false).whereType<Link>()];
      var found = false;
      for (final l in links) {
        try {
          if (hit(l.targetSync())) {
            found = true;
            break;
          }
        } on FileSystemException {
          continue;
        }
      }
      if (found) out.add(FileUser(id, File('${d.path}/comm').readAsStringSync().trim()));
    } on FileSystemException {
      continue; // someone else's, or just ended
    }
  }
  return out;
}

// ------------------------------------------------------------------ macOS

Future<List<FileUser>> _mac(String path, int mine) async {
  // For the top of a drive, lsof lists everything open on it. Other folders are gone through.
  final dir = await FileSystemEntity.isDirectory(path), top = p.dirname(path) == '/Volumes';
  final pr = await Process.start('/usr/sbin/lsof', ['-F', 'pc', if (dir && !top) '+D' else '--', path]);
  pr.stderr.drain<void>().ignore();
  final text = pr.stdout.transform(const SystemEncoding().decoder).join();
  await pr.exitCode.timeout(const Duration(seconds: 15), onTimeout: () {
    pr.kill();
    return -1;
  });
  return lsofUsers(await text, mine);
}

/// Reads `lsof -F pc`.
List<FileUser> lsofUsers(String out, int mine) {
  final l = <FileUser>[];
  int? id;
  for (final x in out.split('\n')) {
    if (x.startsWith('p')) id = int.tryParse(x.substring(1));
    if (x.startsWith('c') && id != null && id != mine) l.add(FileUser(id, x.substring(1)));
  }
  return l;
}

// ------------------------------------------------------------------ Windows: its Restart Manager

final class _Unique extends Struct {
  @Uint32()
  external int pid;
  @Uint32()
  external int startLow;
  @Uint32()
  external int startHigh;
}

final class _Info extends Struct {
  external _Unique process;
  @Array(256)
  external Array<Uint16> name;
  @Array(64)
  external Array<Uint16> service;
  @Uint32()
  external int type; // 3 a service, 4 Explorer, 1000 can't be closed
  @Uint32()
  external int status;
  @Uint32()
  external int session;
  @Int32()
  external int restartable;
}

typedef _Register = int Function(int, int, Pointer<Pointer<Utf16>>, int, Pointer<_Unique>, int, Pointer<Pointer<Utf16>>);

/// Runs [use] with a session of the Restart Manager.
T _session<T>(T none, T Function(DynamicLibrary lib, int session, _Register register) use) {
  final lib = DynamicLibrary.open('rstrtmgr.dll');
  final start = lib.lookupFunction<Uint32 Function(Pointer<Uint32>, Uint32, Pointer<Utf16>), int Function(Pointer<Uint32>, int, Pointer<Utf16>)>('RmStartSession');
  final end = lib.lookupFunction<Uint32 Function(Uint32), int Function(int)>('RmEndSession');
  final register = lib.lookupFunction<Uint32 Function(Uint32, Uint32, Pointer<Pointer<Utf16>>, Uint32, Pointer<_Unique>, Uint32, Pointer<Pointer<Utf16>>), _Register>('RmRegisterResources');
  return using((a) {
    final h = a<Uint32>(), key = a<Uint16>(33).cast<Utf16>();
    if (start(h, 0, key) != 0) return none;
    try {
      return use(lib, h.value, register);
    } finally {
      end(h.value);
    }
  });
}

List<_Found> _list(DynamicLibrary lib, int session) {
  final get = lib.lookupFunction<Uint32 Function(Uint32, Pointer<Uint32>, Pointer<Uint32>, Pointer<_Info>, Pointer<Uint32>), int Function(int, Pointer<Uint32>, Pointer<Uint32>, Pointer<_Info>, Pointer<Uint32>)>('RmGetList');
  return using((a) {
    final need = a<Uint32>(), have = a<Uint32>(), why = a<Uint32>(), room = 64, buf = a<_Info>(room);
    have.value = room;
    if (get(session, need, have, buf, why) != 0) return const [];
    return [
      for (var i = 0; i < have.value; i++)
        (
          user: FileUser(buf[i].process.pid, [for (var k = 0; k < 256 && buf[i].name[k] != 0; k++) buf[i].name[k]].fold('', (s, u) => s + String.fromCharCode(u)), canClose: !const {3, 4, 1000}.contains(buf[i].type)),
          low: buf[i].process.startLow,
          high: buf[i].process.startHigh,
        ),
    ];
  });
}

typedef _Found = ({FileUser user, int low, int high});

List<FileUser> _windows(String path, int mine) {
  // It only knows files, so a folder stands for those in it: the first of them, for a moment.
  final files = <String>[];
  if (FileSystemEntity.isDirectorySync(path)) {
    final clock = Stopwatch()..start(), todo = [Directory(path)];
    while (todo.isNotEmpty && files.length < 2000 && clock.elapsedMilliseconds < 2000) {
      try {
        for (final e in todo.removeLast().listSync(followLinks: false)) {
          if (e is File) files.add(e.path);
          if (e is Directory) todo.add(e);
        }
      } on FileSystemException {
        continue;
      }
    }
  } else {
    files.add(path);
  }
  if (files.isEmpty) return const [];
  return _session(const [], (lib, session, register) => using((a) {
    final l = a<Pointer<Utf16>>(files.length);
    for (final (i, f) in files.indexed) {
      l[i] = f.toNativeUtf16(allocator: a);
    }
    if (register(session, files.length, l, 0, nullptr, 0, nullptr) != 0) return const [];
    return [for (final x in _list(lib, session)) if (x.user.pid != mine) x.user];
  }));
}

/// When a program started (in Windows' own units), which with its number tells it apart.
(int, int)? _started(int id) {
  final k = DynamicLibrary.open('kernel32.dll');
  final open = k.lookupFunction<Pointer<Void> Function(Uint32, Int32, Uint32), Pointer<Void> Function(int, int, int)>('OpenProcess');
  final times = k.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>), int Function(Pointer<Void>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>)>('GetProcessTimes');
  final close = k.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('CloseHandle');
  final h = open(0x1000, 0, id); // only to ask about it
  if (h == nullptr) return null;
  try {
    return using((a) {
      final t = a<Uint32>(8);
      return times(h, t, t + 2, t + 4, t + 6) == 0 ? null : (t[0], t[1]);
    });
  } finally {
    close(h);
  }
}

bool _closeOnWindows(int id) {
  final at = _started(id);
  if (at == null) return true; // gone already
  return _session(false, (lib, session, register) => using((a) {
    final u = a<_Unique>();
    u.ref
      ..pid = id
      ..startLow = at.$1
      ..startHigh = at.$2;
    if (register(session, 0, nullptr, 1, u, 0, nullptr) != 0) return false;
    _list(lib, session); // it has to be asked for before it can be closed
    final shut = lib.lookupFunction<Uint32 Function(Uint32, Uint32, Pointer<Void>), int Function(int, int, Pointer<Void>)>('RmShutdown');
    return shut(session, 0, nullptr) == 0;
  }));
}
