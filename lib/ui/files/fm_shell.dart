import 'dart:async';
import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/platform.dart';
import '../../core/store.dart';
import '../../files/icon_theme.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/ops.dart';
import '../../core/categories.dart';
import '../../files/places.dart';
import '../../files/status.dart';
import '../../files/trash.dart';
import '../send.dart';
import 'controller.dart';
import 'fm_apps.dart';
import 'fm_bars.dart';
import 'fm_details.dart';
import 'fm_icons.dart';
import 'fm_sidebar.dart';
import 'fm_status.dart';
import 'fm_theme.dart';
import 'fm_views.dart';
import 'fm_widgets.dart';

/// The file manager: the app's home on computers. Built from the approved mockup
/// (`mockups/files/`, draft 12). Every FluidTransfer place (Nearby, Activity, Backup, devices,
/// Settings) opens inside it.
class FileManager extends StatefulWidget {
  /// Where the first tab opens (Home by default). Tests pass a temporary folder.
  final String? start;

  /// The trash to use (the system's by default). Tests pass their own.
  final Trash? trash;

  /// Folders for the sidebar's Favourites (the user's own by default).
  final Map<String, String>? dirs;
  final String? home;

  /// System icons and real thumbnails (screen tests turn them off so they look the same everywhere).
  final bool systemLook;

  /// Encryption for the Status column and badges. Not built yet: nothing is encrypted.
  final EncryptionService encryption;

  /// Which folders backups cover (from the backup settings by default). Tests pass their own.
  final BackupScope Function()? backupScope;

  const FileManager({super.key, this.start, this.trash, this.dirs, this.home, this.systemLook = true, this.encryption = const NoEncryption(), this.backupScope});
  @override
  State<FileManager> createState() => FileManagerState();
}

class FileManagerState extends State<FileManager> implements FmHost, SidebarHost {
  @override
  late final FmController ctl;
  late final FileOps ops;
  final _focus = FocusNode(debugLabel: 'files');
  final _searchFocus = FocusNode(debugLabel: 'search');
  final _newKey = GlobalKey(), _sortKey = GlobalKey(), _viewKey = GlobalKey(), _convertKey = GlobalKey();
  final _navKeys = <String, GlobalKey<NavigatorState>>{};
  List<String> sendList = [];
  final Map<String, int> _free = {};

  GlobalKey<NavigatorState> _nav(String id) => _navKeys.putIfAbsent(id, () => GlobalKey<NavigatorState>(debugLabel: 'fm-$id'));

  @override
  void initState() {
    super.initState();
    final trash = widget.trash ?? Trash.forThisDevice(appData: p.dirname(engine.store.dir.path));
    late FmController c;
    ops = FileOps(trash, onChanged: (dirs) => c.reloadAll(dirs: dirs));
    c = ctl = FmController(
      ops: ops,
      prefs: engine.settings.fm,
      onPrefs: () => unawaited(engine.store.saveSettings()),
      dirs: widget.dirs,
      home: widget.home,
      start: widget.start == null ? null : Loc.dir(widget.start!),
    );
    ctl.asker = _askConflict;
    ctl.init();
    FmLook.system = widget.systemLook;
    final special = <String, String>{ctl.home: 'user-home'};
    for (final v in ctl.dirs.values) {
      final name = SystemIcons.specialFolder(v, ctl.dirs, ctl.home);
      if (name != null) special[v] = name;
    }
    SystemIcons.special = special;
    if (widget.systemLook && SystemIcons.instance == null) {
      SystemIcons.load().then((_) => _onCtl());
    }
    ctl.addListener(_onCtl);
    engine.addListener(_onCtl);
  }

  void _onCtl() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    ctl.removeListener(_onCtl);
    engine.removeListener(_onCtl);
    ctl.dispose();
    _focus.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ host

  /// What backups cover right now, from Settings › Backup.
  BackupScope _backupScope() {
    final f = widget.backupScope;
    if (f != null) return f();
    final s = engine.settings;
    final ids = engine.backupCatIds.toSet();
    return BackupScope(
      roots: [
        for (final cat in categoriesForThisDevice())
          if (ids.contains(cat.id)) ...cat.roots,
      ],
      last: s.lastBackup,
      running: engine.backingUp,
      hasPlaces: s.backupPlaces.isNotEmpty,
    );
  }

  bool get _showBackup => engine.settings.feature('backup');
  bool get _showLock => engine.settings.feature('encrypt') && widget.encryption.available;

  @override
  bool get statusColumn => _showBackup || _showLock;

  @override
  Widget statusCell(FsItem it, {required bool onSel, bool words = true}) => StatusCell(item: it, onSelection: onSel, words: words);

  List<(String, Widget)> _statusRows(BuildContext ctx, FsItem it) => statusRows(ctx, it, lastBackup: engine.settings.lastBackup);

  @override
  int? folderCount(FsItem it) => ctl.counts[it.path];

  @override
  int get activityCount => ops.jobs.length + (engine.current?.active == true ? 1 : 0);

  @override
  bool get backupWarning => engine.settings.lastBackupError != null && engine.settings.backupPlaces.isNotEmpty;

  /// Same drive: drags move. Another drive: drags copy (like Explorer and Finder). Ctrl copies,
  /// Shift moves.
  bool _dragMoves(List<String> paths, String dir) {
    if (ctrlDown) return false;
    if (shiftDown) return true;
    String driveOf(String x) {
      var best = '';
      for (final d in ctl.drives) {
        if ((p.isWithin(d.path, x) || p.equals(d.path, x)) && d.path.length > best.length) best = d.path;
      }
      return best;
    }

    final to = driveOf(dir);
    return paths.every((x) => driveOf(x) == to);
  }

  @override
  Future<void> dropPaths(List<String> paths, String dir) async {
    if (paths.isEmpty) return;
    await ctl.transfer(paths, dir, move: _dragMoves(paths, dir));
  }

  @override
  Future<void> dropOnTrash(List<String> paths) async {
    if (ctl.pane.loc.kind == 'trash') return;
    final recs = await ops.moveToTrash(paths).catchError((_) => <TrashRecord>[]);
    if (recs.isNotEmpty) ctl.say(recs.length == 1 ? 'Moved “${recs.first.name}” to the Trash' : 'Moved ${recs.length} items to the Trash', undo: true);
  }

  @override
  Future<void> dropOnDevice(List<String> paths, Peer peer) async {
    if (!engine.settings.feature('send')) return;
    if (!engine.isOnline(peer.id)) {
      ctl.say('${peer.name} is offline. Open FluidTransfer on it, then try again.', error: true);
      return;
    }
    await startSendPaths(context, peer, paths);
  }

  @override
  void dropOnNearby(List<String> paths) => openNearby(paths);

  void openNearby(List<String> paths) {
    setState(() => sendList = {...sendList, ...paths}.toList());
    ctl.go(const Loc.app('nearby'));
  }

  Future<ConflictAnswer?> _askConflict(Conflict c, int remaining) {
    if (!mounted) return Future.value(null);
    return showFmDialog<ConflictAnswer>(
      context,
      (_) => ConflictDialog(
        conflict: c,
        remaining: remaining,
        icon: (it, s) => BigIcon(it, size: s),
      ),
    );
  }

  // ------------------------------------------------------------ commands

  List<FsItem> get _sel => ctl.pane.selected;
  bool get _inTrash => ctl.pane.loc.kind == 'trash';

  void share() {
    if (!engine.settings.feature('send')) return;
    final s = ctl.selection;
    if (s.isEmpty) return;
    openNearby(s);
  }

  Future<void> convert([String? to]) async {
    final s = _sel.where((i) => !i.isDir).toList();
    if (s.isEmpty) return;
    final kinds = s.map((i) => i.kind).toSet();
    final formats = kinds.length == 1 ? convertFormats[kinds.first] : null;
    await showNotYet(
      context,
      icon: Icons.autorenew_rounded,
      title: to == null ? 'Convert ${s.length == 1 ? '“${s.first.name}”' : '${s.length} files'}' : 'Convert to $to',
      text: formats == null
          ? 'These files can’t be converted.'
          : 'Converting isn’t built yet. It will turn ${s.length == 1 ? 'this file' : 'these files'} into ${formats.take(4).join(', ')} and more, next to the originals.',
    );
  }

  Future<void> encrypt() => showNotYet(
    context,
    icon: Icons.lock_rounded,
    title: 'Encrypt',
    text: 'Encryption isn’t built yet. Nothing has been changed. When it is, encrypted files and folders show a lock in the Status column and on their icons.',
  );

  void convertMenu() {
    final s = _sel.where((i) => !i.isDir).toList();
    final kinds = s.map((i) => i.kind).toSet();
    final formats = kinds.length == 1 ? convertFormats[kinds.first] : null;
    if (formats == null) {
      convert();
      return;
    }
    showMenuUnder(context, _convertKey, [for (final f in formats) MenuSpec(f, onTap: () => convert(f))]);
  }

  Future<void> deleteForever() async {
    final n = ctl.selection.length;
    if (n == 0) return;
    final yes = await _confirm(n == 1 ? 'Delete “${p.basename(ctl.selection.first)}” for good?' : 'Delete $n items for good?', 'This can’t be undone.', 'Delete');
    if (yes) await ctl.deleteForeverSel();
  }

  Future<void> emptyTrash() async {
    final yes = await _confirm('Empty the Trash?', 'Everything in the Trash is deleted for good. This can’t be undone.', 'Empty Trash');
    if (yes) await ctl.emptyTrash();
  }

  Future<bool> _confirm(String title, String text, String action) async {
    final r = await showFmDialog<bool>(context, (c) {
      final fm = c.fm;
      return SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fm.ink),
            ),
            const SizedBox(height: 6),
            Text(text, style: TextStyle(fontSize: 12.5, color: fm.mut)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                FmBtn('Cancel', onTap: () => Navigator.of(c).pop(false)),
                const SizedBox(width: 8),
                FmBtn(action, primary: true, danger: true, onTap: () => Navigator.of(c).pop(true)),
              ],
            ),
          ],
        ),
      );
    });
    return r == true;
  }

  void copyPath() {
    final s = ctl.selection;
    final text = s.isEmpty ? (ctl.here ?? '') : s.join('\n');
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ctl.say(s.length > 1 ? 'Copied ${s.length} paths' : 'Copied the path');
  }

  Future<void> terminal() async {
    final dir = (_sel.length == 1 && _sel.first.isDir) ? _sel.first.path : ctl.here;
    if (dir == null) return;
    if (!await openTerminal(dir)) ctl.say('No terminal app was found.', error: true);
  }

  List<MenuSpec> _sortItems() => [
    for (final (k, l) in const [(SortKey.name, 'Name'), (SortKey.date, 'Date modified'), (SortKey.size, 'Size'), (SortKey.kind, 'Kind')])
      MenuSpec(
        l,
        checked: ctl.sortKey == k,
        onTap: () => ctl.sortBy(k, ascending: ctl.sortKey == k ? ctl.sortAsc : null),
      ),
    const MenuSpec.divider(),
    MenuSpec('Ascending', checked: ctl.sortAsc, onTap: () => ctl.sortBy(ctl.sortKey, ascending: true)),
    MenuSpec('Descending', checked: !ctl.sortAsc, onTap: () => ctl.sortBy(ctl.sortKey, ascending: false)),
  ];

  List<MenuSpec> _viewItems() => [
    for (final (v, l, i, k) in const [
      (ViewMode.details, 'Details', Icons.view_list_rounded, 'Ctrl+1'),
      (ViewMode.list, 'List', Icons.view_column_outlined, 'Ctrl+2'),
      (ViewMode.icons, 'Icons', Icons.grid_view_rounded, 'Ctrl+3'),
      (ViewMode.columns, 'Columns', Icons.view_week_rounded, 'Ctrl+4'),
      (ViewMode.gallery, 'Gallery', Icons.view_carousel_rounded, 'Ctrl+5'),
    ])
      MenuSpec(l, icon: i, shortcut: k, checked: ctl.view == v, onTap: () => ctl.setView(v)),
    const MenuSpec.divider(),
    MenuSpec('Show hidden files', shortcut: 'Ctrl+H', checked: ctl.showHidden, onTap: ctl.toggleHidden),
    MenuSpec('Details pane', shortcut: 'Ctrl+I', checked: ctl.detailsPane, onTap: ctl.toggleDetails),
  ];

  List<MenuSpec> _newItems() => [
    MenuSpec('Folder', icon: Icons.create_new_folder_rounded, shortcut: 'Ctrl+Shift+N', onTap: ctl.newFolder),
    MenuSpec('Text document', icon: Icons.note_add_rounded, onTap: ctl.newFile),
  ];

  @override
  void itemMenu(FsItem it, Offset at, PaneState pane) {
    final s = engine.settings;
    final sel = pane.selected;
    final one = sel.length == 1;
    if (_inTrash) {
      showFmMenu(context, at, [
        MenuSpec('Put back', icon: Icons.restore_from_trash_rounded, onTap: ctl.restoreSel),
        MenuSpec('Delete for good…', icon: Icons.delete_forever_rounded, danger: true, onTap: deleteForever),
        const MenuSpec.divider(),
        MenuSpec('Empty Trash…', icon: Icons.delete_sweep_rounded, onTap: emptyTrash),
      ]);
      return;
    }
    final peers = engine.linked.where((d) => engine.isOnline(d.id)).toList();
    final kinds = sel.map((i) => i.kind).toSet();
    final formats = kinds.length == 1 && !it.isDir ? convertFormats[kinds.first] : null;
    showFmMenu(
      context,
      at,
      quick: [
        QuickSpec(Icons.content_cut_rounded, 'Cut', () => ctl.copySel(cut: true)),
        QuickSpec(Icons.content_copy_rounded, 'Copy', () => ctl.copySel()),
        QuickSpec(Icons.edit_rounded, 'Rename', one ? () => ctl.startRename(it.path) : null),
        QuickSpec(Icons.delete_rounded, 'Move to Trash', ctl.trashSel),
      ],
      [
        MenuSpec('Open', icon: Icons.open_in_new_rounded, shortcut: 'Enter', onTap: ctl.openSelected),
        if (it.isDir) MenuSpec('Open in new tab', icon: Icons.tab_rounded, onTap: () => ctl.newTab(Loc.dir(it.path))),
        if (it.isDir && ctl.split)
          MenuSpec(
            'Open in other pane',
            icon: Icons.vertical_split_rounded,
            onTap: () => ctl.go(Loc.dir(it.path), on: ctl.otherPane),
          ),
        if (ctl.pane.loc.kind == 'recent') MenuSpec('Show in folder', icon: Icons.folder_open_rounded, onTap: () => ctl.go(Loc.dir(it.parent))),
        const MenuSpec.divider(),
        if (s.feature('send')) ...[
          MenuSpec('Share…', icon: Icons.ios_share_rounded, shortcut: 'Ctrl+Shift+S', onTap: share),
          if (peers.isNotEmpty)
            MenuSpec(
              'Send to',
              icon: Icons.send_rounded,
              sub: [for (final d in peers) MenuSpec(d.name, onTap: () => startSendPaths(context, d, ctl.selection))],
            ),
        ],
        if (s.feature('convert') && formats != null)
          MenuSpec(
            'Convert to',
            icon: Icons.autorenew_rounded,
            sub: [for (final f in formats) MenuSpec(f, onTap: () => convert(f))],
          ),
        if (s.feature('encrypt')) MenuSpec('Encrypt…', icon: Icons.lock_rounded, shortcut: 'Ctrl+Shift+E', onTap: encrypt),
        const MenuSpec.divider(),
        MenuSpec('Copy path', icon: Icons.link_rounded, onTap: copyPath),
        if (it.isDir) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, shortcut: 'F4', onTap: terminal),
        MenuSpec(ctl.detailsPane ? 'Hide details' : 'Show details', icon: Icons.info_outline_rounded, shortcut: 'Ctrl+I', onTap: ctl.toggleDetails),
        MenuSpec('Open with the system', icon: Icons.launch_rounded, onTap: () => openWithSystem(it.path)),
      ],
    );
  }

  @override
  void backgroundMenu(Offset at, PaneState pane) {
    if (_inTrash) {
      showFmMenu(context, at, [MenuSpec('Empty Trash…', icon: Icons.delete_sweep_rounded, onTap: ctl.trashCount > 0 || ctl.pane.visible.isNotEmpty ? emptyTrash : null)]);
      return;
    }
    final dir = pane.loc.isDir;
    showFmMenu(context, at, [
      if (dir) MenuSpec('New folder', icon: Icons.create_new_folder_rounded, shortcut: 'Ctrl+Shift+N', onTap: ctl.newFolder),
      if (dir) MenuSpec('New text document', icon: Icons.note_add_rounded, onTap: ctl.newFile),
      if (dir) MenuSpec('Paste', icon: Icons.content_paste_rounded, shortcut: 'Ctrl+V', onTap: ctl.clip == null ? null : () => ctl.paste()),
      MenuSpec('Select all', icon: Icons.select_all_rounded, shortcut: 'Ctrl+A', onTap: ctl.selectAll),
      const MenuSpec.divider(),
      MenuSpec('Sort by', icon: Icons.sort_rounded, sub: _sortItems()),
      MenuSpec('View', icon: Icons.visibility_rounded, sub: _viewItems()),
      MenuSpec('Refresh', icon: Icons.refresh_rounded, shortcut: 'F5', onTap: ctl.refresh),
      const MenuSpec.divider(),
      if (dir) MenuSpec('Copy path', icon: Icons.link_rounded, onTap: copyPath),
      if (dir) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, shortcut: 'F4', onTap: terminal),
      if (dir) MenuSpec('Open in the system file manager', icon: Icons.launch_rounded, onTap: () => Sys.openFolder(ctl.here!)),
    ]);
  }

  // ------------------------------------------------------------ keys

  bool get _editing {
    final f = FocusManager.instance.primaryFocus;
    final ctx = f?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_editing) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final ctrl = ctrlDown, shift = shiftDown, alt = altDown;
    final files = ctl.pane.loc.hasFiles;
    bool run(VoidCallback f) {
      f();
      return true;
    }

    bool handled = false;
    if (ctrl) {
      handled = switch (k) {
        LogicalKeyboardKey.keyC when files => run(() => ctl.copySel()),
        LogicalKeyboardKey.keyX when files => run(() => ctl.copySel(cut: true)),
        LogicalKeyboardKey.keyV when files => run(() => ctl.paste()),
        LogicalKeyboardKey.keyZ => run(ctl.undo),
        LogicalKeyboardKey.keyA when files => run(ctl.selectAll),
        LogicalKeyboardKey.keyT when shift => run(ctl.reopenTab),
        LogicalKeyboardKey.keyT => run(() => ctl.newTab()),
        LogicalKeyboardKey.keyW => run(() => ctl.closeTab(ctl.tab)),
        LogicalKeyboardKey.tab => run(() => ctl.selectTab((ctl.tab + (shift ? ctl.tabs.length - 1 : 1)) % ctl.tabs.length)),
        LogicalKeyboardKey.keyL => run(() {
          ctl.editingPath = true;
          setState(() {});
        }),
        LogicalKeyboardKey.keyF => run(_searchFocus.requestFocus),
        LogicalKeyboardKey.keyH => run(ctl.toggleHidden),
        LogicalKeyboardKey.keyI => run(ctl.toggleDetails),
        LogicalKeyboardKey.keyN when shift => run(ctl.newFolder),
        LogicalKeyboardKey.keyS when shift => run(share),
        LogicalKeyboardKey.keyE when shift => run(encrypt),
        LogicalKeyboardKey.digit1 => run(() => ctl.setView(ViewMode.details)),
        LogicalKeyboardKey.digit2 => run(() => ctl.setView(ViewMode.list)),
        LogicalKeyboardKey.digit3 => run(() => ctl.setView(ViewMode.icons)),
        LogicalKeyboardKey.digit4 => run(() => ctl.setView(ViewMode.columns)),
        LogicalKeyboardKey.digit5 => run(() => ctl.setView(ViewMode.gallery)),
        LogicalKeyboardKey.equal || LogicalKeyboardKey.add || LogicalKeyboardKey.numpadAdd => run(() => ctl.setIconSize(ctl.iconSize + 16)),
        LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract => run(() => ctl.setIconSize(ctl.iconSize - 16)),
        LogicalKeyboardKey.arrowUp => run(ctl.up),
        _ => false,
      };
    } else if (alt) {
      handled = switch (k) {
        LogicalKeyboardKey.arrowLeft => run(ctl.back),
        LogicalKeyboardKey.arrowRight => run(ctl.forward),
        LogicalKeyboardKey.arrowUp => run(ctl.up),
        _ => false,
      };
    } else if (files) {
      final grid = ctl.view == ViewMode.icons;
      final horiz = ctl.view == ViewMode.gallery || ctl.view == ViewMode.list;
      handled = switch (k) {
        LogicalKeyboardKey.arrowDown => run(() => ctl.moveFocus(grid ? ctl.gridColumns : 1, shift: shift)),
        LogicalKeyboardKey.arrowUp => run(() => ctl.moveFocus(grid ? -ctl.gridColumns : -1, shift: shift)),
        LogicalKeyboardKey.arrowRight when grid || horiz => run(() => ctl.moveFocus(1, shift: shift)),
        LogicalKeyboardKey.arrowLeft when grid || horiz => run(() => ctl.moveFocus(-1, shift: shift)),
        LogicalKeyboardKey.home => run(() => ctl.focusEdge(false, shift: shift)),
        LogicalKeyboardKey.end => run(() => ctl.focusEdge(true, shift: shift)),
        LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => run(ctl.openSelected),
        LogicalKeyboardKey.backspace => run(ctl.up),
        LogicalKeyboardKey.delete when _inTrash || shift => run(deleteForever),
        LogicalKeyboardKey.delete => run(ctl.trashSel),
        LogicalKeyboardKey.f2 => run(() => ctl.startRename()),
        LogicalKeyboardKey.f3 => run(ctl.toggleSplit),
        LogicalKeyboardKey.f4 => run(terminal),
        LogicalKeyboardKey.f5 => run(ctl.refresh),
        LogicalKeyboardKey.f6 => run(() {
          ctl.editingPath = true;
          setState(() {});
        }),
        LogicalKeyboardKey.tab when ctl.split => run(() => ctl.activate(ctl.otherPane!)),
        LogicalKeyboardKey.escape => run(() => ctl.pane.query.isNotEmpty ? ctl.clearSearch() : ctl.clearSelection()),
        _ => false,
      };
      if (!handled && e.character != null && e.character!.length == 1 && e.character!.trim().isNotEmpty) {
        ctl.typeAhead(e.character!);
        handled = true;
      }
    } else {
      handled = switch (k) {
        LogicalKeyboardKey.f3 => run(ctl.toggleSplit),
        _ => false,
      };
    }
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  // ------------------------------------------------------------ building

  FmColors _colors(BuildContext context) {
    final wall = engine.settings.theme.wall;
    final light = wall == 'light' || (wall == 'system' && MediaQuery.platformBrightnessOf(context) == Brightness.light);
    return light ? FmColors.lightTheme : FmColors.dark;
  }

  @override
  Widget build(BuildContext context) {
    final c = _colors(context);
    final base = Theme.of(context);
    return FmTheme(
      c: c,
      child: Theme(
        data: c.theme(base),
        child: FmFocus(
          node: _focus,
          child: Focus(
            focusNode: _focus,
            autofocus: true,
            onKeyEvent: _onKey,
            child: Material(
              color: c.bg,
              child: SafeArea(
                child: FmStatus(backup: _showBackup ? _backupScope() : null, encryption: widget.encryption, showBackup: _showBackup, showLock: _showLock, child: _frame(context, c)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ fitting the window
  //
  // The mockup's rules (draft 11): labels fold away below 1150, the Details pane hides below
  // 980, the sidebar becomes an icon rail below 820 and hides below 480, and the bars get
  // shorter on windows under 620 high. Columns drop by pane width (see DetailCols).

  double _w = 1400, _h = 900;
  bool get _allLabels => _w > 1150;
  bool get _someLabels => _w > 980;
  bool get detailsFit => _w > 980;
  bool get _rail => _w <= 820 && _w > 480;
  bool get _noSidebar => _w <= 480;
  bool get _compact => _h <= 620;
  double get _searchW => _w > 1150 ? 220 : (_w > 820 ? 180 : 140);
  bool get _searchCollapses => _w <= 680;

  void _openSidebarSheet() {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close places',
      barrierColor: Colors.black38,
      pageBuilder: (ctx, _, _) => FmTheme(
        c: context.fm,
        child: Align(
          alignment: Alignment.centerLeft,
          child: Material(
            elevation: 8,
            child: SizedBox(
              height: double.infinity,
              child: ListenableBuilder(
                listenable: ctl,
                builder: (_, _) => FmSidebar(host: this),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context, FmColors c) => LayoutBuilder(
    builder: (context, box) {
      _w = box.maxWidth;
      _h = box.maxHeight;
      return _frameAt(context, c);
    },
  );

  Widget _frameAt(BuildContext context, FmColors c) {
    final l = ctl.pane.loc;
    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!_noSidebar) FmSidebar(host: this, rail: _rail),
        Expanded(child: l.isApp ? _app(l) : _panes(c)),
        if (ctl.detailsPane && detailsFit && l.hasFiles) DetailsPane(host: this, actions: _quickActions, statusRows: _statusRows),
      ],
    );
    return Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TabStrip(ctl: ctl, onDrop: dropPaths, compact: _compact),
            _toolbar(c),
            if (l.hasFiles) _commandBar(c),
            if (l.hasFiles && ctl.pane.query.isNotEmpty) SearchScope(ctl: ctl),
            Expanded(child: body),
            _status(c),
          ],
        ),
        if (ops.jobs.isNotEmpty && !(l.isApp && l.app == 'activity')) Positioned(right: 12, bottom: 34, child: JobsView(jobs: ops.jobs)),
        if (ctl.toast != null)
          Positioned(
            left: 0,
            right: 0,
            bottom: 40,
            child: Center(
              child: ToastView(toast: ctl.toast!, onUndo: ctl.undo, onClose: ctl.hideToast),
            ),
          ),
      ],
    );
  }

  Widget _toolbar(FmColors c) => Container(
    padding: EdgeInsets.symmetric(horizontal: 10, vertical: _compact ? 4 : 7),
    decoration: BoxDecoration(
      color: c.bg,
      border: Border(bottom: BorderSide(color: c.line)),
    ),
    child: Row(
      children: [
        if (_noSidebar) TbButton(icon: Icons.menu_rounded, tooltip: 'Places', onTap: _openSidebarSheet),
        TbButton(icon: Icons.arrow_back_rounded, tooltip: 'Back (Alt+Left)', onTap: ctl.canBack ? ctl.back : null),
        if (!_noSidebar) TbButton(icon: Icons.arrow_forward_rounded, tooltip: 'Forward (Alt+Right)', onTap: ctl.canForward ? ctl.forward : null),
        TbButton(icon: Icons.arrow_upward_rounded, tooltip: 'Up (Backspace)', onTap: ctl.canUp ? ctl.up : null),
        const SizedBox(width: 6),
        Expanded(
          child: PathBar(ctl: ctl, onDrop: dropPaths),
        ),
        const SizedBox(width: 6),
        SearchBox(ctl: ctl, focus: _searchFocus, width: _searchW, collapses: _searchCollapses),
      ],
    ),
  );

  Widget _commandBar(FmColors c) {
    final sel = ctl.selection.isNotEmpty;
    final dir = ctl.here != null;
    final s = engine.settings;
    final trash = _inTrash;
    final files = _sel.where((i) => !i.isDir).toList();
    String? a(String l) => _allLabels ? l : null; // folds away below 1150
    String? b(String l) => _someLabels ? l : null; // folds away below 980
    final narrow = _w <= 820;
    final left = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (trash) ...[
          TbButton(icon: Icons.restore_from_trash_rounded, label: 'Put back', tooltip: 'Put back where it was', onTap: sel ? ctl.restoreSel : null),
          TbButton(icon: Icons.delete_forever_rounded, label: 'Delete for good', tooltip: 'Delete for good (Delete)', onTap: sel ? deleteForever : null),
          const VSep(),
          TbButton(icon: Icons.delete_sweep_rounded, label: 'Empty Trash', tooltip: 'Empty the Trash', onTap: ctl.pane.visible.isNotEmpty ? emptyTrash : null),
        ] else ...[
          TbButton(
            buttonKey: _newKey,
            icon: Icons.add_circle_outline_rounded,
            label: 'New',
            menu: true,
            tooltip: 'New folder or file',
            onTap: dir ? () => showMenuUnder(context, _newKey, _newItems()) : null,
          ),
          const VSep(),
          if (!narrow) TbButton(icon: Icons.content_cut_rounded, label: a('Cut'), tooltip: 'Cut (Ctrl+X)', onTap: sel ? () => ctl.copySel(cut: true) : null),
          if (!narrow) TbButton(icon: Icons.content_copy_rounded, label: a('Copy'), tooltip: 'Copy (Ctrl+C)', onTap: sel ? () => ctl.copySel() : null),
          TbButton(icon: Icons.content_paste_rounded, label: a('Paste'), tooltip: 'Paste (Ctrl+V)', onTap: ctl.clip != null && dir ? () => ctl.paste() : null),
          TbButton(icon: Icons.edit_rounded, label: a('Rename'), tooltip: 'Rename (F2)', onTap: sel ? () => ctl.startRename() : null),
          TbButton(icon: Icons.delete_rounded, label: b('Delete'), tooltip: 'Move to Trash (Delete)', onTap: sel ? ctl.trashSel : null),
          const VSep(),
          if (s.feature('send')) TbButton(icon: Icons.ios_share_rounded, label: 'Share', primary: true, tooltip: 'Share with people nearby or your devices (Ctrl+Shift+S)', onTap: sel ? share : null),
          if (s.feature('convert')) TbButton(buttonKey: _convertKey, icon: Icons.autorenew_rounded, label: b('Convert'), tooltip: 'Convert', onTap: files.isNotEmpty ? convertMenu : null),
          if (s.feature('encrypt')) TbButton(icon: Icons.lock_rounded, label: b('Encrypt'), tooltip: 'Encrypt (Ctrl+Shift+E)', onTap: sel ? encrypt : null),
        ],
      ],
    );
    final right = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        TbButton(buttonKey: _sortKey, icon: Icons.sort_rounded, label: b('Sort'), menu: true, tooltip: 'Sort', onTap: () => showMenuUnder(context, _sortKey, _sortItems())),
        TbButton(buttonKey: _viewKey, icon: _viewIcon(ctl.view), label: _w > 680 ? 'View' : null, menu: true, tooltip: 'View', onTap: () => showMenuUnder(context, _viewKey, _viewItems())),
        if (!narrow) TbButton(icon: Icons.vertical_split_rounded, label: a('Split'), pressed: ctl.split, tooltip: 'Split view (F3)', onTap: ctl.toggleSplit),
        if (detailsFit) TbButton(icon: Icons.view_sidebar_rounded, label: a('Details pane'), pressed: ctl.detailsPane, tooltip: 'Details pane (Ctrl+I)', onTap: ctl.toggleDetails),
      ],
    );
    return Container(
      constraints: BoxConstraints(minHeight: _compact ? 36 : 42),
      padding: EdgeInsets.symmetric(horizontal: 10, vertical: _compact ? 2 : 5),
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      // If the window is narrower still, the left group scrolls rather than overflowing.
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(scrollDirection: Axis.horizontal, child: left),
            ),
          ),
          right,
        ],
      ),
    );
  }

  static IconData _viewIcon(ViewMode v) => switch (v) {
    ViewMode.details => Icons.view_list_rounded,
    ViewMode.list => Icons.view_column_outlined,
    ViewMode.icons => Icons.grid_view_rounded,
    ViewMode.columns => Icons.view_week_rounded,
    ViewMode.gallery => Icons.view_carousel_rounded,
  };

  List<QuickAction> _quickActions(List<FsItem> sel) {
    if (sel.isEmpty || _inTrash) return const [];
    final s = engine.settings;
    final files = sel.where((i) => !i.isDir).toList();
    return [
      if (s.feature('send')) QuickAction(Icons.ios_share_rounded, 'Share', share),
      if (s.feature('convert') && files.isNotEmpty && files.length == sel.length) QuickAction(Icons.autorenew_rounded, 'Convert', convert),
      if (s.feature('encrypt')) QuickAction(Icons.lock_rounded, 'Encrypt', encrypt),
      if (sel.length == 1) QuickAction(Icons.open_in_new_rounded, 'Open', ctl.openSelected),
      QuickAction(Icons.more_horiz_rounded, 'More', () {
        final box = context.findRenderObject() as RenderBox?;
        final at = box == null ? Offset.zero : box.localToGlobal(Offset(box.size.width - 300, box.size.height / 2));
        itemMenu(sel.first, at, ctl.pane);
      }),
    ];
  }

  Widget _panes(FmColors c) {
    final t = ctl.current;
    Widget pane(PaneState pn) {
      final active = pn == t.pane;
      Widget v = FilesView(host: this, pane: pn, active: active || !ctl.split);
      if (ctl.split) {
        v = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onTap: () => ctl.activate(pn),
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: active ? c.bg : c.side,
                  border: Border(
                    bottom: BorderSide(color: active ? c.acc : c.line, width: active ? 2 : 1),
                  ),
                ),
                child: Row(
                  children: [
                    Icon(locIcon(pn.loc), size: 14, color: c.mut),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        ctl.locName(pn.loc),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: active ? c.ink : c.mut),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: v),
          ],
        );
      }
      return Expanded(
        child: Listener(onPointerDown: (_) => ctl.activate(pn), child: v),
      );
    }

    Widget panes = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, pn) in t.panes.indexed) ...[if (i > 0) VerticalDivider(width: 1, thickness: 1, color: c.line), pane(pn)],
      ],
    );
    // Files dropped from other apps are copied into the open folder.
    final here = ctl.here;
    if (here != null && isDesktopPlatform) {
      panes = DropTarget(
        onDragDone: (d) {
          final paths = [for (final f in d.files) f.path];
          if (paths.isNotEmpty) ctl.transfer(paths, here, move: false);
        },
        child: panes,
      );
    }
    return panes;
  }

  Widget _app(Loc l) {
    final id = l.app!;
    final Widget v = switch (id) {
      'nearby' => NearbyView(sendList: sendList, onChange: (x) => setState(() => sendList = x), navKey: _nav('nearby')),
      'activity' => ActivityView(ops: ops, navKey: _nav('activity')),
      'backup' => backupView(_nav('backup')),
      'devices' => devicesView(_nav('devices')),
      'settings' => settingsView(_nav('settings')),
      'auto' => const AutomationsView(),
      _ when id.startsWith('device:') => DeviceView(id: id.substring(7), selection: const [], openNearby: openNearby),
      _ => const SizedBox.shrink(),
    };
    return KeyedSubtree(key: ValueKey('app-$id'), child: v);
  }

  Widget _status(FmColors c) {
    final pn = ctl.pane;
    final l = pn.loc;
    final left = <Widget>[];
    final right = <Widget>[];
    if (l.isApp) {
      left.add(Text(ctl.locName(l)));
    } else {
      left.add(Text('${pn.visible.length} item${pn.visible.length == 1 ? '' : 's'}'));
      final sel = pn.selected;
      if (sel.isNotEmpty) {
        final bytes = sel.fold<int>(0, (a, i) => a + i.size);
        left.add(Text('${sel.length} selected${bytes > 0 ? ' · ${fileSize(bytes)}' : ''}'));
      }
      if (ctl.clip != null) left.add(Text('${ctl.clip!.paths.length} on the clipboard (${ctl.clip!.cut ? 'cut' : 'copy'})'));
      final here0 = ctl.here;
      if (here0 != null && _showBackup) {
        final st = _backupScope().stateOf(FsItem(path: here0, name: p.basename(here0), isDir: true, size: 0, modified: DateTime(0)));
        if (st != null) {
          final (icon, color) = backupLook(st, c);
          left.add(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(st == BackupState.ok ? 'Backed up' : st.label, style: TextStyle(color: st == BackupState.old ? c.warn : null)),
                ),
              ],
            ),
          );
        }
      }
      if (ctl.view == ViewMode.icons) {
        right.add(
          SizedBox(
            width: 110,
            height: 20,
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 2,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                overlayShape: SliderComponentShape.noOverlay,
                activeTrackColor: c.acc,
                thumbColor: c.acc,
                inactiveTrackColor: c.line,
              ),
              child: Slider(value: ctl.iconSize, min: 64, max: 192, onChanged: ctl.setIconSize, semanticFormatterCallback: (v) => 'Icon size ${v.round()}'),
            ),
          ),
        );
      }
      final here = ctl.here;
      if (here != null) {
        final free = _free[here];
        if (free == null) {
          _free[here] = -1;
          Sys.freeSpace(here).then((v) {
            _free[here] = v;
            if (mounted) setState(() {});
          });
        } else if (free >= 0) {
          right.add(Text('${fileSize(free)} free'));
        }
      }
    }
    return StatusBar(left: left, right: right);
  }
}

bool get isDesktopPlatform => Platform.isLinux || Platform.isWindows || Platform.isMacOS;
