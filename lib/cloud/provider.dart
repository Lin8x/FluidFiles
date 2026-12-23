import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// What went wrong with a cloud service, in plain words.
class CloudError implements Exception {
  final String message;

  /// The person must sign in again.
  final bool signIn;

  /// It may work later without anyone doing something: the network, a busy server.
  final bool later;
  const CloudError(this.message, {this.signIn = false, this.later = false});
  @override
  String toString() => message;
}

class CloudCanceled implements Exception {
  const CloudCanceled();
}

/// A file or folder in the cloud. [path] is relative to the account's top, with "/" between
/// names and none at either end.
@immutable
class RemoteItem {
  final String path;
  final bool isDir;
  final int size;
  final DateTime modified;

  /// Changes whenever the content does: an ETag, a revision, or the size and date.
  final String tag;

  /// Has no file to download: a Google document, opened in the browser.
  final bool webOnly;
  const RemoteItem(this.path, {this.isDir = false, this.size = 0, required this.modified, this.tag = '', this.webOnly = false});
  String get name => path.substring(path.lastIndexOf('/') + 1);
}

/// Whose account it is and how full it is. Null where the service doesn't say.
class CloudAbout {
  final String? who;
  final int? used, total;
  const CloudAbout({this.who, this.used, this.total});
}

/// Shares a speed limit between everything that goes through it. 0 is no limit.
class Throttle {
  int Function() bytesPerSecond;
  Throttle(this.bytesPerSecond);
  double _free = 0;
  DateTime _at = DateTime.now();

  Future<void> take(int bytes) async {
    final limit = bytesPerSecond();
    if (limit <= 0) return;
    final now = DateTime.now();
    _free = math.min(limit.toDouble(), _free + now.difference(_at).inMicroseconds / 1e6 * limit);
    _at = now;
    _free -= bytes;
    if (_free < 0) await Future<void>.delayed(Duration(microseconds: (-_free / limit * 1e6).round()));
  }
}

/// One transfer as it runs: counts bytes, keeps to the limits, pauses and stops.
class Wire {
  final List<Throttle> limits;
  final void Function(int bytes)? onBytes;
  Wire({this.limits = const [], this.onBytes});

  bool canceled = false;
  Completer<void>? _paused;
  void pause() => _paused ??= Completer();
  void resume() {
    _paused?.complete();
    _paused = null;
  }

  void cancel() {
    canceled = true;
    resume();
  }

  /// Call for every piece that goes by.
  Future<void> count(int bytes) async {
    if (canceled) throw const CloudCanceled();
    for (final l in limits) {
      await l.take(bytes);
    }
    if (_paused case final gate?) await gate.future;
    if (canceled) throw const CloudCanceled();
    onBytes?.call(bytes);
  }

  Stream<List<int>> meter(Stream<List<int>> s) => s.asyncMap((b) async {
    await count(b.length);
    return b;
  });
}

/// A cloud service or server that files can be kept on. Paths are as in [RemoteItem].
/// Everything throws [CloudError] when it doesn't work.
abstract class CloudProvider {
  Future<CloudAbout> about();
  Future<List<RemoteItem>> list(String dir);

  /// The item now, or null when there's none.
  Future<RemoteItem?> stat(String path);

  /// Puts [from] at [path], replacing what's there. Folders on the way are made.
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified});
  Future<void> download(RemoteItem item, File to, Wire w);
  Future<void> mkdir(String path);
  Future<void> delete(String path, {required bool dir});

  /// Fails when something is at [to] already.
  Future<void> move(String from, String to, {required bool dir});

  /// What's deleted can be put back on the service's website.
  bool get hasTrash => false;

  /// Whether [shareLink] and [webPage] do something here.
  bool get canShare => false;
  bool get hasPages => false;
  Future<Uri> shareLink(String path) => throw const CloudError('This service has no share links.');
  Future<Uri> webPage(String path, {required bool dir}) => throw const CloudError('This service has no website for files.');

  void close() {}
}

String joinRel(String a, String b) => a.isEmpty ? b : b.isEmpty ? a : '$a/$b';
String parentRel(String path) => path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';

/// A path safe in a URL, its slashes kept.
String urlPath(String path) => path.split('/').map(Uri.encodeComponent).join('/');

/// HTTP for the providers: errors become [CloudError]s, and nothing waits forever.
class Http {
  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 20)
    ..idleTimeout = const Duration(seconds: 30)
    ..autoUncompress = false
    ..userAgent = 'FluidFiles';
  final String host;
  Http(this.host);

  void close() => client.close(force: true);

  static bool ok(int code) => code >= 200 && code < 300;

  Future<HttpClientResponse> send(String method, Uri url, {Map<String, String> headers = const {}, List<int>? body, Stream<List<int>>? stream, int? length, Duration wait = const Duration(seconds: 60)}) async {
    try {
      final rq = await client.openUrl(method, url);
      // A redirect could send the password somewhere else.
      rq.followRedirects = false;
      headers.forEach((k, v) => rq.headers.set(k, v, preserveHeaderCase: false));
      if (stream != null) {
        rq.contentLength = length ?? -1;
        await rq.addStream(stream);
      } else {
        rq.contentLength = body?.length ?? 0;
        if (body != null) rq.add(body);
      }
      return await rq.close().timeout(wait);
    } on CloudCanceled {
      rethrow;
    } on HandshakeException {
      throw CloudError('$host doesn’t have a certificate this device trusts.');
    } on SocketException catch (e) {
      throw CloudError('$host can’t be reached.${e.osError?.message == null ? '' : ' (${e.osError!.message})'}', later: true);
    } on TimeoutException {
      throw CloudError('$host didn’t answer in time.', later: true);
    } on HttpException {
      throw CloudError('The connection to $host broke.', later: true);
    }
  }

  Future<String> text(HttpClientResponse r) async {
    try {
      return await r.transform(const Utf8Decoder(allowMalformed: true)).join().timeout(const Duration(seconds: 90));
    } on CloudCanceled {
      rethrow;
    } catch (_) {
      throw CloudError('The connection to $host broke.', later: true);
    }
  }

  /// Saves an answer to a file.
  Future<void> save(HttpClientResponse r, File to, Wire w) async {
    final out = to.openWrite();
    try {
      await out.addStream(w.meter(r.timeout(const Duration(seconds: 90))));
      await out.flush();
    } on CloudCanceled {
      rethrow;
    } on FileSystemException {
      rethrow;
    } catch (_) {
      throw CloudError('The connection to $host broke.', later: true);
    } finally {
      try {
        await out.close();
      } catch (_) {}
    }
  }

  /// The usual meaning of an answer that isn't a success.
  CloudError error(int code, [String detail = '']) => switch (code) {
    401 => CloudError('$host doesn’t accept this name or password any more.', signIn: true),
    403 => CloudError('$host doesn’t allow that.${detail.isEmpty ? '' : ' $detail'}'),
    404 || 410 => const CloudError('It isn’t there any more.'),
    409 || 412 => const CloudError('It was changed there in the meantime.', later: true),
    413 => CloudError('That file is too big for $host.'),
    423 => const CloudError('It’s locked there: someone is using it.', later: true),
    429 || 503 => CloudError('$host is busy.', later: true),
    507 => CloudError('$host is full.'),
    >= 500 => CloudError('$host had a problem ($code).', later: true),
    >= 300 && < 400 => CloudError('$host sent us to another address. Check the address.'),
    _ => CloudError('$host said no ($code).${detail.isEmpty ? '' : ' $detail'}'),
  };
}
