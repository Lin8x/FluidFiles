import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

import '../files/apps.dart' show shellChannel;
import '../files/netplaces.dart';

/// Cloud passwords, keys and sign-ins, in the system's keychain: never in our files.
class Secrets {
  final Keychain _chain = Keychain();

  /// Kept only while the app runs, where the system has no keychain.
  final Map<String, String> _now = {};

  static String _name(String id) => 'fluidfiles-cloud:$id';

  /// False when it couldn't be kept beyond this run.
  Future<bool> save(String id, String secret) async {
    _now[id] = secret;
    try {
      if (Platform.isWindows) return _winWrite(_name(id), secret);
      if (Platform.isAndroid) return await shellChannel.invokeMethod<bool>('keySave', {'url': _name(id), 'user': 'cloud', 'password': secret}) ?? false;
      return await _chain.save(_name(id), 'cloud', secret);
    } catch (_) {
      return false;
    }
  }

  Future<String?> find(String id) async {
    if (_now[id] case final s?) return s;
    try {
      final s = Platform.isWindows
          ? _winRead(_name(id))
          : Platform.isAndroid
          ? await shellChannel.invokeMethod<String>('keyFind', {'url': _name(id), 'user': 'cloud'})
          : await _chain.find(_name(id), 'cloud');
      if (s != null) _now[id] = s;
      return s;
    } catch (_) {
      return null;
    }
  }

  Future<void> forget(String id) async {
    // An empty secret is no secret; it's all the keychain needs to hold from now on.
    if (await find(id) != null) await save(id, '');
    _now.remove(id);
  }

  // Windows Credential Manager. One credential holds 2,560 bytes, so long ones are divided.
  static const _max = 2400;

  bool _winWrite(String name, String secret) => using((a) {
    final write = DynamicLibrary.open('advapi32.dll').lookupFunction<Int32 Function(Pointer<WinCredential>, Uint32), int Function(Pointer<WinCredential>, int)>('CredWriteW');
    final data = utf8.encode(secret);
    // The last piece is always shorter than the rest, even if that makes it empty.
    for (var n = 0; ; n++) {
      final part = data.sublist(n * _max, (n + 1) * _max > data.length ? data.length : (n + 1) * _max);
      final blob = a<Uint8>(part.length + 1);
      blob.asTypedList(part.length + 1).setAll(0, part);
      final c = a<WinCredential>();
      c.ref
        ..type = 1 // for this app alone
        ..target = '$name${n == 0 ? '' : '#$n'}'.toNativeUtf16(allocator: a)
        ..blobSize = part.length
        ..blob = blob
        ..persist = 2 // this computer
        ..user = 'cloud'.toNativeUtf16(allocator: a);
      if (write(c, 0) == 0) return false;
      if (part.length < _max) return true;
    }
  });

  String? _winRead(String name) => using((a) {
    final lib = DynamicLibrary.open('advapi32.dll');
    final read = lib.lookupFunction<Int32 Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Pointer<WinCredential>>), int Function(Pointer<Utf16>, int, int, Pointer<Pointer<WinCredential>>)>('CredReadW');
    final free = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('CredFree');
    final out = a<Pointer<WinCredential>>();
    final data = <int>[];
    for (var n = 0; ; n++) {
      if (read('$name${n == 0 ? '' : '#$n'}'.toNativeUtf16(allocator: a), 1, 0, out) == 0) return n == 0 ? null : utf8.decode(data);
      final c = out.value.ref, size = c.blobSize;
      data.addAll(c.blob.asTypedList(size));
      free(out.value.cast());
      if (size < _max) return utf8.decode(data);
    }
  });
}
