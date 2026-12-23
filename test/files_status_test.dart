import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/status.dart';
import 'package:flutter_test/flutter_test.dart';

/// Backup status from the backup settings: which folders, when the last backup finished.
void main() {
  final now = DateTime(2026, 12, 15, 12);
  FsItem f(String path, DateTime modified, {bool dir = false}) => FsItem(path: path, name: path.split('/').last, isDir: dir, size: 1, modified: modified);
  BackupScope scope({DateTime? last, bool running = false, bool places = true}) =>
      BackupScope(roots: ['/home/a/Documents', '/home/a/Pictures'], last: last, running: running, hasPlaces: places, now: () => now);

  test('only files in backed-up folders have a status', () {
    final s = scope(last: now.subtract(const Duration(days: 1)));
    expect(s.stateOf(f('/home/a/Documents/x.pdf', DateTime(2026, 1, 1))), BackupState.ok);
    expect(s.stateOf(f('/home/a/Documents', DateTime(2026, 1, 1), dir: true)), BackupState.ok, reason: 'the folder itself');
    expect(s.stateOf(f('/home/a/Music/song.mp3', DateTime(2026, 1, 1))), isNull);
    expect(s.stateOf(f('/home/a/Documents/.hidden', DateTime(2026, 1, 1))), isNull, reason: 'hidden files are not backed up');
  });

  test('changed since the last backup, old backup, backing up now', () {
    final last = now.subtract(const Duration(days: 1));
    expect(scope(last: last).stateOf(f('/home/a/Documents/new.txt', now)), BackupState.none);
    expect(scope().stateOf(f('/home/a/Documents/x.txt', DateTime(2026, 1, 1))), BackupState.none, reason: 'never backed up');
    expect(scope(last: now.subtract(const Duration(days: 9))).stateOf(f('/home/a/Pictures/p.jpg', DateTime(2026, 1, 1))), BackupState.old);
    expect(scope(last: last, running: true).stateOf(f('/home/a/Pictures/p.jpg', DateTime(2026, 1, 1))), BackupState.sync);
  });

  test('no status at all until backups have somewhere to go', () {
    expect(scope(last: now, places: false).stateOf(f('/home/a/Documents/x.pdf', DateTime(2026, 1, 1))), isNull);
  });

  test('encryption is not built yet, so nothing is encrypted', () {
    const e = NoEncryption();
    expect(e.available, isFalse);
    expect(e.stateOf('/home/a/Documents/x.pdf'), isNull);
  });
}
