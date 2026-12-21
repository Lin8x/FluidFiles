import 'dart:io';

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/files/status.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:fluidtransfer/ui/files/controller.dart';
import 'package:fluidtransfer/ui/files/fm_shell.dart';
import 'package:fluidtransfer/ui/files/fm_theme.dart';
import 'package:fluidtransfer/ui/files/fm_views.dart';
import 'package:fluidtransfer/ui/layout.dart';
import 'package:fluidtransfer/ui/theme.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import 'support/harness.dart';

/// The file manager's main flows, on real files in a temporary folder.
void main() {
  late Directory tmp;
  late String home, docs, pics;

  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ft-fm');
    home = p.join(tmp.path, 'home');
    docs = p.join(home, 'Documents');
    pics = p.join(home, 'Pictures');
    for (final d in [docs, pics, p.join(home, 'Downloads')]) {
      await Directory(d).create(recursive: true);
    }
    await File(p.join(home, 'Budget 2026.xlsx')).writeAsString('b');
    await File(p.join(home, 'Notes.txt')).writeAsString('notes');
    await File(p.join(home, 'Trip.jpg')).writeAsString('jpg');
    await File(p.join(docs, 'Letter.pdf')).writeAsString('pdf');
    engine.settings.fm = {};
    engine.settings.featuresOff = {};
  });

  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  FileManagerState fm(WidgetTester t) => t.state<FileManagerState>(find.byType(FileManager));

  /// Lets real file work (on other threads and isolates) finish, then draws.
  Future<void> idle(WidgetTester t, [int rounds = 3]) async {
    for (var i = 0; i < rounds * 4; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
      await t.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> open(WidgetTester t, {Size size = const Size(1400, 860), EncryptionService encryption = const NoEncryption(), BackupScope Function()? backup}) async {
    setWindow(t, size);
    final pal = Pal.from(engine.settings.theme, Brightness.dark);
    await t.pumpWidget(
      PalScope(
        pal: pal,
        child: MaterialApp(
          theme: pal.theme(),
          builder: (c, w) => PalScope(
            pal: pal,
            child: AdaptiveLayout(child: w!),
          ),
          home: FileManager(
            start: home,
            home: home,
            trash: Trash(p.join(tmp.path, 'Trash')),
            dirs: {'documents': docs, 'pictures': pics, 'downloads': p.join(home, 'Downloads')},
            systemLook: false,
            encryption: encryption,
            backupScope: backup,
          ),
        ),
      ),
    );
    await idle(t, 5);
  }

  /// Keeps letting real file work run until [cond] holds.
  Future<void> until(WidgetTester t, bool Function() cond, {String? reason}) async {
    for (var i = 0; i < 150 && !cond(); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(cond(), isTrue, reason: reason);
    await idle(t);
  }

  /// Ends with no timers left (toasts, reloads).
  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 8));
  }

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
    for (final s in ['FluidTransfer', 'Favourites', 'Nearby', 'Activity', 'Backup', 'Your devices', 'Automations', 'Trash', 'Settings', 'Documents', 'Pictures']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    for (final s in ['New', 'Cut', 'Copy', 'Paste', 'Rename', 'Delete', 'Share', 'Convert', 'Encrypt', 'Sort', 'View', 'Split', 'Details pane']) {
      expect(find.text(s), findsWidgets, reason: 'command bar: $s');
    }
    for (final s in ['Name', 'Date modified', 'Size', 'Kind', 'Notes.txt', 'Budget 2026.xlsx', 'Spreadsheet']) {
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(find.text('6 items'), findsWidgets, reason: 'status bar');
    await finish(t);
  });

  testWidgets('click, Ctrl+click and Shift+click select', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, find.text('Budget 2026.xlsx'));
    expect(ctl.selection.map(p.basename), ['Budget 2026.xlsx']);
    await click(t, find.text('Trip.jpg'), ctrl: true);
    expect(ctl.selection.length, 2);
    expect(find.textContaining('2 selected'), findsOneWidget);
    await click(t, find.text('Documents').last, shift: true);
    expect(ctl.selection.length, greaterThanOrEqualTo(3), reason: 'a range from the anchor');
    await key(t, LogicalKeyboardKey.keyA, ctrl: true);
    expect(ctl.selection.length, 6);
    await key(t, LogicalKeyboardKey.escape);
    expect(ctl.selection, isEmpty);
    await finish(t);
  });

  testWidgets('double-click opens a folder; back, forward and up', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    final row = find.descendant(of: find.byType(ListView).at(1), matching: find.text('Documents'));
    await t.tap(row);
    await t.tap(row);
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
    await t.tap(find.text('New'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const ValueKey('fm-menu')), matching: find.text('Folder')));
    await until(t, () => Directory(p.join(home, 'New folder')).existsSync());
    expect(find.byKey(const ValueKey('rename-field')), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('rename-field')), 'Projects');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await until(t, () => Directory(p.join(home, 'Projects')).existsSync());
    expect(find.text('Projects'), findsWidgets);
    await finish(t);
  });

  testWidgets('F2 renames; Undo renames back', (t) async {
    await open(t);
    await click(t, find.text('Notes.txt'));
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
    await click(t, find.text('Trip.jpg'));
    await key(t, LogicalKeyboardKey.delete);
    await until(t, () => !File(p.join(home, 'Trip.jpg')).existsSync());
    expect(find.text('Moved “Trip.jpg” to the Trash'), findsOneWidget);
    await t.tap(find.text('Trash').last);
    await idle(t);
    expect(ctl.pane.loc, const Loc.trash());
    expect(find.text('Trip.jpg'), findsWidgets);
    await click(t, find.text('Trip.jpg').last);
    await t.tap(find.text('Put back'));
    await until(t, () => File(p.join(home, 'Trip.jpg')).existsSync());
    await finish(t);
  });

  testWidgets('copy and paste into a folder that has the same name asks first', (t) async {
    await t.runAsync(() => File(p.join(docs, 'Notes.txt')).writeAsString('older'));
    await open(t);
    final ctl = fm(t).ctl;
    await click(t, find.text('Notes.txt'));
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
    expect(File(p.join(docs, 'Notes (2).txt')).readAsStringSync(), 'notes');
    expect(File(p.join(docs, 'Notes.txt')).readAsStringSync(), 'older');
    await finish(t);
  });

  testWidgets('dragging a file onto a folder moves it', (t) async {
    await open(t);
    final from = t.getCenter(find.text('Budget 2026.xlsx'));
    final to = t.getCenter(find.descendant(of: find.byType(ListView).at(1), matching: find.text('Documents')));
    final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await g.moveBy(const Offset(0, 20));
    await t.pump();
    await g.moveTo(to);
    await t.pump();
    await g.up();
    await until(t, () => File(p.join(docs, 'Budget 2026.xlsx')).existsSync());
    expect(File(p.join(home, 'Budget 2026.xlsx')).existsSync(), isFalse);
    await finish(t);
  });

  testWidgets('right-click opens the context menu', (t) async {
    await open(t);
    await click(t, find.text('Notes.txt'), buttons: kSecondaryMouseButton);
    await t.pumpAndSettle();
    for (final s in ['Open', 'Share…', 'Copy path', 'Open terminal here', 'Convert to']) {
      if (s == 'Open terminal here' || s == 'Convert to') continue; // folders and convertible kinds only
      expect(find.text(s), findsWidgets, reason: s);
    }
    expect(find.byTooltip('Move to Trash'), findsOneWidget, reason: 'the quick-action strip');
    await t.tapAt(const Offset(5, 500));
    await t.pumpAndSettle();
    expect(find.text('Copy path'), findsNothing);
    await finish(t);
  });

  testWidgets('every view shows the files', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    for (final v in ViewMode.values) {
      ctl.setView(v);
      await idle(t);
      expect(t.takeException(), isNull, reason: v.name);
      expect(find.text('Notes.txt'), findsWidgets, reason: v.name);
    }
    ctl.setView(ViewMode.details);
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
    await t.tap(find.text('Split'));
    await idle(t);
    expect(ctl.split, isTrue);
    expect(ctl.current.panes.length, 2);
    await t.tap(find.text('Split'));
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

  testWidgets('FluidTransfer places open inside the window', (t) async {
    await open(t);
    final ctl = fm(t).ctl;
    for (final (place, shows) in [('Activity', 'History'), ('Backup', 'Backup'), ('Your devices', 'Pixel Demo'), ('Automations', 'Every night at 2 AM'), ('Settings', 'Settings')]) {
      await t.tap(find.text(place).first);
      await idle(t);
      expect(ctl.pane.loc.isApp, isTrue, reason: place);
      expect(find.text(shows), findsWidgets, reason: place);
    }
    await finish(t);
  });

  testWidgets('features switched off disappear', (t) async {
    engine.settings.featuresOff = {'send', 'convert', 'encrypt', 'auto'};
    await open(t);
    expect(find.text('Nearby'), findsNothing);
    expect(find.text('Share'), findsNothing);
    expect(find.text('Convert'), findsNothing);
    expect(find.text('Encrypt'), findsNothing);
    expect(find.text('Automations'), findsNothing);
    engine.settings.featuresOff = {};
    await finish(t);
  });

  testWidgets('fits every window size: labels fold, panes hide, nothing overflows', (t) async {
    for (final (size, rail, sidebar, detailsPane) in const [
      (Size(1400, 860), false, true, true),
      (Size(1100, 760), false, true, true),
      (Size(960, 720), false, true, false),
      (Size(760, 700), true, true, false),
      (Size(600, 700), true, true, false),
      (Size(440, 760), false, false, false),
      (Size(1280, 560), false, true, true),
      (Size(900, 400), false, true, false),
    ]) {
      await open(t, size: size);
      expect(t.takeException(), isNull, reason: '\$size');
      expect(find.text('Favourites'), sidebar && !rail ? findsOneWidget : findsNothing, reason: 'sidebar labels at \$size');
      expect(find.byTooltip('Places'), sidebar ? findsNothing : findsOneWidget, reason: 'places button at \$size');
      expect(find.byTooltip('Details pane (Ctrl+I)'), detailsPane ? findsOneWidget : findsNothing, reason: 'details pane at \$size');
      expect(find.text('Cut'), size.width > 1150 ? findsOneWidget : findsNothing, reason: 'labels fold at \$size');
      await t.pumpWidget(const SizedBox());
    }
    await finish(t);
  });

  testWidgets('light and dark follow the app’s theme; selection is solid blue, grey in the other pane', (t) async {
    engine.settings.theme.wall = 'light';
    await open(t);
    FmColors colors() => FmTheme.of(t.element(find.byType(FilesView).first));
    expect(colors().light, isTrue);
    expect(colors().acc, const Color(0xFF007AFF));
    await t.pumpWidget(const SizedBox());
    engine.settings.theme.wall = 'black';
    await open(t);
    expect(colors().light, isFalse);
    expect(colors().rowSel, const Color(0xFF0A64D8));
    expect(colors().rowSelInactive, const Color(0xFF3A3A3C));
    await finish(t);
  });

  testWidgets('the Status column, badges and Details pane show backup and encryption', (t) async {
    final last = DateTime.now().subtract(const Duration(days: 2));
    await t.runAsync(() => File(p.join(home, 'Notes.txt')).setLastModified(DateTime(2025)));
    await open(
      t,
      encryption: _FakeLocks({p.join(home, 'Budget 2026.xlsx')}),
      backup: () => BackupScope(roots: [home], last: last),
    );
    expect(find.text('Status'), findsOneWidget);
    expect(_iconLabelled('Locked'), findsWidgets, reason: 'the encrypted spreadsheet');
    expect(_iconLabelled('Backed up'), findsWidgets, reason: 'Notes.txt is older than the last backup');
    expect(_iconLabelled('Not backed up'), findsWidgets, reason: 'files made after the last backup');
    expect(find.text('Backed up'), findsWidgets, reason: 'the open folder, in the status bar');
    await click(t, find.text('Notes.txt'));
    expect(find.text('Backup'), findsWidgets, reason: 'a Status row in the Details pane');
    fm(t).ctl.setView(ViewMode.icons);
    await idle(t);
    expect(_iconLabelled('Locked'), findsWidgets, reason: 'a badge on the icon');
    await finish(t);
  });

  testWidgets('Settings › Features turns features off', (t) async {
    await open(t);
    expect(find.text('Nearby'), findsOneWidget);
    await t.tap(find.text('Settings').last);
    await idle(t);
    await t.tap(find.text('Features').last);
    await idle(t);
    expect(find.text('Open as a file manager'), findsOneWidget);
    final row = find.ancestor(of: find.text('Send to nearby devices'), matching: find.byType(Row)).first;
    await t.tap(find.descendant(of: row, matching: find.byType(Switch)));
    await idle(t, 6);
    expect(engine.settings.feature('send'), isFalse);
    expect(find.text('Nearby'), findsNothing, reason: 'gone from the sidebar');
    engine.settings.featuresOff = {};
    await finish(t);
  });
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
