import 'dart:io';

import 'package:path/path.dart' as p;

/// The app was called FluidTransfer until 0.3.0. The name people see is FluidFiles; ids that
/// updating depends on (app ids, data folders, the pairing protocol) keep the old one.
const appName = 'FluidFiles';
const _oldName = 'FluidTransfer';

/// Where received files go below [base]: "FluidFiles", or the "FluidTransfer" folder an
/// earlier version made, so everything stays together.
String receivedFolder(String base) => _named(base, appName, _oldName);

/// The folder on a drive or device that holds backups. One made by an earlier version is kept.
String backupsFolder(String root) => _named(root, '$appName Backups', '$_oldName Backups');

String _named(String base, String now, String before) {
  final old = p.join(base, before);
  return Directory(old).existsSync() ? old : p.join(base, now);
}
