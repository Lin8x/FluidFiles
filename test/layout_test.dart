import 'package:fluidtransfer/ui/layout.dart';
import 'package:fluidtransfer/ui/send.dart';
import 'package:fluidtransfer/ui/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

/// The layout follows the window: the right navigation per shape, nothing lost when the
/// window is resized, and nothing overflowing at any size.
void main() {
  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);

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
      expect(at(900, 1600), WindowShape.wide);
      expect(at(600, 479), WindowShape.shortWide);
      expect(at(2560, 479), WindowShape.shortWide);
      expect(at(600, 480), WindowShape.medium);
      expect(at(1280, 359), WindowShape.veryShort);
      expect(at(390, 359), WindowShape.veryShort);
      expect(at(500, 400), WindowShape.narrowTall);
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

  group('navigation per shape', () {
    for (final MapEntry(key: shape, value: size) in shapeSizes.entries) {
      testWidgets(shape.name, (tester) async {
        await pumpApp(tester, size);
        final bar = find.byType(NavigationBar);
        final rail = find.byType(NavigationRail);
        if (shape == WindowShape.narrowTall) {
          expect(bar, findsOneWidget);
          expect(rail, findsNothing);
        } else {
          expect(bar, findsNothing);
          expect(rail, findsOneWidget);
          final extended = tester.widget<NavigationRail>(rail).extended;
          expect(extended, shape == WindowShape.wide || shape == WindowShape.veryWide, reason: 'a full sidebar only on wide windows');
        }
        // The same three places everywhere.
        for (final label in ['Home', 'Backup', 'Settings']) {
          expect(find.text(label), findsWidgets);
        }
      });
    }
  });

  testWidgets('settings: list and page side by side when wide, one at a time when narrow', (tester) async {
    await pumpApp(tester, shapeSizes[WindowShape.wide]!);
    shell(tester).select(2);
    shell(tester).settingsDetail.value = 'look';
    await settle(tester);
    expect(find.text('Theme and colours'), findsWidgets); // the list row
    expect(find.text('Settings'), findsWidgets);
    expect(find.byTooltip('Back'), findsNothing, reason: 'nothing to go back to beside the list');

    setWindow(tester, shapeSizes[WindowShape.narrowTall]!);
    await settle(tester);
    expect(find.byTooltip('Back'), findsOneWidget, reason: 'the page covers the list and can go back to it');
    await tester.tap(find.byTooltip('Back'));
    await settle(tester);
    expect(shell(tester).settingsDetail.value, isNull);
    shell(tester).select(0);
    await settle(tester);
  });

  testWidgets('sheets slide up when narrow and are centred cards otherwise', (tester) async {
    await pumpApp(tester, shapeSizes[WindowShape.narrowTall]!);
    final ctx = tester.element(find.text('FluidTransfer').first);
    showSheet(ctx, (c) => const Text('A sheet'));
    await settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    Navigator.of(tester.element(find.text('A sheet'))).pop();
    await settle(tester);

    setWindow(tester, shapeSizes[WindowShape.wide]!);
    await settle(tester);
    showSheet(tester.element(find.text('FluidTransfer').first), (c) => const Text('A sheet'));
    await settle(tester);
    expect(find.byType(Dialog), findsOneWidget);
    Navigator.of(tester.element(find.text('A sheet'))).pop();
    await settle(tester);
  });

  testWidgets('resizing wide → narrow → wide keeps the place, the open page, scroll position and typed text', (tester) async {
    await pumpApp(tester, shapeSizes[WindowShape.wide]!);

    // Type an address on Home › Send › Connect another way.
    shell(tester).navKeys[0].currentState!.push(MaterialPageRoute(builder: (_) => const ConnectAddressScreen()));
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('address-field')), '100.64.0.7:47821');
    await tester.pump();

    // Open Settings › History and scroll the settings list.
    shell(tester).select(2);
    shell(tester).settingsDetail.value = 'history';
    await settle(tester);
    ScrollableState list() => tester.state<ScrollableState>(find.descendant(of: find.byKey(const PageStorageKey<String>('scroll:settings-list'), skipOffstage: false), matching: find.byType(Scrollable, skipOffstage: false), skipOffstage: false).first);
    list().position.jumpTo(300);
    await tester.pump();

    void expectKept() {
      expect(shell(tester).index, 2, reason: 'still on Settings');
      expect(shell(tester).settingsDetail.value, 'history', reason: 'History still open');
      expect(find.textContaining('Wed 5 Mar', findRichText: true), findsWidgets, reason: 'the History page is showing');
      expect(list().position.pixels, 300, reason: 'the settings list kept its scroll position');
      final field = tester.widget<TextField>(find.byKey(const ValueKey('address-field'), skipOffstage: false));
      expect(field.controller!.text, '100.64.0.7:47821', reason: 'typed text kept');
    }

    expectKept();
    for (final shape in [WindowShape.narrowTall, WindowShape.medium, WindowShape.veryShort, WindowShape.wide]) {
      setWindow(tester, shapeSizes[shape]!);
      await settle(tester);
      expect(tester.takeException(), isNull);
      expectKept();
    }

    // And the address screen is still open on Home, text and all.
    shell(tester).select(0);
    await settle(tester);
    expect(find.text('Connect another way'), findsOneWidget);
    expect(find.text('100.64.0.7:47821'), findsOneWidget);
  });

  group('nothing overflows', () {
    final sizes = {
      ...shapeSizes.map((k, v) => MapEntry(k.name, v)),
      'small phone': const Size(320, 568),
      'phone landscape short': const Size(568, 320),
      'tiny': const Size(360, 280),
      'ultrawide short': const Size(3440, 330),
      'just tall enough': const Size(600, 480),
    };
    for (final MapEntry(key: name, value: size) in sizes.entries) {
      testWidgets(name, (tester) async {
        await pumpApp(tester, size);
        for (final tab in [0, 1, 2]) {
          shell(tester).select(tab);
          await settle(tester);
          expect(tester.takeException(), isNull, reason: 'tab $tab');
        }
        for (final page in ['devices', 'history', 'look', 'notif', 'perms', 'about']) {
          shell(tester).settingsDetail.value = page;
          await settle(tester);
          expect(tester.takeException(), isNull, reason: 'settings $page');
        }
        shell(tester).settingsDetail.value = null;
        shell(tester).select(0);
        final nav = shell(tester).navKeys[0].currentState!;
        for (final screen in [const SendToScreen(), const ConnectAddressScreen()]) {
          nav.push(MaterialPageRoute(builder: (_) => screen));
          await settle(tester);
          expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
        }
        nav.popUntil((r) => r.isFirst);
        await settle(tester);
      });
    }
  });
}
