import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';

/// Checks an OpenPGP signature file (`gpg --armor --detach-sign`) made with an Ed25519 key,
/// the kind the releases are signed with. Anything else is refused.
///
/// [key] and [signature] are the armored texts; [data] is the signed file.
Future<bool> pgpVerify({required String key, required String signature, required List<int> data}) async {
  try {
    final public = _publicKey(_packet(_dearmor(key), 6));
    final s = _packet(_dearmor(signature), 2);
    // Version 4, over a file as it is, EdDSA.
    if (s[0] != 4 || s[1] != 0x00 || s[2] != 22) return false;
    final hashed = 6 + (s[4] << 8 | s[5]);
    final signed = [...data, ...s.sublist(0, hashed), 4, 0xff, ..._u32(hashed)];
    final digest = switch (s[3]) {
      8 => hash.sha256.convert(signed).bytes,
      10 => hash.sha512.convert(signed).bytes,
      _ => null,
    };
    if (digest == null) return false;
    var at = hashed + 2 + (s[hashed] << 8 | s[hashed + 1]);
    if (s[at] != digest[0] || s[at + 1] != digest[1]) return false;
    at += 2;
    final (r, next) = _number(s, at);
    final (v, _) = _number(s, next);
    return await Ed25519().verify(digest, signature: Signature([..._pad(r), ..._pad(v)], publicKey: SimplePublicKey(public, type: KeyPairType.ed25519)));
  } on FormatException {
    return false;
  } on RangeError {
    return false;
  }
}

List<int> _u32(int n) => [n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255];

Uint8List _dearmor(String text) {
  final lines = const LineSplitter().convert(text).map((l) => l.trim()).toList();
  final start = lines.indexWhere((l) => l.startsWith('-----BEGIN PGP '));
  final blank = start < 0 ? -1 : lines.indexOf('', start);
  final end = blank < 0 ? -1 : lines.indexWhere((l) => l.startsWith('=') || l.startsWith('-----END PGP '), blank);
  if (end < 0) throw const FormatException('Not an armored OpenPGP file');
  return base64.decode(lines.sublist(blank + 1, end).join());
}

/// The body of the first packet, which has to be of kind [tag].
Uint8List _packet(Uint8List b, int tag) {
  final head = b[0];
  int got, start, length;
  if (head & 0x40 != 0) {
    got = head & 0x3f;
    if (b[1] < 192) {
      (start, length) = (2, b[1]);
    } else if (b[1] < 224) {
      (start, length) = (3, (b[1] - 192 << 8) + b[2] + 192);
    } else {
      throw const FormatException('Unexpected packet length');
    }
  } else {
    got = head >> 2 & 15;
    (start, length) = switch (head & 3) {
      0 => (2, b[1]),
      1 => (3, b[1] << 8 | b[2]),
      _ => throw const FormatException('Unexpected packet length'),
    };
  }
  if (got != tag) throw const FormatException('Unexpected packet');
  return Uint8List.sublistView(b, start, start + length);
}

const _ed25519 = [0x2b, 0x06, 0x01, 0x04, 0x01, 0xda, 0x47, 0x0f, 0x01];

Uint8List _publicKey(Uint8List k) {
  if (k[0] != 4 || k[5] != 22 || k[6] != _ed25519.length) throw const FormatException('Not an Ed25519 key');
  for (var i = 0; i < _ed25519.length; i++) {
    if (k[7 + i] != _ed25519[i]) throw const FormatException('Not an Ed25519 key');
  }
  final (n, _) = _number(k, 7 + _ed25519.length);
  if (n.length != 33 || n[0] != 0x40) throw const FormatException('Not an Ed25519 key');
  return Uint8List.sublistView(n, 1);
}

/// An OpenPGP number (its length in bits, then its bytes), and where the next one starts.
(Uint8List, int) _number(Uint8List b, int at) {
  final end = at + 2 + ((b[at] << 8 | b[at + 1]) + 7) ~/ 8;
  return (Uint8List.sublistView(b, at + 2, end), end);
}

/// Numbers are stored without their leading zeros.
List<int> _pad(Uint8List n) {
  if (n.length > 32) throw const FormatException('Number too long');
  return [for (var i = n.length; i < 32; i++) 0, ...n];
}
