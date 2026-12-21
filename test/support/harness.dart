import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/core/store.dart';
import 'package:fluidtransfer/ui/layout.dart';
import 'package:fluidtransfer/ui/shell.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// One window size for each shape (dp), the same ones the mockup offers.
const shapeSizes = <WindowShape, Size>{
  WindowShape.narrowTall: Size(390, 844),
  WindowShape.medium: Size(720, 900),
  WindowShape.wide: Size(1280, 800),
  WindowShape.veryWide: Size(2560, 1080),
  WindowShape.shortWide: Size(844, 390),
  WindowShape.veryShort: Size(1280, 340),
};

late Directory _tmp;

/// Loads a made-up device with two made-up linked devices and some history.
Future<void> setUpFakeDevice() async {
  _tmp = await Directory.systemTemp.createTemp('ft-ui');
  await engine.initForScreens(stateDir: _tmp.path);
  final s = engine.settings;
  s.deviceName = 'Test Laptop';
  s.onboarded = true;
  s.fileManager = false; // these tests cover the tabbed app; test/files_*_test.dart cover the file manager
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
  // Plugins that have no test implementation: answer quietly.
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('desktop_drop'), (_) async => null);
}

Future<void> tearDownFakeDevice() async {
  if (await _tmp.exists()) await _tmp.delete(recursive: true);
}

/// Makes the test window [size] dp, at 1 physical pixel per dp.
void setWindow(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
}

/// Lets animations and the 3-second search settle to the same frame every time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> pumpApp(WidgetTester tester, Size size) async {
  setWindow(tester, size);
  await tester.pumpWidget(const FluidApp());
  await settle(tester);
}

AppShellState shell(WidgetTester tester) => tester.state<AppShellState>(find.byType(AppShell));
