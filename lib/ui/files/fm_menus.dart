part of 'fm_shell.dart';

/// Every menu of the file manager, and the system's own.
extension FmMenus on FileManagerState {
  List<MenuSpec> _sortItems() => [
    for (final (k, l) in const [(SortKey.name, 'Name'), (SortKey.date, 'Date modified'), (SortKey.size, 'Size'), (SortKey.kind, 'Kind')])
      MenuSpec(l, checked: ctl.sortKey == k, onTap: () => ctl.sortBy(k, ascending: ctl.sortKey == k ? ctl.sortAsc : null)),
    const MenuSpec.divider(),
    MenuSpec('Ascending', checked: ctl.sortAsc, onTap: () => ctl.sortBy(ctl.sortKey, ascending: true)),
    MenuSpec('Descending', checked: !ctl.sortAsc, onTap: () => ctl.sortBy(ctl.sortKey, ascending: false)),
    const MenuSpec.divider(),
    MenuSpec('Folders first', checked: ctl.foldersFirst, onTap: ctl.toggleFoldersFirst),
    if (!_inTrash) ...[const MenuSpec.divider(), MenuSpec('Group by', icon: Icons.splitscreen_rounded, sub: _groupItems())],
  ];

  List<MenuSpec> _groupItems() => [
    for (final g in GroupKey.values) MenuSpec(g.label, checked: ctl.groupBy == g, onTap: () => ctl.setGroup(g)),
  ];

  List<MenuSpec> _viewItems() => [
    for (final v in ViewMode.values) MenuSpec(FileManagerState._viewName(v), icon: FileManagerState._viewIcon(v), shortcut: _k('view.${v.name}'), checked: ctl.view == v, onTap: v == ViewMode.photos && ctl.here == null ? null : () => ctl.setView(v)),
    const MenuSpec.divider(),
    MenuSpec('Show hidden files', shortcut: _k('hidden'), checked: ctl.showHidden, onTap: ctl.toggleHidden),
    if (!context.fit.compact) MenuSpec('Tick boxes', checked: ctl.checks, onTap: ctl.toggleChecks),
    MenuSpec('Shelf', shortcut: _k('shelf'), checked: ctl.shelfOpen, onTap: ctl.toggleShelf),
    if (context.fit.detailsBeside) MenuSpec('Tabs at the side', checked: ctl.sideTabs, onTap: ctl.toggleSideTabs),
    if (!context.fit.compact) MenuSpec('Folder tree', checked: ctl.tree, onTap: () => ctl.setTree(!ctl.tree)),
    if (!context.fit.compact && !context.fit.rail) MenuSpec('Sidebar', checked: !_sideOff, onTap: toggleSidebar),
    MenuSpec('Folder sizes', checked: ctl.folderSizes, onTap: ctl.toggleFolderSizes),
    if (ctl.here != null) MenuSpec('Own view for this folder', checked: ctl.ownLook, onTap: ctl.toggleOwnLook),
    MenuSpec('Details pane', shortcut: _k('details'), checked: context.fit.detailsBeside ? ctl.detailsPane : ctl.detailsOver, onTap: toggleDetails),
    if (_showBackup && !context.fit.large) MenuSpec('Status column', checked: ctl.statusCol, onTap: ctl.toggleStatus),
    if (!context.fit.compact) MenuSpec('Split view', shortcut: _k('split'), checked: ctl.split, onTap: ctl.toggleSplit),
  ];

  List<MenuSpec> _newItems() => [
    MenuSpec('New tab', icon: Icons.tab_rounded, shortcut: _k('newTab'), onTap: ctl.newTab),
    const MenuSpec.divider(),
    MenuSpec('Folder', icon: Icons.create_new_folder_rounded, shortcut: _k('newFolder'), onTap: ctl.newFolder),
    MenuSpec('Text document', icon: Icons.note_add_rounded, onTap: ctl.newFile),
    MenuSpec('Folders from a list…', icon: Icons.playlist_add_rounded, shortcut: _k('folderList'), onTap: () => run('folderList')),
    MenuSpec('Folder with the selection', icon: Icons.drive_file_move_rtl_rounded, shortcut: _k('withSelection'), onTap: ctl.selection.isEmpty || ctl.fixed ? null : ctl.folderWithSelection),
  ];

  /// Everything the command bar has no button for.
  List<MenuSpec> _moreItems() {
    final sel = ctl.selection.isNotEmpty, dir = ctl.here != null, fixed = ctl.fixed;
    return [
      if (_folded.isNotEmpty && !_inTrash) ...[
        if (_folded.contains('new')) MenuSpec('New', icon: Icons.add_rounded, sub: dir ? _newItems() : null),
        if (_folded.contains('share') && engine.settings.feature('send')) MenuSpec('Share…', icon: Icons.ios_share_rounded, shortcut: _k('share'), onTap: sel ? share : null),
      ],
      if (_folded.contains('view')) MenuSpec('View', icon: Icons.grid_view_rounded, sub: _viewItems()),
      if (_folded.contains('sort')) MenuSpec('Sort by', icon: Icons.sort_rounded, sub: _sortItems()),
      if (_folded.contains('transfers')) MenuSpec('Transfers', icon: Icons.swap_vert_rounded, onTap: () => ctl.go(const Loc.app('activity'))),
      if (_folded.isNotEmpty) const MenuSpec.divider(),
      if (_inTrash) ...[
        MenuSpec('Put back', icon: Icons.restore_from_trash_rounded, onTap: sel ? ctl.restoreSel : null),
        MenuSpec('Delete for good', icon: Icons.delete_forever_rounded, onTap: sel ? deleteForever : null),
        MenuSpec('Empty $trashName', icon: Icons.delete_sweep_rounded, onTap: ctl.pane.visible.isNotEmpty ? emptyTrash : null),
        const MenuSpec.divider(),
      ],
      MenuSpec('Organize…', icon: Icons.auto_awesome_mosaic_rounded, shortcut: _k('organize'), onTap: dir ? organize : null),
      MenuSpec('See what takes space', icon: Icons.donut_large_rounded, shortcut: _k('space'), onTap: () => run('space')),
      MenuSpec('Find duplicates…', icon: Icons.file_copy_outlined, shortcut: _k('dups'), onTap: dir ? () => run('dups') : null),
      MenuSpec('Take files out of folders…', icon: Icons.unfold_less_rounded, shortcut: _k('flatten'), onTap: dir ? () => run('flatten') : null),
      const MenuSpec.divider(),
      MenuSpec('Cut', icon: Icons.content_cut_rounded, shortcut: _k('cut'), onTap: sel && !fixed ? () => ctl.copySel(cut: true) : null),
      MenuSpec('Copy', icon: Icons.content_copy_rounded, shortcut: _k('copy'), onTap: sel && !_inTrash ? () => ctl.copySel() : null),
      MenuSpec('Paste', icon: Icons.content_paste_rounded, shortcut: _k('paste'), onTap: ctl.canPaste && dir ? () => ctl.paste() : null),
      MenuSpec('Rename', icon: Icons.edit_rounded, shortcut: _k('rename'), onTap: sel && !fixed ? rename : null),
      MenuSpec('Move to $trashName', icon: Icons.delete_outline_rounded, shortcut: _k('delete'), onTap: sel && !fixed ? ctl.trashSel : null),
      const MenuSpec.divider(),
      MenuSpec('Quick Look', icon: Icons.visibility_rounded, shortcut: _k('look'), onTap: sel ? quickLook : null),
      MenuSpec('Duplicate', icon: Icons.copy_all_rounded, shortcut: _k('duplicate'), onTap: sel && dir ? ctl.duplicate : null),
      MenuSpec('Compress…', icon: Icons.folder_zip_rounded, onTap: sel && !fixed ? compress : null),
      if (_inArc) MenuSpec('Extract all', icon: Icons.unarchive_rounded, onTap: () => extractAll(ctl.pane.loc.path!)),
      MenuSpec('Select all', icon: Icons.select_all_rounded, shortcut: _k('selectAll'), onTap: ctl.selectAll),
      MenuSpec('Invert selection', icon: Icons.flip_rounded, shortcut: _k('invert'), onTap: ctl.invertSelection),
      MenuSpec('Select by pattern…', icon: Icons.checklist_rounded, shortcut: _k('match'), onTap: selectMatching),
      const MenuSpec.divider(),
      MenuSpec('Undo', icon: Icons.undo_rounded, shortcut: _k('undo'), onTap: ops.undoStack.isEmpty ? null : ctl.undo),
      MenuSpec('Redo', icon: Icons.redo_rounded, shortcut: _k('redo'), onTap: ops.redoStack.isEmpty ? null : ctl.redo),
      const MenuSpec.divider(),
      MenuSpec('Workspaces…', icon: Icons.workspaces_outline, shortcut: _k('spaces'), onTap: () => run('spaces')),
      MenuSpec('Find a command…', icon: Icons.manage_search_rounded, shortcut: _k('palette'), onTap: palette),
      MenuSpec('Refresh', icon: Icons.refresh_rounded, shortcut: _k('refresh'), onTap: ctl.refresh),
      if (!Platform.isAndroid) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, shortcut: _k('terminal'), onTap: dir ? terminal : null),
      MenuSpec('Properties', icon: Icons.info_outline_rounded, shortcut: _k('props'), onTap: fixed ? null : properties),
      MenuSpec('Settings', icon: Icons.settings_rounded, shortcut: _k('settings'), onTap: () => ctl.go(const Loc.app('settings'))),
    ];
  }

  /// The end of every right-click menu: Properties, the system's Properties, and last of all
  /// the system's own menu at the spot that was clicked.
  List<MenuSpec> _tail(Offset at, {List<FsItem>? items}) {
    final d = Desk.here;
    return [
      const MenuSpec.divider(),
      MenuSpec('Properties', icon: Icons.info_outline_rounded, shortcut: _k('props'), onTap: () => showProps(items)),
      if (d.properties.isNotEmpty) MenuSpec(d.properties, icon: Icons.open_in_new_rounded, onTap: () => systemProperties(items)),
      if (engine.settings.feature('osmenu')) MenuSpec('Show more options', icon: Icons.more_horiz_rounded, shortcut: _k('more'), onTap: () => _systemMenu(at, items: items)),
    ];
  }

  /// The app's own Properties, also when Settings says the button opens the system's.
  Future<void> showProps(List<FsItem>? items) async {
    var l = items ?? _sel;
    if (l.isEmpty && ctl.here != null) l = [?await FsItem.stat(ctl.here!)];
    if (l.isEmpty || !mounted) return;
    await showProperties(context, ctl, notes, l);
    _tags.clear();
    _redraw();
  }

  MenuSpec _openWith(String path, List<AppRef> apps) {
    final mine = openChoices.of(path), arc = isArchiveName(p.basename(path));
    return MenuSpec(
      'Open with',
      icon: Icons.apps_rounded,
      sub: [
        if (arc) MenuSpec('FluidFiles', checked: opensLikeFolder(FsItem(path: path, name: p.basename(path), isDir: false, size: 0, modified: DateTime(0))), onTap: () => ctl.go(Loc.archive(path))),
        for (final (i, a) in apps.take(12).indexed)
          MenuSpec('${a.name}${i == 0 ? ' (system default)' : ''}', checked: mine == null ? i == 0 && !(arc && engine.settings.arcFolders) : a == mine, onTap: () async {
            if (!await openIn(path, a)) ctl.say('${a.name} couldn’t be started.', error: true);
          }),
        const MenuSpec.divider(),
        MenuSpec('Choose app and remember…', icon: Icons.tune_rounded, onTap: () => chooseApp(context, path).then((_) => _redraw())),
        if (mine != null) MenuSpec('Back to the system’s choice', icon: Icons.restart_alt_rounded, onTap: () => openChoices.forget(path)),
      ],
    );
  }

  /// Looking up apps mustn't hold the menu back: after a moment it opens without them.
  Future<List<AppRef>> _appsSoon(FsItem it) async {
    if (it.isDir || it.archive != null) return const [];
    return SystemApps.instance.appsFor(it.path).timeout(const Duration(milliseconds: 350), onTimeout: () => const []).catchError((_) => const <AppRef>[]);
  }

  /// Whether this right-click opens the system's menu: the setting says so, and Shift turns
  /// it around.
  bool get _systemFirst => (engine.settings.rightClick == 'system') != shiftDown && !ctl.fixed;

  Future<void> _itemMenu(FsItem it, Offset at, PaneState pane) async {
    _menuAt = at;
    if (_systemFirst) return _systemMenu(at);
    final s = engine.settings;
    final sel = pane.selected, one = sel.length <= 1;
    if (_inTrash) {
      return showFmMenu(context, at, [
        MenuSpec('Put back', icon: Icons.restore_from_trash_rounded, onTap: ctl.restoreSel),
        MenuSpec('Delete for good…', icon: Icons.delete_forever_rounded, danger: true, onTap: deleteForever),
        const MenuSpec.divider(),
        MenuSpec('Empty $trashName…', icon: Icons.delete_sweep_rounded, onTap: emptyTrash),
      ]);
    }
    final send = s.feature('send');
    final peers = [for (final d in engine.linked) if (engine.isOnline(d.id)) d];
    final sharing = [
      if (send) MenuSpec('Share…', icon: Icons.ios_share_rounded, shortcut: _k('share'), onTap: share),
      if (send && peers.isNotEmpty) MenuSpec('Send to', icon: Icons.send_rounded, sub: [for (final d in peers) MenuSpec(d.name, onTap: () => _sendTo(d, ctl.selection))]),
      if (Platform.isAndroid || Platform.isMacOS) MenuSpec('Share with another app…', icon: Icons.share_rounded, onTap: () async => systemShare(await _realFiles(ctl.selection), x: at.dx, y: at.dy)),
    ];
    if (it.archive != null) {
      return showFmMenu(context, at, [
        MenuSpec('Open', icon: Icons.open_in_new_rounded, shortcut: 'Enter', onTap: ctl.openSelected),
        MenuSpec('Copy', icon: Icons.content_copy_rounded, shortcut: _k('copy'), onTap: () => ctl.copySel()),
        MenuSpec('Extract to…', icon: Icons.drive_file_move_rounded, onTap: () => _toFolder(move: false)),
        MenuSpec('Extract all', icon: Icons.unarchive_rounded, onTap: () => extractAll(it.archive!)),
        const MenuSpec.divider(),
        ...sharing,
        MenuSpec('Copy path', icon: Icons.link_rounded, onTap: copyPath),
      ]);
    }
    if (it.online && cloud.find(it.path) != null) return _onlineMenu(it, at);
    final apps = one ? await _appsSoon(it) : const <AppRef>[];
    if (!mounted) return;
    final arc = one && !it.isDir && isArchiveName(it.name);
    final tag = notes.of(it.path).tag;
    await showFmMenu(
      context,
      at,
      quick: [
        QuickSpec(Icons.content_cut_rounded, 'Cut', () => ctl.copySel(cut: true)),
        QuickSpec(Icons.content_copy_rounded, 'Copy', () => ctl.copySel()),
        QuickSpec(Icons.edit_rounded, one ? 'Rename' : 'Rename all', one ? () => ctl.startRename(it.path) : rename),
        if (send) QuickSpec(Icons.ios_share_rounded, 'Share', share),
        QuickSpec(Icons.delete_outline_rounded, 'Move to $trashName', ctl.trashSel),
      ],
      [
        MenuSpec('Open', icon: Icons.open_in_new_rounded, shortcut: 'Enter', onTap: ctl.openSelected),
        MenuSpec('Quick Look', icon: Icons.visibility_rounded, shortcut: _k('look'), onTap: quickLook),
        if (one && !it.isDir && canRunAsAdmin(it.name)) MenuSpec('Run as administrator', icon: Icons.admin_panel_settings_outlined, onTap: () => ChannelApps().open(it.path, admin: true)),
        if (one && it.isDir && isBundle(it.name)) MenuSpec('Show what’s inside', icon: Icons.folder_open_rounded, onTap: () => ctl.go(Loc.dir(it.path))),
        if (one && !it.isDir) _openWith(it.path, apps),
        if (it.isDir && one) MenuSpec('Open in new tab', icon: Icons.tab_rounded, onTap: () => ctl.newTab(Loc.dir(it.path))),
        if (it.isDir && one && ctl.split) MenuSpec('Open in other pane', icon: Icons.vertical_split_rounded, onTap: () => ctl.go(Loc.dir(it.path), on: ctl.otherPane)),
        if (one && (ctl.pane.loc.kind == 'recent' || ctl.pane.found != null)) MenuSpec('Show in folder', icon: Icons.folder_open_rounded, onTap: () => _reveal(it.path)),
        if (arc) ...[MenuSpec('Extract all', icon: Icons.unarchive_rounded, onTap: () => extractAll(it.path)), MenuSpec('Extract to…', icon: Icons.drive_file_move_rounded, onTap: () => _extractTo(it.path))],
        const MenuSpec.divider(),
        ...sharing,
        MenuSpec(
          'Copy, move or link',
          icon: Icons.drive_file_move_outlined,
          sub: [
            MenuSpec('Copy to…', icon: Icons.file_copy_outlined, onTap: () => _toFolder(move: false)),
            MenuSpec('Move to…', icon: Icons.drive_file_move_outlined, onTap: () => _toFolder(move: true)),
            if (ctl.split && ctl.otherPane!.loc.isDir) ...[
              MenuSpec('Copy to other pane', icon: Icons.vertical_split_rounded, onTap: () => ctl.transfer(ctl.selection, ctl.otherPane!.loc.path!, move: false)),
              MenuSpec('Move to other pane', icon: Icons.vertical_split_rounded, onTap: () => ctl.transfer(ctl.selection, ctl.otherPane!.loc.path!, move: true)),
            ],
            if (ctl.here != null) MenuSpec('Duplicate', icon: Icons.copy_all_rounded, shortcut: _k('duplicate'), onTap: ctl.duplicate),
            if (ctl.here != null && !Platform.isAndroid) MenuSpec('Create link', icon: Icons.add_link_rounded, onTap: ctl.linkSel),
              const MenuSpec.divider(),
            MenuSpec('Copy path in quotes', onTap: () => copyText((x) => '"$x"')),
            MenuSpec('Copy name', onTap: () => copyText(p.basename)),
            MenuSpec('Copy name without ending', onTap: () => copyText(p.basenameWithoutExtension)),
            MenuSpec('Copy folder path', onTap: () => copyText(p.dirname)),
          ],
        ),
        MenuSpec('Compress…', icon: Icons.folder_zip_rounded, shortcut: _k('compress'), onTap: compress),
        if (_canConvert) MenuSpec('Convert…', icon: Icons.sync_alt_rounded, shortcut: _k('convert'), onTap: convert),
        if (ctl.here != null && !one) MenuSpec('New folder with these', icon: Icons.create_new_folder_rounded, shortcut: _k('withSelection'), onTap: ctl.folderWithSelection),
        if (_twoFiles) MenuSpec('Compare', icon: Icons.compare_rounded, shortcut: _k('compare'), onTap: compare),
        MenuSpec(
          'Tag',
          icon: Icons.label_outline_rounded,
          sub: [
            for (final t in tagColors.entries) MenuSpec(t.key[0].toUpperCase() + t.key.substring(1), dot: Color(t.value), checked: tag == t.key, onTap: () => _setTag(ctl.selection, t.key)),
            const MenuSpec.divider(),
            MenuSpec('No tag', icon: Icons.label_off_outlined, onTap: () => _setTag(ctl.selection, null)),
          ],
        ),
        if (git.repo != null) MenuSpec('Commit…', icon: Icons.account_tree_outlined, shortcut: _k('commit'), onTap: openGit),
        MenuSpec('Add to the shelf', icon: Icons.inventory_2_outlined, shortcut: _k('toShelf'), onTap: () => run('toShelf')),
        MenuSpec('Copy path', icon: Icons.link_rounded, shortcut: _k('copyPath'), onTap: copyPath),
        if (it.isDir && one) ...[
          MenuSpec('Paste into folder', icon: Icons.content_paste_rounded, onTap: ctl.canPaste ? () => ctl.paste(into: it.path) : null),
          ctl.isPinned(it.path)
              ? MenuSpec('Remove from Favourites', icon: Icons.star_rounded, onTap: () => ctl.unpin(it.path))
              : MenuSpec('Add to Favourites', icon: Icons.star_outline_rounded, onTap: () => ctl.pin([it.path])),
          MenuSpec('Organize…', icon: Icons.auto_awesome_mosaic_rounded, onTap: () => organize(it.path)),
          MenuSpec('See what takes space', icon: Icons.donut_large_rounded, onTap: () => openSpace(it.path)),
          MenuSpec('Find duplicates…', icon: Icons.file_copy_outlined, onTap: () => run('dups')),
          if (!Platform.isAndroid) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, shortcut: _k('terminal'), onTap: terminal),
        ],
        ..._cloudItems(it),
        ..._tail(at),
      ],
    );
  }

  Future<void> _backgroundMenu(Offset at, PaneState pane) async {
    _menuAt = at;
    if (_inTrash) {
      return showFmMenu(context, at, [MenuSpec('Empty $trashName…', icon: Icons.delete_sweep_rounded, onTap: ctl.pane.visible.isNotEmpty ? emptyTrash : null)]);
    }
    final dir = pane.loc.isDir;
    if (dir && _systemFirst) return _systemMenu(at);
    return showFmMenu(context, at, [
      if (dir) ...[
        MenuSpec('New folder', icon: Icons.create_new_folder_rounded, shortcut: _k('newFolder'), onTap: ctl.newFolder),
        MenuSpec('New text document', icon: Icons.note_add_rounded, onTap: ctl.newFile),
        MenuSpec('Paste', icon: Icons.content_paste_rounded, shortcut: _k('paste'), onTap: ctl.canPaste ? () => ctl.paste() : null),
      ],
      if (_inArc) ...[
        if (ctl.canChangeArc) MenuSpec('Paste', icon: Icons.content_paste_rounded, shortcut: _k('paste'), onTap: ctl.canPaste ? () => ctl.paste() : null),
        MenuSpec('Extract all', icon: Icons.unarchive_rounded, onTap: () => extractAll(pane.loc.path!)),
      ],
      MenuSpec('Select all', icon: Icons.select_all_rounded, shortcut: _k('selectAll'), onTap: ctl.selectAll),
      const MenuSpec.divider(),
      MenuSpec('View', icon: Icons.visibility_rounded, sub: _viewItems()),
      MenuSpec('Sort by', icon: Icons.sort_rounded, sub: _sortItems()),
      MenuSpec('Refresh', icon: Icons.refresh_rounded, shortcut: _k('refresh'), onTap: ctl.refresh),
      if (dir) ...[
        const MenuSpec.divider(),
        MenuSpec('Organize…', icon: Icons.auto_awesome_mosaic_rounded, shortcut: _k('organize'), onTap: organize),
        MenuSpec('See what takes space', icon: Icons.donut_large_rounded, onTap: () => openSpace(ctl.here!)),
        MenuSpec('Copy path', icon: Icons.link_rounded, onTap: copyPath),
        if (!Platform.isAndroid) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, shortcut: _k('terminal'), onTap: terminal),
        ..._tail(at),
      ],
    ]);
  }

  Future<void> _placeMenu(Loc l, Offset at) async {
    if (l.kind == 'trash') {
      return showFmMenu(context, at, [MenuSpec('Open', icon: Icons.open_in_new_rounded, onTap: () => ctl.go(l)), MenuSpec('Empty $trashName…', icon: Icons.delete_sweep_rounded, danger: true, onTap: ctl.trashCount > 0 ? emptyTrash : null)]);
    }
    final it = await FsItem.stat(l.path!);
    if (it == null || !mounted) return;
    return showFmMenu(context, at, [
      MenuSpec('Open', icon: Icons.open_in_new_rounded, onTap: () => ctl.go(l)),
      MenuSpec('Open in new tab', icon: Icons.tab_rounded, onTap: () => ctl.newTab(l)),
      if (ctl.split) MenuSpec('Open in other pane', icon: Icons.vertical_split_rounded, onTap: () => ctl.go(l, on: ctl.otherPane)),
      if (ctl.isPinned(l.path!)) ...[
        const MenuSpec.divider(),
        if (ctl.pins.length > 1) ...[
          MenuSpec('Move up', icon: Icons.arrow_upward_rounded, onTap: () => ctl.movePin(l.path!, -1)),
          MenuSpec('Move down', icon: Icons.arrow_downward_rounded, onTap: () => ctl.movePin(l.path!, 1)),
        ],
        MenuSpec('Remove from Favourites', icon: Icons.star_rounded, onTap: () => ctl.unpin(l.path!)),
      ],
      const MenuSpec.divider(),
      MenuSpec('See what takes space', icon: Icons.donut_large_rounded, onTap: () => openSpace(l.path!)),
      if (!Platform.isAndroid) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, onTap: () => terminal(l.path)),
      ..._tail(at, items: [it]),
    ]);
  }

  void _netMenu(NetPlace pl, Offset at) => showFmMenu(context, at, [
    MenuSpec(pl.path == null ? 'Connect' : 'Open', icon: Icons.open_in_new_rounded, onTap: () => openPlace(pl)),
    if (pl.path != null)
      MenuSpec('Disconnect', icon: Icons.link_off_rounded, onTap: () async {
        _leave(pl.path!);
        await connector.disconnect(pl);
        _redraw();
      }),
    MenuSpec('Connect when FluidFiles starts', checked: pl.atStart, onTap: () {
      pl.atStart = !pl.atStart;
      _savePlaces();
    }),
    const MenuSpec.divider(),
    MenuSpec('Remove from the sidebar', icon: Icons.close_rounded, onTap: () {
      places.remove(pl);
      _savePlaces();
      _redraw();
    }),
  ]);

  // ------------------------------------------------------------ the system's own menu

  /// Opens the system's menu at [at], in place of the app's: Explorer's real one on Windows,
  /// a native menu on macOS, and on Linux and Android a menu with that system's own actions.
  Future<void> _systemMenu(Offset at, {List<FsItem>? items}) async {
    if (ctl.fixed) return;
    final sel = items ?? _sel, paths = [for (final x in sel) x.path], here = ctl.here;
    final d = Desk.here;
    if (d.windows && Platform.isWindows) {
      final style = engine.settings.winMenu;
      final modern = d == Desk.win11 && (style == 'new' || style == 'auto' && !await windowsPrefersClassic());
      if (modern && paths.isNotEmpty && mounted) return _win11Menu(at, sel);
      return _explorerMenu(at, paths, here);
    }
    if (Platform.isMacOS) return _finderMenu(at, sel);
    if (d == Desk.win11 && paths.isNotEmpty) return _win11Menu(at, sel);
    return d == Desk.android ? _androidMenu(at, sel) : _linuxMenu(at, sel, d);
  }

  Future<void> _explorerMenu(Offset at, List<String> paths, String? here) async {
    final px = View.of(context).devicePixelRatio;
    final verb = await windowsMenu(paths: paths, dir: paths.isEmpty ? here : null, x: (at.dx * px).round(), y: (at.dy * px).round(), extended: shiftDown);
    if (!mounted) return;
    if (verb == null) {
      ctl.say('Windows has no menu for this.', error: true);
    } else if (verb == 'rename') {
      ctl.startRename(paths.firstOrNull);
    } else {
      ctl.reloadAll();
    }
  }

  List<QuickSpec> _quickRow(FsItem one, bool single) => [
    QuickSpec(Icons.content_cut_rounded, 'Cut', () => ctl.copySel(cut: true)),
    QuickSpec(Icons.content_copy_rounded, 'Copy', () => ctl.copySel()),
    QuickSpec(Icons.edit_rounded, 'Rename', single ? () => ctl.startRename(one.path) : null),
    if (engine.settings.feature('send')) QuickSpec(Icons.ios_share_rounded, 'Share', share),
    QuickSpec(Icons.delete_outline_rounded, 'Delete', ctl.trashSel),
  ];

  MenuSpec _compressTo(List<String> paths) => MenuSpec(
    'Compress to',
    icon: Icons.folder_zip_outlined,
    sub: [
      for (final f in const ['zip', 'tar.gz', 'tar'])
        MenuSpec(f == 'zip' ? 'ZIP file' : f.toUpperCase(), onTap: () async {
          final dir = p.dirname(paths.first);
          final out = await ctl.guard(() => ops.compress(paths, dir, paths.length == 1 ? p.basenameWithoutExtension(paths.first) : p.basename(dir), f));
          if (out != null) ctl.say('Made “${p.basename(out)}”', undo: true);
        }),
      const MenuSpec.divider(),
      MenuSpec('More options…', onTap: compress),
    ],
  );

  MenuSpec get _backToApp => MenuSpec('FluidFiles menu', icon: Icons.menu_rounded, onTap: () {
    // Not through the setting: that would open the system's menu again.
    final was = engine.settings.rightClick;
    engine.settings.rightClick = 'app';
    final f = ctl.pane.focused;
    unawaited((f != null && ctl.pane.sel.isNotEmpty ? _itemMenu(f, _menuAt, ctl.pane) : _backgroundMenu(_menuAt, ctl.pane)).whenComplete(() {}));
    engine.settings.rightClick = was;
  });

  /// The new Windows 11 menu. Windows doesn't let other apps show the real one, so this has
  /// its usual entries; its own "Show more options" opens Explorer's real menu.
  Future<void> _win11Menu(Offset at, List<FsItem> sel) async {
    final it = sel.first, single = sel.length == 1, paths = [for (final x in sel) x.path];
    final apps = single ? await _appsSoon(it) : const <AppRef>[];
    if (!mounted) return;
    await showFmMenu(context, at, title: 'Windows 11', quick: _quickRow(it, single), [
      MenuSpec('Open', icon: Icons.open_in_new_rounded, shortcut: 'Enter', onTap: ctl.openSelected),
      if (single && !it.isDir) _openWith(it.path, apps),
      if (single && it.isDir) MenuSpec('Open in new tab', icon: Icons.tab_rounded, onTap: () => ctl.newTab(Loc.dir(it.path))),
      if (single && !it.isDir && isArchiveName(it.name)) MenuSpec('Extract all…', icon: Icons.unarchive_rounded, onTap: () => extractAll(it.path)),
      _compressTo(paths),
      MenuSpec('Copy as path', icon: Icons.link_rounded, onTap: copyPath),
      MenuSpec('Properties', icon: Icons.info_outline_rounded, onTap: () => systemProperties(sel)),
      const MenuSpec.divider(),
      _backToApp,
      MenuSpec('Show more options', icon: Icons.more_horiz_rounded, onTap: () => _explorerMenu(at, paths, null)),
    ]);
  }

  /// Dolphin's or Files' actions, with the service menus and scripts that are installed.
  Future<void> _linuxMenu(Offset at, List<FsItem> sel, Desk d) async {
    final paths = [for (final x in sel) x.path], single = sel.length == 1, it = sel.firstOrNull;
    final apps = single ? await _appsSoon(it!) : const <AppRef>[];
    final own = await desktopActions(paths, d).timeout(const Duration(seconds: 1), onTimeout: () => const []).catchError((_) => const <DesktopAction>[]);
    if (!mounted) return;
    final kde = d == Desk.kde;
    final groups = <String, List<DesktopAction>>{};
    for (final a in own) {
      (groups[a.group ?? 'Actions'] ??= []).add(a);
    }
    MenuSpec act(DesktopAction a) => MenuSpec(a.name, onTap: () async {
      if (!await a.run()) ctl.say('“${a.name}” couldn’t be started.', error: true);
    });
    final props = MenuSpec('Properties', icon: Icons.info_outline_rounded, onTap: () => systemProperties(sel.isEmpty ? null : sel));
    final name = kde ? 'Dolphin' : d == Desk.gnome ? 'Files' : 'your file manager';
    await showFmMenu(
      context,
      at,
      title: '${d.label} menu',
      it == null
          ? [
              MenuSpec('Create folder…', icon: Icons.create_new_folder_outlined, onTap: ctl.newFolder),
              MenuSpec('Paste', icon: Icons.content_paste_rounded, onTap: ctl.canPaste ? () => ctl.paste() : null),
              MenuSpec('Select all', onTap: ctl.selectAll),
              const MenuSpec.divider(),
              MenuSpec('Open terminal here', icon: Icons.terminal_rounded, onTap: terminal),
              MenuSpec('Show in $name', icon: Icons.launch_rounded, onTap: () => Sys.openFolder(ctl.here!)),
              const MenuSpec.divider(),
              props,
              _backToApp,
            ]
          : [
              if (!kde || it.isDir) MenuSpec('Open', icon: Icons.open_in_new_rounded, onTap: ctl.openSelected),
              if (single && !it.isDir) _openWith(it.path, apps),
              const MenuSpec.divider(),
              MenuSpec('Cut', icon: Icons.content_cut_rounded, onTap: () => ctl.copySel(cut: true)),
              MenuSpec('Copy', icon: Icons.content_copy_rounded, onTap: () => ctl.copySel()),
              if (kde) MenuSpec('Copy location', icon: Icons.link_rounded, onTap: copyPath),
              if (!kde) ...[MenuSpec('Move to…', onTap: () => _toFolder(move: true)), MenuSpec('Copy to…', onTap: () => _toFolder(move: false))],
              MenuSpec('Rename…', icon: Icons.edit_rounded, onTap: single ? () => ctl.startRename(it.path) : null),
              MenuSpec('Move to $trashName', icon: Icons.delete_outline_rounded, onTap: ctl.trashSel),
              const MenuSpec.divider(),
              if (single && !it.isDir && isArchiveName(it.name)) MenuSpec('Extract', icon: Icons.unarchive_rounded, onTap: () => extractAll(it.path)),
              kde ? _compressTo(paths) : MenuSpec('Compress…', icon: Icons.folder_zip_outlined, onTap: compress),
              for (final g in groups.entries)
                if (g.value.length == 1 && g.key != 'Scripts') act(g.value.single) else MenuSpec(g.key, icon: Icons.bolt_rounded, sub: [for (final a in g.value) act(a)]),
              if (engine.settings.feature('send')) MenuSpec('Send with FluidFiles', icon: Icons.ios_share_rounded, onTap: share),
              MenuSpec('Show in $name', icon: Icons.launch_rounded, onTap: () => showInSystem(it.path)),
              const MenuSpec.divider(),
              props,
              _backToApp,
            ],
    );
  }

  Future<void> _androidMenu(Offset at, List<FsItem> sel) async {
    final it = sel.firstOrNull;
    await showFmMenu(context, at, title: 'Android', [
      if (it != null) ...[
        MenuSpec('Share', icon: Icons.share_rounded, onTap: () => systemShare([for (final x in sel) if (!x.isDir) x.path])),
        if (sel.length == 1 && !it.isDir) MenuSpec('Open with…', icon: Icons.apps_rounded, onTap: () => SystemApps.instance.chooser(it.path)),
      ],
      MenuSpec('Open in Files', icon: Icons.launch_rounded, onTap: () => Sys.openFolder(it != null && it.isDir ? it.path : ctl.here ?? ctl.home)),
      MenuSpec('Details', icon: Icons.info_outline_rounded, onTap: () => showProps(sel.isEmpty ? null : sel)),
      const MenuSpec.divider(),
      _backToApp,
    ]);
  }

  /// Finder's entries in a native macOS menu.
  Future<void> _finderMenu(Offset at, List<FsItem> sel) async {
    final it = sel.firstOrNull, single = sel.length == 1, paths = [for (final x in sel) x.path];
    final apps = single ? await _appsSoon(it!) : const <AppRef>[];
    if (!mounted) return;
    final what = it == null ? '' : single ? '“${it.name}”' : '${sel.length} items';
    final picked = await macMenu(
      it == null
          ? [
              const NativeItem('newfolder', 'New Folder'),
              const NativeItem.line(),
              const NativeItem('info', 'Get Info'),
              const NativeItem.line(),
              NativeItem('paste', 'Paste Item', enabled: ctl.canPaste),
              const NativeItem('reveal', 'Show in Finder'),
              const NativeItem('app', 'FluidFiles Menu'),
            ]
          : [
              const NativeItem('open', 'Open'),
              if (apps.isNotEmpty) NativeItem('with', 'Open With', sub: [for (final (i, a) in apps.indexed) NativeItem('app:$i', '${a.name}${i == 0 ? ' (default)' : ''}')]),
              const NativeItem.line(),
              NativeItem('trash', 'Move to $trashName'),
              const NativeItem.line(),
              const NativeItem('info', 'Get Info'),
              NativeItem('rename', 'Rename', enabled: single),
              NativeItem('compress', 'Compress $what'),
              const NativeItem('duplicate', 'Duplicate'),
              const NativeItem.line(),
              NativeItem('copy', 'Copy $what'),
              const NativeItem('share', 'Share…'),
              const NativeItem.line(),
              const NativeItem('reveal', 'Show in Finder'),
              const NativeItem('app', 'FluidFiles Menu'),
            ],
      at.dx,
      at.dy,
    );
    if (picked == null || !mounted) return;
    switch (picked) {
      case 'open':
        ctl.openSelected();
      case 'trash':
        await ctl.trashSel();
      case 'info':
        await systemProperties(sel.isEmpty ? null : sel);
      case 'rename':
        ctl.startRename(it!.path);
      case 'compress':
        compress();
      case 'duplicate':
        await ctl.transfer(paths, p.dirname(paths.first), move: false);
      case 'copy':
        ctl.copySel();
      case 'share':
        await systemShare(paths, x: at.dx, y: at.dy);
      case 'reveal':
        it == null ? await Sys.openFolder(ctl.here!) : await showInSystem(it.path);
      case 'newfolder':
        await ctl.newFolder();
      case 'paste':
        await ctl.paste();
      case 'app':
        _backToApp.onTap!();
      default:
        final i = int.tryParse(picked.replaceFirst('app:', ''));
        if (i != null && i < apps.length) await openIn(it!.path, apps[i]);
    }
  }
}
