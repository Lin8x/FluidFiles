import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Reads bytes from a disk or a disk image. Offsets and lengths are multiples of 4096, which
/// raw disks insist on.
abstract class BlockReader {
  Uint8List read(int offset, int length);
  void close();
}

/// A disk image in a file (used by tests).
class ImageReader implements BlockReader {
  final RandomAccessFile _f;
  ImageReader(String path) : _f = File(path).openSync();
  @override
  Uint8List read(int offset, int length) {
    _f.setPositionSync(offset);
    return _f.readSync(length);
  }

  @override
  void close() => _f.closeSync();
}

/// A Windows volume ("C:"), which only administrators may read directly. Read only.
class VolumeReader implements BlockReader {
  static final _k = DynamicLibrary.open('kernel32.dll');
  static final _create = _k.lookupFunction<IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr), int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW');
  static final _seek = _k.lookupFunction<Int32 Function(IntPtr, Int64, Pointer<Int64>, Uint32), int Function(int, int, Pointer<Int64>, int)>('SetFilePointerEx');
  static final _readFile = _k.lookupFunction<Int32 Function(IntPtr, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>), int Function(int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('ReadFile');
  static final _closeHandle = _k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  final int _h;
  VolumeReader._(this._h);

  /// Null when this isn't allowed (not running as administrator).
  static VolumeReader? open(String letter) => using((a) {
    final h = _create('\\\\.\\$letter'.toNativeUtf16(allocator: a), 0x80000000 /* read */, 3 /* share */, nullptr, 3 /* existing */, 0, 0);
    return h == -1 ? null : VolumeReader._(h);
  });

  @override
  Uint8List read(int offset, int length) => using((a) {
    final buf = a<Uint8>(length), got = a<Uint32>();
    if (_seek(_h, offset, nullptr, 0) == 0 || _readFile(_h, buf, length, got, nullptr) == 0) throw const FileSystemException('The drive can’t be read.');
    return Uint8List.fromList(buf.asTypedList(got.value));
  });

  @override
  void close() => _closeHandle(_h);
}

/// One file or folder from the NTFS file table.
class MftEntry {
  final int id, parent;
  final String name;
  final bool isDir;
  final int size;
  const MftEntry(this.id, this.parent, this.name, this.isDir, this.size);
}

/// NTFS's root folder is always record 5.
const mftRoot = 5;

/// Reads the whole NTFS file table: every file on the drive without walking its folders.
/// Calls [onBatch] with entries as they're read. Throws [FormatException] when it isn't NTFS.
void readMft(BlockReader r, void Function(List<MftEntry> batch, double done) onBatch) {
  final boot = r.read(0, 4096), b = ByteData.sublistView(boot);
  if (String.fromCharCodes(boot, 3, 7) != 'NTFS') throw const FormatException('Not an NTFS drive.');
  final sector = b.getUint16(11, Endian.little);
  final spcRaw = boot[13], cluster = sector * (spcRaw > 128 ? 1 << (256 - spcRaw) : spcRaw);
  final mftAt = b.getInt64(48, Endian.little) * cluster;
  final recRaw = b.getInt8(64), rec = recRaw > 0 ? recRaw * cluster : 1 << -recRaw;
  if (cluster <= 0 || cluster > 2 << 20 || rec < 512 || rec > 65536) throw const FormatException('Not an NTFS drive.');

  // The first record describes the table itself: where its pieces are on the disk.
  Uint8List aligned(int at, int len) {
    final from = at & ~4095, to = (at + len + 4095) & ~4095;
    final x = r.read(from, to - from);
    return x.length < at - from + len ? Uint8List(0) : Uint8List.sublistView(x, at - from, at - from + len);
  }

  final first = Uint8List.fromList(aligned(mftAt, rec));
  if (first.length < rec || !_fixup(first, sector)) throw const FormatException('The file table can’t be read.');
  final runs = <(int at, int len)>[];
  _attributes(first, (type, attr, resident, named) {
    if (type == 0x80 && !resident && !named) runs.addAll(_runs(attr, cluster));
  });
  final total = runs.fold<int>(0, (n, x) => n + x.$2);
  if (total == 0) throw const FormatException('The file table can’t be read.');

  // A file with many pieces keeps its size in another record that points back to it.
  final spill = <int, int>{};
  final waiting = <int, MftEntry>{};
  var batch = <MftEntry>[], id = 0, done = 0;
  const chunk = 4 << 20;
  for (final (at, len) in runs) {
    for (var o = 0; o < len; o += chunk) {
      final n = len - o < chunk ? len - o : chunk;
      final data = at < 0 ? Uint8List(n) : Uint8List.fromList(aligned(at + o, n));
      for (var i = 0; i + rec <= data.length; i += rec, id++) {
        final x = Uint8List.sublistView(data, i, i + rec);
        if (x[0] != 0x46 || x[1] != 0x49 || x[2] != 0x4c || x[3] != 0x45 || !_fixup(x, sector)) continue; // "FILE"
        final h = ByteData.sublistView(x), flags = h.getUint16(22, Endian.little);
        if (flags & 1 == 0) continue; // deleted
        final base = h.getUint32(32, Endian.little) | h.getUint16(36, Endian.little) << 32;
        String? name;
        var parent = 0, space = 9, size = -1, listed = false;
        _attributes(x, (type, attr, resident, named) {
          final d = ByteData.sublistView(attr);
          if (type == 0x20) listed = true;
          if (type == 0x30 && resident) {
            final v = d.getUint16(20, Endian.little), ns = attr[v + 65];
            // Skip the short DOS name (2) when there's a real one.
            if (ns != 2 && space > ns || name == null) {
              space = ns;
              parent = d.getUint32(v, Endian.little) | d.getUint16(v + 4, Endian.little) << 32;
              name = String.fromCharCodes([for (var c = 0; c < attr[v + 64]; c++) d.getUint16(v + 66 + c * 2, Endian.little)]);
            }
          }
          if (type == 0x80 && !named) {
            if (resident) {
              size = d.getUint32(16, Endian.little);
            } else if (d.getInt64(16, Endian.little) == 0) {
              size = d.getInt64(48, Endian.little);
            }
          }
        });
        if (base != 0) {
          if (size >= 0) spill[base] = size;
          continue;
        }
        if (name == null || id < 16 && id != mftRoot) continue; // NTFS's own files
        final e = MftEntry(id, parent, name!, flags & 2 != 0, size < 0 ? 0 : size);
        if (listed && size < 0 && !e.isDir) {
          waiting[id] = e;
        } else {
          batch.add(e);
        }
      }
      done += n;
      if (batch.length > 5000) {
        onBatch(batch, done / total);
        batch = [];
      }
    }
  }
  for (final e in waiting.values) {
    batch.add(MftEntry(e.id, e.parent, e.name, false, spill[e.id] ?? 0));
  }
  onBatch(batch, 1);
}

/// Puts back the two bytes NTFS swaps out at the end of each sector. False when it's damaged.
bool _fixup(Uint8List r, int sector) {
  final d = ByteData.sublistView(r), at = d.getUint16(4, Endian.little), n = d.getUint16(6, Endian.little);
  if (n == 0 || at + n * 2 > r.length || (n - 1) * sector > r.length) return false;
  for (var i = 1; i < n; i++) {
    final end = i * sector - 2;
    if (r[end] != r[at] || r[end + 1] != r[at + 1]) return false;
    r[end] = r[at + i * 2];
    r[end + 1] = r[at + i * 2 + 1];
  }
  return true;
}

void _attributes(Uint8List r, void Function(int type, Uint8List attr, bool resident, bool named) f) {
  final d = ByteData.sublistView(r);
  var i = d.getUint16(20, Endian.little);
  while (i + 16 <= r.length) {
    final type = d.getUint32(i, Endian.little);
    if (type == 0xffffffff) return;
    final len = d.getUint32(i + 4, Endian.little);
    if (len < 16 || i + len > r.length) return;
    f(type, Uint8List.sublistView(r, i, i + len), r[i + 8] == 0, r[i + 9] != 0);
    i += len;
  }
}

/// Where a file's pieces are: (byte offset or -1 for a hole, length).
Iterable<(int, int)> _runs(Uint8List a, int cluster) sync* {
  var i = ByteData.sublistView(a).getUint16(32, Endian.little), lcn = 0;
  while (i < a.length && a[i] != 0) {
    final nl = a[i] & 15, no = a[i] >> 4;
    i++;
    if (i + nl + no > a.length) return;
    var len = 0, off = 0;
    for (var k = 0; k < nl; k++) {
      len |= a[i + k] << (8 * k);
    }
    i += nl;
    for (var k = 0; k < no; k++) {
      off |= a[i + k] << (8 * k);
    }
    if (no > 0 && no < 8 && a[i + no - 1] & 0x80 != 0) off -= 1 << (8 * no);
    i += no;
    lcn += off;
    yield (no == 0 ? -1 : lcn * cluster, len * cluster);
  }
}
