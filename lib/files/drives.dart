import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../core/categories.dart' show androidStorage;
import '../core/platform.dart';
import 'apps.dart';
import 'mounting.dart';
import 'volumes.dart';

enum DriveKind { system, disk, usb, card, phone, image, disc, network, folder }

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

  /// Encrypted, and not unlocked yet.
  final bool locked;

  /// Its format: ntfs, ext4…, when it's known.
  final String fs;

  /// The volume's own ID, the same after every restart.
  final String uuid;

  /// Added by hand; its [icon] is a name from `driveIcons`.
  final bool pinned;
  final String? icon;
  const Drive(this.name, this.path, this.total, this.free, {this.kind = DriveKind.disk, this.id, this.locked = false, this.fs = '', this.uuid = '', this.pinned = false, this.icon});

  Drive copyWith({String? name, String? path, int? total, int? free, bool? pinned, String? icon}) =>
      Drive(name ?? this.name, path ?? this.path, total ?? this.total, free ?? this.free, kind: kind, id: id, locked: locked, fs: fs, uuid: uuid, pinned: pinned ?? this.pinned, icon: icon ?? this.icon);

  bool get mounted => path.isNotEmpty;

  /// Can be unplugged, and so gets Eject.
  bool get removable => kind != DriveKind.system && kind != DriveKind.disk && kind != DriveKind.network && kind != DriveKind.folder;

  /// A built-in volume a person mounted, who can also unmount it. Those the system needs
  /// (at /home, say) stay.
  bool get canUnmount => kind == DriveKind.disk && id != null && (path.startsWith('/media/') || path.startsWith('/run/media/') || path.startsWith('/mnt/') || path.startsWith('/Volumes/') || pinned && Platform.isLinux);
  double get usedFraction => total <= 0 || free < 0 ? 0 : ((total - free) / total).clamp(0, 1);

  @override
  bool operator ==(Object other) => other is Drive && other.name == name && other.path == path && other.total == total && other.free == free && other.kind == kind && other.id == id && other.locked == locked && other.icon == icon && other.pinned == pinned;
  @override
  int get hashCode => Object.hash(name, path, id);
  @override
  String toString() => 'Drive($name, $path, ${kind.name})';
}

/// A drive added by hand: a folder, or a partition that's known by its [uuid].
class DrivePin {
  /// The folder; for a partition, where it was asked to be mounted ('' for the usual place).
  final String path, uuid;
  String name;
  String icon;
  final bool readOnly;
  DrivePin(this.path, this.name, {this.uuid = '', this.icon = '', this.readOnly = false});
  Map<String, dynamic> toJson() => {'path': path, 'uuid': uuid, 'name': name, 'icon': icon, 'readOnly': readOnly};
  static DrivePin? fromJson(Map j) => j['path'] is String && ('${j['path']}'.isNotEmpty || '${j['uuid'] ?? ''}'.isNotEmpty)
      ? DrivePin(j['path'], '${j['name'] ?? ''}', uuid: '${j['uuid'] ?? ''}', icon: '${j['icon'] ?? ''}', readOnly: j['readOnly'] ?? false)
      : null;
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
  late final Future<List<Drive>> Function() lister;
  DriveWatcher({Future<List<Drive>> Function()? lister}) {
    this.lister = lister ?? () => listDrives(also: {for (final x in pins) if (x.uuid.isNotEmpty) x.uuid});
  }

  /// Drives added by hand.
  final pins = <DrivePin>[];
  DrivePin? pinOf(Drive d) => pins.where((x) => x.uuid.isNotEmpty ? x.uuid == d.uuid : d.path.isNotEmpty && p.equals(x.path, d.path) || d.id == 'pin:${x.path}').firstOrNull;

  /// Puts the names and icons people gave on the drives, and adds the folders.
  Future<List<Drive>> _withPins(List<Drive> l) async {
    if (pins.isEmpty) return l;
    final out = [
      for (final d in l)
        if (pinOf(d) case final x?) d.copyWith(name: x.name.isEmpty ? null : x.name, icon: x.icon.isEmpty ? null : x.icon, pinned: true) else d,
    ];
    for (final x in pins) {
      if (x.uuid.isNotEmpty || l.any((d) => pinOf(d) == x)) continue;
      // Not there now (a disk that's unplugged): it stays, dimmed. One that hangs counts as gone.
      final there = await Directory(x.path).exists().timeout(const Duration(seconds: 3), onTimeout: () => false);
      final room = !there ? (-1, -1) : Platform.isWindows ? await Isolate.run(() => _windowsSpace(x.path)) : Platform.isAndroid ? (-1, await Sys.freeSpace(x.path)) : (await _df([x.path]))[x.path] ?? (-1, -1);
      out.add(Drive(x.name.isEmpty ? p.basename(x.path) : x.name, there ? x.path : '', room.$1, room.$2, kind: DriveKind.folder, id: 'pin:${x.path}', pinned: true, icon: x.icon.isEmpty ? null : x.icon));
    }
    return out;
  }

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
      // Volumes that aren't mounted are heard of through Disk Arbitration (see the runner).
      deviceChanged = look;
      _stops.add(() async => deviceChanged = null);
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
      final now = await _withPins(await lister()), before = drives;
      if (_disposed) return;
      drives = now;
      if (before.isNotEmpty) {
        for (final d in now) {
          if (!d.pinned && !before.any((b) => b.id == d.id)) onNew?.call(d);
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

  /// Makes a drive's files reachable, unlocking it with [password] when it's encrypted.
  /// Returns where they are. Throws a readable message.
  Future<String> mount(Drive d, {String? password}) async {
    if (d.mounted) return d.path;
    final id = d.id;
    String? at;
    final pin = pinOf(d);
    if (id == null) {
      throw DriveError('“${d.name}” can’t be opened.');
    } else if (id.startsWith('pin:')) {
      throw DriveError('“${id.substring(4)}” isn’t there now.');
    } else if (id.startsWith('mtp:')) {
      at = await kioMount(id);
    } else if (Platform.isLinux) {
      var block = id;
      if (d.locked) {
        final open = await _udisk(id, 'org.freedesktop.UDisks2.Encrypted', 'Unlock', 'o', [DBusString(password ?? '')]);
        block = open.asObjectPath().value;
      }
      try {
        if (pin != null && pin.path.isNotEmpty) {
          final dev = await _device(block);
          await mountAt(dev, pin.path, fs: d.fs, readOnly: pin.readOnly);
          at = pin.path;
        } else {
          at = (await _udisk(block, 'org.freedesktop.UDisks2.Filesystem', 'Mount', 's', const [], pin?.readOnly ?? false ? {'options': const DBusString('ro')} : const {})).asString();
        }
      } on DriveError {
        // What it unlocked for this shouldn't stay open.
        if (d.locked) await _udisk(id, 'org.freedesktop.UDisks2.Encrypted', 'Lock', '').catchError((_) => const DBusString('') as DBusValue);
        rethrow;
      }
    } else if (Platform.isMacOS) {
      at = await _macMount(d, password);
    } else if (Platform.isWindows) {
      final root = '$id\\';
      if (d.locked) {
        // Windows asks for the BitLocker password in its own window.
        await Process.start('explorer', [root], mode: ProcessStartMode.detached);
        throw DriveError('Unlock “${d.name}” in the window that Windows opened.');
      }
      final ok = await Directory(root).exists().timeout(const Duration(seconds: 25), onTimeout: () => false);
      if (!ok) throw DriveError(d.kind == DriveKind.disc ? 'There’s no disc in “${d.name}”.' : '“${d.name}” can’t be reached.');
      at = root;
    }
    if (at == null) throw DriveError('“${d.name}” couldn’t be opened.');
    await refresh(quiet: true);
    return at;
  }

  /// /dev/sdb2, from UDisks2's name for it.
  Future<String> _device(String block) async {
    final v = await DBusRemoteObject(_bus ??= DBusClient.system(), name: _udisks, path: DBusObjectPath(block)).getProperty('org.freedesktop.UDisks2.Block', 'PreferredDevice');
    return utf8.decode(v.asByteArray().where((b) => b != 0).toList());
  }

  /// Takes a built-in volume away again; it stays in the list.
  Future<void> unmount(Drive d) async {
    if (Platform.isMacOS) {
      final r = await Process.run('diskutil', ['unmount', d.path]);
      if (r.exitCode != 0) throw DriveError('“${d.name}” is still in use.', busy: true);
    } else {
      await _udisk(d.id!, 'org.freedesktop.UDisks2.Filesystem', 'Unmount', '');
      // One that was unlocked for this is locked again.
      final back = await DBusRemoteObject(_bus!, name: _udisks, path: DBusObjectPath(d.id!)).getProperty('org.freedesktop.UDisks2.Block', 'CryptoBackingDevice');
      if (back.asObjectPath().value != '/') await _udisk(back.asObjectPath().value, 'org.freedesktop.UDisks2.Encrypted', 'Lock', '');
    }
    await refresh(quiet: true);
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
      if (r.exitCode != 0) throw DriveError('“${d.name}” is still in use.', busy: true);
    } else if (Platform.isWindows) {
      final letter = d.path.substring(0, 2);
      if (!RegExp(r'^[A-Z]:$').hasMatch(letter)) return;
      await Process.run('powershell', ['-NoProfile', '-Command', "(New-Object -ComObject Shell.Application).Namespace(17).ParseName('$letter').InvokeVerb('Eject'); Start-Sleep -Milliseconds 1500"]);
      if (Directory('$letter\\').existsSync()) throw DriveError('“${d.name}” is still in use.', busy: true);
    } else {
      throw DriveError('“${d.name}” can be unplugged once nothing is being copied.');
    }
    await refresh(quiet: true);
  }

  Future<DBusValue> _udisk(String path, String iface, String method, String reply, [List<DBusValue> first = const [], Map<String, DBusValue> options = const {}]) async {
    final bus = _bus ??= DBusClient.system();
    try {
      final r = await bus.callMethod(destination: _udisks, path: DBusObjectPath(path), interface: iface, name: method, values: [...first, DBusDict.stringVariant(options)], replySignature: DBusSignature(reply));
      return r.values.isEmpty ? const DBusString('') : r.values.first;
    } on DBusMethodResponseException catch (e) {
      final n = e.response.errorName, why = e.response.values.firstOrNull;
      final text = (why is DBusString ? why.value : '').toLowerCase();
      // Windows leaves its drives "half open" with Fast Startup or after hibernating.
      if (method == 'Mount' && RegExp('hibernat|unsafe state|fast restart|unclean|dirty').hasMatch(text)) {
        throw DriveError('Windows hasn’t let go of this drive. Start Windows, turn off Fast Startup, shut it down fully, then try again.');
      }
      if (method == 'Unlock' && !n.contains('NotAuthorized')) throw DriveError('That password isn’t right.');
      if (method == 'Mount' && RegExp('unknown filesystem|wrong fs type').hasMatch(text)) {
        throw DriveError('Your system couldn’t read this drive’s format, or the drive is damaged.');
      }
      throw DriveError(
        n.endsWith('DeviceBusy')
            ? 'It’s still in use. Close what’s open on it, then try again.'
            : n.contains('NotAuthorized')
            ? 'Opening this drive needs your password, and it wasn’t given.'
            : 'The system couldn’t do that.',
        busy: n.endsWith('DeviceBusy'),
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

  /// A program still has something open on it.
  final bool busy;
  DriveError(this.message, {this.busy = false});
  @override
  String toString() => message;
}

const _udisks = 'org.freedesktop.UDisks2';

/// Everything UDisks2 knows, asked once.
Future<UdisksObjects> udisksObjects(DBusClient bus) async {
  final r = await bus
      .callMethod(destination: _udisks, path: DBusObjectPath('/org/freedesktop/UDisks2'), interface: 'org.freedesktop.DBus.ObjectManager', name: 'GetManagedObjects', replySignature: DBusSignature('a{oa{sa{sv}}}'))
      .timeout(const Duration(seconds: 4));
  return {
    for (final e in r.values.first.asDict().entries) e.key.asObjectPath().value: {for (final i in e.value.asDict().entries) i.key.asString(): i.value.asStringVariantDict()},
  };
}

/// Mounted and pluggable drives, the system's own first.
///
/// [also] names volumes (by UUID) to list even though they're usually the system's.
Future<List<Drive>> listDrives({Set<String> also = const {}}) async {
  try {
    if (Platform.isWindows) return await _windowsDrives();
    if (Platform.isAndroid) return await _androidDrives();
    if (Platform.isMacOS) return await _macDrives(also);
    return [...await _linuxDrives(also), ...await _linuxNetwork(), ...await _mtpPhones()];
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

Future<List<Drive>> _linuxDrives(Set<String> also) async {
  final root = await _df(['/']);
  final sys = Drive('File system', '/', root['/']?.$1 ?? -1, root['/']?.$2 ?? -1, kind: DriveKind.system);
  final bus = DBusClient.system();
  try {
    final objs = await udisksObjects(bus);
    return [sys, ...await _fromUdisks(objs, also)];
  } catch (_) {
    // No UDisks2 (a minimal system): what's mounted already.
    final found = {for (final (dev, at, fs) in await _mounts()) if (dev.startsWith('/dev/') && !dev.startsWith('/dev/loop') && !systemMount(at)) at: fs};
    final df = await _df(found.keys.toList());
    return [sys, for (final m in found.entries) Drive(p.basename(m.key), m.key, df[m.key]?.$1 ?? -1, df[m.key]?.$2 ?? -1, fs: m.value)];
  } finally {
    await bus.close();
  }
}

/// What's mounted: the device, where, and its format.
Future<List<(String, String, String)>> _mounts() async {
  String plain(String s) => s.replaceAllMapped(RegExp(r'\\([0-7]{3})'), (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)));
  return [
    for (final l in await File('/proc/mounts').readAsLines())
      if (l.split(' ') case [final dev, final at, final fs, ...]) (plain(dev), plain(at), fs),
  ];
}

/// Network folders the system mounted (from /etc/fstab, say).
Future<List<Drive>> _linuxNetwork() async {
  const kinds = {'nfs', 'nfs4', 'cifs', 'smb3', 'fuse.sshfs', 'davfs', 'fuse.rclone', '9p', 'virtiofs'};
  return [
    for (final (dev, at, fs) in await _mounts())
      // Sizes are left out: asking a server that's gone can hang.
      if (kinds.contains(fs) && !systemMount(at)) Drive(p.basename(at).isEmpty ? dev : p.basename(at), at, -1, -1, kind: DriveKind.network, id: null, fs: fs),
  ];
}

typedef UdisksObjects = Map<String, Map<String, Map<String, DBusValue>>>;

Future<List<Drive>> _fromUdisks(UdisksObjects objs, Set<String> also) async {
  final list = drivesFromUdisks(objs, also: also);
  final df = await _df([for (final d in list) if (d.mounted) d.path]);
  return [for (final d in list) d.copyWith(total: df[d.path]?.$1, free: df[d.path]?.$2)];
}

/// Which of UDisks2's block devices are drives a person cares about: every volume with files on
/// it, built in or not, mounted or not, and encrypted ones that are still locked. Left out is
/// what UDisks2 says to ignore, what [volumes.dart] calls the system's, and "/" itself, which
/// is listed as the main drive.
@visibleForTesting
List<Drive> drivesFromUdisks(UdisksObjects objs, {Set<String> also = const {}}) {
  String bytes(DBusValue? v) => v == null ? '' : utf8.decode(v.asByteArray().where((b) => b != 0).toList(), allowMalformed: true);
  final out = <Drive>[];
  for (final MapEntry(key: path, value: o) in objs.entries) {
    final fs = o['org.freedesktop.UDisks2.Filesystem'], crypt = o['org.freedesktop.UDisks2.Encrypted'], b = o['org.freedesktop.UDisks2.Block'];
    final uuid = b?['IdUUID']?.asString() ?? '', asked = also.contains(uuid);
    if (b == null || fs == null && crypt == null || !asked && (b['HintIgnore']?.asBoolean() ?? false)) continue;
    // An unlocked one shows as the volume inside it.
    if (fs == null && (crypt!['CleartextDevice']?.asObjectPath().value ?? '/') != '/') continue;
    if (!asked && systemPartition(o['org.freedesktop.UDisks2.Partition']?['Type']?.asString())) continue;
    final at = [for (final m in fs?['MountPoints']?.asArray() ?? const <DBusValue>[]) bytes(m)];
    final mine = at.contains('/') ? null : bestMount(at) ?? (asked ? at.firstOrNull : null);
    if (at.isNotEmpty && mine == null) continue;
    final image = o['org.freedesktop.UDisks2.Loop'];
    final backing = image == null ? '' : bytes(image['BackingFile']);
    // Snaps and other apps mount images of their own.
    if (image != null && (backing.isEmpty || systemImage(backing) || (b['IdType']?.asString() ?? '') == 'squashfs' && mine == null)) continue;

    // The disk it's on; for an unlocked volume, the disk under the locked one.
    final under = objs[b['CryptoBackingDevice']?.asObjectPath().value]?['org.freedesktop.UDisks2.Block'];
    final drive = objs[((under ?? b)['Drive'] ?? b['Drive'])?.asObjectPath().value]?['org.freedesktop.UDisks2.Drive'];
    final size = b['Size']?.asUint64() ?? -1;
    if (size == 0) continue; // a reader with no card in it
    final media = drive?['Media']?.asString() ?? '', type = b['IdType']?.asString() ?? '', link = drive?['ConnectionBus']?.asString() ?? '';
    final plug = (drive?['Removable']?.asBoolean() ?? false) || const {'usb', 'ieee1394'}.contains(link);
    final kind = image != null
        ? DriveKind.image
        : drive?['Optical']?.asBoolean() ?? false
        ? DriveKind.disc
        : media.startsWith('flash') || link == 'sdio'
        ? DriveKind.card
        : plug
        ? DriveKind.usb
        : DriveKind.disk;
    final hint = b['HintName']?.asString() ?? '', label = b['IdLabel']?.asString() ?? '';
    final model = '${drive?['Vendor']?.asString() ?? ''} ${drive?['Model']?.asString() ?? ''}'.trim();
    // A stick without a name is known by its maker; a built-in volume by its size.
    final name = [hint, label, p.basename(backing), if (kind != DriveKind.disk) model].firstWhere((x) => x.isNotEmpty, orElse: () => volumeName('', size, type));
    out.add(Drive(name, mine ?? '', size, -1, kind: kind, id: path, locked: fs == null, fs: type, uuid: uuid));
  }
  return out..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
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

/// Reads a property list as Dart values.
@visibleForTesting
dynamic readPlist(String xml) {
  dynamic read(XmlElement e) => switch (e.localName) {
    'dict' => {
      for (final (i, k) in e.childElements.indexed)
        if (k.localName == 'key') k.innerText: read(e.childElements.elementAt(i + 1)),
    },
    'array' => [for (final x in e.childElements) read(x)],
    'integer' => int.tryParse(e.innerText.trim()) ?? 0,
    'true' => true,
    'false' => false,
    _ => e.innerText,
  };
  return read(XmlDocument.parse(xml).rootElement.childElements.first);
}

Future<Map> diskutil(List<String> args) async {
  final r = await Process.run('diskutil', args, stdoutEncoding: utf8).timeout(const Duration(seconds: 15));
  return r.exitCode == 0 ? readPlist('${r.stdout}') as Map : const {};
}

/// The volumes `diskutil` knows, mounted or not, like Finder and Disk Utility show them.
/// [list] is `diskutil list -plist`, [apfs] `diskutil apfs list -plist`, [external] the names
/// of the whole disks that can be unplugged.
@visibleForTesting
List<Drive> drivesFromDiskutil(Map list, Map apfs, Set<String> external, {Set<String> also = const {}}) {
  final roles = <String, List<String>>{}, locked = <String>{}, room = <String, (int, int)>{};
  for (final c in apfs['Containers'] as List? ?? const []) {
    for (final v in (c as Map)['Volumes'] as List? ?? const []) {
      final id = '${(v as Map)['DeviceIdentifier']}';
      roles[id] = List<String>.from(v['Roles'] as List? ?? const []);
      if (v['Locked'] == true) locked.add(id);
      room[id] = (c['CapacityCeiling'] as int? ?? -1, c['CapacityFree'] as int? ?? -1);
    }
  }
  final out = <Drive>[];
  for (final disk in (list['AllDisksAndPartitions'] as List? ?? const []).cast<Map>()) {
    final whole = '${disk['DeviceIdentifier']}';
    // A disk without partitions is its own volume.
    final parts = [...(disk['Partitions'] as List? ?? const []).cast<Map>(), ...(disk['APFSVolumes'] as List? ?? const []).cast<Map>()];
    for (final v in parts.isEmpty ? [disk] : parts) {
      final id = '${v['DeviceIdentifier']}', name = '${v['VolumeName'] ?? ''}', at = '${v['MountPoint'] ?? ''}';
      final uuid = '${v['VolumeUUID'] ?? v['DiskUUID'] ?? ''}', asked = also.contains(uuid);
      if (at == '/' || !asked && (systemPartition('${v['Content'] ?? ''}') || systemRole(roles[id] ?? const []))) continue;
      if (at.isNotEmpty && systemMount(at)) continue;
      // The running system's own data volume, and containers, which have no name.
      if (!asked && name.isEmpty && at.isEmpty || v['OSInternal'] == true) continue;
      final size = room[id]?.$1 ?? v['Size'] as int? ?? -1;
      out.add(Drive(volumeName(name, size), at, size, room[id]?.$2 ?? -1, kind: external.contains(whole) ? DriveKind.usb : DriveKind.disk, id: id, locked: at.isEmpty && locked.contains(id), uuid: uuid));
    }
  }
  return out;
}

Future<List<Drive>> _macDrives(Set<String> also) async {
  final root = (await _df(['/']))['/'];
  final sys = Drive('Macintosh HD', '/', root?.$1 ?? -1, root?.$2 ?? -1, kind: DriveKind.system, id: '/');
  var disks = <Drive>[];
  try {
    final [list, apfs, ext] = await Future.wait([diskutil(['list', '-plist']), diskutil(['apfs', 'list', '-plist']), diskutil(['list', '-plist', 'external'])]);
    // Volumes of a system that isn't running are kept; the running one's are at /System.
    disks = drivesFromDiskutil(list, apfs, {for (final d in ext['WholeDisks'] as List? ?? const []) '$d'}, also: also);
  } catch (_) {}
  // The rest of /Volumes: network folders, and everything if diskutil didn't answer.
  final had = {for (final d in disks) d.path}, more = <String>[];
  await for (final e in Directory('/Volumes').list(followLinks: false)) {
    // The system disk is a link here.
    if (e is Directory && !had.contains(e.path) && !p.basename(e.path).startsWith('.')) more.add(e.path);
  }
  final df = await _df([for (final d in disks) if (d.mounted) d.path]);
  return [
    sys,
    for (final d in disks) d.copyWith(total: df[d.path]?.$1, free: df[d.path]?.$2),
    for (final x in more) Drive(p.basename(x), x, -1, -1, kind: disks.isEmpty ? DriveKind.usb : DriveKind.network, id: x),
  ];
}

Future<String?> _macMount(Drive d, String? password) async {
  final id = d.id!;
  if (!RegExp(r'^disk\d+(s\d+)*$').hasMatch(id)) throw DriveError('“${d.name}” can’t be opened.');
  if (d.locked) {
    // The password goes in on stdin, where nobody else can see it.
    final proc = await Process.start('diskutil', ['apfs', 'unlockVolume', id, '-stdinpassphrase']);
    unawaited(proc.stdout.drain<void>());
    unawaited(proc.stderr.drain<void>());
    proc.stdin.write(password ?? '');
    await proc.stdin.close();
    if (await proc.exitCode != 0) throw DriveError('That password isn’t right.');
  } else {
    final r = await Process.run('diskutil', ['mount', id]);
    if (r.exitCode != 0) throw DriveError('macOS couldn’t open “${d.name}”.');
  }
  final at = '${(await diskutil(['info', '-plist', id]))['MountPoint'] ?? ''}';
  return at.isEmpty ? null : at;
}

Future<List<Drive>> _androidDrives() async {
  final l = await shellChannel.invokeListMethod<Map>('volumes') ?? const <Map>[];
  return [
    for (final v in l)
      if (v['path'] case final String path)
        Drive(v['removable'] == true ? '${v['name']}' : 'Internal storage', path, (v['total'] as int?) ?? -1, await Sys.freeSpace(path), kind: v['removable'] != true
            ? DriveKind.system
            : '${v['name']}'.toUpperCase().contains('USB')
            ? DriveKind.usb
            : DriveKind.card, id: path),
    if (l.isEmpty) Drive('Internal storage', androidStorage, -1, await Sys.freeSpace(androidStorage), kind: DriveKind.system),
  ];
}

/// Every volume Explorer shows: all with a letter, locked and unreachable ones included.
Future<List<Drive>> _windowsDrives() async {
  final mapped = await _windowsMapped();
  // Off the main thread: a disk that has to spin up first would stop the window.
  final found = await Isolate.run(_windowsLetters);
  final out = <Drive>[];
  for (final v in found) {
    final letter = v.letter;
    if (v.type == 4) {
      out.add(await _windowsNetwork(letter, mapped.remove(letter) ?? v.remote));
    } else if (v.ready) {
      final name = v.label.isNotEmpty ? v.label : v.type == 2 ? 'USB drive' : v.type == 5 ? 'Disc' : 'Local Disk';
      out.add(Drive('$name ($letter)', '$letter\\', v.total, v.free, kind: _windowsKind(v), id: letter, fs: v.fs));
    } else if (v.type == 5) {
      out.add(Drive('Disc drive ($letter)', '', -1, -1, kind: DriveKind.disc, id: letter));
    } else if (await _bitLocked(letter)) {
      out.add(Drive('${v.type == 2 ? 'USB drive' : 'Local Disk'} ($letter)', '', -1, -1, kind: _windowsKind(v), id: letter, locked: true));
    } else if (v.type == 3) {
      // No format Windows knows. Explorer shows it too, and says so when it's opened.
      out.add(Drive('Local Disk ($letter)', '', -1, -1, kind: _windowsKind(v), id: letter));
    }
    // What's left is a card reader with no card in it.
  }
  // Mapped drives whose server is away have a letter in the registry only.
  for (final m in mapped.entries) {
    out.add(await _windowsNetwork(m.key, m.value));
  }
  return out..sort((a, b) => a.id!.compareTo(b.id!));
}

DriveKind _windowsKind(_Letter v) => v.system
    ? DriveKind.system
    : v.type == 5
    ? DriveKind.disc
    : v.type == 2 || v.usb
    ? DriveKind.usb
    : DriveKind.disk;

/// "Media (\\nas) (Z:)", with its room when the server answers soon.
Future<Drive> _windowsNetwork(String letter, String remote) async {
  final parts = remote.split(r'\').where((s) => s.isNotEmpty).toList(), root = '$letter\\';
  final name = parts.length > 1 ? '${parts.last} (${parts.first})' : 'Network drive';
  try {
    final (total, free) = await Isolate.run(() => _windowsSpace(root)).timeout(const Duration(seconds: 2));
    if (total >= 0) return Drive('$name ($letter)', root, total, free, kind: DriveKind.network, id: letter);
  } catch (_) {}
  return Drive('$name ($letter)', '', -1, -1, kind: DriveKind.network, id: letter);
}

/// The mapped drives Windows remembers: letter and \\server\share.
Future<Map<String, String>> _windowsMapped() async {
  try {
    final r = await Process.run('reg', ['query', r'HKCU\Network', '/s', '/v', 'RemotePath'], stdoutEncoding: systemEncoding).timeout(const Duration(seconds: 4));
    return mappedDrives('${r.stdout}');
  } catch (_) {
    return {};
  }
}

@visibleForTesting
Map<String, String> mappedDrives(String text) {
  final out = <String, String>{};
  String? letter;
  for (final l in const LineSplitter().convert(text)) {
    if (RegExp(r'\\Network\\([A-Za-z])\s*$').firstMatch(l) case final m?) letter = '${m[1]!.toUpperCase()}:';
    if (RegExp(r'^\s+RemotePath\s+REG_\w+\s+(.+?)\s*$').firstMatch(l) case final m? when letter != null) out[letter] = m[1]!;
  }
  return out;
}

/// Whether BitLocker has a volume locked. Asking takes a second, so the answer is kept until
/// something is plugged in or unlocked.
final _lockedCache = <String, (bool, DateTime)>{};
Future<bool> _bitLocked(String letter) async {
  final had = _lockedCache[letter];
  if (had != null && DateTime.now().difference(had.$2) < const Duration(minutes: 2)) return had.$1;
  var locked = false;
  try {
    final r = await Process.run('powershell', ['-NoProfile', '-NonInteractive', '-Command', "(New-Object -ComObject Shell.Application).NameSpace('$letter').Self.ExtendedProperty('System.Volume.BitLockerProtection')"]).timeout(const Duration(seconds: 8));
    locked = '${r.stdout}'.trim() == '6';
  } catch (_) {}
  _lockedCache[letter] = (locked, DateTime.now());
  return locked;
}

class _Letter {
  final String letter, label, fs, remote;
  final int type, total, free; // type: 2 removable, 3 fixed, 4 network, 5 optical, 6 RAM
  final bool ready, usb, system;
  const _Letter(this.letter, this.type, {this.label = '', this.fs = '', this.remote = '', this.total = -1, this.free = -1, this.ready = false, this.usb = false, this.system = false});
}

(int, int) _windowsSpace(String root) => using((a) {
  final space = DynamicLibrary.open('kernel32.dll').lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>), int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)>('GetDiskFreeSpaceExW');
  final free = a<Uint64>(), total = a<Uint64>();
  return space(root.toNativeUtf16(allocator: a), free, total, nullptr) != 0 ? (total.value, free.value) : (-1, -1);
});

List<_Letter> _windowsLetters() {
  final k = DynamicLibrary.open('kernel32.dll');
  // No "insert a disk" windows from asking about an empty drive.
  k.lookupFunction<Int32 Function(Uint32, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>('SetThreadErrorMode')(1, nullptr);
  final logical = k.lookupFunction<Uint32 Function(), int Function()>('GetLogicalDrives');
  final typeOf = k.lookupFunction<Uint32 Function(Pointer<Utf16>), int Function(Pointer<Utf16>)>('GetDriveTypeW');
  final info = k.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Utf16>, Uint32, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, Uint32), int Function(Pointer<Utf16>, Pointer<Utf16>, int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Utf16>, int)>('GetVolumeInformationW');
  final mask = logical(), sys = (Platform.environment['SystemDrive'] ?? 'C:').toUpperCase();
  final out = <_Letter>[];
  for (var i = 0; i < 26; i++) {
    if (mask & (1 << i) == 0) continue;
    final letter = '${String.fromCharCode(65 + i)}:', root = '$letter\\';
    using((a) {
      final r = root.toNativeUtf16(allocator: a), type = typeOf(r);
      if (type == 4) return out.add(_Letter(letter, 4, remote: _windowsRemote(letter)));
      final name = a<Uint16>(261).cast<Utf16>(), fs = a<Uint16>(261).cast<Utf16>();
      final ready = info(r, name, 261, nullptr, nullptr, nullptr, fs, 261) != 0;
      final (total, free) = ready ? _windowsSpace(root) : (-1, -1);
      out.add(_Letter(letter, type, label: ready ? name.toDartString() : '', fs: ready ? fs.toDartString() : '', total: total, free: free, ready: ready, usb: type == 3 && _onUsb(k, letter), system: letter == sys));
    });
  }
  return out;
}

String _windowsRemote(String letter) => using((a) {
  final get = DynamicLibrary.open('mpr.dll').lookupFunction<Uint32 Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Uint32>), int Function(Pointer<Utf16>, Pointer<Utf16>, Pointer<Uint32>)>('WNetGetConnectionW');
  final name = a<Uint16>(1024).cast<Utf16>(), n = a<Uint32>()..value = 1024;
  return get(letter.toNativeUtf16(allocator: a), name, n) == 0 ? name.toDartString() : '';
});

/// Whether a "fixed" disk hangs on USB: big external drives say they're fixed.
bool _onUsb(DynamicLibrary k, String letter) => using((a) {
  final open = k.lookupFunction<IntPtr Function(Pointer<Utf16>, Uint32, Uint32, Pointer<Void>, Uint32, Uint32, IntPtr), int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)>('CreateFileW');
  final ask = k.lookupFunction<Int32 Function(IntPtr, Uint32, Pointer<Uint8>, Uint32, Pointer<Uint8>, Uint32, Pointer<Uint32>, Pointer<Void>), int Function(int, int, Pointer<Uint8>, int, Pointer<Uint8>, int, Pointer<Uint32>, Pointer<Void>)>('DeviceIoControl');
  final close = k.lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
  // No access asked for, only questions about the device; that needs no administrator.
  final h = open('\\\\.\\$letter'.toNativeUtf16(allocator: a), 0, 3, nullptr, 3, 0, 0);
  if (h == -1) return false;
  try {
    final query = a<Uint8>(12), answer = a<Uint8>(1024), n = a<Uint32>();
    query.asTypedList(12).fillRange(0, 12, 0);
    if (ask(h, 0x2D1400 /* IOCTL_STORAGE_QUERY_PROPERTY */, query, 12, answer, 1024, n, nullptr) == 0 || n.value < 32) return false;
    return (answer + 28).cast<Uint32>().value == 7; // BusTypeUsb
  } finally {
    close(h);
  }
});
