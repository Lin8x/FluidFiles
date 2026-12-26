import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../files/apps.dart' show shellChannel;

/// Something went wrong; [message] is ready to show.
class UpdateError implements Exception {
  final String message;
  const UpdateError(this.message);
  @override
  String toString() => message;
}

/// How this copy was installed, which decides how it's updated.
enum InstallKind { appImage, tarball, deb, winSetup, winZip, mac, android, none }

/// What installing led to.
enum Installed {
  /// The new version is ready: the app has to close, and opens again by itself.
  restart,

  /// The system took over (Android's own install window).
  handedOver,

  /// Android wants "Install unknown apps" allowed first; its settings page is open.
  needsPermission,
}

/// This copy of the app: where it is, and how to put a new version in its place.
class Install {
  final InstallKind kind;

  /// The program to start again.
  final String exe;

  /// The folder whose files are replaced (for a Mac, the one the app is in).
  final String dir;
  const Install(this.kind, this.exe, this.dir);

  static Future<Install> find() async {
    if (Platform.isAndroid) return const Install(kDebugMode ? InstallKind.none : InstallKind.android, '', '');
    final exe = Platform.resolvedExecutable, dir = p.dirname(exe);
    if (kDebugMode) return Install(InstallKind.none, exe, dir);
    if (Platform.isMacOS) {
      // <folder>/FluidFiles.app/Contents/MacOS/FluidFiles
      final app = p.dirname(p.dirname(dir));
      return app.endsWith('.app') ? Install(InstallKind.mac, app, p.dirname(app)) : Install(InstallKind.none, exe, dir);
    }
    if (Platform.isWindows) {
      final setup = await File(p.join(dir, 'unins000.exe')).exists();
      return Install(setup ? InstallKind.winSetup : InstallKind.winZip, exe, dir);
    }
    // Releases for Linux are for 64-bit Intel and AMD only.
    if (!Platform.isLinux || Abi.current() != Abi.linuxX64) return Install(InstallKind.none, exe, dir);
    final image = Platform.environment['APPIMAGE'];
    if (image != null && Platform.environment['APPDIR'] != null) return Install(InstallKind.appImage, image, p.dirname(image));
    try {
      final r = await Process.run('dpkg-query', ['-S', exe]);
      if (r.exitCode == 0) return Install(InstallKind.deb, exe, dir);
    } on ProcessException {
      // Not a Debian-based system.
    }
    return Install(InstallKind.tarball, exe, dir);
  }

  /// Whether Android lets the app hand over updates. Always true elsewhere.
  Future<bool> allowed() async => kind != InstallKind.android || await shellChannel.invokeMethod<bool>('mayInstall') == true;

  /// The release file this copy updates from.
  String? asset(String version) => switch (kind) {
    InstallKind.appImage => 'FluidFiles_${version}_x86_64.AppImage',
    InstallKind.tarball => 'FluidFiles_${version}_linux-x64.tar.gz',
    InstallKind.deb => 'FluidFiles_${version}_amd64.deb',
    InstallKind.winSetup => 'FluidFiles_${version}_windows-x64-setup.exe',
    InstallKind.winZip => 'FluidFiles_${version}_windows-x64.zip',
    InstallKind.mac => 'FluidFiles_${version}_macos.dmg',
    InstallKind.android => 'FluidFiles_${version}_android.apk',
    InstallKind.none => null,
  };

  /// Files for the new version wait here, on the same drive as the app.
  String get _work => p.join(dir, '.fluidfiles-update');

  /// Installs the checked download [file]. On computers the last step (swapping the files, or
  /// Windows' installer) is done by [restart], once the app is closed.
  Future<Installed> install(String file) async {
    switch (kind) {
      case InstallKind.android:
        final r = await shellChannel.invokeMethod<String>('installApk', {'path': file});
        return r == 'permission' ? Installed.needsPermission : Installed.handedOver;
      case InstallKind.winSetup:
        return Installed.restart;
      case InstallKind.deb:
        await _deb(file);
        return Installed.restart;
      case InstallKind.appImage:
        // The running app keeps the old file until it closes.
        final next = p.join(dir, '.${p.basename(exe)}.update');
        await _writable(() async {
          try {
            await File(file).copy(next);
            await _run('chmod', ['755', next]);
            await File(next).rename(exe);
          } finally {
            if (await File(next).exists()) await File(next).delete();
          }
        });
        return Installed.restart;
      case InstallKind.tarball || InstallKind.winZip || InstallKind.mac:
        final fresh = Directory(p.join(_work, 'new'));
        await _writable(() async {
          final old = Directory(_work);
          if (await old.exists()) await old.delete(recursive: true);
          await fresh.create(recursive: true);
        });
        kind == InstallKind.mac ? await _fromDmg(file, fresh.path) : await _unpack(file, fresh);
        return Installed.restart;
      case InstallKind.none:
        throw const UpdateError('This copy can’t update itself.');
    }
  }

  /// Closing is up to the caller: this starts a small helper that waits until the app is gone,
  /// finishes the install, and opens the app again (the old version if the install failed).
  Future<void> restart(String file) async {
    if (Platform.isWindows) {
      await Process.start(
        'powershell.exe',
        ['-NoProfile', '-NonInteractive', '-WindowStyle', 'Hidden', '-Command', windowsHelper],
        environment: helperEnvironment(pid, file),
        workingDirectory: Directory.systemTemp.path,
        mode: ProcessStartMode.detached,
      );
      return;
    }
    final env = {...Platform.environment}..removeWhere((k, _) => const {'APPIMAGE', 'APPDIR', 'ARGV0', 'OWD'}.contains(k));
    await Process.start('/bin/sh', ['-c', unixHelper], environment: {...env, ...helperEnvironment(pid, file)}, includeParentEnvironment: false, workingDirectory: '/', mode: ProcessStartMode.detached);
  }

  @visibleForTesting
  Map<String, String> helperEnvironment(int pid, String file) => {
    'FF_PID': '$pid',
    'FF_DIR': dir,
    'FF_WORK': switch (kind) {
      InstallKind.tarball || InstallKind.winZip || InstallKind.mac => _work,
      _ => '',
    },
    'FF_SETUP': kind == InstallKind.winSetup ? file : '',
    'FF_EXE': exe,
    'FF_MAC': kind == InstallKind.mac ? '1' : '',
  };

  Future<void> _writable(Future<void> Function() f) async {
    try {
      await f();
    } on FileSystemException catch (e) {
      if (e.osError?.errorCode == (Platform.isWindows ? 112 : 28)) throw const UpdateError('There’s not enough free space for the update.');
      throw UpdateError(
        kind == InstallKind.mac
            ? 'FluidFiles can’t replace itself in ${p.basename(dir)}. Move it to your Applications folder, open it from there and try again.'
            : 'FluidFiles isn’t allowed to change its own folder, $dir.',
      );
    }
  }

  Future<void> _unpack(String file, Directory fresh) async {
    final top = Directory(p.join(_work, 'unpacked'));
    await top.create();
    // Windows 10 and newer have tar too, and it reads zip files.
    final tar = Platform.isWindows ? p.join(Platform.environment['SystemRoot'] ?? r'C:\Windows', 'System32', 'tar.exe') : 'tar';
    await _run(tar, ['-xf', file, '-C', top.path]);
    // Everything is in one folder named after the version.
    final all = await top.list().toList();
    if (all.length != 1 || all.first is! Directory || !await File(p.join(all.first.path, p.basename(exe))).exists()) {
      throw const UpdateError('The download doesn’t have the files FluidFiles expected.');
    }
    await fresh.delete();
    await all.first.rename(fresh.path);
  }

  Future<void> _fromDmg(String file, String fresh) async {
    final mount = await Directory.systemTemp.createTemp('fluidfiles-update');
    await _run('hdiutil', ['attach', file, '-nobrowse', '-readonly', '-noautoopen', '-mountpoint', mount.path]);
    try {
      final app = p.join(fresh, p.basename(exe));
      await _run('ditto', [p.join(mount.path, 'FluidFiles.app'), app]);
      await _run('codesign', ['--verify', '--deep', app]);
    } finally {
      await Process.run('hdiutil', ['detach', mount.path, '-force']);
      try {
        await mount.delete();
      } on FileSystemException {
        // Left for the system to clean up.
      }
    }
  }

  /// The system asks for the password.
  Future<void> _deb(String file) async {
    final ProcessResult r;
    try {
      r = await Process.run('pkexec', ['apt-get', 'install', '-y', file], environment: const {'DEBIAN_FRONTEND': 'noninteractive'});
    } on ProcessException {
      throw UpdateError('Your system can’t ask for the password. In a terminal: sudo apt install "$file"');
    }
    if (r.exitCode == 126 || r.exitCode == 127) throw const UpdateError('It needs your password to install. Nothing was changed.');
    if (r.exitCode != 0) throw UpdateError('Installing didn’t work: ${_lastLine(r)}');
  }

  static Future<void> _run(String program, List<String> args) async {
    final ProcessResult r;
    try {
      r = await Process.run(program, args);
    } on ProcessException catch (e) {
      throw UpdateError('Couldn’t run $program: ${e.message}');
    }
    if (r.exitCode != 0) throw UpdateError('Installing didn’t work: ${_lastLine(r)}');
  }

  static String _lastLine(ProcessResult r) => '${r.stderr}'.trim().split('\n').last;
}

/// Swaps every file and folder in $FF_WORK/new into $FF_DIR. If one can't be moved, all of
/// them go back. Files that aren't part of the app stay where they are.
@visibleForTesting
const unixHelper = r'''
n=0
while kill -0 "$FF_PID" 2>/dev/null && [ $n -lt 300 ]; do sleep 0.1; n=$((n+1)); done
if [ -n "$FF_WORK" ] && [ -d "$FF_WORK/new" ]; then
  old="$FF_WORK/old"
  ok=1
  mkdir "$old" || ok=0
  if [ $ok = 1 ]; then
    for f in "$FF_WORK/new"/*; do
      t="$FF_DIR/${f##*/}"
      if [ -e "$t" ]; then mv "$t" "$old/" || { ok=0; break; }; fi
      mv "$f" "$t" || { ok=0; break; }
    done
    if [ $ok = 0 ]; then
      for f in "$old"/*; do
        [ -e "$f" ] || continue
        t="$FF_DIR/${f##*/}"
        rm -rf "$t"
        mv "$f" "$t"
      done
    fi
  fi
  rm -rf "$FF_WORK"
fi
if [ -n "$FF_MAC" ]; then exec open "$FF_EXE"; fi
cd "$HOME" 2>/dev/null
exec "$FF_EXE" >/dev/null 2>&1
''';

/// The same for Windows, or the installer when the app was installed with it (Windows asks for
/// permission if it's installed for everyone).
@visibleForTesting
const windowsHelper = r'''
$ErrorActionPreference = 'Stop'
try { Wait-Process -Id ([int]$env:FF_PID) -Timeout 30 } catch { }
if ($env:FF_SETUP) {
  try { Start-Process -FilePath $env:FF_SETUP -ArgumentList '/SILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait } catch { }
} elseif ($env:FF_WORK) {
  $new = Join-Path $env:FF_WORK 'new'
  $old = Join-Path $env:FF_WORK 'old'
  try {
    New-Item -ItemType Directory -Path $old | Out-Null
    foreach ($f in @(Get-ChildItem -LiteralPath $new -Force)) {
      $t = Join-Path $env:FF_DIR $f.Name
      if (Test-Path -LiteralPath $t) { Move-Item -LiteralPath $t -Destination (Join-Path $old $f.Name) }
      Move-Item -LiteralPath $f.FullName -Destination $t
    }
  } catch {
    foreach ($f in @(Get-ChildItem -LiteralPath $old -Force -ErrorAction SilentlyContinue)) {
      $t = Join-Path $env:FF_DIR $f.Name
      if (Test-Path -LiteralPath $t) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
      Move-Item -LiteralPath $f.FullName -Destination $t -ErrorAction SilentlyContinue
    }
  }
  Remove-Item -LiteralPath $env:FF_WORK -Recurse -Force -ErrorAction SilentlyContinue
}
Start-Process -FilePath $env:FF_EXE
''';
