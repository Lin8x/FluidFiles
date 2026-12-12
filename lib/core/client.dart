import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

class PeerError implements Exception {
  final String message;
  final int? status;
  PeerError(this.message, [this.status]);
  @override
  String toString() => message;
}

/// Talks to another FluidTransfer over HTTPS. The other device's certificate is self-signed,
/// so instead of a certificate authority it is checked against the fingerprint pinned at pairing.
class PeerClient {
  final String host;
  final int port;
  final String? expectFingerprint;
  final String selfId;
  final String? secret;
  String? seenFingerprint;
  late final HttpClient _http;

  PeerClient({required this.host, required this.port, this.expectFingerprint, required this.selfId, this.secret}) {
    _http = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 6)
      ..idleTimeout = const Duration(seconds: 20)
      ..badCertificateCallback = (cert, h, p) {
        final fp = sha256.convert(cert.der).toString();
        seenFingerprint = fp;
        return expectFingerprint == null || expectFingerprint == fp;
      };
  }

  String get _h => host.contains(':') ? '[$host]' : host;
  Uri _u(String path, [Map<String, String>? q]) => Uri(scheme: 'https', host: host.contains(':') ? host : _h, port: port, path: path, queryParameters: q);

  void _auth(HttpClientRequest r) {
    r.headers.set('x-ft-id', selfId);
    if (secret != null) r.headers.set('x-ft-key', secret!);
  }

  Future<dynamic> _json(HttpClientResponse rs) async {
    final body = await rs.transform(utf8.decoder).join();
    if (rs.statusCode >= 400) {
      String msg = 'The other device said no (${rs.statusCode})';
      try {
        msg = (jsonDecode(body) as Map)['error'] ?? msg;
      } catch (_) {}
      throw PeerError(msg, rs.statusCode);
    }
    return body.isEmpty ? null : jsonDecode(body);
  }

  Future<dynamic> get(String path, {Map<String, String>? q, Duration timeout = const Duration(seconds: 10)}) async {
    final rq = await _http.getUrl(_u(path, q)).timeout(timeout);
    _auth(rq);
    final rs = await rq.close().timeout(timeout);
    return _json(rs);
  }

  Future<dynamic> post(String path, Object? body, {Map<String, String>? q, Duration timeout = const Duration(seconds: 15)}) async {
    final rq = await _http.postUrl(_u(path, q)).timeout(timeout);
    _auth(rq);
    rq.headers.contentType = ContentType.json;
    final data = utf8.encode(jsonEncode(body ?? const {}));
    rq.contentLength = data.length;
    rq.add(data);
    final rs = await rq.close().timeout(timeout);
    return _json(rs);
  }

  /// Streams one file's bytes. [onChunk] is called as bytes leave; it may wait (for Pause).
  Future<Map> put(String path, Map<String, String> q, Stream<List<int>> body, int length) async {
    final rq = await _http.putUrl(_u(path, q)).timeout(const Duration(seconds: 10));
    _auth(rq);
    rq.headers.contentType = ContentType.binary;
    rq.contentLength = length;
    await rq.addStream(body);
    final rs = await rq.close().timeout(const Duration(minutes: 2));
    return (await _json(rs)) as Map;
  }

  /// Opens a download of one file (used when restoring a backup from this device's store).
  Future<HttpClientResponse> download(String path, Map<String, String> q) async {
    final rq = await _http.getUrl(_u(path, q)).timeout(const Duration(seconds: 10));
    _auth(rq);
    final rs = await rq.close();
    if (rs.statusCode >= 400) {
      await rs.drain();
      throw PeerError('Download failed (${rs.statusCode})', rs.statusCode);
    }
    return rs;
  }

  void close() => _http.close(force: true);
}

/// The six digits both screens show while pairing. Made from both certificates and both
/// random values, with one side committed in advance, so a device in the middle can't make them match.
String pairCode(String fpA, String fpB, String nonceA, String nonceB) {
  final fps = [fpA, fpB]..sort();
  final ns = [nonceA, nonceB]..sort();
  final h = sha256.convert(utf8.encode('fluidtransfer-pair-v1|${fps[0]}|${fps[1]}|${ns[0]}|${ns[1]}')).bytes;
  final n = ((h[0] << 24) | (h[1] << 16) | (h[2] << 8) | h[3]) & 0x7fffffff;
  final s = (n % 1000000).toString().padLeft(6, '0');
  return '${s.substring(0, 3)} ${s.substring(3)}';
}

String commitOf(String nonce) => sha256.convert(utf8.encode('commit|$nonce')).toString();
