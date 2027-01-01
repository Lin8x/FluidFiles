import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import 'kinds.dart';

/// Tests take the running over, so no program starts on the desktop they run on.
Future<bool> Function(String path)? runProgramForTests;

/// A program on Linux that has to be started itself: desktops refuse to run one that's handed to
/// them with xdg-open (KDE says "launching executables is not allowed in this context").
/// [ready] is false while it still lacks the permission to run, as downloads often do.
class Program {
  final bool ready;
  const Program({required this.ready});

  /// What [path] is as a program, or null when it's something to open in an app. Scripts are
  /// text, so they open in an editor, except .run installers.
  static Future<Program?> of(String path) async {
    if (!Platform.isLinux) return null;
    final name = p.basename(path).toLowerCase(), ext = extOf(name);
    // Libraries look like programs inside, and often have the permission to run.
    if (RegExp(r'\.so(\.|$)').hasMatch(name)) return null;
    try {
      final st = await File(path).stat();
      if (st.type != FileSystemEntityType.file) return null;
      final ready = st.mode & 0x49 != 0;
      if (!ready && !const {'', 'appimage', 'run'}.contains(ext)) return null;
      final f = await File(path).open();
      final Uint8List head;
      try {
        head = await f.read(18);
      } finally {
        await f.close();
      }
      return _elfProgram(head) || ext == 'run' && _script(head) ? Program(ready: ready) : null;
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
  /// call this once the person agreed. False when it couldn't be started.
  Future<bool> run(String path) async {
    if (runProgramForTests case final f?) return f(path);
    try {
      if (!ready && (await Process.run('chmod', ['u+x', path])).exitCode != 0) return false;
      // What FluidFiles' own AppImage was started with mustn't reach another one.
      final env = {...Platform.environment}..removeWhere((k, _) => const {'APPIMAGE', 'APPDIR', 'ARGV0', 'OWD'}.contains(k));
      await Process.start(path, const [], environment: env, includeParentEnvironment: false, workingDirectory: p.dirname(path), mode: ProcessStartMode.detached);
      return true;
    } catch (_) {
      return false;
    }
  }
}
