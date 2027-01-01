import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'apps.dart';
import 'kinds.dart';

/// Tests take the running over, so no program starts on the desktop they run on.
Future<bool> Function(String path)? runProgramForTests;

enum ProgramKind {
  /// A program of its own: an AppImage, or one without an ending.
  binary,

  /// Text that a shell or Python runs. It may just as well be meant to be read.
  script,

  /// A .desktop file: a shortcut that says which program to start.
  launcher,

  /// A Java program, run by the Java that's installed.
  java,
}

/// A program on Linux that has to be started itself: desktops refuse to run one that's handed to
/// them with xdg-open (KDE says "launching executables is not allowed in this context").
/// Windows, macOS and Android start and install programs from their own "open", with their own
/// questions, so there's nothing here for them.
class Program {
  final ProgramKind kind;

  /// False while it still lacks the permission to run, as downloads often do.
  final bool ready;

  /// What a launcher calls itself.
  final String? name;
  const Program({this.kind = ProgramKind.binary, required this.ready, this.name});

  /// Whether it may be one of those that only talk in a terminal.
  bool get maybeTerminal => kind == ProgramKind.binary || kind == ProgramKind.script;

  /// What [path] is as a program, or null when it's something to open in an app.
  static Future<Program?> of(String path) async {
    if (!Platform.isLinux) return null;
    final name = p.basename(path).toLowerCase(), ext = extOf(name);
    // Libraries look like programs inside, and often have the permission to run.
    if (RegExp(r'\.so(\.|$)').hasMatch(name)) return null;
    try {
      final st = await File(path).stat();
      if (st.type != FileSystemEntityType.file) return null;
      final ready = st.mode & 0x49 != 0;
      if (ext == 'desktop') {
        final m = readDesktopFile(File(path))['Desktop Entry'];
        return m?['Type'] == 'Application' && m?['Exec'] != null ? Program(kind: ProgramKind.launcher, ready: true, name: m!['Name']) : null;
      }
      if (ext == 'jar') return await _which('java') ? const Program(kind: ProgramKind.java, ready: true) : null;
      if (!ready && !const {'', 'appimage', 'run'}.contains(ext)) return null;
      final f = await File(path).open();
      final Uint8List head;
      try {
        head = await f.read(18);
      } finally {
        await f.close();
      }
      if (_elfProgram(head)) return Program(ready: ready);
      // On FAT and NTFS drives every file may run: there only the endings of scripts count.
      if (_script(head) && (ext == 'run' || ready && const {'', 'sh', 'bash', 'zsh', 'fish', 'py', 'pl', 'rb'}.contains(ext))) return Program(kind: ProgramKind.script, ready: ready);
      return null;
    } on FileSystemException {
      return null;
    }
  }

  static bool _script(Uint8List b) => b.length > 2 && b[0] == 0x23 && b[1] == 0x21;

  /// ELF's own type: 2 is a program, 3 a program that can load anywhere (most are today).
  static bool _elfProgram(Uint8List b) {
    if (b.length < 18 || b[0] != 0x7f || b[1] != 0x45 || b[2] != 0x4c || b[3] != 0x46) return false;
    final type = b[5] == 2 ? b[16] << 8 | b[17] : b[17] << 8 | b[16];
    return type == 2 || type == 3;
  }

  /// Starts [path], after giving its owner the permission to run it when that's missing. Only
  /// call this once the person agreed. Returns what went wrong, or null.
  Future<String?> run(String path, {bool terminal = false}) async {
    if (runProgramForTests case final f?) return await f(path) ? null : 'It couldn’t be started.';
    final dir = p.dirname(path);
    try {
      if (kind == ProgramKind.launcher) {
        final m = readDesktopFile(File(path))['Desktop Entry']!;
        final ok = await LinuxApps.launch(m['Exec']!, const [], name: name ?? '', icon: m['Icon'], file: path, terminal: m['Terminal'] == 'true', dir: m['Path']);
        return ok ? null : 'The program it starts isn’t installed.';
      }
      if (!ready && (await Process.run('chmod', ['u+x', path])).exitCode != 0) return 'It couldn’t be given the permission to run.';
      final cmd = kind == ProgramKind.java ? ['java', '-jar', path] : [path];
      if (terminal) return await runInTerminal(cmd, dir) ? null : 'No terminal app was found.';
      final env = cleanEnvironment();
      if (await _needsUnpacking(path)) env['APPIMAGE_EXTRACT_AND_RUN'] = '1';
      await Process.start(cmd.first, cmd.sublist(1), environment: env, includeParentEnvironment: false, workingDirectory: dir, mode: ProcessStartMode.detached);
      return null;
    } on ProcessException catch (e) {
      return switch (e.errorCode) {
        13 => 'This drive doesn’t let programs run. Copy it to your home folder and try there.',
        8 => 'It was made for another kind of computer.',
        2 => 'Something it needs to start isn’t installed.',
        _ => e.message,
      };
    } catch (e) {
      return 'It couldn’t be started.';
    }
  }

  /// Most AppImages need FUSE 2, which newer systems (Ubuntu and Kubuntu since 22.04) don't
  /// have. Without it they stop right away, but can unpack themselves and run that way.
  static Future<bool> _needsUnpacking(String path) async {
    final f = await File(path).open();
    try {
      final head = await f.read(1 << 20);
      if (head.length < 11 || head[8] != 0x41 || head[9] != 0x49) return false; // "AI"
      if (!latin1.decode(head).contains('libfuse.so.2')) return false; // newer ones bring their own
    } finally {
      await f.close();
    }
    return !await _hasFuse2();
  }

  static Future<bool> _hasFuse2() async {
    for (final tool in ['ldconfig', '/sbin/ldconfig', '/usr/sbin/ldconfig']) {
      try {
        final r = await Process.run(tool, ['-p']);
        if (r.exitCode == 0) return '${r.stdout}'.contains('libfuse.so.2');
      } catch (_) {}
    }
    for (final d in const ['/usr/lib', '/usr/lib64', '/lib64', '/usr/lib/x86_64-linux-gnu', '/usr/lib/aarch64-linux-gnu']) {
      if (File('$d/libfuse.so.2').existsSync()) return true;
    }
    return false;
  }
}

Future<bool> _which(String tool) async {
  try {
    return (await Process.run('which', [tool])).exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// This app's environment, for the apps it starts. What FluidFiles' own AppImage was started
/// with mustn't reach another one.
Map<String, String> cleanEnvironment() => {...Platform.environment}..removeWhere((k, _) => const {'APPIMAGE', 'APPDIR', 'ARGV0', 'OWD', 'APPIMAGE_EXTRACT_AND_RUN'}.contains(k));

/// Runs a command in the desktop's own terminal and keeps the window open at the end, so what
/// it said can be read. Linux only.
Future<bool> runInTerminal(List<String> cmd, String dir) async {
  const keep = r'"$@"; printf "\nDone. Press Enter to close this window. "; read -r _';
  final sh = ['sh', '-c', keep, 'sh', ...cmd];
  final kde = (Platform.environment['XDG_CURRENT_DESKTOP'] ?? '').toUpperCase().contains('KDE');
  final tries = [
    if (kde) ['konsole', '-e'],
    ['gnome-terminal', '--'],
    ['ptyxis', '--'],
    ['kgx', '--'],
    if (!kde) ['konsole', '-e'],
    ['xfce4-terminal', '-x'],
    ['kitty'],
    ['alacritty', '-e'],
    ['foot'],
    ['x-terminal-emulator', '-e'],
    ['xterm', '-e'],
  ];
  for (final t in tries) {
    try {
      await Process.start(t.first, [...t.sublist(1), ...sh], environment: cleanEnvironment(), includeParentEnvironment: false, workingDirectory: dir, mode: ProcessStartMode.detached);
      return true;
    } catch (_) {}
  }
  return false;
}

/// What each system opens in its own way, although FluidFiles can look inside: disk images and
/// installers on a Mac, disk images on Windows, and Java programs on any computer.
bool opensBySystem(String name, {String? os}) => switch (os ?? Platform.operatingSystem) {
  'macos' => const {'dmg', 'pkg', 'xar', 'jar', 'iso', 'sparseimage'},
  'windows' => const {'iso', 'img', 'vhd', 'vhdx', 'jar'},
  'linux' => const {'jar'},
  _ => const <String>{},
}.contains(extOf(name));

/// Folders that macOS shows and opens as one file: apps, and documents made of many parts.
bool isBundle(String name, {String? os}) =>
    (os ?? Platform.operatingSystem) == 'macos' &&
    const {'app', 'bundle', 'framework', 'kext', 'plugin', 'prefpane', 'qlgenerator', 'saver', 'wdgt', 'workflow', 'rtfd', 'pages', 'numbers', 'key', 'xcodeproj', 'xcworkspace', 'playground', 'photoslibrary', 'imovielibrary', 'fcpbundle', 'band', 'logicx', 'sketch', 'scptd'}.contains(extOf(name));

/// Windows programs that can be run as administrator.
bool canRunAsAdmin(String name) => Platform.isWindows && const {'exe', 'bat', 'cmd', 'com', 'lnk'}.contains(extOf(name));
