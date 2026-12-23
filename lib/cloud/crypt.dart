import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'provider.dart';

/// Files encrypted before they go up, so the service can't read them (their names and sizes
/// it can). AES-256-GCM in pieces of 64 KB:
///
///   "FFE1" · 16 bytes salt · 8 bytes of this file's own · pieces, each with its 16-byte tag
///
/// The key comes from the person's password (PBKDF2-HMAC-SHA256, 210,000 rounds) and the
/// salt. Each piece's nonce is the file's 8 bytes and the piece's number; the last piece is
/// marked, so a file cut short doesn't pass for a whole one.
const cryptEnding = '.ffe';
const _magic = [0x46, 0x46, 0x45, 0x31], _piece = 64 << 10, _tag = 16, _head = 28;

Uint8List newSalt() {
  final r = math.Random.secure();
  return Uint8List.fromList([for (var i = 0; i < 16; i++) r.nextInt(256)]);
}

Uint8List _derive(String password, Uint8List salt) {
  final k = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))..init(Pbkdf2Parameters(salt, 210000, 32));
  return k.process(utf8.encode(password));
}

/// The key for a password, made on another thread: it takes a while on purpose.
Future<Uint8List> deriveKey(String password, Uint8List salt) => Isolate.run(() => _derive(password, salt));

GCMBlockCipher _cipher(bool enc, Uint8List key, Uint8List own, int n, bool last) {
  final nonce = Uint8List(12)..setAll(0, own);
  ByteData.sublistView(nonce).setUint32(8, n);
  return GCMBlockCipher(AESEngine())..init(enc, AEADParameters(KeyParameter(key), _tag * 8, nonce, Uint8List.fromList([last ? 1 : 0])));
}

/// The size [plain] bytes have once encrypted.
int sealedSize(int plain) => _head + plain + _tag * math.max(1, (plain / _piece).ceil());

Future<void> sealFile(String from, String to, Uint8List key, Uint8List salt) => Isolate.run(() {
  final own = newSalt().sublist(0, 8);
  final a = File(from).openSync(), b = File(to).openSync(mode: FileMode.writeOnly);
  try {
    b.writeFromSync([..._magic, ...salt, ...own]);
    final size = a.lengthSync(), pieces = math.max(1, (size / _piece).ceil());
    for (var n = 0; n < pieces; n++) {
      b.writeFromSync(_cipher(true, key, own, n, n == pieces - 1).process(a.readSync(_piece)));
    }
  } finally {
    a.closeSync();
    b.closeSync();
  }
});

/// Whether [f] starts like one of ours.
Future<bool> isSealed(File f) async {
  final h = await f.openRead(0, 4).fold<List<int>>([], (a, b) => a..addAll(b));
  return h.length == 4 && [for (var i = 0; i < 4; i++) h[i] == _magic[i]].every((x) => x);
}

/// Opens an encrypted file. [key] fits [salt]; another device's salt gets its own key made.
Future<void> openSealed(String from, String to, {required String password, required Uint8List key, required Uint8List salt}) => Isolate.run(() {
  final a = File(from).openSync(), b = File(to).openSync(mode: FileMode.writeOnly);
  try {
    final h = a.readSync(_head);
    if (h.length < _head) throw const CloudError('This encrypted file is damaged.');
    final its = h.sublist(4, 20), own = h.sublist(20, 28);
    var same = true;
    for (var i = 0; i < 16; i++) {
      same &= its[i] == salt[i];
    }
    final k = same ? key : _derive(password, its);
    var left = a.lengthSync() - _head;
    for (var n = 0; left > 0; n++) {
      final piece = a.readSync(math.min(left, _piece + _tag));
      left -= piece.length;
      try {
        b.writeFromSync(_cipher(false, k, own, n, left == 0).process(piece));
      } on InvalidCipherTextException {
        throw CloudError(n == 0 ? 'The encryption password isn’t the one this file was locked with.' : 'This encrypted file is damaged.');
      }
    }
  } finally {
    a.closeSync();
    b.closeSync();
  }
});
