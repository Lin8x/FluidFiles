import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'provider.dart';

/// Servers reached over SSH. The system's own ssh makes the connection, so keys, the agent
/// and ~/.ssh/config work as they do in a terminal; the files go through SFTP version 3.
class Sftp extends CloudProvider {
  final String host, user, root;
  final int port;
  final String? _password;

  /// A folder only this user can read, for the little script that hands ssh the password.
  final String privateDir;
  Sftp({required this.host, required this.user, this.port = 22, String root = '', this._password, required this.privateDir}) : root = root.replaceAll(RegExp(r'/+$'), '') {
    // Nothing here may look like an option to ssh.
    if (host.isEmpty || host.startsWith('-') || !RegExp(r'^[\w.\-\[\]:]+$', unicode: true).hasMatch(host)) throw const CloudError('That server name has characters it can’t have.');
    if (user.startsWith('-') || RegExp(r'[\s@]').hasMatch(user)) throw const CloudError('That user name has characters it can’t have.');
  }

  /// Reads sftp://me@server:22/folder, or me@server.
  static ({String host, String? user, int port, String root}) read(String text) {
    final m = RegExp(r'^(?:(?:sftp|ssh)://)?(?:([^@/\s]+)@)?(\[[0-9a-fA-F:]+\]|[^/:@\s]+)(?::(\d{1,5}))?(/.*)?$').firstMatch(text.trim());
    if (m == null) throw const CloudError('That isn’t an address. Try sftp://me@server.');
    return (host: m[2]!, user: m[1]?.split(':').first, port: int.parse(m[3] ?? '22'), root: m[4] ?? '');
  }

  _Channel? _ch;
  Future<_Channel>? _opening;

  Future<_Channel> _open() async {
    final c = _ch;
    if (c != null && !c.dead) return c;
    return _opening ??= _connect().whenComplete(() => _opening = null);
  }

  Future<_Channel> _connect() async {
    final env = <String, String>{};
    if (_password != null) {
      // ssh asks this script for the password. It's in the environment of ssh alone, never on
      // the command line or on disk.
      final ask = File(p.join(privateDir, Platform.isWindows ? 'ask.cmd' : 'ask.sh'));
      await ask.writeAsString(Platform.isWindows ? '@echo off\r\nsetlocal EnableDelayedExpansion\r\necho(!FF_SSH_ANSWER!\r\n' : '#!/bin/sh\nprintf \'%s\\n\' "\$FF_SSH_ANSWER"\n');
      if (!Platform.isWindows) await Process.run('chmod', ['700', ask.path]);
      env.addAll({'SSH_ASKPASS': ask.path, 'SSH_ASKPASS_REQUIRE': 'force', 'DISPLAY': Platform.environment['DISPLAY'] ?? ':0', 'FF_SSH_ANSWER': _password});
    }
    final Process proc;
    try {
      proc = await Process.start('ssh', [
        '-p', '$port', '-T', //
        '-o', 'BatchMode=${_password == null ? 'yes' : 'no'}',
        '-o', 'NumberOfPasswordPrompts=1',
        // A new server is remembered; one whose key changed is refused.
        '-o', 'StrictHostKeyChecking=accept-new',
        '-o', 'ConnectTimeout=20', '-o', 'ServerAliveInterval=20', '-o', 'ServerAliveCountMax=3',
        if (user.isNotEmpty) ...['-l', user],
        '-s', '--', host.replaceAll(RegExp(r'[\[\]]'), ''), 'sftp',
      ], environment: env);
    } on ProcessException {
      throw const CloudError('This device has no ssh. Install OpenSSH to use SFTP servers.');
    }
    final c = _Channel(proc, _why);
    await c.hello();
    return _ch = c;
  }

  CloudError _why(String err) {
    final l = err.toLowerCase();
    if (l.contains('identification has changed') || l.contains('host key verification failed')) return CloudError('$host isn’t the server it was before: its key changed. If that’s right, remove the old key with ssh-keygen -R $host.');
    if (l.contains('permission denied') || l.contains('too many authentication')) return CloudError(_password == null ? '$host wants a password, or a key this device doesn’t have.' : 'That name or password isn’t right.', signIn: true);
    if (l.contains('subsystem request failed')) return CloudError('$host doesn’t offer SFTP.');
    if (RegExp('could not resolve|no route|timed out|refused|unreachable|reset|closed').hasMatch(l)) return CloudError('$host can’t be reached.', later: true);
    return CloudError('The connection to $host broke.${err.trim().isEmpty ? '' : ' (${err.trim().split('\n').last})'}', later: true);
  }

  String? _home;
  Future<String> _at(String path) async {
    final c = await _open();
    // Without a folder of its own it's the home folder on the server.
    final top = root.isNotEmpty ? root : _home ??= await c.realPath('.');
    return path.isEmpty ? (top.isEmpty ? '/' : top) : '$top/$path';
  }

  @override
  Future<CloudAbout> about() async {
    final c = await _open();
    final at = await _at('');
    final st = await c.stat(at);
    if (st == null || !st.isDir) throw CloudError('There’s no folder “$at” on $host.');
    final v = await c.space(at);
    return CloudAbout(who: user.isEmpty ? host : '$user@$host', used: v?.$1, total: v?.$2);
  }

  static RemoteItem _item(String path, _Attr a) => RemoteItem(path, isDir: a.isDir, size: a.isDir ? 0 : a.size, modified: DateTime.fromMillisecondsSinceEpoch(a.mtime * 1000), tag: '${a.size}-${a.mtime}');

  @override
  Future<List<RemoteItem>> list(String dir) async {
    final c = await _open(), at = await _at(dir);
    final out = <RemoteItem>[];
    for (final (name, a) in await c.readDir(at)) {
      if (name == '.' || name == '..' || name.contains('/')) continue;
      // A link counts as what it points to; one that points nowhere doesn't count.
      final real = a.isLink ? await c.stat('$at/$name') : a;
      if (real != null && (real.isDir || real.isFile)) out.add(_item(joinRel(dir, name), real));
    }
    return out;
  }

  @override
  Future<RemoteItem?> stat(String path) async {
    final a = await (await _open()).stat(await _at(path));
    return a == null ? null : _item(path, a);
  }

  @override
  Future<void> mkdir(String path) async {
    final c = await _open();
    var at = '';
    for (final part in path.split('/')) {
      at = joinRel(at, part);
      final full = await _at(at);
      final st = await c.stat(full);
      if (st == null) await c.mkdir(full);
      if (st != null && !st.isDir) throw CloudError('“$at” is a file there, not a folder.');
    }
  }

  @override
  Future<RemoteItem> upload(String path, File from, Wire w, {DateTime? modified}) async {
    final c = await _open();
    if (parentRel(path).isNotEmpty) await mkdir(parentRel(path));
    final full = await _at(path), tmp = '$full.ffpart', size = await from.length();
    // Whoever reads the file there sees the old one until the new one is whole.
    try {
      await c.write(tmp, from, w);
      final st = await c.stat(tmp);
      if (st?.size != size) throw CloudError('$host didn’t keep the whole file.', later: true);
      if (modified != null) await c.setTime(tmp, modified.millisecondsSinceEpoch ~/ 1000);
      await c.replace(tmp, full);
    } catch (_) {
      if (!c.dead) await c.remove(tmp).catchError((_) {});
      rethrow;
    }
    return (await stat(path))!;
  }

  @override
  Future<void> download(RemoteItem item, File to, Wire w) async => (await _open()).read(await _at(item.path), to, w);

  @override
  Future<void> delete(String path, {required bool dir}) async {
    if (path.isEmpty) throw const CloudError('The whole account can’t be deleted.');
    final c = await _open(), full = await _at(path);
    if (!dir) return c.remove(full);
    Future<void> clear(String at) async {
      for (final (name, a) in await c.readDir(at)) {
        if (name == '.' || name == '..') continue;
        // A link is removed, not followed.
        a.isDir ? await clear('$at/$name') : await c.remove('$at/$name');
      }
      await c.rmdir(at);
    }

    if (await c.stat(full) != null) await clear(full);
  }

  @override
  Future<void> move(String from, String to, {required bool dir}) async {
    final c = await _open(), dest = await _at(to);
    if (await c.stat(dest) != null) throw const CloudError('Something with that name is already there.');
    if (parentRel(to).isNotEmpty) await mkdir(parentRel(to));
    await c.rename(await _at(from), dest);
  }

  @override
  void close() => _ch?.kill();
}

class _Attr {
  final int size, mode, mtime;
  const _Attr(this.size, this.mode, this.mtime);
  bool get isDir => mode & 0xF000 == 0x4000;
  bool get isLink => mode & 0xF000 == 0xA000;
  bool get isFile => mode & 0xF000 == 0x8000 || mode == 0;
}

/// Builds and reads the protocol's packets.
class _W {
  final b = BytesBuilder();
  void u8(int v) => b.addByte(v);
  void u32(int v) => b.add([v >> 24 & 255, v >> 16 & 255, v >> 8 & 255, v & 255]);
  void u64(int v) {
    u32(v >> 32 & 0xFFFFFFFF);
    u32(v & 0xFFFFFFFF);
  }

  void bytes(List<int> v) {
    u32(v.length);
    b.add(v);
  }

  void str(String s) => bytes(utf8.encode(s));
}

class _R {
  final Uint8List d;
  final ByteData _v;
  int at = 0;
  _R(this.d) : _v = ByteData.sublistView(d);
  int u8() => d[at++];
  int u32() {
    final v = _v.getUint32(at);
    at += 4;
    return v;
  }

  int u64() {
    final v = _v.getUint64(at);
    at += 8;
    return v;
  }

  Uint8List bytes() {
    final n = u32();
    final v = Uint8List.sublistView(d, at, at + n);
    at += n;
    return v;
  }

  String str() => utf8.decode(bytes(), allowMalformed: true);

  _Attr attrs() {
    final f = u32();
    var size = 0, mode = 0, mtime = 0;
    if (f & 1 != 0) size = u64();
    if (f & 2 != 0) at += 8;
    if (f & 4 != 0) mode = u32();
    if (f & 8 != 0) {
      at += 4;
      mtime = u32();
    }
    if (f & 0x80000000 != 0) {
      for (var n = u32(); n > 0; n--) {
        bytes();
        bytes();
      }
    }
    return _Attr(size, mode, mtime);
  }
}

class _Status implements Exception {
  final int code;
  final String message;
  _Status(this.code, this.message);
}

/// One SFTP session: requests go out numbered, answers come back in any order.
class _Channel {
  final Process proc;
  final CloudError Function(String err) why;
  final _err = StringBuffer();
  final _wait = <int, Completer<_R>>{};
  final _hello = Completer<void>();
  final _ext = <String>{};
  int _id = 0;
  bool dead = false;
  Uint8List _buf = Uint8List(0);

  _Channel(this.proc, this.why) {
    proc.stderr.transform(const Utf8Decoder(allowMalformed: true)).listen((s) => _err.length < 4000 ? _err.write(s) : null, onError: (_) {});
    proc.stdin.done.catchError((_) {});
    proc.stdout.listen(_onData, onDone: _onDone, onError: (_) => _onDone());
  }

  Future<void> _onDone() async {
    if (dead) return;
    dead = true;
    // What it complained about may come just after.
    await proc.exitCode.timeout(const Duration(seconds: 3), onTimeout: () => -1);
    final e = why('$_err');
    if (!_hello.isCompleted) _hello.completeError(e);
    for (final c in _wait.values) {
      c.completeError(e);
    }
    _wait.clear();
  }

  void _onData(List<int> d) {
    _buf = _buf.isEmpty ? Uint8List.fromList(d) : (BytesBuilder(copy: false)..add(_buf)..add(d)).takeBytes();
    var at = 0;
    final v = ByteData.sublistView(_buf);
    while (_buf.length - at >= 4) {
      final n = v.getUint32(at);
      // Not SFTP: a server that prints a greeting first.
      if (n > 1 << 20) {
        _err.write('subsystem request failed');
        proc.kill();
        return;
      }
      if (_buf.length - at - 4 < n) break;
      _packet(Uint8List.sublistView(_buf, at + 4, at + 4 + n));
      at += 4 + n;
    }
    if (at > 0) _buf = _buf.sublist(at);
  }

  void _packet(Uint8List d) {
    final r = _R(d), type = r.u8();
    if (type == 2) {
      r.u32();
      while (r.at < d.length) {
        _ext.add(r.str());
        r.bytes();
      }
      if (!_hello.isCompleted) _hello.complete();
      return;
    }
    final c = _wait.remove(r.u32());
    if (c == null) return;
    if (type == 101) {
      final code = r.u32();
      final msg = r.at < d.length ? r.str() : '';
      code == 0 ? c.complete(r) : c.completeError(_Status(code, msg));
    } else {
      c.complete(r);
    }
  }

  void _put(int type, List<int> body) {
    final w = _W()
      ..u32(body.length + 1)
      ..u8(type)
      ..b.add(body);
    try {
      proc.stdin.add(w.b.takeBytes());
    } catch (_) {}
  }

  Future<void> hello() {
    _put(1, (_W()..u32(3)).b.takeBytes());
    return _hello.future.timeout(const Duration(seconds: 40), onTimeout: () {
      kill();
      throw why('timed out');
    });
  }

  Future<_R> _ask(int type, void Function(_W w) fill) {
    if (dead) return Future.error(why('$_err'));
    final id = ++_id, c = _wait[id] = Completer<_R>();
    final w = _W()..u32(id);
    fill(w);
    _put(type, w.b.takeBytes());
    return c.future.timeout(const Duration(seconds: 90), onTimeout: () {
      _wait.remove(id);
      kill();
      throw why('timed out');
    });
  }

  Future<T> _do<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on _Status catch (s) {
      throw switch (s.code) {
        2 => const CloudError('It isn’t there any more.'),
        3 => const CloudError('The server doesn’t allow that.'),
        _ => CloudError(RegExp('space|quota', caseSensitive: false).hasMatch(s.message) ? 'The server is full.' : 'The server said no. ${s.message}'),
      };
    }
  }

  Future<String> realPath(String x) => _do(() async => ((await _ask(16, (w) => w.str(x)))..u32()).str());

  Future<_Attr?> stat(String x) => _do(() async {
    try {
      return (await _ask(17, (w) => w.str(x))).attrs();
    } on _Status catch (s) {
      if (s.code == 2) return null;
      rethrow;
    }
  });

  /// (used, total), when the server knows how to say.
  Future<(int, int)?> space(String x) async {
    if (!_ext.contains('statvfs@openssh.com')) return null;
    try {
      final r = await _ask(200, (w) => w
        ..str('statvfs@openssh.com')
        ..str(x));
      r.u64();
      final frag = r.u64(), blocks = r.u64(), free = r.u64();
      return ((blocks - free) * frag, blocks * frag);
    } on _Status {
      return null;
    }
  }

  Future<List<(String, _Attr)>> readDir(String x) => _do(() async {
    final h = (await _ask(11, (w) => w.str(x))).bytes();
    final out = <(String, _Attr)>[];
    try {
      while (true) {
        final r = await _ask(12, (w) => w.bytes(h));
        for (var n = r.u32(); n > 0; n--) {
          final name = r.str();
          r.bytes();
          out.add((name, r.attrs()));
        }
      }
    } on _Status catch (s) {
      if (s.code != 1) rethrow;
    } finally {
      await _close(h);
    }
    return out;
  });

  Future<void> _close(Uint8List h) async {
    try {
      await _ask(4, (w) => w.bytes(h));
    } catch (_) {}
  }

  Future<void> mkdir(String x) => _do(() => _ask(14, (w) => w
    ..str(x)
    ..u32(0)));
  Future<void> rmdir(String x) => _do(() => _ask(15, (w) => w.str(x)));
  Future<void> remove(String x) => _do(() async {
    try {
      await _ask(13, (w) => w.str(x));
    } on _Status catch (s) {
      if (s.code != 2) rethrow;
    }
  });
  Future<void> rename(String a, String b) => _do(() => _ask(18, (w) => w
    ..str(a)
    ..str(b)));

  /// Puts [a] in the place of [b], at once where the server can.
  Future<void> replace(String a, String b) async {
    if (_ext.contains('posix-rename@openssh.com')) {
      await _do(() => _ask(200, (w) => w
        ..str('posix-rename@openssh.com')
        ..str(a)
        ..str(b)));
      return;
    }
    await remove(b);
    await rename(a, b);
  }

  Future<void> setTime(String x, int secs) => _do(() => _ask(9, (w) => w
    ..str(x)
    ..u32(8)
    ..u32(secs)
    ..u32(secs)));

  static const _chunk = 32000, _ahead = 48;

  Future<void> write(String x, File from, Wire wire) => _do(() async {
    final h = (await _ask(3, (w) => w
          ..str(x)
          ..u32(2 | 8 | 16) // write, make, empty it
          ..u32(0)))
        .bytes();
    final f = await from.open();
    final open = <Future<void>>{};
    Object? bad;
    try {
      final size = await f.length();
      for (var at = 0; at < size && bad == null;) {
        final data = await f.read(math.min(_chunk, size - at));
        if (data.isEmpty) break;
        await wire.count(data.length);
        final off = at;
        at += data.length;
        late final Future<void> one;
        one = _ask(6, (w) => w
          ..bytes(h)
          ..u64(off)
          ..bytes(data)).then<void>((_) {}, onError: (Object e) {
          bad ??= e;
        }).whenComplete(() => open.remove(one));
        open.add(one);
        if (open.length >= _ahead) await Future.any(open);
      }
    } finally {
      await Future.wait(open.toList());
      await f.close();
      await _close(h);
    }
    if (bad != null) throw bad!;
  });

  Future<void> read(String x, File to, Wire wire) => _do(() async {
    final h = (await _ask(3, (w) => w
          ..str(x)
          ..u32(1)
          ..u32(0)))
        .bytes();
    final out = await to.open(mode: FileMode.write);
    try {
      final size = (await _ask(8, (w) => w.bytes(h))).attrs().size;
      Future<Uint8List> part(int at, int n) async {
        final b = BytesBuilder(copy: false);
        while (b.length < n) {
          try {
            b.add((await _ask(5, (w) => w
                  ..bytes(h)
                  ..u64(at + b.length)
                  ..u32(n - b.length)))
                .bytes());
          } on _Status catch (s) {
            if (s.code == 1) break;
            rethrow;
          }
        }
        return b.takeBytes();
      }

      final parts = <Future<Uint8List>>[];
      var asked = 0;
      while (asked < size || parts.isNotEmpty) {
        while (asked < size && parts.length < _ahead) {
          final n = math.min(_chunk, size - asked);
          parts.add(part(asked, n)..ignore());
          asked += n;
        }
        final d = await parts.removeAt(0);
        await wire.count(d.length);
        await out.writeFrom(d);
      }
    } finally {
      await out.close();
      await _close(h);
    }
  });

  void kill() {
    proc.kill();
  }
}
