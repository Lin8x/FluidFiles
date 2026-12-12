import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// The port FluidTransfer listens on for transfers (TCP) and to find devices (UDP).
const kPort = 47821;
final kGroup = InternetAddress('239.255.47.21');

/// A device that answered on the local network just now.
class Nearby {
  final String id;
  String name;
  String kind;
  String os;
  int port;
  String fingerprint;
  String address;
  DateTime seen;
  Nearby({required this.id, required this.name, required this.kind, required this.os, required this.port, required this.fingerprint, required this.address, required this.seen});
}

/// Finds other FluidTransfer devices with small UDP messages (multicast and broadcast) on
/// private networks. Nothing leaves the local network.
class Discovery extends ChangeNotifier {
  final Map<String, dynamic> Function() hello;
  final String selfId;
  RawDatagramSocket? _sock;
  Timer? _timer;
  final Map<String, Nearby> devices = {};
  bool visible = true;
  bool searching = false;
  Timer? _searchEnd;

  Discovery({required this.hello, required this.selfId});

  Future<void> start() async {
    try {
      _sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kPort, reuseAddress: true, reusePort: !Platform.isWindows && !Platform.isAndroid);
    } catch (_) {
      try {
        _sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, kPort, reuseAddress: true);
      } catch (e) {
        debugPrint('discovery: cannot bind UDP $kPort: $e');
        return;
      }
    }
    final s = _sock!;
    s.broadcastEnabled = true;
    s.multicastLoopback = false;
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        try {
          s.joinMulticast(kGroup, ni);
        } catch (_) {}
      }
    } catch (_) {
      try {
        s.joinMulticast(kGroup);
      } catch (_) {}
    }
    s.listen((ev) {
      if (ev != RawSocketEvent.read) return;
      final d = s.receive();
      if (d == null) return;
      _onPacket(d);
    });
    _timer = Timer.periodic(const Duration(seconds: 4), (_) {
      _expire();
      if (visible) announce();
    });
    announce(ask: true);
  }

  void _onPacket(Datagram d) {
    Map j;
    try {
      j = jsonDecode(utf8.decode(d.data));
    } catch (_) {
      return;
    }
    if (j['ft'] != 1 || j['id'] == selfId || j['id'] is! String) return;
    final id = j['id'] as String;
    if (j['t'] == 'bye') {
      if (devices.remove(id) != null) notifyListeners();
      return;
    }
    final addr = d.address.address;
    final dev = devices[id];
    if (dev == null) {
      devices[id] = Nearby(id: id, name: '${j['name']}', kind: '${j['kind']}', os: '${j['os']}', port: (j['port'] as num?)?.toInt() ?? kPort, fingerprint: '${j['fp']}', address: addr, seen: DateTime.now());
    } else {
      dev
        ..name = '${j['name']}'
        ..kind = '${j['kind']}'
        ..os = '${j['os']}'
        ..port = (j['port'] as num?)?.toInt() ?? kPort
        ..fingerprint = '${j['fp']}'
        ..address = addr
        ..seen = DateTime.now();
    }
    notifyListeners();
    // Someone new is looking: answer them directly.
    if (j['ask'] == true && visible) _send(hello(), [d.address]);
  }

  void _expire() {
    final before = devices.length;
    devices.removeWhere((_, d) => DateTime.now().difference(d.seen) > const Duration(seconds: 14));
    if (devices.length != before) notifyListeners();
  }

  /// Looks for devices for a few seconds (shown as "Looking nearby…").
  void search() {
    searching = true;
    notifyListeners();
    announce(ask: true);
    Future.delayed(const Duration(milliseconds: 700), () => announce(ask: true));
    _searchEnd?.cancel();
    _searchEnd = Timer(const Duration(seconds: 3), () {
      searching = false;
      notifyListeners();
    });
  }

  Future<void> announce({bool ask = false}) async {
    final msg = {...hello(), if (ask) 'ask': true};
    final targets = <InternetAddress>[kGroup, InternetAddress('255.255.255.255')];
    try {
      for (final ni in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final a in ni.addresses) {
          final b = a.rawAddress;
          if (a.isLoopback || b[0] == 169) continue;
          targets.add(InternetAddress('${b[0]}.${b[1]}.${b[2]}.255'));
        }
      }
    } catch (_) {}
    _send(msg, targets);
  }

  void _send(Map msg, List<InternetAddress> to) {
    final s = _sock;
    if (s == null) return;
    final data = utf8.encode(jsonEncode(msg));
    for (final a in to) {
      try {
        s.send(data, a, kPort);
      } catch (_) {}
    }
  }

  void goodbye() => _send({'ft': 1, 't': 'bye', 'id': selfId}, [kGroup, InternetAddress('255.255.255.255')]);

  @override
  void dispose() {
    _timer?.cancel();
    _searchEnd?.cancel();
    _sock?.close();
    super.dispose();
  }
}
