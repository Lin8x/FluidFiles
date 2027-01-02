import 'dart:ffi';
import 'dart:typed_data';

import 'package:archive/archive_io.dart' as dz;
import 'package:ffi/ffi.dart';

/// Tells work on another isolate to stop. The work looks for itself and then ends the usual
/// way, closing its files: ending the isolate from outside leaves them open, and Windows
/// deletes no open file.
class Stop {
  Stop._(this._at);

  /// One for a new job. [free] gives it back once the isolate is gone.
  factory Stop() => Stop._(calloc<Uint8>());

  final Pointer<Uint8> _at;
  int get address => _at.address;
  bool _free = false;
  void now() {
    if (!_free) _at.value = 1;
  }

  void free() {
    _free = true;
    calloc.free(_at);
  }

  static Pointer<Uint8>? _mine;

  /// On the working isolate: what to look at from now on.
  static void listen(int address) => _mine = Pointer.fromAddress(address);

  static bool get asked => _mine != null && _mine!.value != 0;

  /// Ends the work here when that was asked.
  static void check() {
    if (asked) throw const Stopped();
  }
}

class Stopped implements Exception {
  const Stopped();
  @override
  String toString() => 'Canceled';
}

/// A file that's read or written in pieces, with a look at [Stop] before each.
class StopFile extends dz.FileHandle {
  StopFile(super.path, {super.mode});

  @override
  int readInto(Uint8List buffer, [int? length]) {
    Stop.check();
    return super.readInto(buffer, length);
  }

  @override
  void writeFromSync(List<int> buffer, [int start = 0, int? end]) {
    Stop.check();
    super.writeFromSync(buffer, start, end);
  }
}

dz.InputFileStream stopIn(String path) {
  final f = StopFile(path);
  try {
    return dz.InputFileStream.withFileHandle(f); // reads its first piece at once
  } catch (_) {
    f.closeSync();
    rethrow;
  }
}

dz.OutputFileStream stopOut(String path) => dz.OutputFileStream.withFileHandle(StopFile(path, mode: dz.FileAccess.write));
