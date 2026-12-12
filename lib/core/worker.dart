import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';

/// All bulk I/O runs here, on its own isolate: the HTTPS server, file uploads, and local
/// copies. The app's main isolate only handles small control messages, so the screen stays
/// smooth and transfers run at full speed.
///
/// Messages are plain maps. From the main isolate: `upload`, `copy`, `hash`, `ctl`, and replies
/// to requests. To the main isolate: `ready`, `req` (a request to answer), `plan` and `got`
/// (a file arriving), `prog` (bytes moved), and replies.
class NetWorker {
  final ReceivePort _rx = ReceivePort();
  late final SendPort _tx;
  int port = 0;
  String? error;
  int _next = 0;
  final Map<int, Completer<Map>> _waiting = {};

  /// Answers a request the server received: returns {status, body}.
  Future<Map> Function(Map req)? onRequest;

  /// Called with (job id, bytes) as bytes move.
  void Function(String job, int bytes)? onProgress;

  static Future<NetWorker> start(String certPem, String keyPem, int firstPort) async {
    final w = NetWorker();
    final ready = Completer<Map>();
    w._rx.listen((m) {
      m as Map;
      switch (m['op']) {
        case 'ready':
          w._tx = m['port'] as SendPort;
          ready.complete(m);
        case 'reply':
          w._waiting.remove(m['id'])?.complete(m);
        case 'prog':
          w.onProgress?.call(m['job'] as String, m['bytes'] as int);
        case 'req':
          final mid = m['mid'];
          (w.onRequest?.call(m) ?? Future.value({'status': 503, 'body': {'error': 'Starting'}})).then(
            (r) => w._tx.send({'op': 'answer', 'mid': mid, 'status': r['status'] ?? 200, 'body': r['body'], if (r['download'] != null) 'download': r['download']}),
            onError: (Object e) => w._tx.send({'op': 'answer', 'mid': mid, 'status': 500, 'body': {'error': '$e'}}),
          );
      }
    });
    await Isolate.spawn(_main, [w._rx.sendPort, certPem, keyPem, firstPort], debugName: 'fluidtransfer-net');
    final r = await ready.future;
    w.port = r['bound'] as int? ?? 0;
    w.error = r['error'] as String?;
    return w;
  }

  Future<Map> _call(Map m) {
    final id = _next++;
    final c = Completer<Map>();
    _waiting[id] = c;
    _tx.send({...m, 'id': id});
    return c.future;
  }

  /// Streams one file to another device. Returns {status, body, sha, error}.
  Future<Map> upload({required String job, required String host, required int port, required String fingerprint, required String selfId, required String secret, required Map<String, String> query, required String path, required int offset, required int length, required bool hash}) =>
      _call({'op': 'upload', 'job': job, 'host': host, 'port': port, 'fp': fingerprint, 'self': selfId, 'secret': secret, 'q': query, 'path': path, 'offset': offset, 'length': length, 'hash': hash});

  /// Copies files on this device: [{src, dst, mtime}]. Skips one when [skipIfNewer] and the
  /// destination is at least as new. Returns {done: [index...], skipped: [...], error}.
  Future<Map> copy(String job, List<Map> items, {bool skipIfNewer = false}) => _call({'op': 'copy', 'job': job, 'items': items, 'skipIfNewer': skipIfNewer});

  /// SHA-256 of each path. Returns {shas: [...]}.
  Future<Map> hash(String job, List<String> paths) => _call({'op': 'hash', 'job': job, 'paths': paths});

  void pause(String job) => _tx.send({'op': 'ctl', 'job': job, 'a': 'pause'});
  void resume(String job) => _tx.send({'op': 'ctl', 'job': job, 'a': 'resume'});
  void cancel(String job) => _tx.send({'op': 'ctl', 'job': job, 'a': 'cancel'});
  void closeClients() => _tx.send({'op': 'closeClients'});
}

// ------------------------------------------------------------------ the worker isolate

class _Job {
  bool canceled = false;
  Completer<void>? gate;
  HttpClientRequest? request;
  Future<void> wait() async {
    if (gate != null) await gate!.future;
  }
}

class _Canceled implements Exception {}

Future<void> _main(List args) async {
  final toMain = args[0] as SendPort;
  final rx = ReceivePort();
  final jobs = <String, _Job>{};
  final answers = <int, Completer<Map>>{};
  var next = 0;

  // The server.
  HttpServer? server;
  String? err;
  final ctx = SecurityContext(withTrustedRoots: false)
    ..useCertificateChainBytes(utf8.encode(args[1] as String))
    ..usePrivateKeyBytes(utf8.encode(args[2] as String));
  final first = args[3] as int;
  for (var p = first; p < first + 8; p++) {
    try {
      server = await HttpServer.bindSecure(InternetAddress.anyIPv4, p, ctx);
      break;
    } catch (e) {
      err = '$e';
    }
  }

  Future<Map> ask(Map m) {
    final id = next++;
    final c = Completer<Map>();
    answers[id] = c;
    toMain.send({...m, 'op': 'req', 'mid': id});
    return c.future;
  }

  void progress(String job, int bytes) => toMain.send({'op': 'prog', 'job': job, 'bytes': bytes});

  Future<void> respond(HttpRequest rq, int status, Object? body) async {
    rq.response.statusCode = status;
    rq.response.headers.contentType = ContentType.json;
    rq.response.write(jsonEncode(body));
    await rq.response.close();
  }

  Map head(HttpRequest rq) => {
        'method': rq.method,
        'path': rq.uri.path,
        'q': rq.uri.queryParameters,
        'id': rq.headers.value('x-ft-id'),
        'key': rq.headers.value('x-ft-key'),
        'remote': rq.connectionInfo?.remoteAddress.address,
      };

  Future<void> handle(HttpRequest rq) async {
    if (rq.method == 'PUT' && rq.uri.path == '/v1/file') {
      // Ask where this file goes, write it, then let the main isolate finish it.
      final plan = await ask({...head(rq), 'kind': 'plan'});
      if (plan['status'] != 200) {
        await rq.drain<void>();
        return respond(rq, plan['status'] as int, plan['body']);
      }
      final b = plan['body'] as Map;
      final part = File(b['part'] as String);
      final offset = b['offset'] as int;
      final job = b['job'] as String;
      await part.parent.create(recursive: true);
      final sink = part.openWrite(mode: offset == 0 ? FileMode.write : FileMode.append);
      String? sha;
      final hasher = offset == 0 && b['hash'] == true ? sha256.startChunkedConversion(ChunkedConversionSink<Digest>.withCallback((d) => sha = d.single.toString())) : null;
      var pending = 0;
      var last = DateTime.now();
      try {
        await for (final chunk in rq) {
          sink.add(chunk);
          hasher?.add(chunk);
          pending += chunk.length;
          final now = DateTime.now();
          if (now.difference(last).inMilliseconds > 100) {
            progress(job, pending);
            pending = 0;
            last = now;
          }
        }
        hasher?.close();
        await sink.flush();
      } catch (e) {
        await sink.close();
        if (pending > 0) progress(job, pending);
        return;
      }
      await sink.close();
      if (pending > 0) progress(job, pending);
      final done = await ask({...head(rq), 'kind': 'got', 'plan': b, 'sha': sha, 'size': await part.length()});
      return respond(rq, done['status'] as int, done['body']);
    }
    String text = '';
    if (rq.method == 'POST') text = await utf8.decodeStream(rq);
    final r = await ask({...head(rq), 'kind': 'req', 'body': text});
    if (r['download'] is String) {
      rq.response.headers.contentType = ContentType.binary;
      await rq.response.addStream(File(r['download'] as String).openRead());
      return rq.response.close();
    }
    return respond(rq, r['status'] as int, r['body']);
  }

  server?.idleTimeout = const Duration(minutes: 2);
  server?.listen((rq) => handle(rq).catchError((Object e) async {
        try {
          await respond(rq, 500, {'error': '$e'});
        } catch (_) {}
      }));

  // Clients for uploads, kept open between files.
  final clients = <String, (HttpClient, List<String>)>{};
  HttpClient clientFor(String fp) {
    final c = clients[fp];
    if (c != null) return c.$1;
    final h = HttpClient(context: SecurityContext(withTrustedRoots: false))
      ..connectionTimeout = const Duration(seconds: 6)
      ..idleTimeout = const Duration(seconds: 20)
      ..badCertificateCallback = (cert, h, p) => sha256.convert(cert.der).toString() == fp;
    clients[fp] = (h, []);
    return h;
  }

  Stream<List<int>> read(String job, _Job j, String path, int offset, void Function(List<int>)? onChunk) async* {
    var pending = 0;
    var last = DateTime.now();
    try {
      await for (final chunk in File(path).openRead(offset)) {
        if (j.canceled) throw _Canceled();
        if (j.gate != null) {
          if (pending > 0) progress(job, pending);
          pending = 0;
          await j.wait();
        }
        if (j.canceled) throw _Canceled();
        onChunk?.call(chunk);
        yield chunk;
        pending += chunk.length;
        final now = DateTime.now();
        if (now.difference(last).inMilliseconds > 100) {
          progress(job, pending);
          pending = 0;
          last = now;
        }
      }
    } finally {
      if (pending > 0) progress(job, pending);
    }
  }

  Future<Map> upload(Map m) async {
    final job = m['job'] as String;
    final j = jobs.putIfAbsent(job, _Job.new);
    if (j.canceled) return {'error': 'canceled', 'canceled': true};
    String? sha;
    final hasher = m['hash'] == true ? sha256.startChunkedConversion(ChunkedConversionSink<Digest>.withCallback((d) => sha = d.single.toString())) : null;
    try {
      final host = m['host'] as String;
      final uri = Uri(scheme: 'https', host: host, port: m['port'] as int, path: '/v1/file', queryParameters: Map<String, String>.from(m['q'] as Map));
      final rq = await clientFor(m['fp'] as String).putUrl(uri).timeout(const Duration(seconds: 10));
      j.request = rq;
      rq.headers.set('x-ft-id', m['self'] as String);
      rq.headers.set('x-ft-key', m['secret'] as String);
      rq.headers.contentType = ContentType.binary;
      rq.contentLength = m['length'] as int;
      await rq.addStream(read(job, j, m['path'] as String, m['offset'] as int, hasher?.add));
      final rs = await rq.close().timeout(const Duration(minutes: 3));
      final text = await utf8.decodeStream(rs);
      hasher?.close();
      Object? body;
      try {
        body = text.isEmpty ? null : jsonDecode(text);
      } catch (_) {
        body = {'error': text};
      }
      return {'status': rs.statusCode, 'body': body, 'sha': sha};
    } on _Canceled {
      j.request?.abort();
      return {'error': 'canceled', 'canceled': true};
    } catch (e) {
      if (j.canceled) return {'error': 'canceled', 'canceled': true};
      return {'error': '$e', 'network': true};
    } finally {
      j.request = null;
    }
  }

  Future<Map> copy(Map m) async {
    final job = m['job'] as String;
    final j = jobs.putIfAbsent(job, _Job.new);
    final done = <int>[], skipped = <int>[];
    final items = (m['items'] as List).cast<Map>();
    try {
      for (var i = 0; i < items.length; i++) {
        final it = items[i];
        final src = it['src'] as String, dst = File(it['dst'] as String);
        final mtime = it['mtime'] as int?;
        if (m['skipIfNewer'] == true && mtime != null && dst.existsSync() && dst.lastModifiedSync().millisecondsSinceEpoch >= mtime) {
          skipped.add(i);
          progress(job, File(src).lengthSync());
          continue;
        }
        if (it['ifMissing'] == true && dst.existsSync()) {
          skipped.add(i);
          progress(job, File(src).lengthSync());
          continue;
        }
        dst.parent.createSync(recursive: true);
        final tmp = File('${dst.path}.ftpart');
        final sink = tmp.openWrite();
        await sink.addStream(read(job, j, src, 0, null));
        await sink.close();
        if (dst.existsSync()) dst.deleteSync();
        tmp.renameSync(dst.path);
        if (mtime != null) {
          try {
            dst.setLastModifiedSync(DateTime.fromMillisecondsSinceEpoch(mtime));
          } catch (_) {}
        }
        done.add(i);
      }
      return {'done': done, 'skipped': skipped};
    } on _Canceled {
      return {'done': done, 'skipped': skipped, 'canceled': true};
    } catch (e) {
      return {'done': done, 'skipped': skipped, 'error': '$e'};
    }
  }

  Future<Map> hashAll(Map m) async {
    final job = m['job'] as String;
    final j = jobs.putIfAbsent(job, _Job.new);
    final out = <String?>[];
    for (final path in (m['paths'] as List).cast<String>()) {
      if (j.canceled) return {'shas': out, 'canceled': true};
      try {
        out.add((await sha256.bind(File(path).openRead()).first).toString());
      } catch (_) {
        out.add(null);
      }
    }
    return {'shas': out};
  }

  rx.listen((m) async {
    m as Map;
    switch (m['op']) {
      case 'answer':
        answers.remove(m['mid'])?.complete(m);
      case 'ctl':
        final j = jobs.putIfAbsent(m['job'] as String, _Job.new);
        switch (m['a']) {
          case 'pause':
            j.gate ??= Completer();
          case 'resume':
            j.gate?.complete();
            j.gate = null;
          case 'cancel':
            j.canceled = true;
            j.gate?.complete();
            j.gate = null;
            j.request?.abort();
        }
      case 'closeClients':
        for (final c in clients.values) {
          c.$1.close(force: true);
        }
        clients.clear();
      case 'upload':
        toMain.send({...await upload(m), 'op': 'reply', 'id': m['id']});
      case 'copy':
        toMain.send({...await copy(m), 'op': 'reply', 'id': m['id']});
      case 'hash':
        toMain.send({...await hashAll(m), 'op': 'reply', 'id': m['id']});
    }
  });

  toMain.send({'op': 'ready', 'port': rx.sendPort, 'bound': server?.port ?? 0, 'error': server == null ? err : null});
}
