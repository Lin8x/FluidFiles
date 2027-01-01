import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/core/platform.dart';
import 'package:fluidtransfer/core/store.dart';
import 'package:fluidtransfer/files/apps.dart';
import 'package:fluidtransfer/files/drives.dart';
import 'package:fluidtransfer/files/network.dart';
import 'package:fluidtransfer/files/places.dart';
import 'package:fluidtransfer/files/programs.dart';
import 'package:fluidtransfer/files/status.dart';
import 'package:fluidtransfer/files/system.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:fluidtransfer/ui/files/fm_shell.dart';
import 'package:fluidtransfer/ui/files/fm_theme.dart';
import 'package:fluidtransfer/ui/layout.dart';
import 'package:fluidtransfer/ui/look.dart';
import 'package:fluidtransfer/ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'fit.dart';

/// One window size for each shape (dp), the same ones the mockup offers.
const shapeSizes = <WindowShape, Size>{
  WindowShape.narrowTall: Size(390, 800),
  WindowShape.medium: Size(700, 780),
  WindowShape.wide: Size(1366, 800),
  WindowShape.veryWide: Size(2560, 1080),
  WindowShape.shortWide: Size(800, 370),
  WindowShape.veryShort: Size(1280, 340),
};

late Directory _tmp;

/// Loads a made-up device with two made-up linked devices and some history.
Future<void> setUpFakeDevice() async {
  _tmp = await Directory.systemTemp.createTemp('ft-ui');
  await engine.initForScreens(stateDir: _tmp.path);
  resetSettings();
  engine.store.peers
    ..clear()
    ..['p1'] = Peer(id: 'p1', name: 'Pixel Demo', kind: 'phone', os: 'Android 16', fingerprint: 'f1', secret: 's1')
    ..['p2'] = Peer(id: 'p2', name: 'Studio Desktop', kind: 'computer', os: 'Linux', fingerprint: 'f2', secret: 's2');
  engine.store.history
    ..clear()
    ..addAll([
      for (final (i, t) in ['Photos + 2 more', 'Holiday video.mp4', 'Documents', 'Music', 'Notes.txt', 'Downloads', 'Voice memo.m4a', 'Slides.pdf'].indexed)
        HistoryEntry(title: t, outgoing: i.isEven, peerId: i.isEven ? 'p1' : 'p2', peerName: i.isEven ? 'Pixel Demo' : 'Studio Desktop', when: DateTime(2025, 3, 5 - i % 4, 10), bytes: 1000000 * (i + 1), total: 1000000 * (i + 1), status: i == 3 ? 'failed' : 'done'),
    ]);
  final apps = SystemApps.instance = FakeApps();
  openWithSystemForTests = (path) async => apps.bySystem.add(p.basename(path));
  runProgramForTests = (path) async {
    apps.run.add(p.basename(path));
    return true;
  };
  Sys.freeForTests = 412 << 30;
  Desk.override = Desk.kde;
}

/// The settings every test starts from.
void resetSettings() {
  engine.store.settings = Settings()
    ..deviceName = 'Test Laptop'
    ..onboarded = true;
}

Future<void> tearDownFakeDevice() async {
  if (await _tmp.exists()) await _tmp.delete(recursive: true);
}

/// Made-up apps, so tests don't depend on what's installed.
class FakeApps extends SystemApps {
  final opened = <(String, String)>[];

  /// What the system's own choice would have opened.
  final bySystem = <String>[];

  /// Programs that would have been started.
  final run = <String>[];
  static const editor = AppRef('editor', 'Text Editor'), viewer = AppRef('viewer', 'Picture Viewer');
  @override
  Future<AppRef?> defaultFor(String path) async => path.endsWith('.jpg') || path.endsWith('.png') ? viewer : editor;
  @override
  Future<List<AppRef>> appsFor(String path) async => [(await defaultFor(path))!, if (!path.endsWith('.jpg')) viewer else editor];
  @override
  Future<List<AppRef>> all() async => const [viewer, editor];
  @override
  Future<bool> openWith(String path, AppRef app) async {
    opened.add((p.basename(path), app.name));
    return true;
  }
}

/// A made-up home folder on disk, with the same names and dates every time.
class FakeHome {
  final Directory root;
  FakeHome._(this.root);
  String get home => p.join(root.path, 'home');
  String at(String rel) => p.join(home, rel);

  static FakeHome create({String? path, bool long = false}) {
    final root = path == null ? Directory.systemTemp.createTempSync('ft-home') : Directory(path);
    if (path != null && root.existsSync()) root.deleteSync(recursive: true);
    final h = FakeHome._(root..createSync(recursive: true));
    for (final d in ['Documents', 'Pictures', 'Downloads', 'Music', 'Projects']) {
      Directory(h.at(d)).createSync(recursive: true);
    }
    final files = {
      'Budget 2025.xlsx': 51 << 10,
      'Lease agreement.pdf': 1400 << 10,
      'Notes.txt': 900,
      'Trip.jpg': 310 << 10,
      'Holiday photos.zip': 2200 << 10,
      'Song.mp3': 3100 << 10,
      if (long) 'A very long file name that somebody typed without ever thinking about how it would look in a list of files, final version (2).docx': 82 << 10,
      if (long) 'Rindfleischetikettierungsüberwachungsaufgabenübertragungsgesetz.pdf': 12 << 10,
      'Documents/Letter.pdf': 20 << 10,
      'Pictures/Beach.jpg': 100,
    };
    files.forEach((n, size) => File(h.at(n))
      ..writeAsBytesSync(List.filled(size, 0))
      ..setLastModifiedSync(DateTime(2025, 3, 4, 9, 41)));
    if (long) Directory(h.at('A folder with quite a long name for testing where names end')).createSync();
    // Folders get a fixed date too; Dart can only set a file's.
    Process.runSync('find', [h.home, '-type', 'd', '-exec', 'touch', '-d', '2025-03-04 09:41', '{}', '+']);
    return h;
  }

  void delete() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  }
}

/// Drives that are always the same: the system's and a USB stick.
DriveWatcher fakeDrives({bool long = false}) => DriveWatcher(
  lister: () async => [
    const Drive('File system', '/', 1 << 40, 412 << 30, kind: DriveKind.system),
    Drive(long ? 'My enormous backup drive from the living room' : 'BACKUP', '/media/demo/BACKUP', 64 << 30, 12 << 30, kind: DriveKind.usb, id: 'usb'),
  ],
);

NetworkFinder fakeFinder({bool long = false}) => NetworkFinder()
  ..finder = (_) async => [
    NetDevice('192.0.2.5', long ? 'LIVING-ROOM-STORAGE-SERVER-WITH-A-LONG-NAME' : 'LIVING-ROOM-NAS', NetKind.nas, {'sftp': 22, 'webdav': 80}),
    NetDevice('192.0.2.9', 'Living-room TV', NetKind.media),
  ];

/// Makes the test window [size] dp, at 1 physical pixel per dp.
void setWindow(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Opens the file manager the way the app does: same theme, text and interface size.
Future<void> openFiles(WidgetTester t, FakeHome h, {Size size = const Size(1400, 860), EncryptionService encryption = const NoEncryption(), BackupScope Function()? backup, bool long = false, double systemText = 1, bool light = false, bool wait = true}) async {
  setWindow(t, size);
  final drives = fakeDrives(long: long), finder = fakeFinder(long: long);
  addTearDown(drives.dispose);
  addTearDown(finder.dispose);
  await t.pumpWidget(
    ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final look = engine.settings.theme;
        final pal = Pal.from(look, Brightness.dark);
        return PalScope(
          pal: pal,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: pal.theme(),
            builder: (c, w) => MediaQuery(
              data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(systemText * pal.textScale)),
              child: UiScale(
                scale: look.uiScale / 100,
                child: PalScope(
                  pal: pal,
                  child: FmTheme(
                    c: FmColors.of(look, Brightness.dark),
                    child: AdaptiveLayout(child: w!),
                  ),
                ),
              ),
            ),
            home: FileManager(
              start: h.home,
              home: h.home,
              trash: Trash(p.join(h.root.path, 'Trash')),
              dirs: {'documents': h.at('Documents'), 'downloads': h.at('Downloads'), 'pictures': h.at('Pictures'), 'music': h.at('Music')},
              systemLook: false,
              encryption: encryption,
              backupScope: backup,
              drives: drives,
              finder: finder,
            ),
          ),
        );
      },
    ),
  );
  if (wait) await idle(t, 5);
}

FileManagerState fm(WidgetTester t) => t.state<FileManagerState>(find.byType(FileManager));

/// Lets real file work (on other threads and isolates) finish, then draws.
Future<void> idle(WidgetTester t, [int rounds = 3]) async {
  for (var i = 0; i < rounds * 4; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
    await t.pump(const Duration(milliseconds: 20));
  }
  await t.pump(const Duration(milliseconds: 400));
}

/// Keeps letting real file work run until [cond] holds.
Future<void> until(WidgetTester t, bool Function() cond, {String? reason}) async {
  for (var i = 0; i < 200 && !cond(); i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 20));
  }
  expect(cond(), isTrue, reason: reason);
  await idle(t);
}

/// Ends with no timers left (toasts, reloads).
Future<void> finish(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  // Settings that are still being written would hold up the next test's.
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump();
  }
  await t.pump(const Duration(seconds: 40));
  failIfCutOff();
}

/// Opens one of the app's pages.
Future<void> goTo(WidgetTester t, Loc l) async {
  fm(t).ctl.go(l);
  await idle(t);
}
