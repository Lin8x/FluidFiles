import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/core/updates.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:fluidtransfer/ui/layout.dart';
import 'package:fluidtransfer/ui/update.dart';
import 'package:flutter/widgets.dart' show Navigator;
import 'package:flutter_test/flutter_test.dart';

import 'support/fit.dart';
import 'support/harness.dart';

/// The "Update available" window and Settings › About and updates, at every window shape.
void main() {
  late FakeHome h;
  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);
  setUp(() async {
    resetSettings();
    await updates.start(settings: engine.settings, save: () async {}, install: const Install(InstallKind.appImage, '/tmp/x', '/tmp'), dir: Directory('/tmp/fluidfiles-no-such-folder'), run: false);
    h = FakeHome.create();
    updates.release = const Release('9.9.0', releasesPage, [
        'Updates install from inside the app: it downloads the new version, checks it, and opens again by itself.',
        'Faster copies between drives',
        'A fix for the Trash on USB sticks',
        'More icons',
        'Clearer messages',
        'And a sixth thing',
      ]);
  });
  tearDown(() {
    updates
      ..stage = UpdateStage.idle
      ..error = null
      ..release = null;
    h.delete();
  });

  for (final MapEntry(key: shape, value: size) in shapeSizes.entries) {
    testWidgets('${shape.name}: every step fits', (t) async {
      await openFiles(t, h, size: size);
      await goTo(t, const Loc.app('settings'));
      fm(t).settingsSection.value = 'about';
      for (final s in UpdateStage.values) {
        updates
          ..stage = s
          ..progress = .4
          ..error = s == UpdateStage.failed ? 'The download stopped. Check your connection and try again.' : null;
        engine.save();
        await idle(t);
        expectNothingCutOff(t, '${shape.name} about ${s.name}');
        showUpdate(fm(t).context);
        await idle(t);
        expectNothingCutOff(t, '${shape.name} window ${s.name}');
        Navigator.of(fm(t).context, rootNavigator: true).pop();
        await idle(t);
      }
      failIfCutOff();
      await finish(t);
    });
  }

  testWidgets('asks once; Later is remembered, and Settings still offers it', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.wide]!);
    updates.stage = UpdateStage.available;
    showUpdate(fm(t).context);
    await idle(t);
    expect(find.text('Update available'), findsOneWidget);
    expect(find.text('FluidFiles 9.9.0 is out. You have ${updates.version}.'), findsOneWidget);
    expect(find.text('And a sixth thing'), findsNothing);
    expect(find.text('Update'), findsOneWidget);
    await t.tap(find.text('Later'));
    await idle(t);
    expect(engine.settings.updateAsked, '9.9.0');
    await goTo(t, const Loc.app('settings'));
    fm(t).settingsSection.value = 'about';
    await idle(t);
    expect(find.text('Version 9.9.0 is out'), findsOneWidget);
    await finish(t);
  });
}
