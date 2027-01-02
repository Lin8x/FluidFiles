import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive_io.dart' as dz;
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'stop.dart';

/// What went wrong with an archive, in words for the person using it.
class ArchiveError implements Exception {
  final String message;

  /// The archive needs a password (or the one given is wrong).
  final bool needsPassword;
  const ArchiveError(this.message, {this.needsPassword = false});
  @override
  String toString() => message;
}

/// One thing inside an archive. [path] is cleaned: relative, with forward slashes, never "..".
class ArcEntry {
  final String path;
  final bool isDir;
  final int size;
  final DateTime? modified;
  final bool encrypted;
  const ArcEntry(this.path, {this.isDir = false, this.size = 0, this.modified, this.encrypted = false});
  String get name => p.posix.basename(path);
}

/// What an archive holds, as folders you can open one by one.
class ArcListing {
  final List<ArcEntry> entries;
  ArcListing(this.entries);

  late final Map<String, Map<String, ArcEntry>> _dirs = _index();

  Map<String, Map<String, ArcEntry>> _index() {
    final out = <String, Map<String, ArcEntry>>{'': {}};
    void put(ArcEntry e) {
      final up = _parent(e.path);
      // Folders that are only implied by the files in them ("a/b/c.txt") get an entry too.
      if (up.isNotEmpty && !out.containsKey(up)) put(ArcEntry(up, isDir: true));
      final here = out[up]!;
      if (e.isDir) out.putIfAbsent(e.path, () => {});
      if (here[e.name]?.isDir == true && !(e.isDir && e.modified != null)) return;
      here[e.name] = e;
    }

    entries.forEach(put);
    return out;
  }

  static String _parent(String x) {
    final d = p.posix.dirname(x);
    return d == '.' ? '' : d;
  }

  /// What's directly inside the folder [inner] ('' for the top).
  List<ArcEntry> children(String inner) => _dirs[inner]?.values.toList() ?? const [];
  bool hasDir(String inner) => _dirs.containsKey(inner);
  bool get encrypted => entries.any((e) => e.encrypted);

  int bytesOf(Set<String>? only) => entries.where((e) => only == null || only.any((x) => e.path == x || e.path.startsWith('$x/'))).fold(0, (a, e) => a + e.size);
}

/// An archive format, for Settings › File types and for telling archives apart.
class ArcFormat {
  final String label;
  final List<String> exts;

  /// Read by code inside the app, so it works on every system.
  final bool builtIn;
  final bool create;
  const ArcFormat(this.label, this.exts, {this.builtIn = false, this.create = false});
}

const arcFormats = [
  ArcFormat('ZIP, ZIPX, JAR, WAR, APK, CBZ', ['zip', 'zipx', 'jar', 'war', 'apk', 'cbz', 'apkx', 'xapk', 'ipa'], builtIn: true, create: true),
  ArcFormat('TAR, TAR.GZ, TAR.BZ2, TAR.XZ, TAR.ZST', ['tar', 'tgz', 'tbz2', 'tbz', 'txz', 'tzst', 'tar.gz', 'tar.bz2', 'tar.xz', 'tar.zst'], builtIn: true, create: true),
  ArcFormat('GZ, BZ2, XZ, ZST', ['gz', 'bz2', 'xz', 'zst'], builtIn: true),
  ArcFormat('7z', ['7z', 'cb7']),
  ArcFormat('RAR, RAR5', ['rar', 'cbr']),
  ArcFormat('ISO', ['iso']),
  ArcFormat('CAB', ['cab']),
  ArcFormat('LZ, LZMA, LZ4, Z', ['lz', 'lzma', 'lz4', 'z', 'tlz', 'tar.lz', 'tar.lz4', 'tar.lzma', 'tar.z']),
  ArcFormat('LZH, LHA, CPIO, AR, XAR, PKG', ['lzh', 'lha', 'cpio', 'ar', 'xar', 'pkg']),
  ArcFormat('DEB, RPM', ['deb', 'rpm']),
  ArcFormat('ARJ, CHM', ['arj', 'chm']),
  ArcFormat('DMG, IMG, VHD, VHDX, VMDK, VDI, QCOW2', ['dmg', 'img', 'vhd', 'vhdx', 'vmdk', 'vdi', 'qcow2']),
  ArcFormat('WIM, SquashFS, SNAP', ['wim', 'esd', 'squashfs', 'sfs', 'snap']),
  ArcFormat('Split archives (.001)', ['001']),
];

/// Formats only the 7-Zip program can read.
const _cliOnly = {'arj', 'chm', 'dmg', 'img', 'vhd', 'vhdx', 'vmdk', 'vdi', 'qcow2', 'wim', 'esd', 'squashfs', 'sfs', 'snap', '001'};
const _bare = {'gz', 'bz2', 'xz', 'zst', 'lz', 'lzma', 'lz4', 'z'};
final Set<String> _exts = {for (final f in arcFormats) ...f.exts};

/// The archive extension of [name], the double one when it has one ("tar.gz"), or null.
String? arcExt(String name) {
  final l = name.toLowerCase();
  final m = RegExp(r'.\.(tar\.[a-z0-9]+)$').firstMatch(l);
  if (m != null && _exts.contains(m.group(1))) return m.group(1);
  final i = l.lastIndexOf('.');
  if (i <= 0) return null;
  final e = l.substring(i + 1);
  return _exts.contains(e) ? e : null;
}

bool isArchiveName(String name) => arcExt(name) != null;

/// "Photos.tar.gz" → "Photos": the folder Extract all makes.
String arcBaseName(String name) {
  final e = arcExt(name);
  var b = e == null ? name : name.substring(0, name.length - e.length - 1);
  b = b.replaceFirst(RegExp(r'\.part0*1$', caseSensitive: false), '');
  if (e == '001') b = arcBaseName(b);
  return b.isEmpty ? name : b;
}

/// Which readers are on this device.
class ArcTools {
  final bool libarchive;
  final String? sevenZip;
  const ArcTools({required this.libarchive, this.sevenZip});

  static Future<ArcTools>? _found;
  static Future<ArcTools> find() => _found ??= () async {
    return ArcTools(libarchive: _LibArchive.open() != null, sevenZip: await _find7z());
  }();

  bool canOpen(ArcFormat f) => f.builtIn || sevenZip != null || (libarchive && !f.exts.every(_cliOnly.contains));
}

Future<String?> _find7z() async {
  if (Platform.isAndroid || Platform.isIOS) return null;
  for (final n in ['7zz', '7z', '7za']) {
    try {
      final r = await Process.run(Platform.isWindows ? 'where' : 'which', [n]);
      final out = (r.stdout as String).trim().split('\n').first.trim();
      if (r.exitCode == 0 && out.isNotEmpty) return out;
    } catch (_) {}
  }
  if (Platform.isWindows) {
    for (final v in ['ProgramFiles', 'ProgramFiles(x86)']) {
      final x = p.join(Platform.environment[v] ?? r'C:\Program Files', '7-Zip', '7z.exe');
      if (File(x).existsSync()) return x;
    }
  }
  return null;
}

/// Makes an entry's path safe: relative, no "..", no drive letters. Null when nothing is left.
String? cleanEntryPath(String raw) {
  final parts = <String>[];
  for (var s in raw.replaceAll('\\', '/').split('/')) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..' || s.contains('\x00')) return null;
    if (parts.isEmpty && RegExp(r'^[A-Za-z]:$').hasMatch(s)) continue;
    if (Platform.isWindows) s = s.replaceAll(RegExp(r'[<>:"|?*\x01-\x1f]'), '_').replaceFirst(RegExp(r'[. ]+$'), '_');
    parts.add(s);
  }
  return parts.isEmpty ? null : parts.join('/');
}

// ------------------------------------------------------------------ public calls

/// A private folder for unpacked tars and files opened from inside archives, removed on exit.
class ArcTemp {
  static Directory? _dir;
  static Directory get dir => _dir ??= Directory.systemTemp.createTempSync('fluidfiles-');
  static void clear() {
    try {
      _dir?.deleteSync(recursive: true);
    } catch (_) {}
    _dir = null;
  }
}

/// Lists what's inside [path], on a background isolate. Throws [ArchiveError].
Future<ArcListing> listArchive(String path, {String? password}) async {
  final tools = await ArcTools.find();
  final tmp = ArcTemp.dir.path;
  return ArcListing(await Isolate.run(() => _tryAll(path, tools, (e) => e.list(path, tmp, password))));
}

typedef ArcProgress = void Function(int bytes, String name);

/// Unpacks into the empty folder [dest]. With [only], just those entries and what's inside
/// them, placed directly in [dest]. Runs on the calling isolate; `FileOps` gives it its own.
/// Returns how many links were left out because they pointed outside.
Future<int> extractArchive(String path, String dest, {Set<String>? only, String? password, required String tmp, required ArcTools tools, ArcProgress? progress, void Function(int pid)? onPid}) => _tryAll(path, tools, (e) async {
  // A reader that gave up half way must not leave anything for the next one.
  for (final x in Directory(dest).listSync(followLinks: false)) {
    x.deleteSync(recursive: true);
  }
  return e.extract(path, dest, _Pick(only), tmp, password, progress ?? (_, _) {}, onPid);
});

/// Which entries to take, and where they land.
class _Pick {
  final Set<String>? only;
  const _Pick(this.only);

  /// The path below the destination for [entry], or null to skip it.
  String? place(String entry) {
    final o = only;
    if (o == null) return entry;
    for (final x in o) {
      if (entry == x) return p.posix.basename(x);
      if (entry.startsWith('$x/')) return p.posix.join(p.posix.basename(x), entry.substring(x.length + 1));
    }
    return null;
  }
}

Future<T> _tryAll<T>(String path, ArcTools tools, Future<T> Function(_Reader e) f) async {
  final file = File(path);
  if (!file.existsSync()) throw const ArchiveError('This archive isn’t there any more.');
  final ext = arcExt(p.basename(path)) ?? '', size = file.lengthSync();
  final builtIn = arcFormats.any((x) => x.builtIn && x.exts.contains(ext));
  final la = _LibArchive.open();
  // bz2 and xz are slow in Dart, so big ones go to libarchive when it's here.
  final slow = la != null && size > 32 << 20 && (ext.endsWith('bz2') || ext.endsWith('xz') || ext == 'tbz');
  final readers = <_Reader>[
    if (builtIn && !slow) _DartReader(),
    if (la != null && !_cliOnly.contains(ext)) la,
    if (tools.sevenZip != null) _SevenZip(tools.sevenZip!),
    if (builtIn && slow) _DartReader(),
  ];
  if (readers.isEmpty) {
    throw ArchiveError('.$ext files can’t be opened on this device. ${Platform.isAndroid ? 'FluidFiles on a computer can open them.' : 'Install 7-Zip and they open here.'}');
  }
  ArchiveError? password;
  Object? last;
  for (final r in readers) {
    try {
      return await f(r);
    } on ArchiveError catch (e) {
      if (e.needsPassword) password ??= e;
      last = e;
    } catch (e) {
      last = e;
      // No other reader can help with these.
      if (e is FileSystemException) {
        final code = e.osError?.errorCode;
        if (code == 13 || code == 1) throw const ArchiveError('You don’t have permission to do that here.');
        if (code == 28 || (Platform.isWindows && code == 112)) throw const ArchiveError('There isn’t enough room on the drive.');
      }
    }
  }
  if (password != null) throw password;
  if (last is ArchiveError) throw last;
  throw ArchiveError('This archive can’t be opened. It may be damaged, or not really a .$ext file.');
}

abstract class _Reader {
  Future<List<ArcEntry>> list(String path, String tmp, String? password);
  Future<int> extract(String path, String dest, _Pick pick, String tmp, String? password, ArcProgress progress, void Function(int pid)? onPid);
}

/// Links are made after every file, so nothing can be written through one, and only when
/// they stay inside [dest].
class _Links {
  final String dest;
  final _links = <(String at, String target)>[];
  int skipped = 0;
  _Links(this.dest);

  void add(String at, String target) => _links.add((at, target));

  void make() {
    for (final (at, target) in _links) {
      if (Platform.isWindows || p.isAbsolute(target) || !p.isWithin(dest, p.normalize(p.join(p.dirname(at), target)))) {
        skipped++;
        continue;
      }
      try {
        Directory(p.dirname(at)).createSync(recursive: true);
        Link(at).createSync(target);
      } catch (_) {
        skipped++;
      }
    }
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

/// Keeps "can be run" and the date from the archive, and nothing else of its permissions.
void _finishFile(String at, int mode, DateTime? when) {
  if (mode & 0x49 != 0 && _chmod != null) {
    final c = at.toNativeUtf8();
    _chmod!(c, 0x1ed); // 755
    malloc.free(c);
  }
  if (when != null) {
    try {
      File(at).setLastModifiedSync(when);
    } catch (_) {}
  }
}

/// Lets pause and cancel through between files.
Future<void> _breathe() {
  Stop.check();
  return Future<void>.delayed(Duration.zero);
}

ArchiveError _wantsPassword(String? given) => ArchiveError(given == null ? 'This archive needs a password.' : 'That password isn’t right.', needsPassword: true);

// ------------------------------------------------------------------ package:archive (every system)

class _DartReader implements _Reader {
  static bool _isTar(String ext) => ext == 'tar' || ext.startsWith('tar.') || const {'tgz', 'tbz', 'tbz2', 'txz', 'tzst'}.contains(ext);

  Future<(dz.Archive, dz.InputFileStream)> _open(String path, String tmp, String? password) async {
    final name = p.basename(path), ext = arcExt(name) ?? 'zip';
    if (!_isTar(ext) && !_bare.contains(ext)) {
      final f = File(path).openSync();
      final head = f.readSync(2);
      f.closeSync();
      if (head.length < 2 || head[0] != 0x50 || head[1] != 0x4b) throw const FormatException('not a zip');
      final s = stopIn(path);
      return (_orClose(s, () => dz.ZipDecoder().decodeStream(s, password: password)), s);
    }
    final from = ext == 'tar' ? path : await _inflate(path, ext, tmp);
    final s = stopIn(from);
    if (_isTar(ext)) {
      // verify: a file that isn't a tar is refused rather than read as junk.
      return (_orClose(s, () => dz.TarDecoder().decodeStream(s, verify: true)), s);
    }
    final f = dz.ArchiveFile.stream(name.substring(0, name.length - ext.length - 1), s)
      ..size = File(from).lengthSync()
      ..lastModTime = File(path).lastModifiedSync().millisecondsSinceEpoch ~/ 1000;
    return (dz.Archive()..add(f), s);
  }

  /// What [read] gives. [s] is closed when that fails, so the file isn't kept open.
  static T _orClose<T>(dz.InputFileStream s, T Function() read) {
    try {
      return read();
    } catch (_) {
      s.closeSync();
      rethrow;
    }
  }

  /// Unpacks the compression around a tar into a temporary file, once per archive.
  Future<String> _inflate(String path, String ext, String tmp) async {
    final st = File(path).statSync();
    var h = 0;
    for (final c in '$path|${st.size}|${st.modified.microsecondsSinceEpoch}'.codeUnits) {
      h = (h * 31 + c) & 0xffffffffffff;
    }
    final out = File(p.join(tmp, '${h.toRadixString(16)}.unpacked'));
    if (out.existsSync()) return out.path;
    final part = File('${out.path}.${DateTime.now().microsecondsSinceEpoch}');
    try {
      if (ext.endsWith('gz')) {
        await File(path).openRead().map((b) {
          Stop.check();
          return b;
        }).transform(gzip.decoder).pipe(part.openWrite());
      } else {
        final i = stopIn(path), o = stopOut(part.path);
        try {
          final ok = ext.endsWith('xz')
              ? dz.XZDecoder().decodeStream(i, o)
              : ext.endsWith('zst')
              ? dz.ZstdDecoder().decodeStream(i, o)
              : dz.BZip2Decoder().decodeStream(i, o);
          if (!ok) throw const FormatException('damaged');
        } finally {
          await o.close();
          await i.close();
        }
      }
      return part.renameSync(out.path).path;
    } catch (_) {
      if (part.existsSync()) part.deleteSync();
      rethrow;
    }
  }

  @override
  Future<List<ArcEntry>> list(String path, String tmp, String? password) async {
    final (a, s) = await _open(path, tmp, password);
    try {
      return [
        for (final f in a)
          if (cleanEntryPath(f.name) case final n?)
            ArcEntry(n, isDir: f.isDirectory, size: f.isDirectory ? 0 : f.size, modified: f.lastModTime > 0 ? f.lastModDateTime : null, encrypted: _locked(f)),
      ];
    } finally {
      await s.close();
    }
  }

  static bool _locked(dz.ArchiveFile f) {
    final raw = f.rawContent;
    return raw is dz.ZipFile && raw.flags & 1 != 0;
  }

  @override
  Future<int> extract(String path, String dest, _Pick pick, String tmp, String? password, ArcProgress progress, void Function(int pid)? onPid) async {
    final (a, s) = await _open(path, tmp, password);
    final links = _Links(dest);
    final hard = <(String, String)>[];
    var done = 0;
    try {
      for (final f in a) {
        final n = cleanEntryPath(f.name);
        final at = n == null ? null : pick.place(n);
        if (at == null) continue;
        final to = p.joinAll([dest, ...at.split('/')]);
        if (f.isDirectory) {
          Directory(to).createSync(recursive: true);
          continue;
        }
        if (f.isSymbolicLink) {
          if (f.isHardLink) {
            final src = pick.place(cleanEntryPath(p.posix.join(p.posix.dirname(n!), f.symbolicLink!)) ?? '');
            if (src != null) hard.add((p.joinAll([dest, ...src.split('/')]), to));
          } else {
            links.add(to, f.symbolicLink!);
          }
          continue;
        }
        if (_locked(f) && password == null) throw _wantsPassword(null);
        Directory(p.dirname(to)).createSync(recursive: true);
        final o = stopOut(to);
        try {
          f.writeContent(o);
        } on dz.ArchivePasswordException {
          throw _wantsPassword(password);
        } on dz.ArchiveMacException {
          throw _wantsPassword(password);
        } finally {
          await o.close();
        }
        _finishFile(to, f.mode, f.lastModTime > 0 ? f.lastModDateTime : null);
        done += f.size;
        progress(done, p.basename(to));
        await _breathe();
      }
    } finally {
      await s.close();
    }
    _copyHard(hard);
    links.make();
    return links.skipped;
  }
}

void _copyHard(List<(String, String)> hard) {
  for (final (src, to) in hard) {
    if (File(src).existsSync()) {
      Directory(p.dirname(to)).createSync(recursive: true);
      File(src).copySync(to);
    }
  }
}

// ------------------------------------------------------------------ libarchive

typedef _P = Pointer<Void>;

/// libarchive through FFI: `libarchive.so.13` on Linux, part of macOS, and `archiveint.dll`
/// on Windows 10 and 11. Reads 7z, RAR, ISO, CAB and many more.
class _LibArchive implements _Reader {
  final DynamicLibrary lib;
  _LibArchive._(this.lib);

  static bool _tried = false;
  static _LibArchive? _it;
  static _LibArchive? open() {
    if (_tried) return _it;
    _tried = true;
    final names = Platform.isLinux
        ? ['libarchive.so.13', 'libarchive.so']
        : Platform.isMacOS
        ? ['/usr/lib/libarchive.2.dylib', '/opt/homebrew/opt/libarchive/lib/libarchive.dylib']
        : Platform.isWindows
        ? ['archiveint.dll', 'archive.dll']
        : const <String>[];
    for (final n in names) {
      try {
        final l = DynamicLibrary.open(n);
        l.lookup('archive_read_new');
        _utf8Names();
        return _it = _LibArchive._(l);
      } catch (_) {}
    }
    return null;
  }

  /// libarchive drops names it can't write in the process's character set, and apps can start
  /// in the plain "C" locale (always on macOS). Only the character set is changed.
  static void _utf8Names() {
    if (Platform.isWindows) return;
    final set = DynamicLibrary.process().lookupFunction<Pointer<Utf8> Function(Int32, Pointer<Utf8>), Pointer<Utf8> Function(int, Pointer<Utf8>)>('setlocale');
    final ctype = Platform.isMacOS ? 2 : 0;
    final now = set(ctype, nullptr);
    if (now != nullptr && RegExp('utf-?8', caseSensitive: false).hasMatch(now.toDartString())) return;
    for (final l in ['C.UTF-8', 'en_US.UTF-8', 'UTF-8']) {
      final c = l.toNativeUtf8();
      final ok = set(ctype, c) != nullptr;
      malloc.free(c);
      if (ok) return;
    }
  }

  late final _new = lib.lookupFunction<_P Function(), _P Function()>('archive_read_new');
  late final _filters = _int('archive_read_support_filter_all');
  late final _formats = _int('archive_read_support_format_all');
  late final _raw = _int('archive_read_support_format_raw');
  late final _free = _int('archive_read_free');
  late final _pass = lib.lookupFunction<Int32 Function(_P, Pointer<Utf8>), int Function(_P, Pointer<Utf8>)>('archive_read_add_passphrase');
  late final _openName = lib.lookupFunction<Int32 Function(_P, Pointer<Utf8>, Size), int Function(_P, Pointer<Utf8>, int)>('archive_read_open_filename');
  late final _openNameW = lib.lookupFunction<Int32 Function(_P, Pointer<Utf16>, Size), int Function(_P, Pointer<Utf16>, int)>('archive_read_open_filename_w');
  late final _next = lib.lookupFunction<Int32 Function(_P, Pointer<_P>), int Function(_P, Pointer<_P>)>('archive_read_next_header');
  late final _data = lib.lookupFunction<IntPtr Function(_P, Pointer<Uint8>, Size), int Function(_P, Pointer<Uint8>, int)>('archive_read_data');
  late final _error = lib.lookupFunction<Pointer<Utf8> Function(_P), Pointer<Utf8> Function(_P)>('archive_error_string');
  late final _size = _long('archive_entry_size');
  late final _mtime = _long('archive_entry_mtime');
  late final _mode = lib.lookupFunction<Uint16 Function(_P), int Function(_P)>('archive_entry_mode');
  late final _encrypted = _int('archive_entry_is_encrypted');
  late final _path = _text('archive_entry_pathname'), _symlink = _text('archive_entry_symlink'), _hardlink = _text('archive_entry_hardlink');

  int Function(_P) _int(String n) => lib.lookupFunction<Int32 Function(_P), int Function(_P)>(n);
  int Function(_P) _long(String n) => lib.lookupFunction<Int64 Function(_P), int Function(_P)>(n);

  /// The UTF-8 name when libarchive has one, else the wide-character one (7z and RAR store
  /// those, and turning them into UTF-8 needs a UTF-8 locale), else the raw bytes.
  String? Function(_P) _text(String n) {
    final u = lib.lookupFunction<Pointer<Utf8> Function(_P), Pointer<Utf8> Function(_P)>('${n}_utf8');
    final w = lib.lookupFunction<Pointer<WChar> Function(_P), Pointer<WChar> Function(_P)>('${n}_w');
    final b = lib.lookupFunction<Pointer<Utf8> Function(_P), Pointer<Utf8> Function(_P)>(n);
    return (e) {
      final x = u(e);
      if (x != nullptr) return _decode(x);
      final y = w(e);
      if (y != nullptr) {
        final c = <int>[];
        for (var i = 0; (y + i).value != 0; i++) {
          c.add((y + i).value);
        }
        return String.fromCharCodes(c);
      }
      final z = b(e);
      return z == nullptr ? null : _decode(z);
    };
  }

  static String _decode(Pointer<Utf8> s) => utf8.decode(s.cast<Uint8>().asTypedList(s.length), allowMalformed: true);

  static const _eof = 1, _warn = -20;

  Future<void> _walk(String path, String? password, FutureOr<void> Function(_P a, _P e) f) async {
    final a = _new();
    final entry = calloc<_P>();
    try {
      _filters(a);
      _formats(a);
      // Bare compressed files ("notes.txt.lz4") are one entry with no name.
      if (_bare.contains(arcExt(p.basename(path)))) _raw(a);
      if (password != null) {
        final c = password.toNativeUtf8();
        _pass(a, c);
        malloc.free(c);
      }
      final int r;
      if (Platform.isWindows) {
        final c = path.toNativeUtf16();
        r = _openNameW(a, c, 1 << 16);
        malloc.free(c);
      } else {
        final c = path.toNativeUtf8();
        r = _openName(a, c, 1 << 16);
        malloc.free(c);
      }
      if (r < _warn) _fail(a, password);
      while (true) {
        final n = _next(a, entry);
        if (n == _eof) break;
        if (n < _warn) _fail(a, password);
        await f(a, entry.value);
      }
    } finally {
      _free(a);
      calloc.free(entry);
    }
  }

  Never _fail(_P a, String? password) {
    final e = _error(a);
    final msg = e == nullptr ? 'libarchive error' : _decode(e);
    if (RegExp('passphrase|password|encrypt', caseSensitive: false).hasMatch(msg)) throw _wantsPassword(password);
    throw FormatException(msg);
  }

  String? _nameOf(_P e, String path) {
    final b = p.basename(path), x = arcExt(b);
    if (_bare.contains(x)) return b.substring(0, b.length - x!.length - 1);
    return _path(e);
  }

  @override
  Future<List<ArcEntry>> list(String path, String tmp, String? password) async {
    final out = <ArcEntry>[];
    await _walk(path, password, (a, e) {
      final n = cleanEntryPath(_nameOf(e, path) ?? '');
      if (n == null) return;
      final dir = _mode(e) & 0xF000 == 0x4000, t = _mtime(e);
      out.add(ArcEntry(n, isDir: dir, size: dir ? 0 : _size(e), modified: t > 0 ? DateTime.fromMillisecondsSinceEpoch(t * 1000) : null, encrypted: _encrypted(e) != 0));
    });
    return out;
  }

  @override
  Future<int> extract(String path, String dest, _Pick pick, String tmp, String? password, ArcProgress progress, void Function(int pid)? onPid) async {
    const chunk = 1 << 18;
    final links = _Links(dest);
    final hard = <(String, String)>[];
    final buf = malloc<Uint8>(chunk);
    final view = buf.asTypedList(chunk);
    var done = 0, tick = DateTime.now();
    try {
      await _walk(path, password, (a, e) async {
        final n = cleanEntryPath(_nameOf(e, path) ?? '');
        final at = n == null ? null : pick.place(n);
        if (at == null) return;
        final to = p.joinAll([dest, ...at.split('/')]);
        final other = _hardlink(e);
        if (other != null) {
          final src = pick.place(cleanEntryPath(other) ?? '');
          if (src != null) hard.add((p.joinAll([dest, ...src.split('/')]), to));
          return;
        }
        final mode = _mode(e), type = mode & 0xF000, t = _mtime(e);
        if (type == 0x4000) {
          Directory(to).createSync(recursive: true);
          return;
        }
        if (type == 0xA000) {
          final link = _symlink(e);
          if (link != null) links.add(to, link);
          return;
        }
        if (type != 0x8000 && type != 0) return; // devices and pipes
        Directory(p.dirname(to)).createSync(recursive: true);
        final f = File(to).openSync(mode: FileMode.write);
        try {
          while (true) {
            final r = _data(a, buf, chunk);
            if (r == 0) break;
            if (r < 0) _fail(a, password);
            f.writeFromSync(view, 0, r);
            done += r;
            if (DateTime.now().difference(tick).inMilliseconds > 60) {
              tick = DateTime.now();
              progress(done, p.basename(to));
              await _breathe();
            }
          }
        } finally {
          f.closeSync();
        }
        _finishFile(to, mode, t > 0 ? DateTime.fromMillisecondsSinceEpoch(t * 1000) : null);
      });
    } finally {
      malloc.free(buf);
    }
    _copyHard(hard);
    links.make();
    progress(done, '');
    return links.skipped;
  }
}

// ------------------------------------------------------------------ the 7-Zip program

class _SevenZip implements _Reader {
  final String exe;
  _SevenZip(this.exe);

  /// The password goes in through stdin, so it never shows in the list of running programs.
  Future<String> run(List<String> args, String? password, [void Function(int pid)? onPid]) async {
    final proc = await Process.start(exe, args);
    onPid?.call(proc.pid);
    final out = proc.stdout.transform(const Utf8Decoder(allowMalformed: true)).join();
    final err = proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).join();
    try {
      if (password != null) proc.stdin.writeln(password);
      await proc.stdin.close();
    } catch (_) {}
    final code = await proc.exitCode, o = await out, e = await err;
    if (code > 1 || code < 0) {
      if (RegExp('password|encrypted', caseSensitive: false).hasMatch('$o$e')) throw _wantsPassword(password);
      throw FormatException(e.trim().isEmpty ? o.trim() : e.trim());
    }
    return o;
  }

  @override
  Future<List<ArcEntry>> list(String path, String tmp, String? password) async {
    final out = await run(['l', '-slt', '-ba', '-sccUTF-8', '--', path], password);
    final list = <ArcEntry>[];
    for (final block in out.replaceAll('\r\n', '\n').split('\n\n')) {
      final m = <String, String>{};
      for (final l in block.split('\n')) {
        final i = l.indexOf(' =');
        if (i > 0) m[l.substring(0, i).trim()] = l.substring(i + 2).trim();
      }
      // A disk image or bare file may have no name for what it holds.
      final raw = m['Path'];
      if (raw == null) continue;
      final n = cleanEntryPath(raw.isEmpty ? arcBaseName(p.basename(path)) : raw);
      if (n == null) continue;
      final dir = m['Folder'] == '+' || (m['Attributes'] ?? '').startsWith('D');
      list.add(ArcEntry(n, isDir: dir, size: dir ? 0 : int.tryParse(m['Size'] ?? '') ?? 0, modified: DateTime.tryParse((m['Modified'] ?? '').split('.').first), encrypted: m['Encrypted'] == '+'));
    }
    return list;
  }

  @override
  Future<int> extract(String path, String dest, _Pick pick, String tmp, String? password, ArcProgress progress, void Function(int pid)? onPid) async {
    if (pick.only == null) {
      await run(['x', '-y', '-sccUTF-8', '-o$dest', '--', path], password, onPid);
    } else {
      // Only some entries: unpack them with their folders, then lift them to the top.
      final box = Directory(dest).createTempSync('.part-');
      await run(['x', '-y', '-sccUTF-8', '-o${box.path}', '--', path, ...pick.only!], password, onPid);
      for (final x in pick.only!) {
        final from = p.joinAll([box.path, ...x.split('/')]), to = p.join(dest, p.posix.basename(x));
        if (FileSystemEntity.isDirectorySync(from)) {
          Directory(from).renameSync(to);
        } else if (File(from).existsSync()) {
          File(from).renameSync(to);
        }
      }
      box.deleteSync(recursive: true);
    }
    return _dropBadLinks(dest);
  }

  /// 7-Zip makes links itself; the ones that lead outside are removed.
  int _dropBadLinks(String dest) {
    var n = 0;
    for (final x in Directory(dest).listSync(recursive: true, followLinks: false)) {
      if (x is! Link) continue;
      final t = x.targetSync();
      if (p.isAbsolute(t) || !p.isWithin(dest, p.normalize(p.join(p.dirname(x.path), t)))) {
        x.deleteSync();
        n++;
      }
    }
    return n;
  }
}

// ------------------------------------------------------------------ making archives

/// Formats Compress can make here.
Future<List<String>> compressFormats() async => ['zip', 'tar.gz', 'tar', if ((await ArcTools.find()).sevenZip != null) '7z'];

/// Packs [paths] into the new file [out]. Runs on the calling isolate. Links are left out.
Future<void> writeArchive(List<String> paths, String out, String format, {int level = 6, String? password, String? sevenZip, ArcProgress? progress, void Function(int pid)? onPid}) async {
  if (format == '7z') {
    await _SevenZip(sevenZip!).run(['a', '-t7z', '-y', '-snl', '-mx=$level', out, '--', ...paths], null, onPid);
    return;
  }
  final items = <(String at, String name, bool dir)>[];
  void add(String at, String name) {
    switch (FileSystemEntity.typeSync(at, followLinks: false)) {
      case FileSystemEntityType.directory:
        items.add((at, '$name/', true));
        for (final k in Directory(at).listSync(followLinks: false)) {
          add(k.path, '$name/${p.basename(k.path)}');
        }
      case FileSystemEntityType.file:
        items.add((at, name, false));
      default:
    }
  }

  for (final x in paths) {
    add(x, p.basename(x));
  }
  var done = 0;
  Future<void> step(String at) async {
    done += File(at).lengthSync();
    progress?.call(done, p.basename(at));
    await _breathe();
  }

  if (format == 'zip') {
    final z = dz.ZipFileEncoder(password: password)..createWithStream(stopOut(out), level: level);
    try {
      for (final (at, name, dir) in items) {
        if (dir) {
          z.addArchiveFile(dz.ArchiveFile.directory(name));
        } else {
          await _packed(at, name, z.addArchiveFile);
          await step(at);
        }
      }
    } finally {
      await z.close();
    }
    return;
  }
  // Packed and compressed in one go.
  final file = stopOut(out);
  try {
    final to = format == 'tar' ? file : dz.SinkOutputStream(GZipCodec(level: level).encoder.startChunkedConversion(_Into(file)));
    final t = dz.TarEncoder()..start(to);
    for (final (at, name, dir) in items) {
      if (dir) continue;
      await _packed(at, name, t.add);
      await step(at);
    }
    t.finish();
    if (to != file) to.closeSync();
  } finally {
    await file.close();
  }
}

class _Into implements Sink<List<int>> {
  final dz.OutputStream out;
  _Into(this.out);
  @override
  void add(List<int> data) => out.writeBytes(data);
  @override
  void close() => out.flush();
}

/// Hands the file [at] to [add], called [name] and with its date and permissions.
Future<void> _packed(String at, String name, void Function(dz.ArchiveFile f) add) async {
  final st = File(at).statSync(), from = stopIn(at);
  try {
    add(
      dz.ArchiveFile.stream(name, from)
        ..lastModTime = st.modified.millisecondsSinceEpoch ~/ 1000
        ..mode = st.mode,
    );
  } finally {
    await from.close();
  }
}
