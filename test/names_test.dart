import 'dart:io';

import 'package:fluidtransfer/core/names.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('ft-names'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('new installs use the FluidFiles folders', () {
    expect(receivedFolder(tmp.path), p.join(tmp.path, 'FluidFiles'));
    expect(backupsFolder(tmp.path), p.join(tmp.path, 'FluidFiles Backups'));
  });

  test('folders an earlier version made are kept', () {
    Directory(p.join(tmp.path, 'FluidTransfer')).createSync();
    Directory(p.join(tmp.path, 'FluidTransfer Backups')).createSync();
    expect(receivedFolder(tmp.path), p.join(tmp.path, 'FluidTransfer'));
    expect(backupsFolder(tmp.path), p.join(tmp.path, 'FluidTransfer Backups'));
  });
}
