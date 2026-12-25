import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// Opening a folder from another app while FluidFiles runs shows it in the window that's
/// there. The running app listens on this device only, and writes down where, with a secret
/// that other people's programs can't read.
class Handover {
  final File _note;
  ServerSocket? _server;
  Handover(String stateDir) : _note = File(p.join(stateDir, 'window.json'));

  /// Gives [paths] to a running FluidFiles. False when none answers.
  Future<bool> give(List<String> paths) async {
    try {
      final j = jsonDecode(await _note.readAsString()) as Map;
      final s = await Socket.connect(InternetAddress.loopbackIPv4, j['port'] as int, timeout: const Duration(seconds: 1));
      s.writeln(jsonEncode({'key': j['key'], 'open': paths}));
      await s.flush();
      final said = await utf8.decoder.bind(s).join().timeout(const Duration(seconds: 2));
      s.destroy();
      return said.trim() == 'ok';
    } catch (_) {
      return false;
    }
  }

  /// Waits for paths from FluidFiles started later.
  Future<void> listen(void Function(List<String> paths) onOpen) async {
    try {
      final r = Random.secure(), key = base64Url.encode([for (var i = 0; i < 24; i++) r.nextInt(256)]);
      final server = _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      if (await _note.exists()) await _note.delete();
      await _note.create();
      if (!Platform.isWindows) await Process.run('chmod', ['600', _note.path]);
      await _note.writeAsString(jsonEncode({'port': server.port, 'key': key}));
      server.listen((s) => unawaited(_hear(s, key, onOpen)));
    } catch (_) {
      // Without it, folders open in a window of their own.
    }
  }

  static Future<void> _hear(Socket s, String key, void Function(List<String>) onOpen) async {
    try {
      final line = await utf8.decoder.bind(s).transform(const LineSplitter()).first.timeout(const Duration(seconds: 2));
      final j = jsonDecode(line) as Map;
      if (j['key'] != key) return;
      s.writeln('ok');
      await s.flush();
      onOpen((j['open'] as List).cast<String>());
    } catch (_) {
    } finally {
      s.destroy();
    }
  }

  Future<void> close() async => _server?.close();
}

/// The files and folders among what the app was started with, as full paths.
List<String> pathsIn(List<String> args) => [
  for (final a in args)
    if (!a.startsWith('-')) p.normalize(p.absolute(a.startsWith('file://') ? Uri.parse(a).toFilePath() : a)),
];
