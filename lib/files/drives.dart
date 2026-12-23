import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/platform.dart';
import 'apps.dart';
import 'places.dart';

enum DriveKind { system, disk, usb, card, phone, image, disc }

/// A drive or volume to show under Drives.
class Drive {
  final String name;

  /// Where its files are; empty while it isn't mounted.
  final String path;
  final int total; // bytes, -1 when unknown
  final int free;
  final DriveKind kind;

  /// What the system calls it (a UDisks2 object, an mtp:// address), for mounting and ejecting.
  final String? id;
  const Drive(this.name, this.path, this.total, this.free, {this.kind = DriveKind.disk, this.id});

  bool get mounted => path.isNotEmpty;

  /// Can be unplugged, and so gets Eject.
  bool get removable => kind != DriveKind.system && kind != DriveKind.disk;
  double get usedFraction => total <= 0 || free < 0 ? 0 : ((total - free) / total).clamp(0, 1);

  @override
  bool operator ==(Object other) => other is Drive && other.name == name && other.path == path && other.total == total && other.free == free && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(name, path, id);
  @override
  String toString() => 'Drive($name, $path, ${kind.name})';
}

/// The drives on this device, live: they show up when plugged in and go when unplugged.
class DriveWatcher extends ChangeNotifier {
  List<Drive> drives = const [];
  bool scanning = false;
  bool _auto = true, _started = false;
  final _stops = <Future<void> Function()>[];
  Timer? _soon;
  DBusClient? _bus;

  /// Called with a drive that wasn't there at the last look.
  void Function(Drive d)? onNew;

  /// How drives are listed. Replaceable in tests.
  final Future<List<Drive>> Function() lister;
  DriveWatcher({Future<List<Drive>> Function()? lister}) : lister = lister ?? listDrives;

  /// Looks once, then keeps looking when something is plugged in ([auto]).
  Future<void> start({bool auto = true}) async {
    _started = true;
    await refresh();
    setAuto(auto);
  }

  void setAuto(bool on) {
    if (!_started || on == _auto && _stops.isNotEmpty) return;
    _auto = on;
    for (final s in _stops) {
      unawaited(s().catchError((_) {}));
    }
    _stops.clear();
    if (on) _listen();
  }

  void _listen() {
    void look() {
      _soon?.cancel();
      _soon = Timer(const Duration(milliseconds: 700), refresh);
    }

    if (Platform.isLinux) {
      // UDisks2 says when a disk, card or image comes or goes, and when it's mounted.
      try {
        final bus = _bus ??= DBusClient.system();
        final sub = DBusSignalStream(bus, sender: _udisks, pathNamespace: DBusObjectPath('/org/freedesktop/UDisks2')).listen((s) {
          // Jobs and SMART updates are noise.
          if (!s.path.value.contains('/jobs/')) look();
        }, onError: (_) {});
        _stops.add(sub.cancel);
      } catch (_) {}
    } else if (Platform.isMacOS) {
      try {
        _stops.add(Directory('/Volumes').watch().listen((_) => look(), onError: (_) {}).cancel);
      } catch (_) {}
    } else {
      // Windows (WM_DEVICECHANGE) and Android (media broadcasts) call in.
      deviceChanged = look;
      _stops.add(() async => deviceChanged = null);
    }
    // Phones over MTP and network drives have no signal of their own.
    final t = Timer.periodic(const Duration(seconds: 30), (_) => refresh(quiet: true));
    _stops.add(() async => t.cancel());
  }

  /// Set while something wants to hear about plugged-in devices.
  static VoidCallback? deviceChanged;

  Future<void> refresh({bool quiet = false}) async {
    if (scanning) return;
    scanning = !quiet;
    if (!quiet) notifyListeners();
    try {
      final now = await lister(), before = drives;
      if (_disposed) return;
      drives = now;
      if (before.isNotEmpty) {
        for (final d in now) {
          if (!before.any((b) => b.id == d.id && b.name == d.name)) onNew?.call(d);
        }
      }
      if (!quiet || !listEquals(before, now)) notifyListeners();
    } finally {
      if (scanning) {
        scanning = false;
        if (!_disposed) notifyListeners();
      }
    }
  }

  /// Makes a drive's files reachable. Returns where they are. Throws a readable message.
  Future<String> mount(Drive d) async {
    if (d.mounted) return d.path;
    final id = d.id;
    String? at;
    if (id != null && id.startsWith('mtp:')) {
      at = await kioMount(id);
    } else if (id != null && Platform.isLinux) {
      final r = await _udisk(id, 'org.freedesktop.UDisks2.Filesystem', 'Mount', 's');
      at = r.asString();
    }
    if (at == null) throw DriveError('“${d.name}” couldn’t be opened.');
    await refresh(quiet: true);
    return at;
  }

  /// Unmounts and lets go of a drive, so it can be unplugged safely.
  Future<void> eject(Drive d) async {
    if (Platform.isLinux && d.id != null && !d.id!.startsWith('mtp:')) {
      final bus = _bus ??= DBusClient.system();
      if (d.mounted) await _udisk(d.id!, 'org.freedesktop.UDisks2.Filesystem', 'Unmount', '');
      try {
        final block = DBusRemoteObject(bus, name: _udisks, path: DBusObjectPath(d.id!));
        if (d.kind == DriveKind.image) {
          await _udisk(d.id!, 'org.freedesktop.UDisks2.Loop', 'Delete', '');
        } else {
          final drive = (await block.getProperty('org.freedesktop.UDisks2.Block', 'Drive')).asObjectPath().value;
          final can = drive == '/' ? false : (await DBusRemoteObject(bus, name: _udisks, path: DBusObjectPath(drive)).getProperty('org.freedesktop.UDisks2.Drive', 'CanPowerOff')).asBoolean();
          await _udisk(drive, 'org.freedesktop.UDisks2.Drive', can ? 'PowerOff' : 'Eject', '');
        }
      } catch (_) {
        // Unmounted is what matters; some card readers can't eject.
      }
    } else if (Platform.isMacOS) {
      final r = await Process.run('diskutil', ['eject', d.path]);
      if (r.exitCode != 0) throw DriveError('“${d.name}” is still in use.');
    } else if (Platform.isWindows) {
      final letter = d.path.substring(0, 2);
      if (!RegExp(r'^[A-Z]:$').hasMatch(letter)) return;
      await Process.run('powershell', ['-NoProfile', '-Command', "(New-Object -ComObject Shell.Application).Namespace(17).ParseName('$letter').InvokeVerb('Eject'); Start-Sleep -Milliseconds 1500"]);
      if (Directory('$letter\\').existsSync()) throw DriveError('“${d.name}” is still in use.');
    } else {
      throw DriveError('“${d.name}” can be unplugged once nothing is being copied.');
    }
    await refresh(quiet: true);
  }

  Future<DBusValue> _udisk(String path, String iface, String method, String reply) async {
    final bus = _bus ??= DBusClient.system();
    try {
      final r = await bus.callMethod(destination: _udisks, path: DBusObjectPath(path), interface: iface, name: method, values: [DBusDict.stringVariant(const {})], replySignature: DBusSignature(reply));
      return r.values.isEmpty ? const DBusString('') : r.values.first;
    } on DBusMethodResponseException catch (e) {
      final n = e.response.errorName;
      throw DriveError(
        n.endsWith('DeviceBusy')
            ? 'It’s still in use. Close what’s open on it, then try again.'
            : n.contains('NotAuthorized')
            ? 'Your system didn’t allow that.'
            : 'The system couldn’t do that.',
      );
    }
  }

  bool _disposed = false;
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _soon?.cancel();
    for (final s in _stops) {
      unawaited(s().catchError((_) {}));
    }
    unawaited(_bus?.close());
    super.dispose();
  }
}

class DriveError implements Exception {
  final String message;
  DriveError(this.message);
  @override
  String toString() => message;
}

const _udisks = 'org.freedesktop.UDisks2';

/// Mounted and pluggable drives, the system's own first.
Future<List<Drive>> listDrives() async {
  try {
    if (Platform.isWindows) return _windowsDrives();
    if (Platform.isAndroid) return await _androidDrives();
    if (Platform.isMacOS) return await _macDrives();
    return [...await _linuxDrives(), ...await _mtpPhones()];
  } catch (_) {
    final root = Platform.isWindows ? r'C:\' : '/';
    return [Drive(Platform.isWindows ? 'Local Disk (C:)' : 'File system', root, -1, -1, kind: DriveKind.system)];
  }
}

/// Size and free space of mounted paths, from df.
Future<Map<String, (int, int)>> _df(List<String> paths) async {
  final out = <String, (int, int)>{};
  for (final path in paths) {
    try {
      final r = await Process.run('df', ['-Pk', path]).timeout(const Duration(seconds: 3));
      final c = (r.stdout as String).trim().split('\n').last.split(RegExp(r'\s+'));
      out[path] = ((int.tryParse(c[1]) ?? -1) * 1024, (int.tryParse(c[3]) ?? -1) * 1024);
    } catch (_) {}
  }
  return out;
}

Future<List<Drive>> _linuxDrives() async {
  final root = await _df(['/']);
  final sys = Drive('File system', '/', root['/']?.$1 ?? -1, root['/']?.$2 ?? -1, kind: DriveKind.system);
  final bus = DBusClient.system();
  try {
    final r = await bus
        .callMethod(destination: _udisks, path: DBusObjectPath('/org/freedesktop/UDisks2'), interface: 'org.freedesktop.DBus.ObjectManager', name: 'GetManagedObjects', replySignature: DBusSignature('a{oa{sa{sv}}}'))
        .timeout(const Duration(seconds: 4));
    final objs = {
      for (final e in r.values.first.asDict().entries) e.key.asObjectPath().value: {for (final i in e.value.asDict().entries) i.key.asString(): i.value.asStringVariantDict()},
    };
    return [sys, ...await _fromUdisks(objs)];
  } catch (_) {
    // No UDisks2 (a minimal system): what's mounted in the usual places.
    final found = <String>[];
    for (final l in await File('/proc/mounts').readAsLines()) {
      final m = l.split(' ')[1].replaceAll(r'\040', ' ');
      if (_userMount(m)) found.add(m);
    }
    final df = await _df(found);
    return [sys, for (final m in found) Drive(p.basename(m), m, df[m]?.$1 ?? -1, df[m]?.$2 ?? -1, kind: DriveKind.usb)];
  } finally {
    await bus.close();
  }
}

bool _userMount(String m) => m.startsWith('/media/') || m.startsWith('/run/media/') || (m.startsWith('/mnt/') && m.split('/').length == 3);

typedef UdisksObjects = Map<String, Map<String, Map<String, DBusValue>>>;

Future<List<Drive>> _fromUdisks(UdisksObjects objs) async {
  final list = drivesFromUdisks(objs);
  final df = await _df([for (final d in list) if (d.mounted) d.path]);
  return [for (final d in list) Drive(d.name, d.path, df[d.path]?.$1 ?? d.total, df[d.path]?.$2 ?? -1, kind: d.kind, id: d.id)];
}

/// Which of UDisks2's block devices are drives a person cares about: anything mounted under
/// /media, /run/media or /mnt, and everything that can be plugged in, mounted or not.
@visibleForTesting
List<Drive> drivesFromUdisks(UdisksObjects objs) {
  String bytes(DBusValue? v) => v == null ? '' : utf8.decode(v.asByteArray().where((b) => b != 0).toList(), allowMalformed: true);
  final out = <Drive>[];
  for (final MapEntry(key: path, value: o) in objs.entries) {
    final fs = o['org.freedesktop.UDisks2.Filesystem'], b = o['org.freedesktop.UDisks2.Block'];
    if (fs == null || b == null || (b['HintIgnore']?.asBoolean() ?? false)) continue;
    final at = [for (final m in fs['MountPoints']?.asArray() ?? const <DBusValue>[]) bytes(m)];
    final mine = at.where(_userMount).firstOrNull;
    final drive = objs[b['Drive']?.asObjectPath().value]?['org.freedesktop.UDisks2.Drive'];
    final image = o['org.freedesktop.UDisks2.Loop'];
    if (image != null) {
      if (mine == null) continue; // snaps and other system images
    } else {
      final plug = (drive?['Removable']?.asBoolean() ?? false) || const {'usb', 'sdio', 'ieee1394'}.contains(drive?['ConnectionBus']?.asString());
      if (mine == null && (!plug || at.isNotEmpty || (b['HintSystem']?.asBoolean() ?? false))) continue;
    }
    final size = b['Size']?.asUint64() ?? -1;
    final label = b['IdLabel']?.asString() ?? '';
    final model = '${drive?['Vendor']?.asString() ?? ''} ${drive?['Model']?.asString() ?? ''}'.trim();
    final media = drive?['Media']?.asString() ?? '';
    final kind = image != null
        ? DriveKind.image
        : drive?['Optical']?.asBoolean() ?? false
        ? DriveKind.disc
        : media.startsWith('flash') || drive?['ConnectionBus']?.asString() == 'sdio'
        ? DriveKind.card
        : (drive?['Removable']?.asBoolean() ?? false) || drive?['ConnectionBus']?.asString() == 'usb'
        ? DriveKind.usb
        : DriveKind.disk;
    final backing = image == null ? '' : p.basename(bytes(image['BackingFile']));
    out.add(
      Drive(
        label.isNotEmpty
            ? label
            : backing.isNotEmpty
            ? backing
            : model.isNotEmpty
            ? model
            : '${(size / 1e9).round()} GB drive',
        mine ?? '',
        size,
        -1,
        kind: kind,
        id: path,
      ),
    );
  }
  return out..sort((a, b) => a.name.compareTo(b.name));
}

/// Phones and cameras plugged in by USB (MTP), on KDE through KIO.
Future<List<Drive>> _mtpPhones() async {
  if (!(Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase().contains('KDE')) return const [];
  // Asking KIO is slow, so only when something on USB could be a phone.
  if (!await _maybePhone()) return const [];
  try {
    final r = await Process.run('kioclient', ['ls', 'mtp:/']).timeout(const Duration(seconds: 6));
    if (r.exitCode != 0) return const [];
    final mounted = _kioMounts;
    return [
      for (final n in (r.stdout as String).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty && l != '.' && l != '..'))
        Drive(n, mounted['mtp:/$n'] ?? '', -1, -1, kind: DriveKind.phone, id: 'mtp:/$n'),
    ];
  } catch (_) {
    return const [];
  }
}

Future<bool> _maybePhone() async {
  try {
    await for (final d in Directory('/sys/bus/usb/devices').list()) {
      final f = File(p.join(d.path, 'interface'));
      // Interface 6 is "still image", which MTP and PTP use; Android calls it MTP.
      final c = File(p.join(d.path, 'bInterfaceClass'));
      if (await c.exists() && (await c.readAsString()).trim() == '06') return true;
      if (await f.exists() && (await f.readAsString()).toUpperCase().contains('MTP')) return true;
    }
  } catch (_) {}
  return false;
}

final _kioMounts = <String, String>{};

/// KDE: makes any KIO address (smb, sftp, mtp…) reachable as a folder, through KIOFuse.
/// Null when KIOFuse isn't installed. Throws [DriveError] when the address can't be opened.
Future<String?> kioMount(String url) async {
  final bus = DBusClient.session();
  try {
    final r = await bus
        .callMethod(destination: 'org.kde.KIOFuse', path: DBusObjectPath('/org/kde/KIOFuse'), interface: 'org.kde.KIOFuse.VFS', name: 'mountUrl', values: [DBusString(url)], replySignature: DBusSignature('s'))
        .timeout(const Duration(seconds: 60));
    final at = r.values.first.asString();
    if (at.isEmpty) return null;
    return _kioMounts[url] = at;
  } on DBusServiceUnknownException {
    return null;
  } on DBusMethodResponseException catch (e) {
    throw DriveError(e.response.values.isEmpty ? 'It couldn’t be opened.' : e.response.values.first.asString().replaceAll(RegExp(r'://[^@/\s]*@'), '://'));
  } on TimeoutException {
    throw DriveError('It didn’t answer in time.');
  } finally {
    await bus.close();
  }
}

Future<List<Drive>> _macDrives() async {
  final paths = ['/'];
  await for (final e in Directory('/Volumes').list(followLinks: false)) {
    if (e is Directory) paths.add(e.path); // the system disk is a link here
  }
  final df = await _df(paths);
  return [for (final x in paths) Drive(x == '/' ? 'Macintosh HD' : p.basename(x), x, df[x]?.$1 ?? -1, df[x]?.$2 ?? -1, kind: x == '/' ? DriveKind.system : DriveKind.usb, id: x)];
}

Future<List<Drive>> _androidDrives() async {
  final l = await shellChannel.invokeListMethod<Map>('volumes') ?? const <Map>[];
  return [
    for (final v in l)
      if (v['path'] case final String path)
        Drive(v['removable'] == true ? '${v['name']}' : 'Internal storage', path, (v['total'] as int?) ?? -1, await Sys.freeSpace(path), kind: v['removable'] == true ? DriveKind.card : DriveKind.system, id: path),
    if (l.isEmpty) Drive('Internal storage', androidRoot, -1, await Sys.freeSpace(androidRoot), kind: DriveKind.system),
  ];
}

List<Drive> _windowsDrives() {
  final k = DynamicLibrary.open('kernel32.dll');
  final logical = k.lookupFunction<Uint32 Function(), int Function()>('GetLogicalDrives');
  final typeOf = k.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetDriveTypeW');
  final info = k.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, Uint32), int Function(Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, int)>('GetVolumeInformationW');
  final space = k.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>), int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)>('GetDiskFreeSpaceExW');
  final mask = logical(), sys = (Platform.environment['SystemDrive'] ?? 'C:').toUpperCase();
  final out = <Drive>[];
  for (var i = 0; i < 26; i++) {
    if (mask & (1 << i) == 0) continue;
    final letter = '${String.fromCharCode(65 + i)}:', root = '$letter\\';
    using((a) {
      final r = root.toNativeUtf16(allocator: a), name = a<Uint16>(261).cast<Utf16>();
      final type = typeOf(r); // 2 removable, 3 fixed, 4 network, 5 optical, 6 RAM
      // An empty card reader has a letter but no volume.
      if (info(r, name, 261, nullptr, nullptr, nullptr, nullptr, 0) == 0) return;
      final free = a<Uint64>(), total = a<Uint64>();
      final ok = space(r, free, total, nullptr) != 0;
      final label = name.toDartString();
      out.add(
        Drive(
          '${label.isNotEmpty ? label : type == 4 ? 'Network drive' : type == 2 ? 'USB drive' : 'Local Disk'} ($letter)',
          root,
          ok ? total.value : -1,
          ok ? free.value : -1,
          kind: letter == sys
              ? DriveKind.system
              : type == 2
              ? DriveKind.usb
              : type == 5
              ? DriveKind.disc
              : DriveKind.disk,
          id: root,
        ),
      );
    });
  }
  return out;
}
