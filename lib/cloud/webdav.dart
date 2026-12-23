import 'dart:convert';
import 'dart:io';

import 'package:xml/xml.dart';

import 'provider.dart';

/// WebDAV servers, and Nextcloud and ownCloud (which also have share links and a trash).
class WebDav extends CloudProvider {
  final Uri base;
  final String user;
  final String _password;
  final Http _http;

  /// [address] is what the person typed: the server, or its WebDAV address.
  factory WebDav(String address, String user, String password) => WebDav._(_read(address, user), user, password);
  WebDav._(this.base, this.user, this._password) : _http = Http(base.host);

  static Uri _read(String address, String user) {
    var t = address.trim();
    t = t.replaceFirst(RegExp('^(davs|webdavs)://'), 'https://').replaceFirst(RegExp('^(dav|webdav)://'), 'http://');
    if (!t.contains('://')) t = 'https://$t';
    final u = Uri.tryParse(t);
    if (u == null || u.host.isEmpty || !const {'http', 'https'}.contains(u.scheme)) throw const CloudError('That isn’t an address. Try https://cloud.example.com.');
    var path = u.path.replaceAll(RegExp(r'/+$'), '');
    // Nextcloud's own hint is /remote.php/dav; the files are one level further.
    if (path.endsWith('/remote.php/dav')) path = '$path/files/${Uri.encodeComponent(user)}';
    return Uri(scheme: u.scheme, host: u.host, port: u.hasPort ? u.port : null, path: path.isEmpty ? '/' : path);
  }

  /// Finds the files' address: what was typed, or where Nextcloud keeps them.
  static Future<WebDav> connect(String address, String user, String password) async {
    final first = WebDav(address, user, password);
    try {
      await first.list('');
      return first;
    } on CloudError catch (e) {
      if (e.signIn || e.later || first._nextcloud) {
        first.close();
        rethrow;
      }
      final at = first.base.path == '/' ? '' : first.base.path;
      final next = WebDav._(first.base.replace(path: '$at/remote.php/dav/files/${Uri.encodeComponent(user)}'), user, password);
      first.close();
      try {
        await next.list('');
        return next;
      } on CloudError catch (e2) {
        next.close();
        throw e2.signIn ? e2 : e;
      }
    }
  }

  bool get _nextcloud => base.path.contains('/remote.php/');

  /// The start of a Nextcloud's own pages.
  Uri _page(String path, [Map<String, String>? query]) => base.replace(path: base.path.substring(0, base.path.indexOf('/remote.php/')) + path, queryParameters: query);

  Uri _url(String path, {bool dir = false}) {
    final b = base.path.endsWith('/') ? base.path : '${base.path}/';
    return Uri.parse('${base.scheme}://${base.host}${base.hasPort ? ':${base.port}' : ''}$b${urlPath(path)}${dir && path.isNotEmpty ? '/' : ''}');
  }

  Map<String, String> get _auth => {'authorization': 'Basic ${base64.encode(utf8.encode('$user:$_password'))}'};

  Future<(int, String)> _do(String method, Uri url, {Map<String, String> headers = const {}, String? body}) async {
    final r = await _http.send(method, url, headers: {..._auth, if (body != null) 'content-type': 'application/xml; charset=utf-8', ...headers}, body: body == null ? null : utf8.encode(body));
    return (r.statusCode, await _http.text(r));
  }

  static const _props = '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/><d:getetag/></d:prop></d:propfind>';

  Future<List<RemoteItem>?> _find(String path, String depth, {bool dir = false}) async {
    final (code, text) = await _do('PROPFIND', _url(path, dir: dir), headers: {'depth': depth}, body: _props);
    if (code == 404) return null;
    if (code != 207) throw code == 405 || code == 200 ? CloudError('${base.host} doesn’t offer WebDAV at that address.') : _http.error(code);
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(text);
    } catch (_) {
      throw CloudError('${base.host} answered with something that isn’t WebDAV.');
    }
    final top = Uri.decodeFull(base.path).replaceAll(RegExp(r'/+$'), '');
    final out = <RemoteItem>[];
    for (final r in doc.findAllElements('response', namespaceUri: 'DAV:')) {
      final href = r.findElements('href', namespaceUri: 'DAV:').firstOrNull?.innerText.trim();
      if (href == null) continue;
      String at;
      try {
        at = Uri.decodeComponent(Uri.parse(href).path);
      } catch (_) {
        continue;
      }
      if (!at.startsWith(top)) continue;
      final rel = at.substring(top.length).replaceAll(RegExp(r'^/+|/+$'), '');
      // Never let a server's answer point outside the account's folder.
      if (rel.split('/').any((s) => s == '..' || s == '.')) continue;
      final prop = r.findElements('propstat', namespaceUri: 'DAV:').where((s) => s.getElement('status', namespaceUri: 'DAV:')?.innerText.contains(' 200') ?? true).expand((s) => s.findElements('prop', namespaceUri: 'DAV:')).firstOrNull;
      String? get(String n) => prop?.getElement(n, namespaceUri: 'DAV:')?.innerText;
      final isDir = prop?.getElement('resourcetype', namespaceUri: 'DAV:')?.findElements('collection', namespaceUri: 'DAV:').isNotEmpty ?? false;
      final size = int.tryParse(get('getcontentlength') ?? '') ?? 0;
      final mod = _date(get('getlastmodified'));
      out.add(RemoteItem(rel, isDir: isDir, size: size, modified: mod, tag: get('getetag') ?? '$size-${mod.millisecondsSinceEpoch}'));
    }
    return out;
  }

  static DateTime _date(String? s) {
    try {
      return HttpDate.parse(s ?? '').toLocal();
    } catch (_) {
      return DateTime.fromMillisecondsSinceEpoch(0);
    }
  }

  @override
  Future<CloudAbout> about() async {
    int? used, free;
    try {
      final (code, text) = await _do('PROPFIND', _url(''), headers: {'depth': '0'}, body: '<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:quota-used-bytes/><d:quota-available-bytes/></d:prop></d:propfind>');
      if (code == 207) {
        final d = XmlDocument.parse(text);
        used = int.tryParse(d.findAllElements('quota-used-bytes', namespaceUri: 'DAV:').firstOrNull?.innerText ?? '');
        free = int.tryParse(d.findAllElements('quota-available-bytes', namespaceUri: 'DAV:').firstOrNull?.innerText ?? '');
      }
    } on XmlException {
      // The quota is nice to have.
    }
    // Below zero: "no limit" or "don't know".
    return CloudAbout(who: user.contains('@') ? user : '$user@${base.host}', used: used, total: used != null && free != null && free >= 0 ? used + free : null);
  }

  @override
  Future<List<RemoteItem>> list(String dir) async {
    final l = await _find(dir, '1', dir: true);
    if (l == null) throw const CloudError('That folder isn’t there any more.');
    return l.where((i) => i.path != dir && parentRel(i.path) == dir).toList();
  }

  @override
  Future<RemoteItem?> stat(String path) async => (await _find(path, '0'))?.firstOrNull;

  @override
  Future<void> mkdir(String path) async {
    if (path.isEmpty) return;
    final (code, _) = await _do('MKCOL', _url(path, dir: true));
    if (code == 409) {
      // The folder it goes in is missing too.
      await mkdir(parentRel(path));
      final (again, _) = await _do('MKCOL', _url(path, dir: true));
      if (!Http.ok(again) && again != 405) throw _http.error(again);
      return;
    }
    if (!Http.ok(code) && code != 405) throw _http.error(code);
  }

  @override
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified}) async {
    final size = await from.length();
    Future<int> put() async {
      final r = await _http.send(
        'PUT',
        _url(path),
        headers: {..._auth, 'content-type': 'application/octet-stream', if (modified != null) 'x-oc-mtime': '${modified.millisecondsSinceEpoch ~/ 1000}'},
        stream: w.meter(from.openRead()),
        length: size,
        wait: const Duration(minutes: 5),
      );
      await _http.text(r);
      return r.statusCode;
    }

    // Asked before sending: a missing folder shows only after the whole file went up.
    final parent = parentRel(path);
    if (parent.isNotEmpty && !_known.contains(parent)) {
      if (await stat(parent) == null) await mkdir(parent);
      _known.add(parent);
    }
    final code = await put();
    if (!Http.ok(code)) {
      _known.remove(parent);
      throw _http.error(code);
    }
    final now = await stat(path);
    if (now == null || now.size != size) throw CloudError('${base.host} didn’t keep the whole file.', later: true);
    return now;
  }

  final _known = <String>{};

  @override
  Future<void> download(RemoteItem item, File to, Wire w) async {
    final r = await _http.send('GET', _url(item.path), headers: _auth);
    if (!Http.ok(r.statusCode)) {
      await _http.text(r);
      throw _http.error(r.statusCode);
    }
    await _http.save(r, to, w);
  }

  @override
  Future<void> delete(String path, {required bool dir}) async {
    if (path.isEmpty) throw const CloudError('The whole account can’t be deleted.');
    _known.clear();
    final (code, _) = await _do('DELETE', _url(path, dir: dir));
    if (!Http.ok(code) && code != 404) throw _http.error(code);
  }

  @override
  Future<void> move(String from, String to, {required bool dir}) async {
    _known.clear();
    if (parentRel(to).isNotEmpty) await mkdir(parentRel(to));
    final (code, _) = await _do('MOVE', _url(from, dir: dir), headers: {'destination': '${_url(to, dir: dir)}', 'overwrite': 'F'});
    if (!Http.ok(code)) throw code == 412 ? const CloudError('Something with that name is already there.') : _http.error(code);
  }

  @override
  bool get hasTrash => _nextcloud;
  @override
  bool get canShare => _nextcloud;
  @override
  bool get hasPages => _nextcloud;

  @override
  Future<Uri> shareLink(String path) async {
    if (!_nextcloud) return super.shareLink(path);
    final r = await _http.send(
      'POST',
      _page('/ocs/v2.php/apps/files_sharing/api/v1/shares', {'format': 'json'}),
      headers: {..._auth, 'ocs-apirequest': 'true', 'content-type': 'application/x-www-form-urlencoded'},
      body: utf8.encode(Uri(queryParameters: {'path': '/$path', 'shareType': '3'}).query),
    );
    final text = await _http.text(r);
    try {
      final j = jsonDecode(text) as Map;
      return Uri.parse(((j['ocs'] as Map)['data'] as Map)['url'] as String);
    } catch (_) {
      throw r.statusCode == 403 ? CloudError('${base.host} doesn’t allow share links.') : _http.error(r.statusCode);
    }
  }

  @override
  Future<Uri> webPage(String path, {required bool dir}) async => !_nextcloud ? super.webPage(path, dir: dir) : _page('/index.php/apps/files/', {'dir': '/${dir ? path : parentRel(path)}'});

  @override
  void close() => _http.close();
}
