import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';

/// Small things each system does differently.
class Sys {
  static const _ch = MethodChannel('fluidtransfer/system');

  /// Screen tests show the same free space everywhere.
  static int? freeForTests;

  /// Free bytes on the drive that holds [path], or -1 when unknown.
  static Future<int> freeSpace(String path) async {
    if (freeForTests case final n?) return n;
    try {
      var dir = Directory(path);
      while (!await dir.exists() && dir.parent.path != dir.path) {
        dir = dir.parent;
      }
      if (Platform.isAndroid) return await _ch.invokeMethod<int>('freeSpace', {'path': dir.path}) ?? -1;
      if (Platform.isWindows) return _winFree(dir.path);
      final r = await Process.run('df', ['-Pk', dir.path]);
      final lines = (r.stdout as String).trim().split('\n');
      if (lines.length < 2) return -1;
      final cols = lines.last.split(RegExp(r'\s+'));
      return (int.tryParse(cols[3]) ?? -1) * 1024;
    } catch (_) {
      return -1;
    }
  }

  static int _winFree(String path) {
    final k32 = DynamicLibrary.open('kernel32.dll');
    final fn = k32.lookupFunction<Int32 Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>),
        int Function(Pointer<Utf16>, Pointer<Uint64>, Pointer<Uint64>, Pointer<Uint64>)>('GetDiskFreeSpaceExW');
    final p = path.toNativeUtf16();
    final free = calloc<Uint64>();
    try {
      return fn(p, free, nullptr, nullptr) != 0 ? free.value : -1;
    } finally {
      calloc.free(p);
      calloc.free(free);
    }
  }

  /// Tells Android's gallery and music apps about new files.
  static Future<void> mediaScan(List<String> paths) async {
    if (!Platform.isAndroid || paths.isEmpty) return;
    try {
      await _ch.invokeMethod('scan', {'paths': paths});
    } catch (_) {}
  }

  /// Android drops multicast packets unless an app asks for them.
  static Future<void> multicastLock(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _ch.invokeMethod('multicastLock', {'on': on});
    } catch (_) {}
  }

  static Future<bool> hasAllFilesAccess() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _ch.invokeMethod<bool>('hasAllFiles') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Where this user's files are on Android, or null when it can't be told.
  static Future<String?> storageRoot() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('storageRoot');
    } catch (_) {
      return null;
    }
  }

  /// A folder of the app's own that Android always lets it use, or null. It goes when the app is removed.
  static Future<String?> ownFolder() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _ch.invokeMethod<String>('ownFolder');
    } catch (_) {
      return null;
    }
  }

  /// Android's page about this app: its permissions, and Storage Scopes on GrapheneOS.
  static Future<void> openAppSettings() async {
    try {
      await _ch.invokeMethod('appSettings');
    } catch (_) {}
  }

  static Future<void> openAllFilesSettings() async {
    try {
      await _ch.invokeMethod('openAllFiles');
    } catch (_) {}
  }

  static Future<void> openWifiSettings() async {
    try {
      await _ch.invokeMethod('openWifi');
    } catch (_) {}
  }

  static Future<String> deviceName() async {
    if (Platform.isAndroid) {
      try {
        return await _ch.invokeMethod<String>('deviceName') ?? 'Android phone';
      } catch (_) {
        return 'Android phone';
      }
    }
    if (Platform.isMacOS) {
      try {
        final r = await Process.run('scutil', ['--get', 'ComputerName']);
        final n = (r.stdout as String).trim();
        if (n.isNotEmpty) return n;
      } catch (_) {}
    }
    final h = Platform.localHostname;
    return h.isEmpty ? 'My computer' : h;
  }

  /// Opens a folder in the system's file manager.
  static Future<void> openFolder(String path) async {
    try {
      if (Platform.isAndroid) {
        await _ch.invokeMethod('openFolder', {'path': path});
      } else if (Platform.isWindows) {
        await const MethodChannel('fluidtransfer/shell').invokeMethod('open', {'path': path});
      } else if (Platform.isMacOS) {
        await Process.start('open', [path], mode: ProcessStartMode.detached);
      } else {
        await Process.start('xdg-open', [path], mode: ProcessStartMode.detached);
      }
    } catch (_) {}
  }
}
