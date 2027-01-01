import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:path/path.dart' as p;

import 'apps.dart';
import 'hidden.dart';

/// Which desktop this is, for the names and the actions its own menus have.
enum Desk {
  win11('Windows 11', 'Windows Properties'),
  win10('Windows', 'Windows Properties'),
  mac('macOS', 'Get Info in Finder'),
  kde('KDE', 'Dolphin Properties'),
  gnome('GNOME', 'Files Properties'),
  linux('Linux', 'System Properties'),
  android('Android', '');

  final String label;

  /// What the button that opens the system's own Properties says; empty when it has none.
  final String properties;
  const Desk(this.label, this.properties);

  bool get windows => this == win11 || this == win10;
  bool get isLinux => this == kde || this == gnome || this == linux;

  static Desk? override; // tests
  static Desk get here => override ?? _here;

  static final Desk _here = () {
    if (Platform.isWindows) {
      final build = int.tryParse(RegExp(r'(\d{5})').firstMatch(Platform.operatingSystemVersion)?.group(1) ?? '') ?? 0;
      return build >= 22000 ? win11 : win10;
    }
    if (Platform.isMacOS) return mac;
    if (Platform.isAndroid) return android;
    final d = (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase();
    return d.contains('KDE')
        ? kde
        : d.contains('GNOME') || d.contains('UNITY')
        ? gnome
        : linux;
  }();
}

/// Opens the system's own Properties window. False when it couldn't.
Future<bool> openSystemProperties(List<String> paths) async {
  if (paths.isEmpty) return false;
  try {
    if (Platform.isWindows) return await shellChannel.invokeMethod<bool>('properties', {'paths': paths}) ?? false;
    if (Platform.isMacOS) {
      // The paths are arguments, never part of the script.
      final r = await Process.run('osascript', [
        '-e', 'on run argv',
        '-e', 'tell application "Finder"',
        '-e', 'repeat with f in argv',
        '-e', 'open information window of (POSIX file (contents of f) as alias)',
        '-e', 'end repeat',
        '-e', 'activate',
        '-e', 'end tell',
        '-e', 'end run',
        ...paths,
      ]);
      return r.exitCode == 0;
    }
    if (Platform.isLinux) {
      if (await fileManagerCall('ShowItemProperties', paths)) return true;
      // No file manager answers on D-Bus: open the folder it's in.
      await Process.start('xdg-open', [p.dirname(paths.first)], mode: ProcessStartMode.detached);
      return true;
    }
  } catch (_) {}
  return false;
}

/// Shows [path] selected in the system's file manager.
Future<bool> showInSystem(String path) async {
  try {
    if (Platform.isWindows) {
      // Not through explorer.exe's own words: it trips over commas in names.
      return await shellChannel.invokeMethod<bool>('reveal', {'path': path}) ?? false;
    } else if (Platform.isMacOS) {
      await Process.start('open', ['-R', path], mode: ProcessStartMode.detached);
    } else if (Platform.isLinux) {
      if (!await fileManagerCall('ShowItems', [path])) await Process.start('xdg-open', [p.dirname(path)], mode: ProcessStartMode.detached);
    } else {
      return false;
    }
    return true;
  } catch (_) {
    return false;
  }
}

/// Calls the desktop's file manager (org.freedesktop.FileManager1: Dolphin, Files, Nemo…).
Future<bool> fileManagerCall(String method, List<String> paths, {DBusClient? bus}) async {
  final client = bus ?? DBusClient.session();
  try {
    await client
        .callMethod(
          destination: 'org.freedesktop.FileManager1',
          path: DBusObjectPath('/org/freedesktop/FileManager1'),
          interface: 'org.freedesktop.FileManager1',
          name: method,
          values: [DBusArray.string(paths.map((x) => Uri.file(x).toString())), const DBusString('')],
          replySignature: DBusSignature(''),
        )
        .timeout(const Duration(seconds: 6));
    return true;
  } catch (_) {
    return false;
  } finally {
    if (bus == null) await client.close();
  }
}

/// Shares files through the system's own share window (Android and macOS).
Future<bool> systemShare(List<String> paths, {double x = 0, double y = 0}) async {
  if (!Platform.isAndroid && !Platform.isMacOS) return false;
  try {
    paths = await HiddenFolders.readableAll(paths);
    return await shellChannel.invokeMethod<bool>('share', {'paths': paths, 'x': x, 'y': y}) ?? false;
  } catch (_) {
    return false;
  }
}

/// Windows: the real Explorer menu for [paths] (or the background of [dir]) at a point in
/// the window, in physical pixels. Returns the verb that was picked when the app has to do it
/// itself ("rename"), '' when Explorer did it or nothing was picked, null when it failed.
Future<String?> windowsMenu({List<String> paths = const [], String? dir, required int x, required int y, bool extended = false}) async {
  try {
    return await shellChannel.invokeMethod<String>('contextMenu', {'paths': paths, 'dir': dir ?? '', 'x': x, 'y': y, 'extended': extended});
  } catch (_) {
    return null;
  }
}

/// Whether Windows 11 was set to always show the classic menu (the well-known registry key).
Future<bool> windowsPrefersClassic() async {
  if (!Platform.isWindows) return false;
  try {
    final r = await Process.run('reg', ['query', r'HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32']);
    return r.exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// An entry of macOS's native menu.
class NativeItem {
  final String id, title;
  final bool enabled;
  final List<NativeItem> sub;
  const NativeItem(this.id, this.title, {this.enabled = true, this.sub = const []});
  const NativeItem.line() : id = '-', title = '', enabled = false, sub = const [];
  Map<String, dynamic> toJson() => {'id': id, 'title': title, 'enabled': enabled, 'sub': [for (final s in sub) s.toJson()]};
}

/// macOS: a native menu at a point in the window. Returns what was picked, or null.
Future<String?> macMenu(List<NativeItem> items, double x, double y) async {
  try {
    return await shellChannel.invokeMethod<String>('menu', {'items': [for (final i in items) i.toJson()], 'x': x, 'y': y});
  } catch (_) {
    return null;
  }
}

/// Something the desktop adds to its own menu: a KDE service menu entry or a Files script.
class DesktopAction {
  final String name;
  final String? group;
  final Future<bool> Function() run;
  const DesktopAction(this.name, this.group, this.run);
}

/// The actions installed for these files: Dolphin's service menus on KDE, scripts on GNOME.
Future<List<DesktopAction>> desktopActions(List<String> paths, Desk desk, {Map<String, String>? env, Future<String> Function(String path)? mimeOf}) async {
  env ??= Platform.environment;
  final out = <DesktopAction>[];
  if (paths.isEmpty) return out;
  if (desk == Desk.gnome) {
    final dir = Directory(p.join(xdgDataDirs(env).first, 'nautilus', 'scripts'));
    if (!dir.existsSync()) return out;
    for (final f in dir.listSync().whereType<File>()) {
      if (f.statSync().mode & 0x49 == 0) continue;
      out.add(
        DesktopAction(p.basename(f.path), 'Scripts', () async {
          await Process.start(f.path, paths.map(p.basename).toList(), workingDirectory: p.dirname(paths.first), environment: {'NAUTILUS_SCRIPT_SELECTED_FILE_PATHS': '${paths.join('\n')}\n'}, mode: ProcessStartMode.detached);
          return true;
        }),
      );
    }
    return out..sort((a, b) => a.name.compareTo(b.name));
  }
  if (desk != Desk.kde) return out;
  final apps = SystemApps.instance;
  mimeOf ??= apps is LinuxApps ? apps.mimeOf : (_) async => 'application/octet-stream';
  final mimes = <String>{};
  for (final x in paths.take(50)) {
    mimes.add(FileSystemEntity.isDirectorySync(x) ? 'inode/directory' : await mimeOf(x));
  }
  final seen = <String>{};
  for (final d in xdgDataDirs(env)) {
    for (final sub in ['kio/servicemenus', 'kservices6/ServiceMenus', 'kservices5/ServiceMenus']) {
      final dir = Directory(p.join(d, sub));
      if (!dir.existsSync()) continue;
      for (final f in dir.listSync().whereType<File>()) {
        if (!f.path.endsWith('.desktop') || !seen.add(p.basename(f.path))) continue;
        try {
          final g = readDesktopFile(f), m = g['Desktop Entry'];
          if (m == null || m['Hidden'] == 'true') continue;
          final types = (m['MimeType'] ?? m['ServiceTypes'] ?? '').split(';').where((t) => t.isNotEmpty).toList();
          if (!mimes.every((x) => types.any((t) => _mimeFits(x, t)))) continue;
          final need = (m['X-KDE-RequiredNumberOfUrls'] ?? '').split(',').map((n) => int.tryParse(n.trim())).nonNulls;
          if (need.isNotEmpty && !need.contains(paths.length)) continue;
          for (final a in (m['Actions'] ?? '').split(';')) {
            final act = g['Desktop Action $a'];
            final exec = act?['Exec'], name = act?['Name'];
            if (exec == null || name == null || exec.isEmpty) continue;
            out.add(DesktopAction(name.replaceAll('&', ''), m['X-KDE-Submenu'], () => LinuxApps.launch(exec, paths, name: name, icon: act!['Icon'], file: f.path)));
          }
        } catch (_) {}
      }
    }
  }
  return out;
}

bool _mimeFits(String mime, String rule) {
  if (rule == 'all/all' || rule == 'application/octet-stream' && mime != 'inode/directory') return true;
  if (rule == 'all/allfiles' || rule == 'KonqPopupMenu/Plugin') return mime != 'inode/directory';
  if (rule.endsWith('/*')) return mime.startsWith(rule.substring(0, rule.length - 1));
  return rule == mime;
}
