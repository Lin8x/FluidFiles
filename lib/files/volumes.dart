/// Which volumes a person cares about, the same on every system: all of them, mounted or not,
/// except the ones the system keeps for itself. This is what Dolphin, Explorer and Finder do.
library;

/// Partitions no file manager shows, by what their partition table calls them: GPT type IDs,
/// MBR types, and macOS's names for them.
const _systemTypes = {
  'c12a7328-f81f-11d2-ba4b-00a0c93ec93b', '0xef', 'efi', // EFI system
  'e3c9e316-0b5c-4db8-817d-f92df00215ae', 'microsoft reserved', // Microsoft reserved
  'de94bba4-06d1-4d40-a16a-bfd50179d6ac', '0x27', 'windows recovery', // Windows recovery
  '21686148-6449-6e6f-744e-656564454649', // BIOS boot
  'bc13c2ff-59e6-4262-a352-b275fd6f7172', // Linux extended boot
  '0657fd6d-a4ab-43c4-84e5-0933c84b4f4f', '0x82', 'linux swap', // swap
  '0x5', '0x05', '0xf', '0x0f', '0x85', // extended: only holds others
  '426f6f74-0000-11aa-aa11-00306543ecac', 'apple_boot', 'apple_kernelcoredump', //
  '5265636f-7665-11aa-aa11-00306543ecac', 'apple_apfs_recovery', 'apple_apfs_isc',
};

bool systemPartition(String? type) => type != null && _systemTypes.contains(type.toLowerCase());

/// Parts of an APFS disk that belong to macOS itself.
const _systemRoles = {'preboot', 'recovery', 'vm', 'update', 'xart', 'hardware', 'baseband', 'prelogin', 'installer'};
bool systemRole(Iterable<String> roles) => roles.any((r) => _systemRoles.contains(r.toLowerCase()));

/// Places the system mounts its own things at.
const _systemPlaces = [
  '/boot', '/efi', '/snap', '/var', '/usr', '/etc', '/tmp', '/proc', '/sys', '/dev', '/run', '/nix', '/swap', '/root', '/ostree', '/sysroot', //
  '/System', '/private', '/Library',
];

/// Whether [path] is where the system keeps its own volumes, not a person's.
bool systemMount(String path) {
  if (path == '/') return true;
  if (path.startsWith('/run/media/')) return false;
  return _systemPlaces.any((s) => path == s || path.startsWith('$s/'));
}

/// Whether a disk image belongs to an app or the system (a snap, a container), going by where
/// it is, rather than being one a person opened.
bool systemImage(String file) => const ['/var/', '/usr/', '/snap/', '/opt/'].any(file.startsWith);

/// Where a volume's files are, out of the places it's mounted at: the person's own first.
/// Null when it's only mounted for the system.
String? bestMount(List<String> at) {
  final fine = at.where((m) => !systemMount(m)).toList();
  return fine.where((m) => m.startsWith('/media/') || m.startsWith('/run/media/')).firstOrNull ?? fine.firstOrNull;
}

/// The volume's own name, or its size and format: "931 GB Volume (NTFS)".
String volumeName(String label, int bytes, [String fs = '']) {
  if (label.trim().isNotEmpty) return label.trim();
  const gb = 1 << 30;
  final size = bytes <= 0
      ? ''
      : bytes >= gb * 1024
      ? '${(bytes / gb / 1024).toStringAsFixed(1)} TB '
      : bytes >= gb
      ? '${(bytes / gb).round()} GB '
      : '${(bytes / (1 << 20)).round()} MB ';
  final kind = fsName(fs);
  return '${size}Volume${kind.isEmpty ? '' : ' ($kind)'}';
}

/// A format's name as people know it.
String fsName(String fs) => switch (fs.toLowerCase()) {
  '' => '',
  'ntfs' || 'ntfs3' => 'NTFS',
  'exfat' => 'exFAT',
  'vfat' || 'msdos' || 'fat32' => 'FAT',
  'hfs' || 'hfsplus' => 'HFS+',
  'apfs' => 'APFS',
  'btrfs' => 'Btrfs',
  'xfs' => 'XFS',
  'zfs_member' => 'ZFS',
  'iso9660' || 'udf' => 'disc',
  'crypto_luks' => 'encrypted',
  'bitlocker' => 'BitLocker',
  final x => x,
};
