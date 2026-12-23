import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// What a device on the network is, for its icon and description.
enum NetKind {
  pc('Windows PC'),
  mac('Mac'),
  server('Server'),
  nas('Network storage'),
  media('Media server (DLNA)');

  final String label;
  const NetKind(this.label);
}

/// A computer, server, NAS or media device found on the local network.
class NetDevice {
  final String host; // its address
  String name;
  NetKind kind;

  /// Ways to reach its files: smb, sftp, ftp, webdav, webdavs, nfs, afp → port.
  final Map<String, int> protos;

  /// The folder a WebDAV server says to open.
  String? davPath;

  /// A media server's own page, when it has one.
  Uri? page;
  NetDevice(this.host, this.name, this.kind, [Map<String, int>? protos]) : protos = protos ?? {};

  bool get opens => protos.isNotEmpty;
}

/// Finds devices with the ways they announce themselves: mDNS (Bonjour) for Macs, Linux and
/// NAS, WS-Discovery for Windows, SSDP for media servers. Only asks the local network, and
/// only while the Network page is open or it's asked to.
class NetworkFinder extends ChangeNotifier {
  final Map<String, NetDevice> _by = {};
  bool scanning = false;
  DateTime? last;

  List<NetDevice> get devices => _by.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// Runs the lookups. Replaceable in tests.
  Future<List<NetDevice>> Function(Duration wait) finder = _findAll;

  Future<void> scan({Duration wait = const Duration(seconds: 4)}) async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      final found = await finder(wait);
      if (_disposed) return;
      _by
        ..clear()
        ..addEntries([for (final d in found) MapEntry(d.host, d)]);
    } catch (_) {
      // Not on a network: what was found before stays.
    } finally {
      scanning = false;
      last = DateTime.now();
      notifyListeners();
    }
  }

  // Tells when this device joins another network, so the page can look again.
  Timer? _watch;
  String _where = '';
  void watchNetwork(bool on) {
    _watch?.cancel();
    if (!on) return;
    Future<String> here() async => [
      for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4))
        for (final a in i.addresses) a.address,
    ].join(',');
    unawaited(here().then((v) => _where = v).catchError((_) => ''));
    _watch = Timer.periodic(const Duration(seconds: 15), (_) async {
      final now = await here().catchError((_) => _where);
      if (now == _where || _disposed) return;
      _where = now;
      unawaited(scan());
    });
  }

  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _watch?.cancel();
    super.dispose();
  }
}

Future<List<NetDevice>> _findAll(Duration wait) async {
  final out = <String, NetDevice>{};
  void merge(NetDevice d) {
    final o = out[d.host];
    if (o == null) {
      out[d.host] = d;
      return;
    }
    o.protos.addAll(d.protos);
    o.davPath ??= d.davPath;
    o.page ??= d.page;
    // A computer that also streams media is a computer first.
    if (o.kind == NetKind.media && d.kind != NetKind.media) {
      o
        ..kind = d.kind
        ..name = d.name;
    }
  }

  final mine = {
    for (final i in await NetworkInterface.list())
      for (final a in i.addresses) a.address,
  };
  await Future.wait([
    for (final f in [_mdns, _wsDiscovery, _ssdp]) f(wait, merge).catchError((_) {}),
  ]);
  return [
    for (final d in out.values)
      if (!mine.contains(d.host)) d,
  ];
}

// ------------------------------------------------------------------ mDNS (Bonjour)

const _services = {
  '_smb._tcp': 'smb',
  '_sftp-ssh._tcp': 'sftp',
  '_ftp._tcp': 'ftp',
  '_webdav._tcp': 'webdav',
  '_webdavs._tcp': 'webdavs',
  '_afpovertcp._tcp': 'afp',
  '_nfs._tcp': 'nfs',
};

/// One socket per network this device is on (Wi-Fi, a cable, a VPN), each asking on its own.
Future<List<RawDatagramSocket>> _sockets() async {
  final out = <RawDatagramSocket>[];
  for (final i in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
    final a = i.addresses.first;
    try {
      final s = await RawDatagramSocket.bind(a, 0);
      s.setRawOption(RawSocketOption(RawSocketOption.levelIPv4, RawSocketOption.IPv4MulticastInterface, a.rawAddress));
      s.multicastHops = 2;
      out.add(s);
    } catch (_) {}
  }
  return out;
}

Future<void> _mdns(Duration wait, void Function(NetDevice) add) async {
  final socks = await _sockets();
  final group = InternetAddress('224.0.0.251');
  final records = DnsRecords();
  for (final s in socks) {
    s.listen((e) {
      if (e != RawSocketEvent.read) return;
      for (var d = s.receive(); d != null; d = s.receive()) {
        records.read(d.data);
      }
    }, onError: (_) {});
  }
  try {
    // Asked from an ordinary port, so the answers come straight back here and the system's own
    // Bonjour service isn't disturbed. Twice, because one packet is easily lost.
    for (var i = 0; i < 2; i++) {
      _sendOn(socks, dnsQuery([for (final t in _services.keys) ('$t.local', 12), ('_device-info._tcp.local', 12)]), group, 5353);
      await Future<void>.delayed(wait * .35);
    }
    final missing = records.missing();
    if (missing.isNotEmpty) _sendOn(socks, dnsQuery(missing), group, 5353);
    await Future<void>.delayed(wait * .3);
  } finally {
    for (final s in socks) {
      s.close();
    }
  }
  records.devices(_services).forEach(add);
}

void _sendOn(List<RawDatagramSocket> socks, List<int> data, InternetAddress to, int port) {
  for (final s in socks) {
    try {
      s.send(data, to, port);
    } catch (_) {}
  }
}

/// An mDNS question for [names], each with its record type (12 PTR, 33 SRV, 16 TXT, 1 A).
Uint8List dnsQuery(List<(String, int)> names) {
  final b = BytesBuilder()..add([0, 0, 0, 0, names.length >> 8, names.length & 255, 0, 0, 0, 0, 0, 0]);
  for (final (n, type) in names) {
    for (final l in _labels(n)) {
      final u = utf8.encode(l);
      b
        ..addByte(u.length)
        ..add(u);
    }
    b.add([0, 0, type, 0x80, 1]); // class IN, unicast answer please
  }
  return b.toBytes();
}

/// "Alex\.s NAS._smb._tcp.local" → its labels; a name's own dots are escaped.
List<String> _labels(String n) => n.split(RegExp(r'(?<!\\)\.')).map((l) => l.replaceAll(r'\.', '.')).toList();

/// Collects mDNS answers and puts them together into devices.
class DnsRecords {
  final ptr = <String, Set<String>>{}; // service → instances
  final srv = <String, (String host, int port)>{};
  final txt = <String, Map<String, String>>{};
  final a = <String, String>{};

  void read(Uint8List d) {
    try {
      final v = ByteData.sublistView(d);
      if (d.length < 12) return;
      var i = 12;
      String name() {
        final parts = <String>[];
        var at = i, jumped = false, hops = 0;
        while (true) {
          final n = d[at];
          if (n == 0) {
            if (!jumped) i = at + 1;
            break;
          }
          if (n & 0xC0 == 0xC0) {
            if (!jumped) i = at + 2;
            jumped = true;
            if (++hops > 20) throw const FormatException('loop');
            at = (n & 0x3F) << 8 | d[at + 1];
            continue;
          }
          parts.add(utf8.decode(d.sublist(at + 1, at + 1 + n), allowMalformed: true).replaceAll('.', r'\.'));
          at += 1 + n;
        }
        return parts.join('.');
      }

      for (var q = v.getUint16(4); q > 0; q--) {
        name();
        i += 4;
      }
      for (var n = v.getUint16(6) + v.getUint16(8) + v.getUint16(10); n > 0; n--) {
        final who = name(), type = v.getUint16(i), len = v.getUint16(i + 8);
        i += 10;
        final end = i + len;
        switch (type) {
          case 12:
            (ptr[who] ??= {}).add(name());
          case 33:
            final port = v.getUint16(i + 4);
            i += 6;
            srv[who] = (name(), port);
          case 16:
            final m = <String, String>{};
            while (i < end) {
              final l = d[i], s = utf8.decode(d.sublist(i + 1, i + 1 + l), allowMalformed: true), eq = s.indexOf('=');
              if (eq > 0) m[s.substring(0, eq).toLowerCase()] = s.substring(eq + 1);
              i += 1 + l;
            }
            txt[who] = m;
          case 1 when len == 4:
            a[who] = d.sublist(i, i + 4).join('.');
        }
        i = end;
      }
    } catch (_) {
      // A broken packet: what was read so far still counts.
    }
  }

  /// Questions still open: instances without a host, hosts without an address.
  List<(String, int)> missing() => [
    for (final s in ptr.values)
      for (final x in s)
        if (!srv.containsKey(x)) ...[(x, 33), (x, 16)],
    for (final (h, _) in srv.values)
      if (!a.containsKey(h)) (h, 1),
  ].take(30).toList();

  Iterable<NetDevice> devices(Map<String, String> services) sync* {
    for (final MapEntry(key: type, value: proto) in services.entries) {
      for (final x in ptr['$type.local'] ?? const <String>{}) {
        final s = srv[x], ip = s == null ? null : a[s.$1];
        if (s == null || ip == null) continue;
        final name = _labels(x).first;
        final info = (txt['${name.replaceAll('.', r'\.')}._device-info._tcp.local'] ?? const {})['model'] ?? '';
        final mac = info.contains('Mac') || (ptr['_afpovertcp._tcp.local']?.any((y) => _labels(y).first == name) ?? false);
        final nas = RegExp('nas|synology|diskstation|qnap|truenas|readynas|unraid|xserve', caseSensitive: false).hasMatch('$name ${s.$1} $info');
        yield NetDevice(
          ip,
          name,
          nas
              ? NetKind.nas
              : mac
              ? NetKind.mac
              : NetKind.server,
          {proto: s.$2},
        )..davPath = proto.startsWith('webdav') ? (txt[x] ?? const {})['path'] : null;
      }
    }
  }
}

// ------------------------------------------------------------------ WS-Discovery (Windows)

Future<void> _wsDiscovery(Duration wait, void Function(NetDevice) add) async {
  final socks = await _sockets();
  final seen = <String, Future<void>>{};
  for (final s in socks) {
    s.listen((e) {
      if (e != RawSocketEvent.read) return;
      for (var d = s.receive(); d != null; d = s.receive()) {
        final from = d.address.address, text = utf8.decode(d.data, allowMalformed: true);
        if (!text.contains('Computer') || seen.containsKey(from)) continue;
        final id = RegExp(r'Address>\s*(urn:uuid:[0-9a-fA-F-]+)').allMatches(text).lastOrNull?.group(1);
        final at = RegExp(r'XAddrs>([^<]+)<').firstMatch(text)?.group(1)?.split(' ').map(Uri.tryParse).nonNulls.where((u) => u.scheme == 'http' && u.host == from).firstOrNull;
        seen[from] = _windowsName(id, at).then((n) => add(NetDevice(from, n ?? from, NetKind.pc, {'smb': 445})));
      }
    }, onError: (_) {});
  }
  try {
    final probe =
        '<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing" xmlns:wsd="http://schemas.xmlsoap.org/ws/2005/04/discovery" xmlns:wsdp="http://schemas.xmlsoap.org/ws/2006/02/devprof">'
        '<soap:Header><wsa:To>urn:schemas-xmlsoap-org:ws:2005:04:discovery</wsa:To><wsa:Action>http://schemas.xmlsoap.org/ws/2005/04/discovery/Probe</wsa:Action><wsa:MessageID>urn:uuid:${_uuid()}</wsa:MessageID></soap:Header>'
        '<soap:Body><wsd:Probe><wsd:Types>wsdp:Device</wsd:Types></wsd:Probe></soap:Body></soap:Envelope>';
    for (var i = 0; i < 2; i++) {
      _sendOn(socks, utf8.encode(probe), InternetAddress('239.255.255.250'), 3702);
      await Future<void>.delayed(wait * .4);
    }
    await Future.wait(seen.values).timeout(wait * .4, onTimeout: () => const []);
  } finally {
    for (final s in socks) {
      s.close();
    }
  }
}

/// Asks a Windows PC for its name, the way Explorer does.
Future<String?> _windowsName(String? id, Uri? at) async {
  if (id == null || at == null) return null;
  final body =
      '<?xml version="1.0" encoding="utf-8"?><soap:Envelope xmlns:soap="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://schemas.xmlsoap.org/ws/2004/08/addressing">'
      '<soap:Header><wsa:To>$id</wsa:To><wsa:Action>http://schemas.xmlsoap.org/ws/2004/09/transfer/Get</wsa:Action><wsa:MessageID>urn:uuid:${_uuid()}</wsa:MessageID>'
      '<wsa:ReplyTo><wsa:Address>http://schemas.xmlsoap.org/ws/2004/08/addressing/role/anonymous</wsa:Address></wsa:ReplyTo><wsa:From><wsa:Address>urn:uuid:${_uuid()}</wsa:Address></wsa:From></soap:Header><soap:Body/></soap:Envelope>';
  final t = await _http(at, post: body, type: 'application/soap+xml');
  return t == null ? null : windowsNameIn(t);
}

/// `<pub:Computer>DESKTOP-ALEX/Workgroup:WORKGROUP</pub:Computer>` → "DESKTOP-ALEX"
String? windowsNameIn(String xml) => RegExp(r'Computer>\s*([^/\\<]+)[/\\]').firstMatch(xml)?.group(1)?.trim();

String _uuid() {
  final h = [for (var i = 0; i < 4; i++) (DateTime.now().microsecondsSinceEpoch * (i * 7919 + 1) & 0xffffffff).toRadixString(16).padLeft(8, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-4${h.substring(13, 16)}-a${h.substring(17, 20)}-${h.substring(20, 32)}';
}

/// A small request to a device on this network. Answers over 256 KB are dropped.
Future<String?> _http(Uri u, {String? post, String? type}) async {
  final c = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    return await () async {
      final rq = await c.openUrl(post == null ? 'GET' : 'POST', u);
      rq.followRedirects = false;
      if (post != null) {
        rq.headers.set('content-type', type!);
        rq.add(utf8.encode(post));
      }
      final rs = await rq.close();
      final b = BytesBuilder();
      await for (final x in rs) {
        b.add(x);
        if (b.length > 256 << 10) return null;
      }
      return utf8.decode(b.toBytes(), allowMalformed: true);
    }().timeout(const Duration(seconds: 3));
  } catch (_) {
    return null;
  } finally {
    c.close(force: true);
  }
}

// ------------------------------------------------------------------ SSDP (DLNA media servers)

Future<void> _ssdp(Duration wait, void Function(NetDevice) add) async {
  final socks = await _sockets();
  final seen = <String, Future<void>>{};
  for (final s in socks) {
    s.listen((e) {
      if (e != RawSocketEvent.read) return;
      for (var d = s.receive(); d != null; d = s.receive()) {
        final from = d.address.address;
        final loc = RegExp(r'^location:\s*(\S+)', multiLine: true, caseSensitive: false).firstMatch(utf8.decode(d.data, allowMalformed: true))?.group(1);
        final u = loc == null ? null : Uri.tryParse(loc);
        // Only the device that answered is asked, never an address it points to.
        if (u == null || u.scheme != 'http' || u.host != from || seen.containsKey(from)) continue;
        seen[from] = _http(u).then((xml) {
          if (xml == null || !xml.contains('MediaServer')) return;
          String? tag(String t) => RegExp('<$t>([^<]+)</$t>').firstMatch(xml)?.group(1)?.replaceAll('&amp;', '&').replaceAll('&apos;', '’').trim();
          final page = Uri.tryParse(tag('presentationURL') ?? '');
          final full = page == null || page.toString().isEmpty ? null : u.resolveUri(page);
          add(NetDevice(from, tag('friendlyName') ?? from, NetKind.media)..page = full != null && full.host == from ? full : null);
        });
      }
    }, onError: (_) {});
  }
  try {
    const ask = 'M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: "ssdp:discover"\r\nMX: 2\r\nST: urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n';
    for (var i = 0; i < 2; i++) {
      _sendOn(socks, utf8.encode(ask), InternetAddress('239.255.255.250'), 1900);
      await Future<void>.delayed(wait * .4);
    }
    await Future.wait(seen.values).timeout(wait * .3, onTimeout: () => const []);
  } finally {
    for (final s in socks) {
      s.close();
    }
  }
}
