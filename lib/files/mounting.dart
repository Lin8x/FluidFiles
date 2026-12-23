import 'dart:convert';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'drives.dart';
import 'volumes.dart';

/// One partition of a disk in this computer, hidden ones too, for "Mount a partition".
class Partition {
  /// What mounts it: /dev/sdb2, disk3s1, or \\?\Volume{…}\.
  final String device;
  final String label, fs, uuid;
  final int size;

  /// Where it is now, or ''.
  final String at;

  /// Usually left out of the list, being the system's.
  final bool hidden;
  final bool locked;
  const Partition(this.device, {this.label = '', this.fs = '', this.uuid = '', this.size = -1, this.at = '', this.hidden = false, this.locked = false});
  String get name => volumeName(label, size, fs);
}

/// Every partition with a format on it, the running system's own left out.
Future<List<Partition>> listPartitions() async {
  final l = Platform.isLinux
      ? await _linux()
      : Platform.isMacOS
      ? await _mac()
      : Platform.isWindows
      ? await _windows()
      : const <Partition>[];
  return [...l]..sort((a, b) => a.hidden != b.hidden ? (a.hidden ? 1 : -1) : b.size.compareTo(a.size));
}

Future<List<Partition>> _linux() async {
  final bus = DBusClient.system();
  try {
    final objs = await udisksObjects(bus);
    String bytes(DBusValue? v) => v == null ? '' : utf8.decode(v.asByteArray().where((b) => b != 0).toList(), allowMalformed: true);
    final out = <Partition>[];
    for (final o in objs.values) {
      final b = o['org.freedesktop.UDisks2.Block'], fs = o['org.freedesktop.UDisks2.Filesystem'], crypt = o['org.freedesktop.UDisks2.Encrypted'];
      if (b == null || fs == null && crypt == null) continue;
      if (fs == null && (crypt!['CleartextDevice']?.asObjectPath().value ?? '/') != '/') continue;
      final at = [for (final m in fs?['MountPoints']?.asArray() ?? const <DBusValue>[]) bytes(m)];
      final back = bytes(o['org.freedesktop.UDisks2.Loop']?['BackingFile']);
      if (at.contains('/') || b['IdType']?.asString() == 'squashfs' || back.isNotEmpty && systemImage(back)) continue;
      out.add(
        Partition(
          bytes(b['PreferredDevice']),
          label: b['IdLabel']?.asString() ?? '',
          fs: b['IdType']?.asString() ?? '',
          uuid: b['IdUUID']?.asString() ?? '',
          size: b['Size']?.asUint64() ?? -1,
          at: bestMount(at) ?? at.firstOrNull ?? '',
          hidden: (b['HintIgnore']?.asBoolean() ?? false) || systemPartition(o['org.freedesktop.UDisks2.Partition']?['Type']?.asString()),
          locked: fs == null,
        ),
      );
    }
    return out;
  } finally {
    await bus.close();
  }
}

Future<List<Partition>> _mac() async {
  final list = await diskutil(['list', '-plist']);
  final out = <Partition>[];
  for (final disk in (list['AllDisksAndPartitions'] as List? ?? const []).cast<Map>()) {
    for (final v in [...(disk['Partitions'] as List? ?? const []), ...(disk['APFSVolumes'] as List? ?? const [])].cast<Map>()) {
      final type = '${v['Content'] ?? ''}', at = '${v['MountPoint'] ?? ''}', name = '${v['VolumeName'] ?? ''}';
      if (at == '/' || at.startsWith('/System/') || type == 'Apple_APFS') continue;
      out.add(Partition('${v['DeviceIdentifier']}', label: name, uuid: '${v['VolumeUUID'] ?? v['DiskUUID'] ?? ''}', size: v['Size'] as int? ?? -1, at: at, hidden: systemPartition(type) || name.isEmpty));
    }
  }
  return out;
}

Future<List<Partition>> _windows() async {
  final r = await Process.run('powershell', [
    '-NoProfile', '-NonInteractive', '-Command', //
    r'[Console]::OutputEncoding=[Text.Encoding]::UTF8; ConvertTo-Json -Compress @(Get-CimInstance Win32_Volume | Where-Object {$_.DriveType -in 2,3} | Select-Object DeviceID,Label,FileSystem,Capacity,DriveLetter,Name,SystemVolume,BootVolume)',
  ], stdoutEncoding: utf8).timeout(const Duration(seconds: 25));
  if (r.exitCode != 0) throw DriveError('Windows didn’t list its partitions.');
  final l = jsonDecode('${r.stdout}');
  return [
    for (final v in l is List ? l : [l])
      if (v is Map && v['BootVolume'] != true)
        Partition(
          '${v['DeviceID']}',
          label: '${v['Label'] ?? ''}',
          fs: '${v['FileSystem'] ?? ''}',
          uuid: '${v['DeviceID']}',
          size: (v['Capacity'] as num?)?.toInt() ?? -1,
          at: '${v['Name']}'.startsWith(r'\\?\') ? '' : '${v['Name']}',
          hidden: v['SystemVolume'] == true || v['DriveLetter'] == null,
        ),
  ];
}

/// Why [dir] can't be where a partition goes, or null.
Future<String?> badMountPoint(String dir) async {
  if (!p.isAbsolute(dir)) return Platform.isWindows ? r'Type a letter like E: or a whole path like C:\Mount\Data.' : 'Type the whole path, like /mnt/data.';
  if (dir.contains(RegExp(r'[\n\r\x00]')) || p.split(dir).contains('..')) return 'That path has characters it can’t have.';
  if (!Platform.isWindows && systemMount(p.normalize(dir))) return 'The system needs that folder. Try /mnt/data.';
  final d = Directory(dir);
  try {
    // What's in the folder would be hidden while something is mounted over it.
    if (await d.exists() && !await d.list().isEmpty) return 'That folder isn’t empty. Pick an empty one, or one that isn’t there yet.';
  } on FileSystemException {
    return 'That folder can’t be read.';
  }
  return null;
}

/// How a format is mounted so that the person owns the files: FAT, exFAT and NTFS don't know
/// Linux users.
@visibleForTesting
String mountOptions(String fs, {required bool readOnly, required int uid, required int gid}) => [
  if (readOnly) 'ro' else 'rw',
  'nosuid',
  'nodev',
  if (const {'vfat', 'exfat', 'ntfs'}.contains(fs)) ...['uid=$uid', 'gid=$gid', 'umask=022'],
].join(',');

Future<int> _id(String flag) async => int.parse('${(await Process.run('id', [flag])).stdout}'.trim());
Future<String> _options(String fs, bool readOnly) async => mountOptions(fs, readOnly: readOnly, uid: await _id('-u'), gid: await _id('-g'));

/// Runs a fixed script as administrator; the system asks for the password. Values go in as
/// arguments, never into the script's text.
Future<void> _asAdmin(String script, List<String> args) async {
  final ProcessResult r;
  try {
    r = await Process.run('pkexec', ['/bin/sh', '-c', script, 'fluidfiles', ...args], environment: {'LC_ALL': 'C'});
  } on ProcessException {
    throw DriveError('Your system has no way to ask for the administrator (pkexec).');
  }
  if (r.exitCode == 126 || r.exitCode == 127) throw DriveError('That needs your password, and it wasn’t given.');
  if (r.exitCode != 0) {
    final why = '${r.stderr}'.trim().split('\n').where((l) => l.isNotEmpty).lastOrNull ?? '';
    throw DriveError(RegExp('hibernat|unsafe|dirty|unclean').hasMatch(why) ? 'Windows hasn’t let go of this drive. Start Windows, turn off Fast Startup, shut it down fully, then try again.' : why.isEmpty ? 'The system couldn’t do that.' : why);
  }
}

/// Mounts [device] at a folder of the person's choice, making the folder when it's missing.
Future<void> mountAt(String device, String dir, {String fs = '', bool readOnly = false}) async {
  final bad = await badMountPoint(dir);
  if (bad != null) throw DriveError(bad);
  if (Platform.isLinux) {
    if (!device.startsWith('/dev/')) throw DriveError('That isn’t a partition.');
    await _asAdmin(r'mkdir -p -- "$2" && exec mount -o "$3" -- "$1" "$2"', [device, dir, await _options(fs, readOnly)]);
  } else if (Platform.isMacOS) {
    await Directory(dir).create(recursive: true);
    final r = await Process.run('diskutil', ['mount', if (readOnly) 'readOnly', '-mountPoint', dir, device]);
    if (r.exitCode != 0) throw DriveError('macOS couldn’t mount it there.');
  } else if (Platform.isWindows) {
    if (!RegExp(r'^\\\\\?\\Volume\{[0-9a-fA-F-]+\}\\$').hasMatch(device)) throw DriveError('That isn’t a volume.');
    final letter = RegExp(r'^[A-Za-z]:\\?$').hasMatch(dir);
    if (!letter) await Directory(dir).create(recursive: true);
    // mountvol needs the administrator; Windows asks. Quotes can't be in a Windows path.
    final to = letter ? dir.substring(0, 2).toUpperCase() : dir;
    String q(String x) => "'${x.replaceAll("'", "''")}'";
    final r = await Process.run('powershell', ['-NoProfile', '-Command', 'try { \$p = Start-Process mountvol.exe -Verb RunAs -WindowStyle Hidden -Wait -PassThru -ArgumentList ${q('"$to"')},${q(device)}; exit \$p.ExitCode } catch { exit 126 }']);
    if (r.exitCode == 126) throw DriveError('That needs an administrator, and Windows wasn’t allowed to.');
    if (r.exitCode != 0) throw DriveError('Windows couldn’t mount it there. Is the letter in use, or the folder on a drive that isn’t NTFS?');
  }
}

/// The line that mounts a partition when Linux starts. It's found by its ID, not by a name
/// that can change; "nofail" lets the computer start without it.
Future<String> fstabLine(Partition x, String dir, {required bool readOnly}) async => fstabText(x.uuid, dir, x.fs, await _options(x.fs, readOnly));

@visibleForTesting
String fstabText(String uuid, String dir, String fs, String options) {
  final at = dir.replaceAll(r'\', r'\134').replaceAll(' ', r'\040').replaceAll('\t', r'\011');
  final type = fs == 'ntfs' || fs.isEmpty ? 'auto' : fs;
  return 'UUID=$uuid  $at  $type  $options,nofail  0  ${const {'ext2', 'ext3', 'ext4'}.contains(fs) ? 2 : 0}';
}

const _mark = '# Added by FluidFiles:';

/// Adds [line] to /etc/fstab, exactly as it was shown, and mounts [dir] with it. The old file
/// is kept beside it. Nothing changes unless the new one passes the system's own check, and
/// when the drive doesn't mount with it, the old one is put back.
Future<void> addToFstab(String uuid, String line, String dir) async {
  final bad = await badMountPoint(dir);
  if (bad != null) throw DriveError(bad);
  if (!RegExp(r'^[0-9A-Za-z-]+$').hasMatch(uuid) || line.contains('\n')) throw DriveError('This partition has no ID to find it by at startup.');
  await _asAdmin(r'''
set -e
if grep -Eq "^[[:space:]]*UUID=\"?$1\"?[[:space:]]" /etc/fstab; then echo "It is in /etc/fstab already." >&2; exit 1; fi
new=$(mktemp /etc/fstab.fluidfiles.XXXXXX)
trap 'rm -f "$new"' EXIT
mkdir -p -- "$4"
cat /etc/fstab > "$new"
[ -z "$(tail -c 1 "$new")" ] || echo >> "$new"
printf '%s\n%s\n' "$3 $1" "$2" >> "$new"
if command -v findmnt > /dev/null; then findmnt --verify --tab-file "$new" > /dev/null 2>&1 || { echo "The new /etc/fstab did not pass the check, so nothing was changed." >&2; exit 1; }; fi
old="/etc/fstab.before-fluidfiles-$(date +%Y%m%d-%H%M%S)"
cp -p /etc/fstab "$old"
cat "$new" > /etc/fstab
if command -v systemctl > /dev/null; then systemctl daemon-reload || true; fi
if ! mount -- "$4"; then
  cat "$old" > /etc/fstab
  if command -v systemctl > /dev/null; then systemctl daemon-reload || true; fi
  exit 1
fi
''', [uuid, line, _mark, dir]);
}

/// Whether a line of ours mounts this partition at startup.
Future<bool> inFstab(String uuid) async {
  try {
    return uuid.isNotEmpty && (await File('/etc/fstab').readAsLines()).contains('$_mark $uuid');
  } catch (_) {
    return false;
  }
}

/// Takes our own line out again, and only ours.
Future<void> removeFromFstab(String uuid) async {
  if (!RegExp(r'^[0-9A-Za-z-]+$').hasMatch(uuid)) return;
  await _asAdmin(r'''
set -e
new=$(mktemp /etc/fstab.fluidfiles.XXXXXX)
trap 'rm -f "$new"' EXIT
awk -v mark="$2 $1" -v id="UUID=$1" '$0 == mark {ours = 1; next} ours && index($0, id) == 1 {ours = 0; next} {ours = 0; print}' /etc/fstab > "$new"
[ -s "$new" ]
cp -p /etc/fstab "/etc/fstab.before-fluidfiles-$(date +%Y%m%d-%H%M%S)"
cat "$new" > /etc/fstab
if command -v systemctl > /dev/null; then systemctl daemon-reload || true; fi
''', [uuid, _mark]);
}
