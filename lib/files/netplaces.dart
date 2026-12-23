import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'apps.dart';
import 'drives.dart';
import 'network.dart';

/// What went wrong with a network place, in plain words.
class NetError implements Exception {
  final String message;

  /// A name and password are needed (or the ones given are wrong).
  final bool signIn;
  const NetError(this.message, {this.signIn = false});
  @override
  String toString() => message;
}

/// A shared folder or server someone connected to, kept in the sidebar.
class NetPlace {
  /// smb://host/share, sftp://host/…: never with a password in it.
  final String url;
  String name;
  String? user;

  /// Connect again when the app starts.
  bool atStart;

  /// Windows: the drive letter it's mapped to.
  String? letter;

  /// Where its files are now, or null while it isn't connected.
  String? path;
  NetPlace(this.url, this.name, {this.user, this.atStart = false, this.letter, this.path});

  Map<String, dynamic> toJson() => {'url': url, 'name': name, 'user': user, 'atStart': atStart, 'letter': letter};
  static NetPlace? fromJson(Map j) => j['url'] is String ? NetPlace(j['url'], '${j['name']}', user: j['user'], atStart: j['atStart'] ?? false, letter: j['letter']) : null;
}

const netSchemes = ['smb', 'sftp', 'ftp', 'webdav', 'nfs', 'afp'];

/// Reads what a person typed: smb://nas/Media, \\NAS\Media, sftp://me@server/path, webdav://…
/// The user name is taken out of it. Throws [NetError] when it isn't an address.
(String url, String? user) parseNetAddress(String text) {
  var t = text.trim();
  if (t.startsWith(r'\\') || t.startsWith('//')) t = 'smb://${t.substring(2).replaceAll('\\', '/')}';
  final m = RegExp(r'^([a-z]+)://(?:([^@/]*)@)?(\[[0-9a-fA-F:]+\]|[^/:@\s]+)(?::(\d{1,5}))?(/.*)?$', caseSensitive: false).firstMatch(t);
  if (m == null) throw const NetError(r'That isn’t an address. Try smb://nas/Media, \\NAS\Media or sftp://me@server.');
  var scheme = m[1]!.toLowerCase();
  scheme = const {'cifs': 'smb', 'ssh': 'sftp', 'dav': 'webdav', 'http': 'webdav', 'https': 'webdavs', 'davs': 'webdavs'}[scheme] ?? scheme;
  if (!netSchemes.contains(scheme) && scheme != 'webdavs') throw NetError('“$scheme” addresses can’t be opened. Use ${netSchemes.map((s) => '$s://').join(', ')}.');
  final host = m[3]!, port = m[4] == null ? '' : ':${m[4]}';
  // Host names only: nothing here may look like an option to the programs that mount it.
  if (host.startsWith('-') || !RegExp(r'^[\w.\-\[\]:]+$', unicode: true).hasMatch(host)) throw const NetError('That server name has characters it can’t have.');
  final path = (m[5] ?? '').replaceAll(RegExp(r'/+$'), '');
  if (path.split('/').contains('..')) throw const NetError('That address can’t have “..” in it.');
  // A password typed into the address isn't kept: it would end up in the sidebar.
  final user = m[2] == null || m[2]!.isEmpty ? null : Uri.decodeComponent(m[2]!.split(':').first);
  return ('$scheme://$host$port${path.split('/').map((s) => Uri.encodeComponent(_decode(s))).join('/')}', user);
}

String _decode(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

/// "Media on nas", "me on server".
String netName(String url) {
  final u = Uri.parse(url), parts = u.pathSegments.where((s) => s.isNotEmpty);
  return parts.isEmpty ? u.host : '${parts.last} on ${u.host}';
}

/// Connects to servers through what the system has: KIOFuse or GVfs on Linux, Windows
/// networking, NetFS on macOS. The files then have ordinary paths, so everything in the app
/// works on them.
class NetConnector {
  /// The protocols that can be opened on this device.
  static Future<Set<String>> can() async {
    if (Platform.isAndroid) return const {};
    if (Platform.isWindows) return const {'smb', 'webdav', 'webdavs'};
    if (Platform.isMacOS) return const {'smb', 'afp', 'nfs', 'webdav', 'webdavs', 'ftp'};
    return const {'smb', 'sftp', 'ftp', 'webdav', 'webdavs', 'nfs', 'afp'};
  }

  static String _why(String scheme) => Platform.isAndroid
      ? 'Android doesn’t let apps open network folders as files. Open FluidFiles on both devices and send with Nearby instead.'
      : '${Platform.isWindows ? 'Windows' : 'macOS'} can’t open $scheme:// folders by itself.';

  /// Returns where the files are. [letter] maps it as that drive on Windows.
  Future<String> connect(String url, {String? user, String? password, String? letter}) async {
    final u = Uri.parse(url);
    if (!(await can()).contains(u.scheme)) throw NetError(_why(u.scheme));
    if (u.scheme == 'smb' && u.pathSegments.where((s) => s.isNotEmpty).isEmpty) throw const NetError('Add the shared folder’s name, like smb://nas/Media.');
    try {
      return await (Platform.isWindows
          ? _windows(u, user, password, letter)
          : Platform.isMacOS
          ? _mac(u, user, password)
          : _linux(u, user, password));
    } on DriveError catch (e) {
      throw _read(e.message, password != null);
    }
  }

  /// Turns a system's message into ours.
  static NetError _read(String msg, bool had) {
    final l = msg.toLowerCase();
    if (RegExp('password|authenti|denied|login|credential|permission|logon').hasMatch(l)) return NetError(had ? 'That name or password isn’t right.' : 'This place needs a name and password.', signIn: true);
    if (RegExp('unknown host|not known|no route|unreachable|timed out|time|refused|could not connect|not found').hasMatch(l)) return const NetError('It can’t be reached. Is it on, and on the same network?');
    // KDE says no more than this, whether it's off or wants a password.
    if (l.contains('input/output error') || l.contains('failed to mount')) return NetError('It couldn’t be opened. Check the address and that it’s on${had ? ', and the name and password' : ', or sign in'}.', signIn: true);
    return NetError(msg.isEmpty ? 'It couldn’t be opened.' : msg);
  }

  Future<String> _linux(Uri u, String? user, String? password) async {
    final scheme = const {'webdav': 'webdav', 'webdavs': 'webdavs'}[u.scheme] ?? u.scheme;
    final who = user == null ? '' : '${Uri.encodeComponent(user)}${password == null ? '' : ':${Uri.encodeComponent(password)}'}@';
    // KDE first: it's what Dolphin uses, and has every protocol.
    final kio = await kioMount('$scheme://$who${u.authority}${u.path}');
    if (kio != null) {
      try {
        // A mount that needs a password can answer and still not list.
        await Directory(kio).list().take(1).toList().timeout(const Duration(seconds: 20));
      } on FileSystemException catch (e) {
        final code = e.osError?.errorCode;
        throw DriveError(code == 13 || code == 1 || code == 5 && password == null ? 'permission denied' : e.osError?.message ?? '');
      } on TimeoutException {
        throw DriveError('timed out');
      }
      return kio;
    }
    // GNOME and others: GVfs.
    final dav = const {'webdav': 'dav', 'webdavs': 'davs'}[u.scheme] ?? u.scheme;
    final url = '$dav://${user == null ? '' : '${Uri.encodeComponent(user)}@'}${u.authority}${u.path}';
    final Process proc;
    try {
      proc = await Process.start('gio', ['mount', if (user == null && password == null) '-a', url], environment: {'LC_ALL': 'C'});
    } on ProcessException {
      throw const NetError('Your system has nothing to open network folders with. Install gvfs or kio-fuse.');
    }
    final err = StringBuffer();
    var sent = false;
    void answer(String chunk) {
      err.write(chunk);
      // It asks for the domain, then the password; the user is already in the address.
      if (RegExp(r'Domain \[.*\]: *$').hasMatch(chunk)) proc.stdin.writeln();
      if (RegExp(r'Password: *$').hasMatch(chunk)) {
        if (sent || password == null) {
          proc.kill();
        } else {
          sent = true;
          proc.stdin.writeln(password);
        }
      }
    }

    final a = proc.stdout.transform(utf8.decoder).listen(answer).asFuture<void>(), b = proc.stderr.transform(utf8.decoder).listen(answer).asFuture<void>();
    final code = await proc.exitCode.timeout(const Duration(seconds: 45), onTimeout: () {
      proc.kill();
      return -1;
    });
    await Future.wait([a, b]);
    final text = err.toString();
    if (code != 0 && !text.contains('already mounted')) throw DriveError(text.contains('Password') || code < 0 && password != null ? 'password' : text.split(':').last.trim());
    final info = await Process.run('gio', ['info', url], environment: {'LC_ALL': 'C'});
    final at = RegExp(r'^local path: (.+)$', multiLine: true).firstMatch('${info.stdout}')?.group(1);
    if (at == null) throw const NetError('It’s connected, but your system doesn’t show it as a folder. Install gvfs-fuse.');
    return at;
  }

  Future<String> _mac(Uri u, String? user, String? password) async {
    final scheme = const {'webdav': 'http', 'webdavs': 'https'}[u.scheme] ?? u.scheme;
    try {
      final at = await shellChannel.invokeMethod<String>('netMount', {'url': '$scheme://${u.authority}${u.path}', 'user': user, 'password': password});
      if (at != null) return at;
    } catch (e) {
      final code = RegExp(r'code (-?\d+)').firstMatch('$e')?.group(1);
      // 80 is "authentication error", -5045/-6600 are NetAuth's versions of it.
      throw DriveError(const {'80', '13', '-5045', '-6600', '-5023'}.contains(code) ? 'authentication' : const {'2', '60', '61', '64', '65', '-6003'}.contains(code) ? 'unreachable' : '');
    }
    throw DriveError('');
  }

  /// \\server\share, which Windows opens like any folder.
  static String uncOf(Uri u) {
    final parts = u.pathSegments.where((s) => s.isNotEmpty).join(r'\');
    if (u.scheme == 'smb') return '\\\\${u.host}\\$parts';
    final ssl = u.scheme == 'webdavs' ? '@SSL' : '', port = u.hasPort ? '@${u.port}' : '';
    return '\\\\${u.host}$ssl$port\\DavWWWRoot${parts.isEmpty ? '' : '\\$parts'}';
  }

  Future<String> _windows(Uri u, String? user, String? password, String? letter) async {
    final unc = uncOf(u);
    final code = using((a) {
      final add = DynamicLibrary.open('mpr.dll').lookupFunction<Uint32 Function(Pointer<_NetResource>, Pointer<Utf16>, Pointer<Utf16>, Uint32), int Function(Pointer<_NetResource>, Pointer<Utf16>, Pointer<Utf16>, int)>('WNetAddConnection2W');
      final r = a<_NetResource>();
      r.ref
        ..type = 1 // a disk
        ..local = letter == null ? nullptr : letter.toNativeUtf16(allocator: a)
        ..remote = unc.toNativeUtf16(allocator: a);
      return add(r, password == null ? nullptr : password.toNativeUtf16(allocator: a), user == null ? nullptr : user.toNativeUtf16(allocator: a), letter == null ? 0 : 1 /* remember the letter */);
    });
    // 1219: already connected with another name; the folder opens with that one.
    if (code != 0 && code != 1219) {
      throw DriveError(const {5, 86, 1326, 1327, 1331, 2202}.contains(code) ? 'denied' : const {53, 67, 1203, 1231}.contains(code) ? 'unreachable' : code == 85 ? 'That drive letter is in use.' : 'Windows couldn’t connect (error $code).');
    }
    return letter == null ? unc : '$letter\\';
  }

  /// Lets go of a place. Files that are open on it keep working until they're closed.
  Future<void> disconnect(NetPlace pl) async {
    final at = pl.path;
    pl.path = null;
    if (at == null) return;
    try {
      if (Platform.isWindows) {
        using((a) {
          final cancel = DynamicLibrary.open('mpr.dll').lookupFunction<Uint32 Function(Pointer<Utf16>, Uint32, Int32), int Function(Pointer<Utf16>, int, int)>('WNetCancelConnection2W');
          return cancel((pl.letter ?? at).toNativeUtf16(allocator: a), 1, 0);
        });
      } else if (Platform.isMacOS) {
        await Process.run('diskutil', ['unmount', at]);
      } else if (at.contains('/gvfs/')) {
        await Process.run('gio', ['mount', '-u', pl.url]);
      }
    } catch (_) {}
  }
}

final class _NetResource extends Struct {
  @Uint32()
  external int scope;
  @Uint32()
  external int type;
  @Uint32()
  external int displayType;
  @Uint32()
  external int usage;
  external Pointer<Utf16> local;
  external Pointer<Utf16> remote;
  external Pointer<Utf16> comment;
  external Pointer<Utf16> provider;
}

/// The shared folders of a device, as addresses to open. Throws [NetError] with `signIn` when
/// it only lists them for people it knows.
Future<List<(String name, String url)>> sharesOf(NetDevice d, {String? user, String? password}) async {
  final out = <(String, String)>[];
  String host(String proto, int usual) => d.protos[proto] == usual ? d.host : '${d.host}:${d.protos[proto]}';
  NetError? wants;
  if (d.protos.containsKey('smb')) {
    try {
      for (final s in await _smbShares(d.host, d.protos['smb']!, user, password)) {
        out.add((s, 'smb://${host('smb', 445)}/${Uri.encodeComponent(s)}'));
      }
    } on NetError catch (e) {
      wants = e;
    }
  }
  if (d.protos.containsKey('nfs') && !Platform.isWindows) {
    try {
      final r = await Process.run('showmount', ['-e', '--no-headers', d.host]).timeout(const Duration(seconds: 5));
      for (final l in const LineSplitter().convert('${r.stdout}')) {
        final path = l.split(RegExp(r'\s')).first;
        if (path.startsWith('/')) out.add((p.posix.basename(path), 'nfs://${d.host}$path'));
      }
    } catch (_) {}
  }
  if (d.protos.containsKey('sftp')) out.add(('Files (SFTP)', 'sftp://${host('sftp', 22)}'));
  if (d.protos.containsKey('ftp')) out.add(('Files (FTP)', 'ftp://${host('ftp', 21)}'));
  for (final (s, port) in [('webdav', 80), ('webdavs', 443)]) {
    if (d.protos.containsKey(s)) out.add(('Files (WebDAV)', '$s://${host(s, port)}${(d.davPath ?? '').replaceAll(RegExp(r'/+$'), '')}'));
  }
  if (out.isEmpty && wants != null) throw wants;
  return out;
}

Future<List<String>> _smbShares(String host, int port, String? user, String? password) async {
  const slow = Duration(seconds: 10);
  if (Platform.isWindows) {
    final r = await Process.run('net', ['view', '\\\\$host'], stdoutEncoding: systemEncoding).timeout(slow);
    if (r.exitCode != 0) throw NetError('Sign in to see its folders.', signIn: '${r.stderr}'.contains(' 5'));
    return netViewShares('${r.stdout}');
  }
  if (Platform.isMacOS) {
    final r = await Process.run('smbutil', ['view', '-g', '-N', '//$host']).timeout(slow);
    if (r.exitCode != 0) throw const NetError('Sign in to see its folders.', signIn: true);
    return [
      for (final l in const LineSplitter().convert('${r.stdout}'))
        if (RegExp(r'^(.+?)\s+Disk\b').firstMatch(l)?.group(1)?.trim() case final n? when !n.endsWith(r'$')) n,
    ];
  }
  final ProcessResult r;
  try {
    // The password goes in the environment, not on the command line where others could see it.
    r = await Process.run('smbclient', ['-g', '-L', '//$host', if (port != 445) ...['-p', '$port'], if (user == null) '-N' else ...['-U', user]], environment: {'PASSWD': ?password, 'LC_ALL': 'C'}).timeout(slow);
  } on ProcessException {
    throw const NetError('Install smbclient to see shared folders, or type the address in “Connect to server”.');
  } on TimeoutException {
    throw const NetError('It didn’t answer in time.');
  }
  if (r.exitCode != 0) {
    final t = '${r.stdout}${r.stderr}';
    if (RegExp('ACCESS_DENIED|LOGON_FAILURE|anonymous').hasMatch(t)) throw NetError(user == null ? 'Sign in to see its folders.' : 'That name or password isn’t right.', signIn: true);
    throw const NetError('It didn’t say which folders it shares.');
  }
  return [
    for (final l in const LineSplitter().convert('${r.stdout}'))
      if (l.split('|') case ['Disk', final n, ...] when !n.endsWith(r'$')) n,
  ];
}

/// The disk shares in what `net view` prints: the lines after the dashes, in any language.
List<String> netViewShares(String text) {
  final lines = const LineSplitter().convert(text);
  final from = lines.indexWhere((l) => l.startsWith('-----'));
  if (from < 0) return const [];
  final out = <String>[];
  for (final l in lines.skip(from + 1)) {
    // Two or more spaces divide the columns; the last line says the command finished.
    final c = l.split(RegExp(r'\s{2,}'));
    if (c.length < 2 || c.first.isEmpty) continue;
    if (!c.first.endsWith(r'$')) out.add(c.first.trim());
  }
  return out;
}

/// Passwords for network places, kept in the system's own keychain: KWallet or GNOME Keyring
/// (the Secret Service), Windows Credential Manager, the macOS keychain. Never in our files.
class Keychain {
  final DBusClient? bus;
  Keychain({this.bus});
  static const _svc = 'org.freedesktop.secrets';

  /// False when it couldn't be kept.
  Future<bool> save(String url, String user, String password) async {
    try {
      if (Platform.isWindows) return _winWrite(Uri.parse(url).host, user, password);
      if (Platform.isMacOS) return await shellChannel.invokeMethod<bool>('keySave', {'url': url, 'user': user, 'password': password}) ?? false;
      if (!Platform.isLinux) return false;
      return await _secrets((c, session) async {
        final secret = DBusStruct([session, DBusArray.byte(const []), DBusArray.byte(utf8.encode(password)), const DBusString('text/plain')]);
        final props = DBusDict.stringVariant({'org.freedesktop.Secret.Item.Label': DBusString('FluidFiles: $url'), 'org.freedesktop.Secret.Item.Attributes': _attrs(url, user)});
        final r = await c.callMethod(destination: _svc, path: DBusObjectPath('/org/freedesktop/secrets/aliases/default'), interface: 'org.freedesktop.Secret.Collection', name: 'CreateItem', values: [props, secret, const DBusBoolean(true)]);
        return r.values.first.asObjectPath().value != '/' || await _prompt(c, r.values[1].asObjectPath());
      });
    } catch (_) {
      return false;
    }
  }

  Future<String?> find(String url, String user) async {
    try {
      if (Platform.isWindows) return null; // Windows signs in with it by itself
      if (Platform.isMacOS) return await shellChannel.invokeMethod<String>('keyFind', {'url': url, 'user': user});
      if (!Platform.isLinux) return null;
      return await _secrets((c, session) async {
        final r = await c.callMethod(destination: _svc, path: DBusObjectPath('/org/freedesktop/secrets'), interface: 'org.freedesktop.Secret.Service', name: 'SearchItems', values: [_attrs(url, user)]);
        var item = r.values[0].asObjectPathArray().firstOrNull;
        final locked = r.values[1].asObjectPathArray().firstOrNull;
        if (item == null && locked != null) {
          final u = await c.callMethod(destination: _svc, path: DBusObjectPath('/org/freedesktop/secrets'), interface: 'org.freedesktop.Secret.Service', name: 'Unlock', values: [DBusArray.objectPath([locked])]);
          if (u.values[1].asObjectPath().value != '/' && !await _prompt(c, u.values[1].asObjectPath())) return null;
          item = locked;
        }
        if (item == null) return null;
        final s = await c.callMethod(destination: _svc, path: item, interface: 'org.freedesktop.Secret.Item', name: 'GetSecret', values: [session]);
        return utf8.decode(s.values.first.asStruct()[2].asByteArray().toList());
      });
    } catch (_) {
      return null;
    }
  }

  DBusValue _attrs(String url, String user) => DBusDict(DBusSignature('s'), DBusSignature('s'), {
    for (final (k, v) in [('application', 'fluidfiles'), ('url', url), ('user', user)]) DBusString(k): DBusString(v),
  });

  Future<T> _secrets<T>(Future<T> Function(DBusClient c, DBusObjectPath session) f) async {
    final c = bus ?? DBusClient.session();
    try {
      final r = await c.callMethod(destination: _svc, path: DBusObjectPath('/org/freedesktop/secrets'), interface: 'org.freedesktop.Secret.Service', name: 'OpenSession', values: [const DBusString('plain'), const DBusVariant(DBusString(''))]).timeout(const Duration(seconds: 5));
      return await f(c, r.values[1].asObjectPath());
    } finally {
      if (bus == null) await c.close();
    }
  }

  /// The keychain asks the person to unlock it, in its own window.
  Future<bool> _prompt(DBusClient c, DBusObjectPath prompt) async {
    if (prompt.value == '/') return true;
    final done = DBusSignalStream(c, sender: _svc, interface: 'org.freedesktop.Secret.Prompt', name: 'Completed', path: prompt).first;
    await c.callMethod(destination: _svc, path: prompt, interface: 'org.freedesktop.Secret.Prompt', name: 'Prompt', values: [const DBusString('')]);
    return !(await done.timeout(const Duration(minutes: 2))).values.first.asBoolean();
  }

  bool _winWrite(String host, String user, String password) => using((a) {
    final write = DynamicLibrary.open('advapi32.dll').lookupFunction<Int32 Function(Pointer<WinCredential>, Uint32), int Function(Pointer<WinCredential>, int)>('CredWriteW');
    final units = password.codeUnits, blob = a<Uint16>(units.length + 1);
    blob.asTypedList(units.length).setAll(0, units);
    final c = a<WinCredential>();
    c.ref
      ..type = 2 // a domain password: Windows uses it for this server
      ..target = host.toNativeUtf16(allocator: a)
      ..blobSize = units.length * 2
      ..blob = blob.cast()
      ..persist = 3
      ..user = user.toNativeUtf16(allocator: a);
    return write(c, 0) != 0;
  });
}

/// CREDENTIALW
final class WinCredential extends Struct {
  @Uint32()
  external int flags;
  @Uint32()
  external int type;
  external Pointer<Utf16> target;
  external Pointer<Utf16> comment;
  @Uint64()
  external int lastWritten;
  @Uint32()
  external int blobSize;
  external Pointer<Uint8> blob;
  @Uint32()
  external int persist;
  @Uint32()
  external int attributeCount;
  external Pointer<Void> attributes;
  external Pointer<Utf16> alias;
  external Pointer<Utf16> user;
}
