import 'dart:async';
import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/files/apps.dart';
import 'package:fluidtransfer/files/clipboard.dart';
import 'package:fluidtransfer/files/item.dart';
import 'package:fluidtransfer/files/status.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:fluidtransfer/ui/files/fm_drag.dart';
import 'package:fluidtransfer/ui/files/fm_sidebar.dart';
import 'package:fluidtransfer/ui/files/fm_theme.dart';
import 'package:fluidtransfer/ui/files/fm_views.dart';
import 'package:fluidtransfer/ui/files/fm_widgets.dart';
import 'package:fluidtransfer/ui/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'support/harness.dart';

/// The file manager's main flows, on real files in a temporary folder.
void main() {
  late FakeHome h;
  late String home, docs;

  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);
  setUp(() {
    resetSettings();
    h = FakeHome.create();
    home = h.home;
    docs = h.at('Documents');
  });
  tearDown(() => h.delete());

  Future<void> open(WidgetTester t, {Size size = const Size(1400, 860), EncryptionService encryption = const NoEncryption(), BackupScope Function()? backup}) => openFiles(t, h, size: size, encryption: encryption, backup: backup);

  Finder row(String name) => find.descendant(of: find.byType(ItemGestures), matching: find.text(name));
  /// Where a mouse picks a file up: on its name, not beside it.
  Offset grab(WidgetTester t, String name) => t.getRect(row(name)).centerLeft + const Offset(12, 0);
  Finder place(String name) => find.descendant(of: find.byType(FmSidebar), matching: find.text(name));
  Finder menu(String name) => find.descendant(of: find.byKey(const ValueKey('fm-menu')), matching: find.text(name));

  Future<void> click(WidgetTester t, Finder f, {bool ctrl = false, bool shift = false, int buttons = kPrimaryButton}) async {
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final g = await t.startGesture(t.getCenter(f), kind: PointerDeviceKind.mouse, buttons: buttons);
    await g.up();
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await t.pump(const Duration(milliseconds: 350)); // past the double-click time
  }

  Future<void> key(WidgetTester t, LogicalKeyboardKey k, {bool ctrl = false, bool shift = false}) async {
    if (ctrl) await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await t.sendKeyEvent(k);
    if (shift) await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.pump();
  }

  testWidgets('opens the folder with the sidebar, command bar and details', (t) async {
    await open(t);
    for (final s in ['Favourites', 'Devices', 'Nearby', 'Drives', 'This computer', 'BACKUP', 'Trash', 'Settings', 'Documents', 'Pictures']) {
      expect(place(s), findsWidgets, reason: s);
    }
    for (final s in ['Activity', 'Backup', 'Your devices', 'Automations']) {
      expect(place(s), findsNothing, reason: '$s lives in Settings or behind the transfers button');
    }
    for (final s in ['New folder or file', 'Share (Ctrl+Shift+S)', 'Sort', 'View', 'More']) {
      expect(find.byTooltip(s), findsOneWidget, reason: 'toolbar: $s');
    }
    for (final s in ['Convert', 'Encrypt']) {
      expect(find.text(s), findsNothing, reason: '$s doesn’t work yet');
    }
    for (final s in ['Name', 'Date modified', 'Size', 'Kind', 'Notes.txt', 'Budget 2025.xlsx', 'Spreadsheet']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(find.text('11 items'), findsWidgets, reason: 'status bar');
    await finish(t);
  });

  testWidgets('click, Ctrl+click and Shift+click select', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, row('Budget 2025.xlsx'));
    expect(ctl.selection.map(p.basename), ['Budget 2025.xlsx']);
    await click(t, row('Trip.jpg'), ctrl: true);
    expect(ctl.selection.length, 2);
    expect(find.textContaining('2 selected'), findsOneWidget);
    await click(t, row('Documents'), shift: true);
    expect(ctl.selection.length, greaterThanOrEqualTo(3), reason: 'a range from the anchor');
    await key(t, LogicalKeyboardKey.keyA, ctrl: true);
    expect(ctl.selection.length, 11);
    await key(t, LogicalKeyboardKey.escape);
    expect(ctl.selection, isEmpty);
    await finish(t);
  });

  testWidgets('double-click opens a folder; back, forward and up', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    await t.tap(row('Documents'));
    await t.tap(row('Documents'));
    await idle(t);
    expect(ctl.pane.loc, Loc.dir(docs));
    expect(find.text('Letter.pdf'), findsWidgets);
    await key(t, LogicalKeyboardKey.backspace);
    await idle(t);
    expect(ctl.pane.loc, Loc.dir(home));
    expect(ctl.selection.map(p.basename), ['Documents'], reason: 'going up selects where you came from');
    await t.tap(find.byTooltip('Back (Alt+Left)'));
    await idle(t);
    expect(ctl.pane.loc, Loc.dir(docs));
    await t.tap(find.byTooltip('Forward (Alt+Right)'));
    await idle(t);
    expect(ctl.pane.loc, Loc.dir(home));
    await finish(t);
  });

  testWidgets('New folder, then name it in place', (t) async {
    await open(t);
    await t.tap(find.byTooltip('New folder or file'));
    await t.pumpAndSettle();
    await t.tap(menu('Folder'));
    await until(t, () => Directory(p.join(home, 'New folder')).existsSync());
    expect(find.byKey(const ValueKey('rename-field')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('rename-field')), 'Ideas');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await until(t, () => Directory(p.join(home, 'Ideas')).existsSync());
    expect(find.text('Ideas'), findsWidgets);
    await finish(t);
  });

  testWidgets('F2 renames; Undo renames back', (t) async {
    await open(t);
    await click(t, row('Notes.txt'));
    await key(t, LogicalKeyboardKey.f2);
    await t.pump();
    await t.enterText(find.byKey(const ValueKey('rename-field')), 'Ideas.txt');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await until(t, () => File(p.join(home, 'Ideas.txt')).existsSync());
    await t.tap(find.text('Undo'));
    await until(t, () => File(p.join(home, 'Notes.txt')).existsSync());
    await finish(t);
  });

  testWidgets('Delete moves to the Trash; it can be put back', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, row('Trip.jpg'));
    await key(t, LogicalKeyboardKey.delete);
    await until(t, () => !File(p.join(home, 'Trip.jpg')).existsSync());
    expect(find.text('Moved “Trip.jpg” to the Trash'), findsOneWidget);
    await t.tap(place('Trash'));
    await idle(t);
    expect(ctl.pane.loc, const Loc.trash());
    expect(find.text('Trip.jpg'), findsWidgets);
    await click(t, row('Trip.jpg'));
    await t.tap(find.byTooltip('Put back where it was'));
    await until(t, () => File(p.join(home, 'Trip.jpg')).existsSync());
    await finish(t);
  });

  testWidgets('copy and paste into a folder that has the same name asks first', (t) async {
    await t.runAsync(() => File(p.join(docs, 'Notes.txt')).writeAsString('older'));
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, row('Notes.txt'));
    await key(t, LogicalKeyboardKey.keyC, ctrl: true);
    ctl.go(Loc.dir(docs));
    await idle(t);
    await key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await idle(t);
    expect(find.text('“Notes.txt” is already in Documents'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.text('Replace'), findsOneWidget);
    await t.tap(find.text('Keep both'));
    await until(t, () => File(p.join(docs, 'Notes (2).txt')).existsSync());
    expect(File(p.join(docs, 'Notes (2).txt')).lengthSync(), 900);
    expect(File(p.join(docs, 'Notes.txt')).readAsStringSync(), 'older');
    await finish(t);
  });

  testWidgets('dragging a file onto a folder moves it', (t) async {
    await open(t);
    final from = grab(t, 'Budget 2025.xlsx');
    final to = t.getCenter(row('Documents'));
    final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(0, 20));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.up();
    await until(t, () => File(p.join(docs, 'Budget 2025.xlsx')).existsSync());
    expect(File(h.at('Budget 2025.xlsx')).existsSync(), isFalse);
    await finish(t);
  });

  testWidgets('dragging beside the names draws a box that selects; Ctrl adds to it', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    Future<void> box(String from, String to) async {
      final g = await t.startGesture(t.getRect(row(from)).centerRight, kind: PointerDeviceKind.mouse);
      await g.moveTo(t.getRect(row(to)).center);
      await t.pump();
      expect(find.byKey(const ValueKey('fm-band')), findsOneWidget);
      await g.up();
      await t.pump(const Duration(milliseconds: 350));
      expect(find.byKey(const ValueKey('fm-band')), findsNothing);
    }

    await box('Holiday photos.zip', 'Notes.txt');
    expect(ctl.selection.map(p.basename), ['Holiday photos.zip', 'Lease agreement.pdf', 'Notes.txt']);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await box('Song.mp3', 'Trip.jpg');
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(ctl.selection.length, 5);
    ctl.setView(ViewMode.icons);
    await idle(t);
    final g = await t.startGesture(t.getBottomRight(find.byType(FilesView)) - const Offset(5, 5), kind: PointerDeviceKind.mouse);
    await g.moveTo(t.getTopLeft(find.byType(FilesView)) + const Offset(2, 2));
    await t.pump();
    await g.up();
    expect(ctl.selection.length, 11);
    expect(File(h.at('Notes.txt')).existsSync(), isTrue, reason: 'nothing was moved');
    await finish(t);
  });

  testWidgets('the list follows the arrow keys, Page Down and typed names', (t) async {
    for (var i = 0; i < 120; i++) {
      File(h.at('file ${i.toString().padLeft(3, '0')}.txt')).writeAsStringSync('$i');
    }
    await open(t);
    final ctl = fm(t).ctl;
    void visible() {
      final list = t.getRect(find.byType(FilesView)), at = t.getRect(row(p.basename(ctl.selection.single)));
      expect(list.contains(at.center), isTrue, reason: '${ctl.selection.single} at $at in $list');
    }

    for (final v in [ViewMode.details, ViewMode.icons, ViewMode.list, ViewMode.columns]) {
      ctl.setView(v);
      await idle(t);
      await key(t, LogicalKeyboardKey.end);
      await t.pump();
      visible();
      await key(t, LogicalKeyboardKey.home);
      await key(t, LogicalKeyboardKey.pageDown);
      await key(t, LogicalKeyboardKey.pageDown);
      await t.pump();
      visible();
      await key(t, LogicalKeyboardKey.pageUp);
      await t.pump();
      visible();
    }
    await key(t, LogicalKeyboardKey.keyT);
    await t.pump();
    expect(ctl.selection.map(p.basename), ['Trip.jpg']);
    visible();
    await finish(t);
  });

  testWidgets('Quick Look shows the file, the arrows go on, Space closes it', (t) async {
    File(h.at('Notes.txt')).writeAsStringSync('Remember the milk');
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, row('Notes.txt'));
    await key(t, LogicalKeyboardKey.space);
    await idle(t);
    expect(find.text('Remember the milk'), findsOneWidget);
    await key(t, LogicalKeyboardKey.arrowDown);
    await idle(t);
    expect(find.text('Remember the milk'), findsNothing);
    expect(ctl.selection.map(p.basename), ['Song.mp3']);
    await key(t, LogicalKeyboardKey.space);
    await idle(t);
    expect(find.byKey(const ValueKey('quick-look')), findsNothing);
    ctl.selectPaths([docs]);
    await key(t, LogicalKeyboardKey.space);
    await idle(t);
    expect(find.text('Letter.pdf'), findsOneWidget, reason: 'what is in a folder');
    await key(t, LogicalKeyboardKey.space);
    await idle(t);
    await finish(t);
  });

  testWidgets('F2 with several files renames them all, after a look at the names', (t) async {
    await open(t);
    fm(t).ctl.selectPaths([h.at('Notes.txt'), h.at('Trip.jpg')]);
    await key(t, LogicalKeyboardKey.f2);
    await idle(t);
    await t.enterText(find.widgetWithText(TextField, '{name}'), 'Summer {n}');
    await t.pump();
    expect(find.text('Summer 02.jpg'), findsOneWidget);
    await t.tap(find.text('Rename').last);
    await until(t, () => File(h.at('Summer 02.jpg')).existsSync() && File(h.at('Summer 01.txt')).existsSync());
    fm(t).ctl.undo();
    await until(t, () => File(h.at('Notes.txt')).existsSync() && File(h.at('Trip.jpg')).existsSync());
    fm(t).ctl.redo();
    await until(t, () => File(h.at('Summer 01.txt')).existsSync());
    await finish(t);
  });

  testWidgets('Shift+Delete asks, and then doesn’t use the Trash', (t) async {
    await open(t);
    await click(t, row('Trip.jpg'));
    await key(t, LogicalKeyboardKey.delete, shift: true);
    await idle(t);
    expect(File(h.at('Trip.jpg')).existsSync(), isTrue);
    await t.tap(find.text('Delete'));
    await until(t, () => !File(h.at('Trip.jpg')).existsSync());
    expect(fm(t).ctl.trashCount, 0);
    await finish(t);
  });

  testWidgets('copy and paste go through the system’s clipboard, both ways', (t) async {
    final board = _FakeClipboard();
    final was = FileClipboard.instance;
    FileClipboard.instance = board;
    addTearDown(() => FileClipboard.instance = was);
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, row('Notes.txt'));
    await key(t, LogicalKeyboardKey.keyX, ctrl: true);
    await idle(t);
    expect(board.now!.paths, [h.at('Notes.txt')]);
    expect(board.now!.cut, isTrue);
    // Another app copies something else: that's what gets pasted.
    final other = File(p.join(h.root.path, 'other.txt'))..writeAsStringSync('hi');
    board.now = (paths: [other.path], cut: false);
    ctl.go(Loc.dir(docs));
    await idle(t);
    await key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await until(t, () => File(p.join(docs, 'other.txt')).existsSync());
    expect(other.existsSync(), isTrue);
    expect(File(h.at('Notes.txt')).existsSync(), isTrue, reason: 'the old cut is forgotten');
    // Cut there, pasted here: moved, and only once.
    board.now = (paths: [other.path], cut: true);
    ctl.go(Loc.dir(h.at('Music')));
    await idle(t);
    await key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await until(t, () => !other.existsSync());
    expect(board.now!.paths, isEmpty);
    // Text was copied since: nothing to paste.
    await key(t, LogicalKeyboardKey.keyV, ctrl: true);
    await idle(t);
    expect(find.text('There are no files to paste.'), findsOneWidget);
    await finish(t);
  });

  testWidgets('two folders with the same name can be merged', (t) async {
    File(h.at('Pictures/Documents/New.pdf'))
      ..createSync(recursive: true)
      ..writeAsStringSync('x');
    await open(t);
    fm(t).ctl.transfer([h.at('Pictures/Documents')], home, move: false);
    await idle(t);
    await t.tap(find.text('Merge'));
    await until(t, () => File(p.join(docs, 'New.pdf')).existsSync());
    expect(File(p.join(docs, 'Letter.pdf')).existsSync(), isTrue);
    await finish(t);
  });

  testWidgets('a middle click opens a folder in a tab behind; the mouse’s Back goes back', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, row('Documents'), buttons: kMiddleMouseButton);
    await idle(t);
    expect(ctl.tabs.length, 2);
    expect(ctl.tab, 0);
    expect(ctl.tabs[1].pane.loc, Loc.dir(docs));
    ctl.go(Loc.dir(docs));
    await idle(t);
    await click(t, find.byType(FilesView).first, buttons: kBackMouseButton);
    await idle(t);
    expect(ctl.pane.loc, Loc.dir(home));
    await click(t, find.byType(FilesView).first, buttons: kForwardMouseButton);
    await idle(t);
    expect(ctl.pane.loc, Loc.dir(docs));
    await finish(t);
  });

  testWidgets('folders pinned to Favourites stay in the sidebar', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    expect(place('Projects'), findsNothing);
    ctl.pin([h.at('Projects'), h.at('Notes.txt')]);
    await idle(t);
    expect(place('Projects'), findsOneWidget);
    expect(engine.settings.fm['pins'], [h.at('Projects')], reason: 'only folders');
    await click(t, place('Projects'), buttons: kSecondaryMouseButton);
    await idle(t);
    await t.tap(menu('Remove from Favourites'));
    await idle(t);
    expect(place('Projects'), findsNothing);
    await finish(t);
  });

  testWidgets('search looks in subfolders and in text, with filters', (t) async {
    File(h.at('Projects/plan.md')).writeAsStringSync('The secret word is BANANA.');
    File(h.at('Projects/banana.jpg')).writeAsBytesSync([1, 2, 3]);
    await open(t);
    final ctl = fm(t).ctl;
    await t.enterText(find.byKey(const ValueKey('search-field')), 'banana');
    await idle(t);
    expect(ctl.pane.visible, isEmpty);
    await t.tap(find.text('Subfolders too'));
    await until(t, () => ctl.pane.found != null && !ctl.pane.searching);
    expect(ctl.pane.visible.map((i) => i.name), ['banana.jpg']);
    expect(find.text('Folder'), findsWidgets, reason: 'a column that says where it is');
    await t.tap(find.text('In the text of files'));
    await until(t, () => ctl.pane.visible.length == 2 && !ctl.pane.searching);
    await t.tap(find.text('Any kind ▾'));
    await idle(t);
    await t.tap(menu('Images'));
    await until(t, () => ctl.pane.visible.length == 1 && !ctl.pane.searching);
    ctl.clearSearch();
    await idle(t);
    expect(ctl.pane.visible.length, 11);
    await finish(t);
  });

  testWidgets('Group by puts headings in Details and Icons', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    ctl.setGroup(GroupKey.kind);
    await idle(t);
    for (final v in [ViewMode.details, ViewMode.icons]) {
      ctl.setView(v);
      await idle(t);
      expect(ctl.pane.groups.map((g) => g.$1), ['Folders', 'Archive', 'Audio', 'Image', 'PDF document', 'Spreadsheet', 'Text']);
      expect(find.textContaining('Folders  5', findRichText: true), findsOneWidget, reason: v.name);
      // The boxes the keys and the mouse go by are where the items are drawn.
      final view = t.getRect(find.byType(FilesView)), i = ctl.pane.visible.indexWhere((x) => x.name == 'Music');
      final at = ctl.pane.rectOf!(i).shift(view.topLeft + Offset(0, v == ViewMode.details ? 37 : 0));
      expect(at.contains(t.getCenter(row('Music'))), isTrue, reason: '${v.name}: $at');
    }
    await finish(t);
  });

  testWidgets('a folder can keep a view of its own; tabs come back', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    ctl.go(Loc.dir(docs));
    await idle(t);
    ctl
      ..toggleOwnLook()
      ..setView(ViewMode.icons);
    ctl.go(Loc.dir(home));
    await idle(t);
    expect(ctl.view, ViewMode.details);
    ctl.go(Loc.dir(docs));
    await idle(t);
    expect(ctl.view, ViewMode.icons);
    ctl.newTab(const Loc.trash());
    await t.pump(const Duration(seconds: 1));
    final again = FmController(ops: fm(t).ops, prefs: Map.of(engine.settings.fm), home: home);
    expect(again.tabs.map((x) => x.pane.loc), [Loc.dir(docs), const Loc.trash()]);
    expect(again.tab, 1);
    expect(again.tabs.first.pane.look.view, ViewMode.icons);
    again.dispose();
    await idle(t); // the settings are being written
    await finish(t);
  });

  testWidgets('folder sizes show in the Size column and sort', (t) async {
    await open(t);
    final ctl = fm(t).ctl..toggleFolderSizes();
    await until(t, () => ctl.pane.visible.where((i) => i.isDir).every((i) => ctl.sizeOf(i) != null));
    expect(ctl.sizeOf(ctl.pane.visible.firstWhere((i) => i.name == 'Documents')), 20 << 10);
    ctl.sortBy(SortKey.size, ascending: false);
    expect(ctl.pane.visible.first.name, 'Documents');
    await idle(t); // the settings are being written
    await finish(t);
  });

  testWidgets('the path bar suggests folders', (t) async {
    await open(t);
    await key(t, LogicalKeyboardKey.keyL, ctrl: true);
    await idle(t);
    await t.enterText(find.byKey(const ValueKey('path-field')), p.join(home, 'do'));
    await idle(t);
    expect(find.descendant(of: find.byKey(const ValueKey('path-options')), matching: find.byType(Text)), findsNWidgets(2));
    await t.tap(find.text(docs));
    await idle(t);
    expect(fm(t).ctl.pane.loc, Loc.dir(docs));
    await finish(t);
  });

  testWidgets('Ctrl+K finds commands, places and files', (t) async {
    await open(t);
    Future<void> find_(String q) async {
      await key(t, LogicalKeyboardKey.keyK, ctrl: true);
      await idle(t);
      await t.enterText(find.descendant(of: find.byKey(const ValueKey('fm-palette')), matching: find.byType(TextField)), q);
      await t.pump(const Duration(milliseconds: 250));
      await idle(t);
    }

    await find_('split');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await idle(t);
    expect(fm(t).ctl.split, isTrue);
    await find_('letter');
    await t.tap(find.text('Letter.pdf'));
    await idle(t);
    expect(fm(t).ctl.pane.loc, Loc.dir(docs));
    expect(fm(t).ctl.selection.map(p.basename), ['Letter.pdf']);
    await finish(t);
  });

  testWidgets('one click opens when Settings say so', (t) async {
    engine.settings.fm['oneClick'] = true;
    await open(t);
    await click(t, row('Documents'), ctrl: true);
    expect(fm(t).ctl.pane.loc, Loc.dir(home));
    final g = await t.startGesture(grab(t, 'Documents'), kind: PointerDeviceKind.mouse);
    await g.up();
    await idle(t);
    expect(fm(t).ctl.pane.loc, Loc.dir(docs));
    await finish(t);
  });

  testWidgets('holding files over a folder opens it', (t) async {
    await open(t);
    final g = await t.startGesture(grab(t, 'Notes.txt'), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(0, 20));
    await t.pump();
    await g.moveTo(t.getCenter(row('Documents')));
    await t.pump(const Duration(milliseconds: 1100));
    await idle(t);
    expect(fm(t).ctl.pane.loc, Loc.dir(docs));
    await g.moveTo(t.getCenter(find.byType(FilesView)));
    await t.pump();
    await g.up();
    await until(t, () => File(p.join(docs, 'Notes.txt')).existsSync());
    await finish(t);
  });

  /// What the Linux runner says while something is dragged over the window.
  Future<String?> system(WidgetTester t, String method, [Offset at = Offset.zero, Map<String, Object> more = const {}]) async {
    const codec = StandardMethodCodec();
    String? said;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      'fluidtransfer/drag',
      codec.encodeMethodCall(MethodCall(method, {'x': at.dx, 'y': at.dy, 'own': false, 'ctrl': false, 'shift': false, ...more})),
      (r) => said = r == null ? null : codec.decodeEnvelope(r) as String?,
    );
    await t.pump();
    return said;
  }

  testWidgets('files from another app are copied where they are dropped', (t) async {
    await open(t);
    final out = File(p.join(Directory(h.at('Budget 2025.xlsx')).parent.parent.path, 'ft-outside.txt'))..writeAsStringSync('hello');
    addTearDown(out.deleteSync);
    final folder = t.getCenter(row('Documents')), file = t.getCenter(row('Notes.txt'));
    expect(await system(t, 'motion', folder), 'copy');
    expect(await system(t, 'motion', const Offset(2, 2)), 'none', reason: 'nothing takes files there');
    // On a folder: into that folder.
    await system(t, 'leave');
    await system(t, 'drop', folder, {'paths': [out.path]});
    await until(t, () => File(p.join(docs, 'ft-outside.txt')).existsSync());
    // Anywhere else in the list: into the open folder.
    await system(t, 'drop', file, {'paths': [out.path]});
    await until(t, () => File(h.at('ft-outside.txt')).existsSync());
    expect(out.existsSync(), isTrue);
    await finish(t);
  }, skip: !Platform.isLinux);

  testWidgets('a drag is handed to the system, and dropping it back inside moves or copies', (t) async {
    final started = <MethodCall>[];
    final done = Completer<bool>();
    const channel = MethodChannel('fluidtransfer/drag');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) {
      if (c.method == 'hello') return Future.value(true);
      started.add(c);
      return done.future;
    });
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      SystemDrag.instance.available = false;
    });
    await open(t);
    await t.pump();
    final g = await t.startGesture(grab(t, 'Budget 2025.xlsx'), kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(0, 20));
    await g.up();
    await t.pump();
    final path = h.at('Budget 2025.xlsx');
    expect((started.single.arguments as Map)['paths'], [path]);
    final to = t.getCenter(row('Documents'));
    expect(await system(t, 'motion', to, {'own': true}), 'move');
    expect(await system(t, 'motion', to, {'own': true, 'ctrl': true}), 'copy');
    expect(await system(t, 'motion', t.getCenter(row('Notes.txt')), {'own': true}), 'none', reason: 'it is already in this folder');
    await system(t, 'leave');
    await system(t, 'drop', to, {'own': true, 'paths': [path]});
    done.complete(true);
    await until(t, () => File(p.join(docs, 'Budget 2025.xlsx')).existsSync());
    expect(File(path).existsSync(), isFalse);
    await finish(t);
  }, skip: !Platform.isLinux);

  test('Details shows every column while names stay readable', () {
    List<bool> shown(double w, {bool status = false, bool compact = false}) {
      final c = DetailCols.forWidth(w, status: status, compact: compact);
      return [c.status > 0, c.date > 0, c.size > 0, c.kind > 0];
    }

    expect(shown(680), [false, true, true, true]);
    expect(shown(505), [false, true, true, false], reason: 'a 1050 wide window with the Details pane open');
    expect(shown(505, status: true), [true, true, true, false]);
    expect(shown(400), [false, false, true, false]);
    expect(shown(300), [false, false, true, false]);
    expect(shown(412, compact: true), [false, false, true, false], reason: 'a phone');
    expect(shown(200), [false, false, false, false]);
  });

  testWidgets('right-click: the app menu, ending in Properties, the system’s Properties and Show more options', (t) async {
    await open(t);
    await click(t, row('Notes.txt'), buttons: kSecondaryMouseButton);
    await idle(t);
    for (final s in ['Open', 'Open with', 'Share…', 'Compress…', 'Copy path']) {
      expect(menu(s), findsOneWidget, reason: s);
    }
    expect(find.byTooltip('Move to Trash'), findsOneWidget, reason: 'the quick-action strip');
    final last = [for (final s in ['Copy path', 'Properties', 'Dolphin Properties', 'Show more options']) t.getCenter(menu(s)).dy];
    expect(last, [...last]..sort(), reason: 'in this order');
    final lowest = t.widgetList<Text>(find.descendant(of: find.byKey(const ValueKey('fm-menu')), matching: find.byType(Text))).map((w) => w.data).toList();
    expect(lowest.lastWhere((s) => s != 'Shift+F10'), 'Show more options');
    await t.tapAt(const Offset(5, 500));
    await idle(t);
    expect(menu('Copy path'), findsNothing);
    await finish(t);
  });

  testWidgets('Show more options opens the system’s menu where the app’s menu was', (t) async {
    await open(t);
    final spot = t.getCenter(row('Budget 2025.xlsx'));
    await click(t, row('Budget 2025.xlsx'), buttons: kSecondaryMouseButton);
    await idle(t);
    Rect box() => t.getRect(find.byKey(const ValueKey('fm-menu')));
    final first = box();
    await t.tap(menu('Show more options'));
    await idle(t, 6);
    expect(menu('Compress…'), findsNothing, reason: 'the app’s menu is gone');
    expect(find.byKey(const ValueKey('fm-menu')), findsOneWidget);
    expect(box().topLeft, first.topLeft);
    expect((box().topLeft - spot).distance, lessThan(12), reason: 'at the pointer');
    await finish(t);
  });

  testWidgets('Settings can make right-click open the system’s menu; Shift gives the other one', (t) async {
    engine.settings.rightClick = 'system';
    await open(t);
    await click(t, row('Notes.txt'), buttons: kSecondaryMouseButton);
    await idle(t, 6);
    expect(menu('Show more options'), findsNothing);
    expect(find.byKey(const ValueKey('fm-menu')), findsOneWidget);
    await t.tapAt(const Offset(5, 500));
    await idle(t);
    await click(t, row('Notes.txt'), buttons: kSecondaryMouseButton, shift: true);
    await idle(t);
    expect(menu('Compress…'), findsOneWidget);
    await finish(t);
  });

  testWidgets('Open with: the system’s app first; a remembered app is used next time', (t) async {
    final apps = SystemApps.instance as FakeApps
      ..opened.clear()
      ..bySystem.clear();
    await open(t);
    fm(t).ctl.selectPaths([h.at('Notes.txt')]);
    fm(t).ctl.openSelected();
    await idle(t);
    expect(apps.opened, isEmpty);
    expect(apps.bySystem, ['Notes.txt'], reason: 'nothing remembered: the system opens it');
    engine.settings.openWith['ext'] = {'txt': FakeApps.viewer.toJson()};
    fm(t).ctl.openSelected();
    await idle(t);
    expect(apps.opened, [('Notes.txt', 'Picture Viewer')]);
    await finish(t);
  });

  testWidgets('an archive opens like a folder and extracts', (t) async {
    await t.runAsync(() async {
      await Process.run('sh', ['-c', 'mkdir -p stuff && echo hello > stuff/inside.txt && echo top > top.txt && tar -czf Bundle.tar.gz stuff top.txt && rm -r stuff top.txt'], workingDirectory: home);
    });
    await open(t);
    final ctl = fm(t).ctl;
    await t.tap(row('Bundle.tar.gz'));
    await t.tap(row('Bundle.tar.gz'));
    await until(t, () => ctl.pane.loc.isArc && row('top.txt').evaluate().isNotEmpty);
    await t.tap(row('stuff'));
    await t.tap(row('stuff'));
    await until(t, () => row('inside.txt').evaluate().isNotEmpty);
    fm(t).extractAll(h.at('Bundle.tar.gz'));
    await until(t, () => File(h.at('Bundle/stuff/inside.txt')).existsSync());
    expect(File(h.at('Bundle/stuff/inside.txt')).readAsStringSync(), 'hello\n');
    await finish(t);
  });

  testWidgets('Properties: rename, read-only and comments take effect with OK', (t) async {
    await open(t);
    fm(t).ctl.selectPaths([h.at('Notes.txt')]);
    fm(t).properties();
    await idle(t, 5);
    await t.enterText(find.widgetWithText(TextField, 'Notes.txt'), 'Ideas.txt');
    await t.tap(find.text('Read-only'));
    await t.pump();
    await t.tap(find.text('OK'));
    await until(t, () => File(h.at('Ideas.txt')).existsSync());
    await until(t, () => File(h.at('Ideas.txt')).statSync().mode & 0x92 == 0, reason: 'nobody can write to it');
    await finish(t);
  });

  testWidgets('Organize sorts files into folders after a preview, and undoes in one step', (t) async {
    await open(t);
    fm(t).organize();
    await idle(t);
    expect(find.text('Preview'), findsOneWidget);
    await t.tap(find.byWidgetPredicate((w) => w is FmBtn && w.primary));
    await until(t, () => !File(h.at('Trip.jpg')).existsSync());
    expect(Directory(home).listSync(recursive: true).whereType<File>().map((f) => p.basename(f.path)), contains('Trip.jpg'));
    fm(t).ctl.undo();
    await until(t, () => File(h.at('Trip.jpg')).existsSync() && File(h.at('Notes.txt')).existsSync());
    await finish(t);
  });

  testWidgets('presets and single colours change the app at once', (t) async {
    await open(t);
    FmColors c() => FmTheme.of(t.element(find.byType(FilesView).first));
    final before = c().bg;
    engine.settings.theme.usePreset('nord');
    unawaited(engine.save()); // awaiting it here would wait for a write that needs a pump
    await idle(t);
    expect(c().bg, isNot(before));
    engine.settings.theme.colors['acc'] = 0xFFFF00AA;
    unawaited(engine.save()); // awaiting it here would wait for a write that needs a pump
    await idle(t);
    expect(c().acc, const Color(0xFFFF00AA));
    await finish(t);
  });

  testWidgets('the command bar and sidebar show what’s chosen in Settings', (t) async {
    engine.settings.theme
      ..toolbar = {'new', 'cut', 'split'}
      ..hidden = {'network', 'devices'};
    await open(t);
    expect(find.byTooltip('Share'), findsNothing);
    expect(find.byTooltip('Split view (F3)'), findsOneWidget);
    expect(place('Network'), findsNothing);
    expect(place('Pixel Demo'), findsNothing);
    await finish(t);
  });

  testWidgets('every view shows the files', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    for (final v in ViewMode.values) {
      ctl.setView(v);
      await idle(t);
      expect(t.takeException(), isNull, reason: v.name);
      // Photos shows nothing but pictures, without their names.
      expect(find.text('Notes.txt'), v == ViewMode.photos ? findsNothing : findsWidgets, reason: v.name);
    }
    expect(ctl.pane.visible.map((i) => i.name), ['Trip.jpg']);
    expect(ctl.pane.groups, hasLength(1), reason: 'a heading for its month');
    ctl.go(Loc.dir(docs));
    await idle(t);
    expect(ctl.view, isNot(ViewMode.photos), reason: 'only the folder it was picked in');
    ctl.go(Loc.dir(home));
    await idle(t);
    expect(ctl.view, ViewMode.photos);
    ctl.setView(ViewMode.details);
    expect(ctl.ownLook, isFalse);
    await finish(t);
  });

  testWidgets('the shelf collects files from folders and puts them in one place', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    ctl.selectPaths([h.at('Notes.txt'), h.at('Trip.jpg')]);
    fm(t).run('toShelf');
    await idle(t);
    expect(find.text('Move here'), findsOneWidget);
    expect(ctl.shelf, hasLength(2));
    ctl.offShelf(h.at('Trip.jpg'));
    ctl.go(Loc.dir(docs));
    await idle(t);
    await t.tap(find.text('Copy here'));
    await idle(t, 6);
    expect(File(p.join(docs, 'Notes.txt')).existsSync(), isTrue);
    expect(File(h.at('Notes.txt')).existsSync(), isTrue);
    expect(ctl.shelf, isEmpty);
    ctl.toggleShelf();
    await finish(t);
  });

  testWidgets('a workspace opens its tabs again; tabs can be at the side', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    ctl.newTab(Loc.dir(docs));
    await idle(t);
    expect(ctl.saveSpace('Taxes'), isTrue);
    ctl.toggleSideTabs();
    await idle(t);
    expect(t.getTopLeft(find.byKey(const ValueKey('tab-1'))).dy, greaterThan(t.getTopLeft(find.byKey(const ValueKey('tab-0'))).dy));
    ctl.toggleSideTabs();
    ctl.closeTab(1);
    await idle(t);
    await t.runAsync(() => ctl.openSpace('Taxes'));
    await idle(t);
    expect([for (final x in ctl.tabs) x.pane.loc], [Loc.dir(home), Loc.dir(docs)]);
    ctl.removeSpace('Taxes');
    expect(ctl.spaces, isEmpty);
    await finish(t);
  });

  testWidgets('tabs and split view', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    await key(t, LogicalKeyboardKey.keyT, ctrl: true);
    await idle(t);
    expect(ctl.tabs.length, 2);
    ctl.go(Loc.dir(docs));
    await idle(t);
    expect(find.byKey(const ValueKey('tab-1')), findsOneWidget);
    await key(t, LogicalKeyboardKey.keyW, ctrl: true);
    await idle(t);
    expect(ctl.tabs.length, 1);
    fm(t).run('split');
    await idle(t);
    expect(ctl.split, isTrue);
    expect(ctl.current.panes.length, 2);
    fm(t).run('split');
    await idle(t);
    expect(ctl.split, isFalse);
    await finish(t);
  });

  testWidgets('search filters the folder', (t) async {
    await open(t);
    await t.enterText(find.byKey(const ValueKey('search-field')), 'trip');
    await idle(t);
    expect(find.text('Trip.jpg'), findsWidgets);
    expect(find.text('Notes.txt'), findsNothing);
    expect(find.text('1 found'), findsOneWidget);
    await finish(t);
  });

  testWidgets('pages open inside the window', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    for (final (name, shows) in [('Nearby', 'Send to'), ('This computer', 'See what takes space'), ('Network', 'Connect to server'), ('Settings', 'Your devices')]) {
      await t.ensureVisible(place(name).last);
      await t.pump();
      await t.tap(place(name).last);
      await idle(t);
      expect(ctl.pane.loc.isApp, isTrue, reason: name);
      expect(find.text(shows), findsWidgets, reason: name);
    }
    await finish(t);
  });

  testWidgets('features switched off disappear', (t) async {
    engine.settings.featuresOff = {'send', 'auto'};
    await open(t);
    expect(find.text('Nearby'), findsNothing);
    expect(find.text('Share'), findsNothing);
    await goTo(t, const Loc.app('settings'));
    expect(find.text('Automations'), findsOneWidget, reason: 'only its switch, no section');
    await finish(t);
  });

  testWidgets('light and dark follow the app’s theme; selection is solid blue, grey in the other pane', (t) async {
    engine.settings.theme.usePreset('ff-light');
    await open(t);
    FmColors colors() => FmTheme.of(t.element(find.byType(FilesView).first));
    expect(colors().light, isTrue);
    expect(colors().acc, const Color(0xFF007AFF));
    await t.pumpWidget(const SizedBox());
    engine.settings.theme.usePreset('ff-dark');
    await open(t);
    expect(colors().light, isFalse);
    expect(colors().rowSel, const Color(0xFF0A62D6));
    expect(colors().rowSelInactive, const Color(0xFF3A3A3C));
    await finish(t);
  });

  testWidgets('the Status column (off until chosen), badges and Details pane show backup and encryption', (t) async {
    final last = DateTime.now().subtract(const Duration(days: 2));
    await t.runAsync(() => File(h.at('Trip.jpg')).setLastModified(DateTime.now()));
    await open(
      t,
      encryption: _FakeLocks({h.at('Budget 2025.xlsx')}),
      backup: () => BackupScope(roots: [home], last: last),
    );
    expect(find.text('Status'), findsNothing);
    fm(t).ctl.toggleStatus();
    await idle(t);
    expect(find.text('Status'), findsOneWidget);
    expect(_iconLabelled('Locked'), findsWidgets, reason: 'the encrypted spreadsheet');
    expect(_iconLabelled('Backed up'), findsWidgets, reason: 'Notes.txt is older than the last backup');
    expect(_iconLabelled('Not backed up'), findsWidgets, reason: 'files made after the last backup');
    expect(find.text('Backed up'), findsWidgets, reason: 'the open folder, in the status bar');
    await click(t, row('Notes.txt'));
    expect(find.text('Backup'), findsWidgets, reason: 'a Status row in the Details pane');
    fm(t).ctl.setView(ViewMode.icons);
    await idle(t);
    expect(_iconLabelled('Locked'), findsWidgets, reason: 'a badge on the icon');
    await finish(t);
  });

  testWidgets('Settings › Features turns features off', (t) async {
    await open(t);
    expect(place('Nearby'), findsOneWidget);
    await goTo(t, const Loc.app('settings'));
    fm(t).settingsSection.value = 'features';
    await idle(t);
    final line = find.ancestor(of: find.text('Send and receive'), matching: find.byType(SettingRow)).first;
    await t.tap(find.descendant(of: line, matching: find.byType(Switch)));
    await idle(t, 6);
    expect(engine.settings.feature('send'), isFalse);
    expect(place('Nearby'), findsNothing, reason: 'gone from the sidebar');
    await finish(t);
  });
}

class _FakeClipboard extends FileClipboard {
  ClipFiles? now;
  @override
  Future<bool> write(List<String> paths, {required bool cut}) async {
    now = (paths: paths, cut: cut);
    return true;
  }

  @override
  Future<ClipFiles?> read() async => now;
  @override
  Future<void> clear() async => now = (paths: const [], cut: false);
}

class _FakeLocks implements EncryptionService {
  final Set<String> locked;
  _FakeLocks(this.locked);
  @override
  bool get available => true;
  @override
  Lock? stateOf(String path) => locked.contains(path) ? Lock.locked : null;
}

Finder _iconLabelled(String label) => find.byWidgetPredicate((w) => w is Icon && w.semanticLabel == label);
