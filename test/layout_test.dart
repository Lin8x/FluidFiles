import 'dart:async';
import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:fluidtransfer/ui/files/fm_bars.dart';
import 'package:fluidtransfer/ui/files/fm_details.dart';
import 'package:fluidtransfer/ui/files/fm_sidebar.dart';
import 'package:fluidtransfer/ui/files/fm_views.dart';
import 'package:fluidtransfer/ui/files/fm_widgets.dart';
import 'package:fluidtransfer/ui/layout.dart';
import 'package:fluidtransfer/ui/onboarding.dart';
import 'package:fluidtransfer/ui/send.dart';
import 'package:fluidtransfer/ui/settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fit.dart';
import 'support/harness.dart';

/// The layout follows the window: the right arrangement per shape, nothing lost when the
/// window is resized, and nothing overflowing or cut off at any size, theme or text size.
void main() {
  late FakeHome h;
  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);
  setUp(() {
    resetSettings();
    h = FakeHome.create(long: true);
  });
  tearDown(() => h.delete());

  group('breakpoints', () {
    test('each sample size is the shape it is named for', () {
      for (final MapEntry(key: shape, value: size) in shapeSizes.entries) {
        expect(WindowShape.of(size), shape, reason: '$size');
      }
    });

    test('switches at the Material 3 window size classes, by width and height', () {
      WindowShape at(double w, double h) => Breakpoints.shapeOf(w, h);
      expect(at(599, 900), WindowShape.narrowTall);
      expect(at(600, 900), WindowShape.medium);
      expect(at(839, 900), WindowShape.medium);
      expect(at(840, 900), WindowShape.wide);
      expect(at(1599, 900), WindowShape.wide);
      expect(at(1600, 900), WindowShape.veryWide);
      expect(at(700, 1400), WindowShape.narrowTall, reason: '9:16 or taller stays narrow up to 840');
      expect(at(600, 479), WindowShape.shortWide);
      expect(at(600, 480), WindowShape.medium);
      expect(at(1280, 359), WindowShape.veryShort);
      expect(at(390, 359), WindowShape.veryShort);
    });
  });

  testWidgets('the on-screen keyboard counts: less height can change the shape', (tester) async {
    late WindowShape seen;
    setWindow(tester, const Size(844, 600));
    Widget probe(double keyboard) => MediaQuery(
          data: MediaQueryData(size: const Size(844, 600), viewInsets: EdgeInsets.only(bottom: keyboard)),
          child: AdaptiveLayout(child: Builder(builder: (c) {
            seen = c.shape;
            return const SizedBox();
          })),
        );
    await tester.pumpWidget(probe(0));
    expect(seen, WindowShape.wide);
    await tester.pumpWidget(probe(200));
    expect(seen, WindowShape.shortWide);
    await tester.pumpWidget(probe(300));
    expect(seen, WindowShape.veryShort);
  });

  testWidgets('animations are instant when the system asks for less motion', (tester) async {
    late Duration d;
    Widget probe(bool off) => MediaQuery(
          data: MediaQueryData(disableAnimations: off),
          child: Builder(builder: (c) {
            d = c.layoutAnim;
            return const SizedBox();
          }),
        );
    await tester.pumpWidget(probe(false));
    expect(d, const Duration(milliseconds: 200));
    await tester.pumpWidget(probe(true));
    expect(d, Duration.zero);
  });

  group('arrangement per shape', () {
    for (final MapEntry(key: shape, value: size) in shapeSizes.entries) {
      testWidgets(shape.name, (t) async {
        await openFiles(t, h, size: size);
        final phone = size.width < 600, rail = !phone && size.width < 840;
        expect(find.byType(BottomNav), phone ? findsOneWidget : findsNothing);
        expect(find.byType(FmSidebar), phone ? findsNothing : findsOneWidget);
        if (!phone) expect(t.widget<FmSidebar>(find.byType(FmSidebar)).rail, rail);
        expect(find.byType(DetailsPane), size.width >= 980 && size.height >= 360 ? findsOneWidget : findsNothing);
        expect(find.byType(StatusBar), phone || size.height < 360 ? findsNothing : findsOneWidget);
        expect(find.byTooltip('More'), findsOneWidget, reason: 'every action is reachable');
        if (phone) {
          for (final l in ['Files', 'Recent', 'Nearby', 'Settings']) {
            expect(find.descendant(of: find.byType(BottomNav), matching: find.text(l)), findsOneWidget, reason: l);
          }
        }
        await finish(t);
      });
    }
  });

  testWidgets('phone layout: rows and bottom bar are a finger high; the drawer has every place', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.narrowTall]!);
    expect(t.getSize(find.ancestor(of: find.text('Notes.txt'), matching: find.byType(ItemGestures)).first).height, greaterThanOrEqualTo(44));
    expect(t.getSize(find.byKey(const ValueKey('nav-Files'))).height, greaterThanOrEqualTo(44));
    await t.tap(find.byKey(const ValueKey('nav-Files')));
    await idle(t);
    expect(find.byType(FmSidebar), findsOneWidget);
    Finder inDrawer(String s) => find.descendant(of: find.byType(FmSidebar), matching: find.text(s));
    final list = find.descendant(of: find.byType(FmSidebar), matching: find.byType(Scrollable)).first;
    for (final s in ['Favourites', 'Documents', 'Devices', 'Nearby', 'Drives', 'This computer', 'Network']) {
      for (var i = 0; i < 30 && inDrawer(s).evaluate().isEmpty; i++) {
        await t.drag(list, const Offset(0, -60));
        await t.pump();
      }
      expect(inDrawer(s), findsWidgets, reason: s);
    }
    await t.scrollUntilVisible(inDrawer('Documents'), -60, scrollable: list);
    await t.drag(list, const Offset(0, 300));
    await t.pump();
    await t.tap(find.descendant(of: find.byType(FmSidebar), matching: find.text('Documents')));
    await idle(t);
    expect(find.byType(FmSidebar), findsNothing, reason: 'going somewhere closes it');
    expect(fm(t).ctl.pane.loc, Loc.dir(h.at('Documents')));
    await finish(t);
  });

  testWidgets('Settings works like a phone when it’s narrow: the list, then one section with a way back', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.narrowTall]!);
    await goTo(t, const Loc.app('settings'));
    expect(find.text('System integration'), findsOneWidget);
    expect(find.byType(AboutScreen), findsNothing);
    await t.ensureVisible(find.text('System integration'));
    await idle(t);
    await t.tap(find.text('System integration'));
    await idle(t);
    expect(find.text('Right-click opens'), findsOneWidget);
    expect(find.text('File types'), findsNothing, reason: 'the list is gone while a section is open');
    // Wide controls sit under their text instead of squeezing it.
    final title = t.getRect(find.text('Right-click opens')), choice = t.getRect(find.text('FluidFiles menu'));
    expect(choice.top, greaterThan(title.bottom));
    await t.tap(find.byTooltip('Back'));
    await idle(t);
    expect(find.text('File types'), findsOneWidget);

    fm(t).settingsSection.value = 'types';
    setWindow(t, shapeSizes[WindowShape.wide]!);
    await idle(t);
    expect(find.text('System integration'), findsOneWidget, reason: 'list and section side by side');
    expect(find.text('.jpg'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    await finish(t);
  });

  testWidgets('menus, dialogs and Details are bottom sheets in the phone layout', (t) async {
    await openFiles(t, h, size: shapeSizes[WindowShape.narrowTall]!);
    await t.tap(find.byTooltip('More'));
    await idle(t);
    final sheet = t.getRect(find.descendant(of: find.byKey(const ValueKey('fm-menu')), matching: find.byType(Material)).first);
    expect(sheet.bottom, 800);
    expect(sheet.width, 390);
    await t.tapAt(const Offset(200, 20));
    await idle(t);
    fm(t).ctl.selectPaths([h.at('Notes.txt')]);
    fm(t).properties();
    await idle(t);
    expect(t.getRect(find.byType(FmSheet)).bottom, 800);
    expect(find.text('Notes.txt properties'), findsOneWidget);
    // Turning the phone keeps it open, with what was typed.
    await t.enterText(find.widgetWithText(TextField, 'Notes.txt').first, 'Half typed');
    setWindow(t, shapeSizes[WindowShape.wide]!);
    await idle(t);
    expect(find.byType(FmSheet), findsNothing);
    expect(find.text('Half typed'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await idle(t);
    await finish(t);
  });

  testWidgets('resizing keeps the place, selection, scroll position, search text and open pages', (t) async {
    for (var i = 0; i < 80; i++) {
      File(h.at('Projects/item ${'$i'.padLeft(2, '0')}.txt')).writeAsStringSync('$i');
    }
    await openFiles(t, h, size: shapeSizes[WindowShape.wide]!);
    final ctl = fm(t).ctl..go(Loc.dir(h.at('Projects')));
    await idle(t);
    ctl.selectPaths([h.at('Projects/item 30.txt'), h.at('Projects/item 31.txt')]);
    ctl.pane.scroll.jumpTo(36.0 * 25);
    await idle(t);
    for (final s in [WindowShape.narrowTall, WindowShape.medium, WindowShape.veryShort, WindowShape.shortWide, WindowShape.veryWide, WindowShape.wide]) {
      setWindow(t, shapeSizes[s]!);
      await idle(t);
      expect(t.takeException(), isNull, reason: s.name);
      expect(ctl.pane.loc, Loc.dir(h.at('Projects')), reason: s.name);
      expect(ctl.selection.length, 2, reason: s.name);
      final row = s == WindowShape.narrowTall
          ? 58
          : s == WindowShape.shortWide || s == WindowShape.veryShort
          ? 30
          : 36;
      expect(ctl.pane.scroll.offset / row, closeTo(25, 1.5), reason: 'the same files at the top in ${s.name}');
    }
    await t.enterText(find.byKey(const ValueKey('search-field')), 'item 3');
    await idle(t);
    for (final s in [WindowShape.narrowTall, WindowShape.shortWide, WindowShape.wide]) {
      setWindow(t, shapeSizes[s]!);
      await idle(t);
      expect(find.widgetWithText(TextField, 'item 3'), findsOneWidget, reason: s.name);
      expect(ctl.pane.visible.length, 10);
    }
    // A page opened inside Settings stays open, typed text and all.
    ctl.clearSearch();
    ctl.go(const Loc.app('settings'));
    fm(t).settingsSection.value = 'conn';
    await idle(t);
    await t.tap(find.text('Connect by address'));
    await idle(t);
    await t.enterText(find.byKey(const ValueKey('address-field')), '100.64.0.7');
    for (final s in [WindowShape.narrowTall, WindowShape.veryShort, WindowShape.medium, WindowShape.wide]) {
      setWindow(t, shapeSizes[s]!);
      await idle(t);
      expect(find.widgetWithText(TextField, '100.64.0.7'), findsOneWidget, reason: s.name);
    }
    await finish(t);
  });

  // ------------------------------------------------------------ nothing cut off

  final sizes = {
    ...shapeSizes.map((k, v) => MapEntry(k.name, v)),
    'small phone': const Size(320, 568),
    'phone on its side': const Size(568, 320),
    'tiny': const Size(360, 280),
    'just below medium': const Size(599, 700),
    'just medium': const Size(600, 480),
    'below wide': const Size(839, 640),
    'just wide': const Size(840, 640),
    'below details': const Size(979, 700),
    'small laptop': const Size(1100, 620),
    'ultrawide and short': const Size(3440, 330),
  };

  Future<void> everyPage(WidgetTester t, String where) async {
    final w = fm(t);
    void ok(String what) => expectNothingCutOff(t, '$where, $what');
    ok('files');
    w.ctl.selectAll();
    await idle(t, 1);
    ok('all selected');
    w.ctl.selectPaths([w.ctl.pane.visible.firstWhere((i) => i.name.startsWith('A very long')).path]);
    if (!w.context.fit.detailsBeside) w.ctl.toggleOver(true);
    await idle(t, 1);
    ok('details');
    w.ctl.toggleOver(false);
    for (final v in ViewMode.values.skip(1)) {
      w.ctl.setView(v);
      await idle(t, 1);
      ok('${v.name} view');
    }
    w.ctl.setView(ViewMode.details);
    if (w.context.fit.compact) {
      await t.tap(find.byKey(const ValueKey('nav-Files')));
      await idle(t, 1);
      ok('places');
      await t.tap(find.byKey(const ValueKey('nav-Files')));
      await idle(t, 1);
    }
    for (final app in ['nearby', 'activity', 'pc', 'network', 'space', 'device:p1']) {
      await goTo(t, Loc.app(app));
      ok(app);
    }
    await goTo(t, const Loc.app('settings'));
    ok('settings');
    for (final s in settingsSections) {
      w.settingsSection.value = s.id;
      await idle(t, 1);
      ok('settings ${s.id}');
    }
  }

  Future<void> everyDialog(WidgetTester t, String where) async {
    final w = fm(t);
    Future<void> show(String what, void Function() open, {Future<void> Function()? then}) async {
      open();
      await idle(t, 2);
      expectNothingCutOff(t, '$where, $what');
      await then?.call();
      if (Navigator.of(w.context, rootNavigator: true).canPop()) Navigator.of(w.context, rootNavigator: true).pop();
      await idle(t, 1);
    }

    final pn = w.ctl.pane;
    final long = pn.visible.firstWhere((i) => i.name.startsWith('A very long'));
    w.ctl.selectPaths([long.path]);
    await show('right-click menu', () => w.itemMenu(long, const Offset(120, 90), pn));
    await show('system menu', () => w.systemMenu(const Offset(120, 90)));
    await show('background menu', () => w.backgroundMenu(const Offset(9000, 9000), pn));
    await show('properties', w.properties, then: () async {
      for (final tab in ['Permissions', 'Checksums', 'Versions']) {
        await t.ensureVisible(find.text(tab));
        await t.tap(find.text(tab));
        await idle(t, 2);
        expectNothingCutOff(t, '$where, properties $tab');
      }
    });
    await show('organize', w.organize);
    await show('folders from a list', () => w.run('folderList'));
    await show('workspaces', () => w.run('spaces'));
    await show('compress', w.compress);
    w.ctl.selectPaths([h.at('Trip.jpg')]);
    await idle(t);
    await show('convert', () => w.run('convert'));
    await show('change an archive', () => unawaited(w.ctl.arcAsker!('/x/Trip photos.zip', ['/x/IMG_2201.jpg', '/x/IMG_2202.jpg'], ['Trip/blurry.jpg'])));
    await show('file in use', () => unawaited(w.ctl.onBusy!(h.at('Budget 2025.xlsx'))));
    await show('connect to server', w.connectToServer);
    await show('transfers', () => w.run('newTab'));
  }

  group('nothing is cut off', () {
    testWidgets('the check itself notices what is cut off, and nothing else', (t) async {
      Future<int> found(Widget w) async {
        await t.pumpWidget(MaterialApp(home: Material(child: Align(alignment: Alignment.topLeft, child: w))));
        expectNothingCutOff(t, 'probe');
        return takeCutOff().length;
      }

      const text = 'Some words that need room';
      expect(await found(const Text(text)), 0);
      expect(await found(const SizedBox(width: 60, child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis))), 0);
      expect(await found(const SizedBox(width: 60, child: Text(text, maxLines: 1, overflow: TextOverflow.clip))), 1);
      expect(await found(const SizedBox(width: 60, child: Row(children: [Text(text)]))), greaterThan(0), reason: 'overflow');
      expect(await found(const SizedBox(width: 300, height: 8, child: Text(text))), 1, reason: 'too low');
      expect(await found(const SizedBox(width: 60, height: 30, child: ClipRect(child: OverflowBox(maxWidth: 400, alignment: Alignment.topLeft, child: Text(text))))), 1, reason: 'clipped by its container');
      expect(await found(const SizedBox(width: 60, height: 30, child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: Text(text)))), 0, reason: 'scrolls');
      expect(await found(const SizedBox(width: 60, height: 10, child: TextField(decoration: InputDecoration.collapsed(hintText: null)))), 1);
    });

    for (final MapEntry(key: name, value: size) in sizes.entries) {
      testWidgets('$name (${size.width.round()}×${size.height.round()})', (t) async {
        await openFiles(t, h, size: size, long: true);
        await everyDialog(t, name);
        fm(t).ctl.closeTab(1);
        await idle(t, 1);
        await everyPage(t, name);
        await finish(t);
      });
    }

    for (final (name, size) in [('phone', const Size(390, 800)), ('foldable', const Size(700, 780)), ('laptop', const Size(1366, 800)), ('phone on its side', const Size(800, 370))]) {
      testWidgets('very large text on a $name', (t) async {
        await openFiles(t, h, size: size, long: true, systemText: 2);
        await everyDialog(t, 'large text, $name');
        fm(t).ctl.closeTab(1);
        await idle(t, 1);
        await everyPage(t, 'large text, $name');
        await finish(t);
      });
    }

    testWidgets('interface at 80% and 140%, light theme, roomy rows, every toolbar button', (t) async {
      final look = engine.settings.theme
        ..wall = 'light'
        ..roomy = true
        ..toolbar = {'new', 'share', 'transfers', 'sort', 'view', 'details', 'cut', 'copy', 'paste', 'rename', 'delete', 'organize', 'split'};
      for (final ui in [80, 140]) {
        look.uiScale = ui;
        for (final size in [const Size(390, 800), const Size(1366, 800)]) {
          await openFiles(t, h, size: size, long: true);
          await everyPage(t, 'interface $ui%, $size');
          await t.pumpWidget(const SizedBox());
        }
      }
      await finish(t);
    });

    testWidgets('setup and sending screens', (t) async {
      for (final size in sizes.values) {
        setWindow(t, size);
        for (final page in [const WelcomeScreen(), const PermsScreen(), const SendToScreen(), const ConnectAddressScreen(), ChooseScreen(peer: engine.linked.first)]) {
          engine.settings.onboarded = false;
          await t.pumpWidget(const SizedBox());
          await t.pumpWidget(const FluidApp());
          await t.pump(const Duration(milliseconds: 300));
          navKey.currentState!.push(PageRouteBuilder<void>(pageBuilder: (_, _, _) => page));
          for (var i = 0; i < 9; i++) {
            await t.pump(const Duration(milliseconds: 500));
          }
          expectNothingCutOff(t, '${page.runtimeType} at $size');
        }
      }
      engine.settings.onboarded = true;
      await finish(t);
    });
  });
}
