import 'dart:io';

import 'package:fluidtransfer/files/apps.dart';
import 'package:fluidtransfer/files/programs.dart';
import 'package:fluidtransfer/ui/files/fm_widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

/// The start of a 64-bit ELF file of [type]: 1 object, 2 program, 3 program or library.
List<int> elf(int type) => [0x7f, 0x45, 0x4c, 0x46, 2, 1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, type, 0, 0x3e, 0];

/// Programs are started after a yes, and nothing else is taken for one. Nothing really runs.
void main() {
  late FakeHome h;
  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);
  setUp(() {
    resetSettings();
    h = FakeHome.create();
  });
  tearDown(() => h.delete());

  String put(String name, List<int> bytes, {bool x = false}) {
    final f = File(h.at(name))..writeAsBytesSync(bytes);
    Process.runSync('chmod', [x ? '755' : '644', f.path]);
    return f.path;
  }

  test('knows programs from files that open in an app', () async {
    Future<bool?> ready(String path) async => (await Program.of(path))?.ready;
    expect(await ready(put('Tool-x86_64.AppImage', elf(3), x: true)), true);
    expect(await ready(put('Download.AppImage', elf(2))), false);
    expect(await ready(put('tool', elf(3), x: true)), true);
    expect(await ready(put('Setup.run', '#!/bin/sh\necho hi, a long enough file\n'.codeUnits)), false);
    expect(await ready(put('libthing.so.2', elf(3), x: true)), isNull, reason: 'a library');
    expect(await ready(put('thing.o', elf(1), x: true)), isNull, reason: 'not a whole program');
    expect(await ready(put('build.sh', '#!/bin/sh\necho hi, a long enough file\n'.codeUnits, x: true)), isNull, reason: 'scripts open in an editor');
    expect(await ready(put('Report.pdf', '%PDF-1.7 and a lot more text'.codeUnits, x: true)), isNull);
    expect(await ready(put('empty', const [], x: true)), isNull);
    expect(await ready(h.at('Documents')), isNull);
    expect(await ready(h.at('gone.AppImage')), isNull);
  }, skip: !Platform.isLinux);

  testWidgets('an AppImage runs only after a yes, and never goes to the system', (t) async {
    final apps = SystemApps.instance as FakeApps
      ..bySystem.clear()
      ..run.clear();
    final path = put('Tool.AppImage', elf(3));
    await openFiles(t, h);
    final ctl = fm(t).ctl..selectPaths([path]);

    Finder button(String s) => find.widgetWithText(FmBtn, s);
    ctl.openSelected();
    await until(t, () => button('Run').evaluate().isNotEmpty);
    expect(apps.run, isEmpty);
    await t.tap(button('Cancel'));
    await idle(t);
    expect(apps.run, isEmpty);

    ctl.openSelected();
    await until(t, () => button('Run').evaluate().isNotEmpty);
    await t.tap(button('Run'));
    await idle(t);
    expect(apps.run, ['Tool.AppImage']);
    expect(apps.bySystem, isEmpty);
    await finish(t);
  }, skip: !Platform.isLinux);
}
