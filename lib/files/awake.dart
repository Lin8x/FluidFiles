import 'dart:async';
import 'dart:ffi';
import 'dart:io';

/// Keeps the computer from going to sleep while files are copied.
class Awake {
  static bool _want = false;
  static Timer? _soon;
  static Process? _p;

  static void whileTrue(bool busy) {
    if (busy == _want || Platform.isAndroid) return;
    _want = busy;
    _soon?.cancel();
    if (!busy) {
      _p?.kill();
      _p = null;
      return;
    }
    // Most copies are over before it matters.
    _soon = Timer(const Duration(seconds: 10), _start);
  }

  static Future<void> _start() async {
    if (Platform.isWindows) {
      final set = DynamicLibrary.open('kernel32.dll').lookupFunction<Uint32 Function(Uint32), int Function(int)>('SetThreadExecutionState');
      set(1); // ES_SYSTEM_REQUIRED: starts the time until sleep again
      _soon = Timer.periodic(const Duration(seconds: 30), (_) => set(1));
      return;
    }
    try {
      // Both end by themselves when the app does.
      final p = Platform.isMacOS
          ? await Process.start('caffeinate', ['-i', '-w', '$pid'])
          : await Process.start('systemd-inhibit', ['--what=idle:sleep', '--who=FluidFiles', '--why=Copying files', 'cat']);
      _want ? _p = p : p.kill();
    } catch (_) {
      // No such program here.
    }
  }
}
