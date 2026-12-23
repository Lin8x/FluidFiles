import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

import 'provider.dart';

/// Storage that speaks Amazon's S3: AWS, Backblaze B2, Wasabi, Cloudflare R2, MinIO…
/// Folders don't exist there; a "/" in a name makes one, and an empty "name/" keeps one.
class S3 extends CloudProvider {
  final Uri endpoint;
  final String bucket, region, accessKey;

  /// Everything goes under this folder of the bucket ('' for its top).
  final String prefix;
  final String _secret;
  final Http _http;
  final DateTime Function() now;

  factory S3(String endpoint, {required String bucket, required String accessKey, required String secret, String? region, String prefix = '', DateTime Function()? now}) =>
      S3._(_read(endpoint), bucket.trim(), region, accessKey, secret, prefix, now);

  S3._(this.endpoint, this.bucket, String? region, this.accessKey, this._secret, String prefix, DateTime Function()? now)
    : region = region == null || region.trim().isEmpty ? regionOf(endpoint.host) : region.trim(),
      prefix = prefix.replaceAll(RegExp(r'^/+|/+$'), ''),
      now = now ?? DateTime.now,
      _http = Http(endpoint.host) {
    if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{1,62}$').hasMatch(bucket)) throw const CloudError('Type the bucket’s name.');
  }

  static Uri _read(String t) {
    t = t.trim().replaceAll(RegExp(r'/+$'), '');
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty || !const {'http', 'https'}.contains(u.scheme)) throw const CloudError('That isn’t an address. Try s3.eu-central-1.amazonaws.com.');
    return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null);
  }

  /// Most services have the region in their address.
  static String regionOf(String host) {
    if (host.endsWith('.r2.cloudflarestorage.com')) return 'auto';
    final m = RegExp(r'^s3[.-]([a-z0-9-]+)\.(amazonaws\.com|backblazeb2\.com|wasabisys\.com|[a-z0-9.-]+)$').firstMatch(host);
    final r = m?[1];
    return r != null && r.contains('-') ? r : 'us-east-1';
  }

  static const _empty = 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
  static const _unsigned = 'UNSIGNED-PAYLOAD';

  /// AWS's own way of encoding: everything but letters, digits and -._~
  static String _enc(String s, {bool slash = false}) {
    final b = StringBuffer();
    for (final c in utf8.encode(s)) {
      final keep = c >= 48 && c <= 57 || c >= 65 && c <= 90 || c >= 97 && c <= 122 || c == 45 || c == 46 || c == 95 || c == 126 || slash && c == 47;
      b.write(keep ? String.fromCharCode(c) : '%${c.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
    return b.toString();
  }

  String _key(String path) => joinRel(prefix, path);

  /// Signs a request (AWS Signature Version 4).
  (Uri, Map<String, String>) _sign(String method, String key, Map<String, String> query, Map<String, String> headers, String hash) {
    final t = now().toUtc();
    String two(int n) => '$n'.padLeft(2, '0');
    final day = '${t.year}${two(t.month)}${two(t.day)}', stamp = '${day}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z';
    final path = '/$bucket${key.isEmpty ? '' : '/${_enc(key, slash: true)}'}';
    final host = '${endpoint.host}${endpoint.hasPort && endpoint.port != (endpoint.scheme == 'https' ? 443 : 80) ? ':${endpoint.port}' : ''}';
    final all = {for (final h in headers.entries) h.key.toLowerCase(): h.value.trim(), 'host': host, 'x-amz-date': stamp, 'x-amz-content-sha256': hash};
    final names = all.keys.toList()..sort();
    final keys = query.keys.toList()..sort();
    final q = keys.map((k) => '${_enc(k)}=${_enc(query[k]!)}').join('&');
    final canonical = [method, path, q, for (final n in names) '$n:${all[n]}', '', names.join(';'), hash].join('\n');
    final scope = '$day/$region/s3/aws4_request';
    final sign = ['AWS4-HMAC-SHA256', stamp, scope, '${sha256.convert(utf8.encode(canonical))}'].join('\n');
    List<int> mac(List<int> k, String d) => Hmac(sha256, k).convert(utf8.encode(d)).bytes;
    final k = mac(mac(mac(mac(utf8.encode('AWS4$_secret'), day), region), 's3'), 'aws4_request');
    final sig = '${Hmac(sha256, k).convert(utf8.encode(sign))}';
    return (
      Uri.parse('${endpoint.scheme}://$host$path${q.isEmpty ? '' : '?$q'}'),
      {...all..remove('host'), 'authorization': 'AWS4-HMAC-SHA256 Credential=$accessKey/$scope, SignedHeaders=${names.join(';')}, Signature=$sig'},
    );
  }

  Future<HttpClientResponse> _send(String method, String key, {Map<String, String> query = const {}, Map<String, String> headers = const {}, List<int>? body, Stream<List<int>>? stream, int? length, Duration wait = const Duration(seconds: 90)}) {
    final (url, h) = _sign(method, key, query, headers, stream != null ? _unsigned : body == null ? _empty : '${sha256.convert(body)}');
    return _http.send(method, url, headers: h, body: body, stream: stream, length: length, wait: wait);
  }

  CloudError _why(int code, String text) {
    final what = RegExp('<Code>([^<]+)</Code>').firstMatch(text)?[1] ?? '';
    return switch (what) {
      'InvalidAccessKeyId' || 'SignatureDoesNotMatch' => const CloudError('The access key or the secret key isn’t right.', signIn: true),
      'NoSuchBucket' => CloudError('There’s no bucket named “$bucket” there.'),
      'AccessDenied' => CloudError('This key isn’t allowed to do that in “$bucket”.'),
      'RequestTimeTooSkewed' => const CloudError('This device’s clock is wrong, so the server refuses. Set the time right.'),
      'AuthorizationHeaderMalformed' || 'PermanentRedirect' => const CloudError('The bucket is in another region. Check the region.'),
      'SlowDown' => CloudError('${endpoint.host} is busy.', later: true),
      _ => _http.error(code, what),
    };
  }

  Future<String> _ok(HttpClientResponse r) async {
    final text = await _http.text(r);
    if (!Http.ok(r.statusCode)) throw _why(r.statusCode, text);
    return text;
  }

  @override
  Future<CloudAbout> about() async {
    // Answers whether the key and the bucket work; S3 doesn't say how full it is.
    await _ok(await _send('GET', '', query: {'list-type': '2', 'max-keys': '1'}));
    return CloudAbout(who: '${prefix.isEmpty ? bucket : '$bucket/$prefix'} · ${endpoint.host}');
  }

  /// Everything whose key starts with [start]; with [flat] false only the next level.
  Stream<RemoteItem> _walk(String start, {required bool flat}) async* {
    String? next;
    do {
      final text = await _ok(await _send('GET', '', query: {'list-type': '2', 'prefix': start, 'encoding-type': 'url', if (!flat) 'delimiter': '/', 'continuation-token': ?next}));
      final doc = XmlDocument.parse(text);
      String dec(String s) => Uri.decodeQueryComponent(s);
      String cut(String key) => prefix.isEmpty ? key : key.substring(prefix.length + 1);
      bool fine(String rel) => rel.isNotEmpty && !rel.split('/').any((s) => s.isEmpty || s == '.' || s == '..');
      for (final c in doc.findAllElements('Contents')) {
        final key = dec(c.getElement('Key')!.innerText);
        if (!flat && (key == start || key.endsWith('/'))) continue;
        final rel = cut(key.endsWith('/') ? key.substring(0, key.length - 1) : key);
        if (!fine(rel)) continue;
        yield RemoteItem(rel, isDir: key.endsWith('/'), size: int.tryParse(c.getElement('Size')?.innerText ?? '') ?? 0, modified: DateTime.tryParse(c.getElement('LastModified')?.innerText ?? '')?.toLocal() ?? DateTime(1970), tag: _tag(c.getElement('ETag')?.innerText));
      }
      for (final d in doc.findAllElements('CommonPrefixes')) {
        final key = dec(d.getElement('Prefix')!.innerText), rel = cut(key.substring(0, key.length - 1));
        if (fine(rel)) yield RemoteItem(rel, isDir: true, modified: DateTime(1970));
      }
      next = doc.findAllElements('IsTruncated').firstOrNull?.innerText == 'true' ? doc.findAllElements('NextContinuationToken').firstOrNull?.innerText : null;
    } while (next != null);
  }

  static String _tag(String? s) => (s ?? '').replaceAll('"', '');

  @override
  Future<List<RemoteItem>> list(String dir) {
    final k = _key(dir);
    return _walk(k.isEmpty ? '' : '$k/', flat: false).toList();
  }

  @override
  Future<RemoteItem?> stat(String path) async {
    final r = await _send('HEAD', _key(path));
    await _http.text(r);
    if (r.statusCode == 404) {
      final under = await _walk('${_key(path)}/', flat: false).take(1).toList();
      final kept = under.isEmpty ? (await _send('HEAD', '${_key(path)}/')) : null;
      if (kept != null) await _http.text(kept);
      return under.isNotEmpty || kept!.statusCode == 200 ? RemoteItem(path, isDir: true, modified: DateTime(1970)) : null;
    }
    // A HEAD has no body to say why.
    if (!Http.ok(r.statusCode)) throw r.statusCode == 403 ? CloudError('This key isn’t allowed to do that in “$bucket”.') : _http.error(r.statusCode);
    DateTime mod;
    try {
      mod = HttpDate.parse(r.headers.value('last-modified') ?? '').toLocal();
    } catch (_) {
      mod = DateTime(1970);
    }
    return RemoteItem(path, size: r.contentLength, modified: mod, tag: _tag(r.headers.value('etag')));
  }

  static const _part = 16 << 20, _single = 64 << 20;

  @override
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified}) async {
    final size = await from.length(), key = _key(path);
    if (size <= _single) {
      await _ok(await _send('PUT', key, headers: {'content-type': 'application/octet-stream'}, stream: w.meter(from.openRead()), length: size, wait: const Duration(minutes: 5)));
    } else {
      final start = await _ok(await _send('POST', key, query: {'uploads': ''}));
      final id = XmlDocument.parse(start).findAllElements('UploadId').first.innerText;
      try {
        final part = math.max(_part, (size / 9000).ceil());
        final tags = <String>[];
        for (var at = 0, n = 1; at < size; at += part, n++) {
          final end = math.min(size, at + part);
          final r = await _send('PUT', key, query: {'partNumber': '$n', 'uploadId': id}, stream: w.meter(from.openRead(at, end)), length: end - at, wait: const Duration(minutes: 5));
          await _ok(r);
          tags.add(r.headers.value('etag') ?? '');
        }
        final done = '<CompleteMultipartUpload>${[for (final (i, t) in tags.indexed) '<Part><PartNumber>${i + 1}</PartNumber><ETag>${const HtmlEscape().convert(t)}</ETag></Part>'].join()}</CompleteMultipartUpload>';
        final text = await _ok(await _send('POST', key, query: {'uploadId': id}, headers: {'content-type': 'application/xml'}, body: utf8.encode(done), wait: const Duration(minutes: 5)));
        // It can say 200 and fail all the same.
        if (text.contains('<Error>')) throw _why(500, text);
      } catch (_) {
        try {
          await _http.text(await _send('DELETE', key, query: {'uploadId': id}));
        } catch (_) {}
        rethrow;
      }
    }
    final now = await stat(path);
    if (now == null || now.isDir || now.size != size) throw CloudError('${endpoint.host} didn’t keep the whole file.', later: true);
    return now;
  }

  @override
  Future<void> download(RemoteItem item, File to, Wire w) async {
    final r = await _send('GET', _key(item.path));
    if (!Http.ok(r.statusCode)) throw _why(r.statusCode, await _http.text(r));
    await _http.save(r, to, w);
  }

  @override
  Future<void> mkdir(String path) async {
    if (path.isNotEmpty) await _ok(await _send('PUT', '${_key(path)}/', body: const []));
  }

  Future<void> _remove(String key) async {
    final r = await _send('DELETE', key);
    final text = await _http.text(r);
    if (!Http.ok(r.statusCode) && r.statusCode != 404) throw _why(r.statusCode, text);
  }

  @override
  Future<void> delete(String path, {required bool dir}) async {
    if (path.isEmpty) throw const CloudError('The whole account can’t be deleted.');
    if (!dir) return _remove(_key(path));
    final all = await _walk('${_key(path)}/', flat: true).toList();
    for (final i in all) {
      await _remove(_key(i.path) + (i.isDir ? '/' : ''));
    }
    await _remove('${_key(path)}/');
  }

  Future<void> _copy(String from, String to) async {
    final text = await _ok(await _send('PUT', to, headers: {'x-amz-copy-source': '/$bucket/${_enc(from, slash: true)}'}, wait: const Duration(minutes: 5)));
    if (text.contains('<Error>')) throw _why(500, text);
  }

  @override
  Future<void> move(String from, String to, {required bool dir}) async {
    if (await stat(to) != null) throw const CloudError('Something with that name is already there.');
    if (!dir) {
      await _copy(_key(from), _key(to));
      return _remove(_key(from));
    }
    // Everything is copied before anything is removed.
    final all = await _walk('${_key(from)}/', flat: true).toList();
    for (final i in all) {
      final end = i.isDir ? '/' : '';
      await _copy(_key(i.path) + end, _key(to + i.path.substring(from.length)) + end);
    }
    if (all.isEmpty) await mkdir(to);
    for (final i in all) {
      await _remove(_key(i.path) + (i.isDir ? '/' : ''));
    }
    await _remove('${_key(from)}/');
  }

  @override
  bool get canShare => true;

  /// A link that works for a week, the longest S3 allows.
  @override
  Future<Uri> shareLink(String path) async {
    final t = now().toUtc();
    String two(int n) => '$n'.padLeft(2, '0');
    final day = '${t.year}${two(t.month)}${two(t.day)}', stamp = '${day}T${two(t.hour)}${two(t.minute)}${two(t.second)}Z', scope = '$day/$region/s3/aws4_request';
    final host = '${endpoint.host}${endpoint.hasPort ? ':${endpoint.port}' : ''}';
    final query = {'X-Amz-Algorithm': 'AWS4-HMAC-SHA256', 'X-Amz-Credential': '$accessKey/$scope', 'X-Amz-Date': stamp, 'X-Amz-Expires': '604800', 'X-Amz-SignedHeaders': 'host'};
    final q = query.entries.map((e) => '${_enc(e.key)}=${_enc(e.value)}').join('&');
    final at = '/$bucket/${_enc(_key(path), slash: true)}';
    final sign = ['AWS4-HMAC-SHA256', stamp, scope, '${sha256.convert(utf8.encode(['GET', at, q, 'host:$host', '', 'host', _unsigned].join('\n')))}'].join('\n');
    List<int> mac(List<int> k, String d) => Hmac(sha256, k).convert(utf8.encode(d)).bytes;
    final k = mac(mac(mac(mac(utf8.encode('AWS4$_secret'), day), region), 's3'), 'aws4_request');
    return Uri.parse('${endpoint.scheme}://$host$at?$q&X-Amz-Signature=${Hmac(sha256, k).convert(utf8.encode(sign))}');
  }

  @override
  void close() => _http.close();
}
