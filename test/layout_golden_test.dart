@Tags(['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:fluidtransfer/ui/layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/harness.dart';

/// Screenshots of the main screens at each window shape, dark and light, compared with
/// test/goldens/. Made-up device, drives, files and history (see support/harness.dart).
/// After a deliberate change:
///   flutter test --update-goldens --tags golden
void main() {
  late FakeHome h;
  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);
  setUp(() {
    resetSettings();
    // A fixed path: it shows in the path bar and the Details pane.
    h = FakeHome.create(path: '/tmp/fluidfiles-golden');
  });
  tearDown(() => h.delete());

  Future<void> shot(WidgetTester t, String name) => expectLater(find.byType(Directionality).first, matchesGoldenFile('goldens/$name.png'));

  Future<void> pick(WidgetTester t, [String name = 'Trip.jpg']) async {
    fm(t).ctl.selectPaths([h.at(name)]);
    await idle(t);
  }

  for (final MapEntry(key: shape, value: size) in shapeSizes.entries) {
    for (final wall in ['dark', 'light']) {
      testWidgets('${shape.name} $wall', (t) async {
        engine.settings.theme.usePreset(wall == 'light' ? 'ff-light' : 'ff-dark');
        await openFiles(t, h, size: size);
        await pick(t);
        await shot(t, '${shape.name}_${wall}_files');
        await goTo(t, const Loc.app('settings'));
        if (shape != WindowShape.narrowTall) {
          fm(t).settingsSection.value = 'look';
          await idle(t);
        }
        await shot(t, '${shape.name}_${wall}_settings');
        await finish(t);
      });
    }

    testWidgets('${shape.name} pages', (t) async {
      await openFiles(t, h, size: size);
      for (final page in ['nearby', 'activity', 'cloud', 'pc', 'network']) {
        await goTo(t, Loc.app(page));
        await shot(t, '${shape.name}_$page');
      }
      await finish(t);
    });

    testWidgets('${shape.name} menu and properties', (t) async {
      await openFiles(t, h, size: size);
      await pick(t);
      final pn = fm(t).ctl.pane;
      fm(t).itemMenu(pn.visible.firstWhere((i) => i.name == 'Trip.jpg'), const Offset(330, 150), pn);
      await idle(t);
      await shot(t, '${shape.name}_menu');
      Navigator.of(fm(t).context, rootNavigator: true).pop();
      await idle(t);
      fm(t).properties();
      await idle(t, 6);
      await shot(t, '${shape.name}_properties');
      await finish(t);
    });
  }

  testWidgets('space', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.wide]!);
    fm(t).openSpace(h.home);
    await idle(t, 10);
    await shot(t, 'wide_space');
    setWindow(t, shapeSizes[WindowShape.narrowTall]!);
    await idle(t);
    await shot(t, 'narrowTall_space');
    await finish(t);
  });

  testWidgets('cards, photos, the shelf and tabs at the side', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.wide]!);
    final ctl = fm(t).ctl;
    ctl.setView(ViewMode.cards);
    ctl.toShelf([h.at('Trip.jpg'), h.at('Budget 2025.xlsx')]);
    ctl.newTab(Loc.dir(h.home));
    ctl.toggleSideTabs();
    await idle(t);
    await shot(t, 'wide_cards');
    for (var i = 1; i < 9; i++) {
      File(h.at('Trip.jpg')).copySync(h.at('IMG_220$i.jpg'));
      File(h.at('IMG_220$i.jpg')).setLastModifiedSync(DateTime(2025, 1 + i ~/ 3, 3 + i));
    }
    ctl.refresh();
    ctl.setView(ViewMode.photos);
    await idle(t, 4);
    await shot(t, 'wide_photos');
    setWindow(t, shapeSizes[WindowShape.narrowTall]!);
    await idle(t);
    await shot(t, 'narrowTall_photos');
    ctl.setView(ViewMode.cards);
    await idle(t);
    await shot(t, 'narrowTall_cards');
    await finish(t);
  });

  testWidgets('converting, and changing an archive', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.wide]!);
    final w = fm(t);
    w.ctl.selectPaths([h.at('Trip.jpg')]);
    await idle(t);
    w.run('convert');
    await idle(t);
    await shot(t, 'wide_convert');
    await t.tap(find.text('Cancel'));
    await idle(t);
    unawaited(w.ctl.arcAsker!('/x/Trip photos.zip', ['/x/IMG_2201.jpg', '/x/IMG_2202.jpg'], ['Trip/blurry.jpg']));
    await idle(t);
    await shot(t, 'wide_archive');
    await finish(t);
  });

  testWidgets('phone: places, one settings section, icons view', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.narrowTall]!);
    await t.tap(find.byKey(const ValueKey('nav-Files')));
    await idle(t);
    await shot(t, 'narrowTall_places');
    await t.tap(find.byKey(const ValueKey('nav-Files')));
    await idle(t);
    fm(t).ctl.setView(ViewMode.icons);
    await idle(t);
    await shot(t, 'narrowTall_icons');
    await goTo(t, const Loc.app('settings'));
    fm(t).settingsSection.value = 'look';
    await idle(t);
    await shot(t, 'narrowTall_look');
    await finish(t);
  });
}

