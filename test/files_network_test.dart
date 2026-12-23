import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dbus/dbus.dart';
import 'package:fluidtransfer/files/drives.dart';
import 'package:fluidtransfer/files/netplaces.dart';
import 'package:fluidtransfer/files/network.dart';
import 'package:flutter_test/flutter_test.dart';

/// Network places and drives: what devices answer, addresses people type, and drives coming
/// and going. Made-up devices; nothing here touches a real network.
void main() {
  group('addresses', () {
    test('every way people write them', () {
      expect(parseNetAddress(r'\\NAS\Media'), ('smb://NAS/Media', null));
      expect(parseNetAddress('smb://nas.local/My Files/'), ('smb://nas.local/My%20Files', null));
      expect(parseNetAddress('sftp://alex@server:2222/home/alex'), ('sftp://server:2222/home/alex', 'alex'));
      expect(parseNetAddress('https://cloud.example/dav'), ('webdavs://cloud.example/dav', null));
      expect(parseNetAddress('SSH://box'), ('sftp://box', null));
      expect(netName('smb://nas.local/My%20Files'), 'My Files on nas.local');
    });
    test('a typed password is never kept in the address', () {
      final (url, user) = parseNetAddress('smb://alex:hunter2@nas/Media');
      expect(url, 'smb://nas/Media');
      expect(user, 'alex');
    });
    test('refuses what isn’t an address, or could be an option', () {
      for (final bad in ['', 'nas', 'file:///etc', 'javascript://x/y', 'smb://-oProxyCommand=x/y', r'smb://a b/c', 'smb://nas/../x', r'smb://nas$(x)/y']) {
        expect(() => parseNetAddress(bad), throwsA(isA<NetError>()), reason: bad);
      }
    });
    test('Windows paths', () {
      expect(NetConnector.uncOf(Uri.parse('smb://NAS/My%20Files/2025')), r'\\nas\My Files\2025');
      expect(NetConnector.uncOf(Uri.parse('webdavs://cloud.example/dav')), r'\\cloud.example@SSL\DavWWWRoot\dav');
    });
  });

  test('net view, in any language', () {
    const text = 'Freigegebene Ressourcen auf \\\\NAS\r\n\r\nFreigabename  Typ     Verwendet als  Kommentar\r\n\r\n-------------------------------------------\r\nMedia         Platte                 Filme\r\nMy Files      Platte\r\nprint\$        Platte\r\nDer Befehl wurde erfolgreich ausgeführt.\r\n';
    expect(netViewShares(text), ['Media', 'My Files']);
  });

  test('mDNS answers become devices', () {
    final r = DnsRecords()
      ..read(_answer([
        ('_smb._tcp.local', 12, _name('Living NAS._smb._tcp.local')),
        ('_afpovertcp._tcp.local', 12, _name('Alex Mac._afpovertcp._tcp.local')),
        ('_smb._tcp.local', 12, _name('Alex Mac._smb._tcp.local')),
      ]));
    expect(r.missing(), contains(('Living NAS._smb._tcp.local', 33)));
    r.read(_answer([
      for (final (n, h) in [('Living NAS._smb._tcp', 'nas'), ('Alex Mac._smb._tcp', 'mac'), ('Alex Mac._afpovertcp._tcp', 'mac')])
        ('$n.local', 33, [0, 0, 0, 0, n.contains('afp') ? 2 : 1, n.contains('afp') ? 36 : 189, ..._name('$h.local')]),
      ('nas.local', 1, [192, 0, 2, 5]),
      ('mac.local', 1, [192, 0, 2, 6]),
    ]));
    final d = r.devices({'_smb._tcp': 'smb', '_afpovertcp._tcp': 'afp'}).toList();
    expect(d.map((x) => (x.name, x.host, x.kind, x.protos.keys.single)), [
      ('Living NAS', '192.0.2.5', NetKind.nas, 'smb'),
      ('Alex Mac', '192.0.2.6', NetKind.mac, 'smb'),
      ('Alex Mac', '192.0.2.6', NetKind.mac, 'afp'),
    ]);
    expect(d.first.protos['smb'], 445);
  });

  test('broken packets are ignored', () {
    final r = DnsRecords();
    for (var n = 0; n < 200; n++) {
      r.read(Uint8List.fromList([for (var i = 0; i < n; i++) (i * 73 + n * 31) & 255]));
    }
    // A name that points at itself must not hang.
    r.read(Uint8List.fromList([0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0xC0, 12, 0, 12, 0, 1, 0, 0, 0, 0, 0, 2, 0xC0, 12]));
    expect(r.devices({'_smb._tcp': 'smb'}), isEmpty);
  });

  test('a Windows PC’s name', () {
    expect(windowsNameIn('<pub:Computer>DESKTOP-ALEX/Workgroup:WORKGROUP</pub:Computer>'), 'DESKTOP-ALEX');
    expect(windowsNameIn('<x/>'), isNull);
  });

  group('drives', () {
    Map<String, DBusValue> block(String drive, {String label = '', bool ignore = false, bool system = false}) => {'Drive': DBusObjectPath(drive), 'IdLabel': DBusString(label), 'HintIgnore': DBusBoolean(ignore), 'HintSystem': DBusBoolean(system), 'Size': const DBusUint64(64000000000)};
    Map<String, DBusValue> fs([String? at]) => {'MountPoints': DBusArray(DBusSignature('ay'), [if (at != null) DBusArray.byte([...utf8.encode(at), 0])])};
    Map<String, DBusValue> drive(String bus, {bool removable = true, String media = '', String model = 'Stick'}) => {'Removable': DBusBoolean(removable), 'ConnectionBus': DBusString(bus), 'Media': DBusString(media), 'Vendor': const DBusString(''), 'Model': DBusString(model), 'Optical': const DBusBoolean(false)};
    const b = 'org.freedesktop.UDisks2.Block', f = 'org.freedesktop.UDisks2.Filesystem', d = 'org.freedesktop.UDisks2.Drive', l = 'org.freedesktop.UDisks2.Loop';

    test('shows what can be plugged in, not the system’s own disks and images', () {
      final got = drivesFromUdisks({
        '/d/ssd': {d: drive('', removable: false)},
        '/d/usb': {d: drive('usb')},
        '/d/sd': {d: drive('sdio', media: 'flash_sd', model: 'Reader')},
        '/b/root': {b: block('/d/ssd', system: true), f: fs('/')},
        '/b/usb': {b: block('/d/usb', label: 'BACKUP'), f: fs('/media/me/BACKUP')},
        '/b/sd': {b: block('/d/sd'), f: fs()},
        '/b/snap': {b: block('/'), f: fs('/snap/core/1'), l: {'BackingFile': DBusArray.byte(utf8.encode('/x/core.snap'))}},
        '/b/iso': {b: block('/', label: 'Install'), f: fs('/media/me/Install'), l: {'BackingFile': DBusArray.byte(utf8.encode('/x/a.iso'))}},
        '/b/swap': {b: block('/d/ssd')},
      });
      expect(got.map((x) => (x.name, x.path, x.kind, x.mounted)), [
        ('BACKUP', '/media/me/BACKUP', DriveKind.usb, true),
        ('Install', '/media/me/Install', DriveKind.image, true),
        ('Reader', '', DriveKind.card, false),
      ]);
      expect(got.every((x) => x.removable), isTrue);
    });

    test('a new drive is announced once, and goes when unplugged', () async {
      const sys = Drive('File system', '/', 100, 50, kind: DriveKind.system), usb = Drive('BACKUP', '/media/me/BACKUP', 10, 5, kind: DriveKind.usb, id: 'x');
      var now = [sys];
      final news = <String>[];
      final w = DriveWatcher(lister: () async => now)..onNew = (d) => news.add(d.name);
      await w.refresh();
      expect(news, isEmpty, reason: 'nothing is new at the first look');
      now = [sys, usb];
      await w.refresh();
      await w.refresh();
      expect(news, ['BACKUP']);
      now = [sys];
      await w.refresh();
      expect(w.drives, [sys]);
      w.dispose();
    });
  });

  test('the keychain keeps a password and finds it again', () async {
    final tmp = Directory.systemTemp.createTempSync('ft-bus');
    final daemon = DBusServer();
    final addr = await daemon.listenAddress(DBusAddress.unix(dir: tmp));
    final fake = DBusClient(addr);
    await fake.requestName('org.freedesktop.secrets');
    final item = _Item();
    await fake.registerObject(_Service(item));
    await fake.registerObject(_Collection(item));
    await fake.registerObject(item);
    final k = Keychain(bus: DBusClient(addr));
    expect(await k.save('smb://nas/Media', 'alex', 'pässword'), isTrue);
    expect(await k.find('smb://nas/Media', 'alex'), 'pässword');
    expect(await k.find('smb://other/x', 'alex'), isNull);
    await k.bus!.close();
    await fake.close();
    await daemon.close();
    tmp.deleteSync(recursive: true);
  }, skip: !Platform.isLinux);
}

List<int> _name(String n) => [for (final l in n.split('.')) ...[utf8.encode(l).length, ...utf8.encode(l)], 0];

Uint8List _answer(List<(String, int, List<int>)> rr) => Uint8List.fromList([
  0, 0, 0x84, 0, 0, 0, 0, rr.length, 0, 0, 0, 0,
  for (final (n, type, data) in rr) ...[..._name(n), 0, type, 0, 1, 0, 0, 0, 120, data.length >> 8, data.length & 255, ...data],
]);

class _Item extends DBusObject {
  DBusValue? attrs, secret;
  _Item() : super(DBusObjectPath('/org/freedesktop/secrets/item/1'));
  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall m) async => DBusMethodSuccessResponse([secret!]);
}

class _Collection extends DBusObject {
  final _Item item;
  _Collection(this.item) : super(DBusObjectPath('/org/freedesktop/secrets/aliases/default'));
  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall m) async {
    item
      ..attrs = m.values[0].asStringVariantDict()['org.freedesktop.Secret.Item.Attributes']
      ..secret = m.values[1];
    return DBusMethodSuccessResponse([item.path, DBusObjectPath('/')]);
  }
}

class _Service extends DBusObject {
  final _Item item;
  _Service(this.item) : super(DBusObjectPath('/org/freedesktop/secrets'));
  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall m) async => switch (m.name) {
    'OpenSession' => DBusMethodSuccessResponse([const DBusVariant(DBusString('')), DBusObjectPath('/session')]),
    'SearchItems' => DBusMethodSuccessResponse([DBusArray.objectPath([if (item.attrs == m.values[0]) item.path]), DBusArray.objectPath(const [])]),
    _ => DBusMethodErrorResponse.unknownMethod(),
  };
}
