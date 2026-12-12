import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'discovery.dart';

/// Ports used over a USB cable. adb carries them through the cable:
/// the computer reaches the phone on 127.0.0.1:[kUsbToPhone], and the phone
/// reaches the computer on 127.0.0.1:[kUsbToComputer].
const kUsbToPhone = 47830;
const kUsbToComputer = 47831;

/// Watches for Android phones plugged in by USB (with USB debugging on) using adb, and
/// sets up the tunnels so a transfer can go over the cable instead of Wi-Fi.
class UsbLink extends ChangeNotifier {
  String? adb;
  List<String> phones = [];
  Timer? _t;
  int serverPort = kPort;
  bool get plugged => phones.isNotEmpty;

  Future<void> start(int port) async {
    serverPort = port;
    if (!(Platform.isLinux || Platform.isWindows || Platform.isMacOS)) return;
    adb = await _findAdb();
    if (adb == null) return;
    await _poll();
    _t = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  Future<String?> _findAdb() async {
    final exe = Platform.isWindows ? 'adb.exe' : 'adb';
    final home = Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'] ?? '';
    final cands = <String>[
      if (Platform.environment['ANDROID_HOME'] != null) p.join(Platform.environment['ANDROID_HOME']!, 'platform-tools', exe),
      if (Platform.environment['ANDROID_SDK_ROOT'] != null) p.join(Platform.environment['ANDROID_SDK_ROOT']!, 'platform-tools', exe),
      if (Platform.isWindows && Platform.environment['LOCALAPPDATA'] != null) p.join(Platform.environment['LOCALAPPDATA']!, 'Android', 'Sdk', 'platform-tools', exe),
      p.join(home, 'Android', 'Sdk', 'platform-tools', exe),
      p.join(home, 'Library', 'Android', 'sdk', 'platform-tools', exe),
      '/opt/homebrew/bin/adb', '/usr/local/bin/adb', '/usr/bin/adb',
    ];
    for (final c in cands) {
      if (await File(c).exists()) return c;
    }
    try {
      final r = await Process.run(Platform.isWindows ? 'where' : 'which', [exe]);
      final out = (r.stdout as String).trim().split('\n').first.trim();
      if (r.exitCode == 0 && out.isNotEmpty) return out;
    } catch (_) {}
    return null;
  }

  Future<void> _poll() async {
    try {
      final r = await Process.run(adb!, ['devices']);
      final now = <String>[];
      for (final line in (r.stdout as String).split('\n').skip(1)) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length >= 2 && parts[1] == 'device') now.add(parts[0]);
      }
      final added = now.where((s) => !phones.contains(s)).toList();
      for (final s in added) {
        await Process.run(adb!, ['-s', s, 'forward', 'tcp:$kUsbToPhone', 'tcp:$kPort']);
        await Process.run(adb!, ['-s', s, 'reverse', 'tcp:$kUsbToComputer', 'tcp:$serverPort']);
      }
      if (added.isNotEmpty || now.length != phones.length) {
        phones = now;
        notifyListeners();
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }
}
