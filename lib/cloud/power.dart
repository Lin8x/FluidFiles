import 'dart:ffi';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';

import '../files/apps.dart' show shellChannel;

/// Whether the device runs on its battery now.
Future<bool> onBattery() async {
  try {
    if (Platform.isAndroid) return await shellChannel.invokeMethod<bool>('onBattery') ?? false;
    if (Platform.isWindows) {
      return await Future.value(using((a) {
        final s = a<Uint8>(12);
        final get = DynamicLibrary.open('kernel32.dll').lookupFunction<Int32 Function(Pointer<Uint8>), int Function(Pointer<Uint8>)>('GetSystemPowerStatus');
        return get(s) != 0 && s[0] == 0; // ACLineStatus
      }));
    }
    if (Platform.isMacOS) return '${(await Process.run('pmset', ['-g', 'batt'])).stdout}'.contains("'Battery Power'");
    var battery = false;
    for (final d in Directory('/sys/class/power_supply').listSync()) {
      String read(String f) {
        try {
          return File('${d.path}/$f').readAsStringSync().trim();
        } catch (_) {
          return '';
        }
      }

      final type = read('type');
      if ((type == 'Mains' || type == 'USB') && read('online') == '1') return false;
      // A mouse has a battery too.
      if (type == 'Battery' && read('scope') != 'Device' && read('status') == 'Discharging') battery = true;
    }
    return battery;
  } catch (_) {
    return false;
  }
}

/// Only these systems say whether a network is metered.
bool get knowsMetered => Platform.isLinux || Platform.isAndroid;

Future<bool> onMetered() async {
  try {
    if (Platform.isAndroid) return await shellChannel.invokeMethod<bool>('metered') ?? false;
    if (!Platform.isLinux) return false;
    final bus = DBusClient.system();
    try {
      final v = await DBusRemoteObject(bus, name: 'org.freedesktop.NetworkManager', path: DBusObjectPath('/org/freedesktop/NetworkManager')).getProperty('org.freedesktop.NetworkManager', 'Metered').timeout(const Duration(seconds: 3));
      return const {1, 3}.contains(v.asUint32()); // yes, or most likely
    } finally {
      await bus.close();
    }
  } catch (_) {
    return false;
  }
}
