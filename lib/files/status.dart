import 'package:path/path.dart' as p;

import 'item.dart';

/// Where a file stands with backups.
enum BackupState {
  /// In a backed-up folder and unchanged since the last backup.
  ok('Backed up'),

  /// A backup is running now.
  sync('Backing up'),

  /// Backed up, but the last backup is more than a week old.
  old('Backup is old'),

  /// In a backed-up folder, but new or changed since the last backup (or never backed up).
  none('Not backed up');

  final String label;
  const BackupState(this.label);
}

/// What the backup settings say about files: which folders are backed up, when the last
/// backup finished, and whether one is running.
class BackupScope {
  final List<String> roots;
  final DateTime? last;
  final bool running;
  final bool hasPlaces;
  final DateTime Function() now;
  BackupScope({required this.roots, this.last, this.running = false, this.hasPlaces = true, DateTime Function()? now}) : now = now ?? DateTime.now;

  static const oldAfter = Duration(days: 7);

  /// The state of [it], or null when it isn't in a backed-up folder (or backups aren't set up).
  BackupState? stateOf(FsItem it) {
    if (!hasPlaces || roots.isEmpty || it.hidden) return null;
    final inside = roots.any((r) => p.equals(r, it.path) || p.isWithin(r, it.path));
    if (!inside) return null;
    if (running) return BackupState.sync;
    final l = last;
    if (l == null || it.modified.isAfter(l)) return BackupState.none;
    if (now().difference(l) > oldAfter) return BackupState.old;
    return BackupState.ok;
  }
}

/// Whether a file is encrypted, and if so whether it's unlocked right now.
enum Lock { locked, unlocked }

/// Encryption for files and folders. Not built yet: [NoEncryption] says nothing is encrypted,
/// so the Status column, badges and Details pane only show it once a real one exists.
abstract class EncryptionService {
  Lock? stateOf(String path);
  bool get available;
}

class NoEncryption implements EncryptionService {
  const NoEncryption();
  @override
  Lock? stateOf(String path) => null;
  @override
  bool get available => false;
}
