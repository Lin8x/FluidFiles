import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:url_launcher/url_launcher.dart';

import 'provider.dart';

/// Services people sign in to in their browser. The app has to be registered with each one;
/// the IDs come with the build (they aren't secret):
///
///   flutter build … --dart-define=FF_GOOGLE_CLIENT_ID=… --dart-define=FF_MS_CLIENT_ID=… \
///     --dart-define=FF_DROPBOX_APP_KEY=…
///
/// Without its ID a service shows as "Coming soon".
enum SignInService {
  google('accounts.google.com', String.fromEnvironment('FF_GOOGLE_CLIENT_ID')),
  microsoft('login.microsoftonline.com', String.fromEnvironment('FF_MS_CLIENT_ID')),
  dropbox('www.dropbox.com', String.fromEnvironment('FF_DROPBOX_APP_KEY'));

  final String host, clientId;
  const SignInService(this.host, this.clientId);
  bool get ready => clientId.isNotEmpty;

  /// Google gives desktop apps a "secret" too, and wants it back; it protects nothing.
  String get _extra => this == google ? const String.fromEnvironment('FF_GOOGLE_CLIENT_SECRET') : '';

  Uri _ask(String back, String challenge, String state) => switch (this) {
    google => Uri.https('accounts.google.com', '/o/oauth2/v2/auth', {
      'client_id': clientId, 'redirect_uri': back, 'response_type': 'code', 'scope': 'https://www.googleapis.com/auth/drive openid email', //
      'code_challenge': challenge, 'code_challenge_method': 'S256', 'state': state, 'access_type': 'offline', 'prompt': 'select_account consent',
    }),
    microsoft => Uri.https('login.microsoftonline.com', '/common/oauth2/v2.0/authorize', {
      'client_id': clientId, 'redirect_uri': back, 'response_type': 'code', 'scope': 'Files.ReadWrite.All User.Read offline_access', //
      'code_challenge': challenge, 'code_challenge_method': 'S256', 'state': state, 'prompt': 'select_account',
    }),
    dropbox => Uri.https('www.dropbox.com', '/oauth2/authorize', {
      'client_id': clientId, 'redirect_uri': back, 'response_type': 'code', 'token_access_type': 'offline', //
      'code_challenge': challenge, 'code_challenge_method': 'S256', 'state': state, 'force_reauthentication': 'false',
    }),
  };

  Uri get _token => switch (this) {
    google => Uri.https('oauth2.googleapis.com', '/token'),
    microsoft => Uri.https('login.microsoftonline.com', '/common/oauth2/v2.0/token'),
    dropbox => Uri.https('api.dropboxapi.com', '/oauth2/token'),
  };
}

/// Android gets the answer through a link only this app opens; set by the window.
Completer<Uri>? _linkBack;

/// A link the system handed to the app: the end of a sign-in, or nothing of ours.
bool finishSignIn(Uri link) {
  final c = _linkBack;
  if (c == null || c.isCompleted || !link.path.endsWith('oauth2redirect')) return false;
  c.complete(link);
  return true;
}

String _random(int bytes) {
  final r = math.Random.secure();
  return base64Url.encode([for (var i = 0; i < bytes; i++) r.nextInt(256)]).replaceAll('=', '');
}

/// Signs in with the browser (OAuth with PKCE). Returns the refresh token to keep.
Future<String> signIn(SignInService s, {Future<void>? giveUp}) async {
  final verifier = _random(48), state = _random(18);
  final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
  final answer = Completer<Uri>();
  HttpServer? server;
  String back;
  if (Platform.isAndroid) {
    back = 'io.github.lin8x.fluidtransfer:/oauth2redirect';
    _linkBack = answer;
  } else {
    // The browser comes back to this computer alone. Dropbox wants the port known beforehand.
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, s == SignInService.dropbox ? 53682 : 0);
    back = s == SignInService.google ? 'http://127.0.0.1:${server.port}' : 'http://localhost:${server.port}/';
    server.listen((rq) async {
      final q = rq.uri.queryParameters, ours = q['state'] == state && (q.containsKey('code') || q.containsKey('error'));
      rq.response
        ..statusCode = ours ? 200 : 404
        ..headers.contentType = ContentType.html
        ..write(ours ? '<!doctype html><title>FluidFiles</title><body style="font:16px system-ui;display:grid;place-items:center;height:90vh;margin:0"><p>${q.containsKey('code') ? 'You’re signed in.' : 'You didn’t sign in.'} You can close this tab and go back to FluidFiles.</p>' : '');
      await rq.response.close();
      if (ours && !answer.isCompleted) answer.complete(rq.uri);
    });
  }
  try {
    if (!await launchUrl(s._ask(back, challenge, state), mode: LaunchMode.externalApplication)) throw const CloudError('Your browser couldn’t be opened.');
    giveUp?.then((_) {
      if (!answer.isCompleted) answer.completeError(const CloudCanceled());
    });
    final got = await answer.future.timeout(const Duration(minutes: 10), onTimeout: () => throw const CloudError('Signing in took too long. Try again.'));
    final q = got.queryParameters;
    if (q['state'] != state) throw const CloudError('That answer didn’t come from this sign-in. Try again.');
    if (q['code'] == null) throw const CloudError('You didn’t sign in.');
    final j = await _tokens(s, {'grant_type': 'authorization_code', 'code': q['code']!, 'redirect_uri': back, 'code_verifier': verifier});
    final keep = j['refresh_token'];
    if (keep is! String) throw CloudError('${s.host} didn’t let FluidFiles stay signed in. Try again.');
    return keep;
  } finally {
    _linkBack = null;
    await server?.close();
  }
}

Future<Map> _tokens(SignInService s, Map<String, String> form) async {
  final http = Http(s._token.host);
  try {
    final body = Uri(queryParameters: {...form, 'client_id': s.clientId, if (s._extra.isNotEmpty) 'client_secret': s._extra}).query;
    final r = await http.send('POST', s._token, headers: {'content-type': 'application/x-www-form-urlencoded'}, body: utf8.encode(body));
    final text = await http.text(r);
    if (r.statusCode == 400 || r.statusCode == 401) throw const CloudError('Your sign-in has ended. Sign in again.', signIn: true);
    if (!Http.ok(r.statusCode)) throw http.error(r.statusCode);
    return jsonDecode(text) as Map;
  } on FormatException {
    throw CloudError('${s.host} gave an answer that makes no sense.', later: true);
  } finally {
    http.close();
  }
}

/// What the three services share: tokens that renew themselves, and JSON.
abstract class _Signed extends CloudProvider {
  final SignInService service;
  String _refresh;

  /// Called when the service gives a new refresh token; the old one stops working.
  final Future<void> Function(String token)? onRefresh;
  final Http _http;
  _Signed(this.service, this._refresh, String host, this.onRefresh) : _http = Http(host);

  String? _access;
  DateTime _until = DateTime(0);
  Future<String>? _renewing;

  Future<String> _bearer() async {
    final a = _access;
    if (a != null && DateTime.now().isBefore(_until)) return a;
    return _renewing ??= () async {
      final j = await _tokens(service, {'grant_type': 'refresh_token', 'refresh_token': _refresh});
      _until = DateTime.now().add(Duration(seconds: ((j['expires_in'] as num?)?.toInt() ?? 3600) - 120));
      if (j['refresh_token'] case final String r when r != _refresh) {
        _refresh = r;
        await onRefresh?.call(r);
      }
      return _access = j['access_token'] as String;
    }().whenComplete(() => _renewing = null);
  }

  Future<HttpClientResponse> _raw(String method, Uri url, {Map<String, String> headers = const {}, List<int>? body, Stream<List<int>>? stream, int? length}) async {
    for (var i = 0; ; i++) {
      final r = await _http.send(method, url, headers: {'authorization': 'Bearer ${await _bearer()}', ...headers}, body: body, stream: stream, length: length, wait: const Duration(minutes: 5));
      if (r.statusCode == 401 && i == 0 && stream == null) {
        await _http.text(r);
        _access = null;
        continue;
      }
      return r;
    }
  }

  Future<dynamic> _json(String method, Uri url, {Object? body, Map<String, String> headers = const {}}) async {
    final r = await _raw(method, url, headers: {if (body != null) 'content-type': 'application/json', ...headers}, body: body == null ? null : utf8.encode(jsonEncode(body)));
    final text = await _http.text(r);
    if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, text);
    return text.isEmpty ? null : jsonDecode(text);
  }

  CloudError _fail(int code, String text) {
    if (code == 401) return const CloudError('Your sign-in has ended. Sign in again.', signIn: true);
    if (RegExp('quota|insufficient_space|storageQuotaExceeded', caseSensitive: false).hasMatch(text) && code != 429) return const CloudError('Your cloud storage is full.');
    if (RegExp('rateLimit|too_many', caseSensitive: false).hasMatch(text)) return const CloudError('The service is busy.', later: true);
    return _http.error(code);
  }

  @override
  bool get hasTrash => true;
  @override
  bool get canShare => true;
  @override
  bool get hasPages => true;
  @override
  void close() => _http.close();

  Future<void> _get(Uri url, File to, Wire w, {Map<String, String> headers = const {}, bool plain = false}) async {
    var r = plain ? await _http.send('GET', url) : await _raw('GET', url, headers: headers);
    // The file itself is often at another address, which mustn't get our token.
    for (var i = 0; i < 3 && r.isRedirect; i++) {
      final at = r.headers.value('location');
      await _http.text(r);
      if (at == null) break;
      final next = url.resolve(at);
      if (next.scheme != 'https') throw const CloudError('The service sent us somewhere that isn’t safe.');
      r = await _http.send('GET', next);
    }
    if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, await _http.text(r));
    await _http.save(r, to, w);
  }
}

/// Google Drive. Google finds things by ID, not by path, so the IDs of folders are remembered.
class GoogleDrive extends _Signed {
  GoogleDrive(String refresh, {Future<void> Function(String)? onRefresh}) : super(SignInService.google, refresh, 'www.googleapis.com', onRefresh);

  static const _folder = 'application/vnd.google-apps.folder';
  static const _fields = 'id,name,mimeType,size,modifiedTime,md5Checksum,version,webViewLink';
  final _ids = <String, String>{'': 'root'};

  Uri _u(String path, [Map<String, String> q = const {}]) => Uri.https('www.googleapis.com', path, {'supportsAllDrives': 'true', ...q});

  RemoteItem _item(String dir, Map j) {
    final mime = '${j['mimeType']}', path = joinRel(dir, '${j['name']}'.replaceAll('/', '∕'));
    _ids[path] = j['id'];
    final web = mime.startsWith('application/vnd.google-apps.') && mime != _folder;
    return RemoteItem(path, isDir: mime == _folder, size: int.tryParse('${j['size']}') ?? 0, modified: DateTime.tryParse('${j['modifiedTime']}')?.toLocal() ?? DateTime(1970), tag: '${j['md5Checksum'] ?? j['version'] ?? ''}', webOnly: web);
  }

  @override
  Future<List<RemoteItem>> list(String dir) async {
    final id = await _id(dir);
    if (id == null) throw const CloudError('That folder isn’t there any more.');
    final out = <String, RemoteItem>{};
    String? page;
    do {
      final j = await _json('GET', _u('/drive/v3/files', {'q': "'$id' in parents and trashed = false", 'fields': 'nextPageToken,files($_fields)', 'pageSize': '1000', 'includeItemsFromAllDrives': 'true', 'pageToken': ?page})) as Map;
      for (final f in j['files'] as List) {
        final path = joinRel(dir, '${(f as Map)['name']}'.replaceAll('/', '∕')), had = _ids[path], old = out[path];
        final i = _item(dir, f);
        // Google allows two files with one name; a folder on disk doesn't. The newest shows.
        if (old == null || i.modified.isAfter(old.modified)) {
          out[path] = i;
        } else {
          _ids[path] = had!;
        }
      }
      page = j['nextPageToken'];
    } while (page != null);
    return out.values.toList();
  }

  Future<Map?> _child(String parent, String name) async {
    final safe = name.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
    final j = await _json('GET', _u('/drive/v3/files', {'q': "'$parent' in parents and name = '$safe' and trashed = false", 'fields': 'files($_fields)', 'orderBy': 'modifiedTime desc', 'pageSize': '1', 'includeItemsFromAllDrives': 'true'})) as Map;
    return (j['files'] as List).firstOrNull as Map?;
  }

  Future<String?> _id(String path) async {
    if (_ids[path] case final id?) return id;
    final up = await _id(parentRel(path));
    if (up == null) return null;
    final f = await _child(up, path.substring(path.lastIndexOf('/') + 1));
    return f == null ? null : _ids[path] = f['id'];
  }

  void _forget(String path) => _ids.removeWhere((k, _) => k == path || k.startsWith('$path/'));

  @override
  Future<RemoteItem?> stat(String path) async {
    final up = await _id(parentRel(path));
    if (up == null) return null;
    final f = await _child(up, path.substring(path.lastIndexOf('/') + 1));
    if (f == null) {
      _forget(path);
      return null;
    }
    return _item(parentRel(path), f);
  }

  @override
  Future<CloudAbout> about() async {
    final j = await _json('GET', _u('/drive/v3/about', {'fields': 'user(emailAddress),storageQuota(limit,usage)'})) as Map;
    final q = j['storageQuota'] as Map? ?? const {};
    return CloudAbout(who: (j['user'] as Map?)?['emailAddress'], used: int.tryParse('${q['usage']}'), total: int.tryParse('${q['limit']}'));
  }

  @override
  Future<void> mkdir(String path) async {
    if (path.isEmpty || await _id(path) != null) return;
    await mkdir(parentRel(path));
    final j = await _json('POST', _u('/drive/v3/files', {'fields': 'id'}), body: {'name': path.substring(path.lastIndexOf('/') + 1), 'mimeType': _folder, 'parents': [await _id(parentRel(path))]}) as Map;
    _ids[path] = j['id'];
  }

  @override
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified}) async {
    await mkdir(parentRel(path));
    final size = await from.length(), old = await stat(path);
    final meta = {if (old == null) 'name': path.substring(path.lastIndexOf('/') + 1), if (old == null) 'parents': [await _id(parentRel(path))], if (modified != null) 'modifiedTime': modified.toUtc().toIso8601String()};
    final start = await _raw(old == null ? 'POST' : 'PATCH', _u('/upload/drive/v3/files${old == null ? '' : '/${_ids[path]}'}', {'uploadType': 'resumable', 'fields': _fields}), headers: {'content-type': 'application/json', 'x-upload-content-length': '$size'}, body: utf8.encode(jsonEncode(meta)));
    final text = await _http.text(start), at = start.headers.value('location');
    if (!Http.ok(start.statusCode) || at == null) throw _fail(start.statusCode, text);
    final r = await _http.send('PUT', Uri.parse(at), stream: w.meter(from.openRead()), length: size, wait: const Duration(minutes: 5));
    final done = await _http.text(r);
    if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, done);
    return _item(parentRel(path), jsonDecode(done) as Map);
  }

  @override
  Future<void> download(RemoteItem item, File to, Wire w) async {
    if (item.webOnly) throw const CloudError('That’s a Google document. It opens in the browser.');
    final id = await _id(item.path);
    if (id == null) throw const CloudError('It isn’t there any more.');
    await _get(_u('/drive/v3/files/$id', {'alt': 'media'}), to, w);
  }

  @override
  Future<void> delete(String path, {required bool dir}) async {
    if (path.isEmpty) throw const CloudError('The whole account can’t be deleted.');
    _forget(path);
    final id = await _id(path);
    if (id == null) return;
    await _json('PATCH', _u('/drive/v3/files/$id'), body: {'trashed': true});
    _forget(path);
  }

  @override
  Future<void> move(String from, String to, {required bool dir}) async {
    if (await stat(to) != null) throw const CloudError('Something with that name is already there.');
    await mkdir(parentRel(to));
    final id = await _id(from), a = await _id(parentRel(from)), b = await _id(parentRel(to));
    if (id == null || a == null || b == null) throw const CloudError('It isn’t there any more.');
    await _json('PATCH', _u('/drive/v3/files/$id', {if (a != b) 'addParents': b, if (a != b) 'removeParents': a}), body: {'name': to.substring(to.lastIndexOf('/') + 1)});
    _forget(from);
  }

  @override
  Future<Uri> shareLink(String path) async {
    final id = await _id(path);
    await _json('POST', _u('/drive/v3/files/$id/permissions'), body: {'role': 'reader', 'type': 'anyone'});
    return Uri.parse((await _json('GET', _u('/drive/v3/files/$id', {'fields': 'webViewLink'})) as Map)['webViewLink']);
  }

  @override
  Future<Uri> webPage(String path, {required bool dir}) async => Uri.parse((await _json('GET', _u('/drive/v3/files/${await _id(path)}', {'fields': 'webViewLink'})) as Map)['webViewLink']);
}

/// OneDrive, personal and work, through Microsoft Graph.
class OneDrive extends _Signed {
  OneDrive(String refresh, {Future<void> Function(String)? onRefresh}) : super(SignInService.microsoft, refresh, 'graph.microsoft.com', onRefresh);

  Uri _u(String path, [String after = '', Map<String, String>? q]) =>
      Uri.parse('https://graph.microsoft.com/v1.0/me/drive/root${path.isEmpty ? (after.isEmpty ? '' : '/$after') : ':/${urlPath(path)}${after.isEmpty ? '' : ':/$after'}'}').replace(queryParameters: q);

  static RemoteItem _item(String dir, Map j) => RemoteItem(
    joinRel(dir, j['name']),
    isDir: j['folder'] != null,
    size: j['folder'] != null ? 0 : (j['size'] as num?)?.toInt() ?? 0,
    modified: DateTime.tryParse('${(j['fileSystemInfo'] as Map?)?['lastModifiedDateTime'] ?? j['lastModifiedDateTime']}')?.toLocal() ?? DateTime(1970),
    tag: '${j['cTag'] ?? j['eTag'] ?? ''}',
    webOnly: (j['package'] as Map?)?['type'] == 'oneNote',
  );

  @override
  Future<CloudAbout> about() async {
    final me = await _json('GET', Uri.https('graph.microsoft.com', '/v1.0/me')) as Map, d = await _json('GET', Uri.https('graph.microsoft.com', '/v1.0/me/drive')) as Map;
    final q = d['quota'] as Map? ?? const {};
    return CloudAbout(who: me['mail'] ?? me['userPrincipalName'], used: (q['used'] as num?)?.toInt(), total: (q['total'] as num?)?.toInt());
  }

  @override
  Future<List<RemoteItem>> list(String dir) async {
    final out = <RemoteItem>[];
    Uri? next = _u(dir, 'children', {r'$top': '500'});
    while (next != null) {
      final j = await _json('GET', next) as Map;
      out.addAll([for (final f in j['value'] as List) _item(dir, f as Map)]);
      next = j['@odata.nextLink'] == null ? null : Uri.parse(j['@odata.nextLink']);
      if (next != null && next.host != 'graph.microsoft.com') break;
    }
    return out;
  }

  @override
  Future<RemoteItem?> stat(String path) async {
    final r = await _raw('GET', _u(path));
    final text = await _http.text(r);
    if (r.statusCode == 404) return null;
    if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, text);
    return _item(parentRel(path), jsonDecode(text) as Map);
  }

  @override
  Future<void> mkdir(String path) async {
    if (path.isEmpty || await stat(path) != null) return;
    await mkdir(parentRel(path));
    try {
      await _json('POST', _u(parentRel(path), 'children'), body: {'name': path.substring(path.lastIndexOf('/') + 1), 'folder': {}, '@microsoft.graph.conflictBehavior': 'fail'});
    } on CloudError {
      if (await stat(path) == null) rethrow;
    }
  }

  @override
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified}) async {
    final size = await from.length();
    if (size == 0) {
      // An upload session can't be empty.
      return _item(parentRel(path), await _json('PUT', _u(path, 'content'), headers: {'content-type': 'application/octet-stream'}) as Map);
    }
    final s = await _json('POST', _u(path, 'createUploadSession'), body: {
      'item': {'@microsoft.graph.conflictBehavior': 'replace', if (modified != null) 'fileSystemInfo': {'lastModifiedDateTime': modified.toUtc().toIso8601String()}},
    }) as Map;
    final to = Uri.parse(s['uploadUrl']);
    // Pieces have to be a multiple of 320 KB.
    const part = 327680 * 32;
    for (var at = 0; ; at += part) {
      final end = math.min(size, at + part);
      final r = await _http.send('PUT', to, headers: {'content-range': 'bytes $at-${end - 1}/$size'}, stream: w.meter(from.openRead(at, end)), length: end - at, wait: const Duration(minutes: 5));
      final text = await _http.text(r);
      if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, text);
      if (end == size) return _item(parentRel(path), jsonDecode(text) as Map);
    }
  }

  @override
  Future<void> download(RemoteItem item, File to, Wire w) => _get(_u(item.path, 'content'), to, w);

  @override
  Future<void> delete(String path, {required bool dir}) async {
    if (path.isEmpty) throw const CloudError('The whole account can’t be deleted.');
    final r = await _raw('DELETE', _u(path));
    final text = await _http.text(r);
    if (!Http.ok(r.statusCode) && r.statusCode != 404) throw _fail(r.statusCode, text);
  }

  @override
  Future<void> move(String from, String to, {required bool dir}) async {
    await mkdir(parentRel(to));
    final up = parentRel(to);
    await _json('PATCH', _u(from), body: {'name': to.substring(to.lastIndexOf('/') + 1), if (parentRel(from) != up) 'parentReference': {'path': '/drive/root:${up.isEmpty ? '' : '/$up'}'}});
  }

  @override
  Future<Uri> shareLink(String path) async => Uri.parse((((await _json('POST', _u(path, 'createLink'), body: {'type': 'view', 'scope': 'anonymous'})) as Map)['link'] as Map)['webUrl']);

  @override
  Future<Uri> webPage(String path, {required bool dir}) async => Uri.parse(((await _json('GET', _u(path))) as Map)['webUrl']);
}

/// Dropbox.
class Dropbox extends _Signed {
  Dropbox(String refresh, {Future<void> Function(String)? onRefresh}) : super(SignInService.dropbox, refresh, 'api.dropboxapi.com', onRefresh);

  Future<dynamic> _call(String what, [Object? body]) => _json('POST', Uri.https('api.dropboxapi.com', '/2/$what'), body: body);
  static String _at(String path) => path.isEmpty ? '' : '/$path';

  static RemoteItem _item(String dir, Map j) => RemoteItem(
    joinRel(dir, j['name']),
    isDir: j['.tag'] == 'folder',
    size: (j['size'] as num?)?.toInt() ?? 0,
    modified: DateTime.tryParse('${j['client_modified']}')?.toLocal() ?? DateTime(1970),
    tag: '${j['rev'] ?? ''}',
    webOnly: j['is_downloadable'] == false,
  );

  /// Arguments go in a header, which holds only plain letters.
  static String _arg(Object o) => jsonEncode(o).replaceAllMapped(RegExp(r'[\u007f-￿]'), (m) => '\\u${m[0]!.codeUnitAt(0).toRadixString(16).padLeft(4, '0')}');

  @override
  Future<CloudAbout> about() async {
    final me = await _call('users/get_current_account') as Map, q = await _call('users/get_space_usage') as Map;
    return CloudAbout(who: me['email'], used: (q['used'] as num?)?.toInt(), total: ((q['allocation'] as Map?)?['allocated'] as num?)?.toInt());
  }

  @override
  Future<List<RemoteItem>> list(String dir) async {
    var j = await _call('files/list_folder', {'path': _at(dir), 'limit': 2000}) as Map;
    final out = <RemoteItem>[];
    while (true) {
      out.addAll([for (final f in j['entries'] as List) if ((f as Map)['.tag'] != 'deleted') _item(dir, f)]);
      if (j['has_more'] != true) return out;
      j = await _call('files/list_folder/continue', {'cursor': j['cursor']}) as Map;
    }
  }

  @override
  Future<RemoteItem?> stat(String path) async {
    final r = await _raw('POST', Uri.https('api.dropboxapi.com', '/2/files/get_metadata'), headers: {'content-type': 'application/json'}, body: utf8.encode(jsonEncode({'path': _at(path)})));
    final text = await _http.text(r);
    if (r.statusCode == 409 && text.contains('not_found')) return null;
    if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, text);
    return _item(parentRel(path), jsonDecode(text) as Map);
  }

  @override
  Future<void> mkdir(String path) async {
    if (path.isEmpty || await stat(path) != null) return;
    await _call('files/create_folder_v2', {'path': _at(path)});
  }

  Future<Map?> _content(String what, Object arg, Stream<List<int>> data, int length) async {
    final r = await _raw('POST', Uri.https('content.dropboxapi.com', '/2/files/$what'), headers: {'dropbox-api-arg': _arg(arg), 'content-type': 'application/octet-stream'}, stream: data, length: length);
    final text = await _http.text(r);
    if (!Http.ok(r.statusCode)) throw _fail(r.statusCode, text);
    return text.isEmpty || text == 'null' ? null : jsonDecode(text) as Map;
  }

  @override
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified}) async {
    final size = await from.length();
    final commit = {'path': _at(path), 'mode': 'overwrite', 'mute': true, if (modified != null) 'client_modified': '${modified.toUtc().toIso8601String().split('.').first}Z'};
    const part = 32 << 20;
    if (size <= part) return _item(parentRel(path), (await _content('upload', commit, w.meter(from.openRead()), size))!);
    final id = (await _content('upload_session/start', {'close': false}, w.meter(from.openRead(0, part)), part))!['session_id'];
    var at = part;
    while (size - at > part) {
      await _content('upload_session/append_v2', {'cursor': {'session_id': id, 'offset': at}, 'close': false}, w.meter(from.openRead(at, at + part)), part);
      at += part;
    }
    return _item(parentRel(path), (await _content('upload_session/finish', {'cursor': {'session_id': id, 'offset': at}, 'commit': commit}, w.meter(from.openRead(at)), size - at))!);
  }

  @override
  Future<void> download(RemoteItem item, File to, Wire w) => _get(Uri.https('content.dropboxapi.com', '/2/files/download'), to, w, headers: {'dropbox-api-arg': _arg({'path': _at(item.path)})});

  @override
  Future<void> delete(String path, {required bool dir}) async {
    if (path.isEmpty) throw const CloudError('The whole account can’t be deleted.');
    if (await stat(path) != null) await _call('files/delete_v2', {'path': _at(path)});
  }

  @override
  Future<void> move(String from, String to, {required bool dir}) => _call('files/move_v2', {'from_path': _at(from), 'to_path': _at(to), 'autorename': false});

  @override
  Future<Uri> shareLink(String path) async {
    final had = await _call('sharing/list_shared_links', {'path': _at(path), 'direct_only': true}) as Map;
    final l = (had['links'] as List).firstOrNull as Map? ?? await _call('sharing/create_shared_link_with_settings', {'path': _at(path)}) as Map;
    return Uri.parse(l['url']);
  }

  @override
  Future<Uri> webPage(String path, {required bool dir}) async => Uri.parse('https://www.dropbox.com/home/${urlPath(dir ? path : parentRel(path))}');
}
