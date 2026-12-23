part of 'fm_shell.dart';

/// Cloud folders in the file manager: what's online-only shows with the rest, and is fetched,
/// renamed or deleted in the cloud when it has to be.
extension FmCloud on FileManagerState {
  void _initCloud() {
    ctl
      ..onlineIn = _onlineIn
      ..fetchFirst = _fetchFirst
      ..deleteOnline = _deleteOnline
      ..renameOnline = _renameOnline
      ..nameOf = _cloudName;
    cloud.addListener(_onCloud);
    BackupMoved.go = () => openCloud();
  }

  bool get _showCloud => engine.settings.feature('cloud');

  /// The Cloud and backup page has something to show.
  bool get _cloudPage => _showCloud || _showBackup;

  String? _cloudName(String path) {
    final at = cloud.accounts.isEmpty ? null : cloud.find(path);
    return at != null && at.$2.isEmpty ? '${at.$1.account.name} · ${at.$1.account.email}' : null;
  }

  List<FsItem> _onlineIn(String dir) {
    if (cloud.accounts.isEmpty || cloud.find(dir) == null) return const [];
    final last = _visited[dir], now = DateTime.now();
    if (last == null || now.difference(last) > const Duration(seconds: 20)) {
      _visited[dir] = now;
      unawaited(cloud.visit(dir));
    }
    return [for (final (name, size, modified) in cloud.onlineIn(dir)) FsItem(path: p.join(dir, name), name: name, isDir: false, size: size, modified: modified, online: true)];
  }

  /// Something changed: folders that show it load again, and only those.
  void _onCloud() {
    _cloudTick++;
    if (!mounted) return;
    for (final t in ctl.tabs) {
      for (final pn in t.panes) {
        final dir = pn.loc.isDir ? pn.loc.path : null;
        if (dir == null || cloud.find(dir) == null) continue;
        final now = Object.hashAll([for (final (n, s, m) in cloud.onlineIn(dir)) Object.hash(n, s, m)]);
        if (_cloudSeen[pn] == now) continue;
        final first = _cloudSeen[pn] == null;
        _cloudSeen[pn] = now;
        if (!first || pn.all.where((i) => i.online).length != cloud.onlineIn(dir).length) ctl.load(pn, keepSel: true);
      }
    }
    _redraw();
  }

  bool _hasOnline(List<String> paths) => paths.any((x) {
    final at = cloud.find(x);
    return at != null && at.$1.onlineUnder(at.$2).isNotEmpty;
  });

  Future<bool> _fetchFirst(List<String> paths) async {
    if (cloud.accounts.isEmpty) return true;
    final inside = [for (final x in paths) if (cloud.find(x) != null) x];
    // A folder may hold things nobody asked the cloud about yet.
    if (inside.isEmpty || !_hasOnline(inside) && !inside.any(FileSystemEntity.isDirectorySync)) return true;
    try {
      if (_hasOnline(inside)) ctl.say(inside.length == 1 ? 'Getting “${p.basename(inside.first)}” from the cloud…' : 'Getting ${inside.length} items from the cloud…');
      await cloud.fetch(inside);
      return true;
    } on CloudCanceled {
      ctl.say('Canceled.');
    } on CloudError catch (e) {
      ctl.say(e.message, error: true);
    } catch (_) {
      ctl.say('It couldn’t be fetched from the cloud.', error: true);
    }
    return false;
  }

  Future<List<String>?> _deleteOnline(List<String> paths) async {
    if (cloud.accounts.isEmpty) return paths;
    if (paths.any((x) => cloud.find(x)?.$2.isEmpty ?? false)) {
      ctl.say('That’s a whole cloud account. Sign out of it in Cloud and backup instead.', error: true);
      return null;
    }
    final there = [for (final x in paths) if (_hasOnline([x])) x];
    if (there.isEmpty) return paths;
    final (sync, _) = cloud.find(there.first)!;
    if (!mounted || !await askDeleteOnline(context, there.length, sync.account)) return null;
    try {
      for (final x in there) {
        final (s, rel) = cloud.find(x)!;
        await s.deleteThere(rel);
      }
    } on CloudError catch (e) {
      ctl.say(e.message, error: true);
      return null;
    }
    ctl.say(there.length == 1 ? 'Deleted “${p.basename(there.first)}” from the cloud' : 'Deleted ${there.length} items from the cloud');
    return [for (final x in paths) if (FileSystemEntity.typeSync(x) != FileSystemEntityType.notFound) x];
  }

  Future<void> _renameOnline(String from, String to, {required bool local}) async {
    final a = cloud.accounts.isEmpty ? null : cloud.find(from), b = a == null ? null : cloud.find(to);
    if (a == null || b == null || a.$1 != b.$1) return;
    try {
      await a.$1.renamed(a.$2, b.$2);
    } on CloudError catch (e) {
      // A file that's here goes up under its new name by itself; others didn't change.
      if (!local) throw FileOpError(e.message);
    }
    cloud.changed();
  }

  void _cloudFlyout() {
    final box = _cloudKey.currentContext?.findRenderObject() as RenderBox?;
    final at = box?.localToGlobal(Offset(box.size.width, box.size.height + 4)) ?? Offset.zero;
    showFmPopover(context, at, width: 370, (c) {
      void close(VoidCallback f) {
        Navigator.of(c).pop();
        f();
      }

      return CloudFlyout(
        onAll: () => close(openCloud),
        onSettings: () => close(() => openCloud('set')),
        onAccount: (a) => close(() => ctl.go(Loc.dir(a.root))),
        onShow: (j) => close(() => _showJob(j)),
      );
    });
  }

  Future<void> _showJob(CloudJob j) async {
    final s = cloud.syncOf(j.account);
    if (s != null) await _reveal(s.abs(j.rel));
  }

  Future<void> _free(List<FsItem> items) async {
    var n = 0, kept = 0;
    for (final it in items) {
      final at = cloud.find(it.path);
      if (at == null) continue;
      final (s, rel) = at;
      final files = [for (final e in s.index.entries) if (!e.value.dir && e.value.local && (e.key == rel || e.key.startsWith('$rel/'))) e.key];
      for (final f in files) {
        try {
          await s.free(f) ? n++ : kept++;
        } on CloudError catch (e) {
          return ctl.say(e.message, error: true);
        }
      }
    }
    cloud.changed();
    ctl
      ..reloadAll()
      ..say(n == 0 ? 'Nothing was freed: ${kept == 0 ? 'it’s online-only already' : 'the cloud doesn’t have the newest version yet'}.' : '${n == 1 ? '1 file is' : '$n files are'} online-only now${kept > 0 ? ', $kept still have to upload' : ''}');
  }

  Future<void> _web(FsItem it, {required bool link}) async {
    final (s, rel) = cloud.find(it.path)!;
    final e = s.index[rel];
    if (e == null) return ctl.say('It’s not in the cloud yet.', error: true);
    try {
      final prov = await s.provider(), at = s.remotePath(rel, e);
      final u = link ? await prov.shareLink(at) : await prov.webPage(at, dir: e.dir);
      if (link) {
        await Clipboard.setData(ClipboardData(text: '$u'));
        ctl.say(s.account.kind == CloudKind.s3 ? 'Copied a link that works for 7 days' : 'Copied a link. Everyone who has it can see the file.');
      } else {
        await launchUrl(u);
      }
    } on CloudError catch (e) {
      ctl.say(e.message, error: true);
    }
  }

  /// What the right-click menu has for things in a cloud folder.
  List<MenuSpec> _cloudItems(FsItem it) {
    final at = cloud.accounts.isEmpty ? null : cloud.find(it.path);
    if (at == null || at.$2.isEmpty) return const [];
    final (s, rel) = at;
    final sel = _sel.isEmpty ? [it] : _sel, one = sel.length == 1, state = s.stateOf(rel);
    final k = s.account.kind;
    final shares = k != CloudKind.sftp && (k != CloudKind.webdav || s.account.at['url']!.contains('/remote.php/'));
    final web = s.index[rel]?.webOnly ?? false;
    return [
      const MenuSpec.divider(),
      if (state != CloudState.pinned && !web)
        MenuSpec(
          'Always keep on this device',
          icon: Icons.download_for_offline_outlined,
          onTap: () {
            for (final x in sel) {
              if (cloud.find(x.path) case (final s, final r)?) s.pin(r);
            }
            cloud.changed();
          },
        ),
      if (!it.online && s.account.mode == KeepMode.opened) MenuSpec('Free up space', icon: Icons.cloud_outlined, onTap: () => _free(sel)),
      if (one && shares && !(it.isDir && k == CloudKind.s3)) MenuSpec('Copy share link', icon: Icons.link_rounded, onTap: () => _web(it, link: true)),
      if (one && shares && k != CloudKind.s3) MenuSpec('Open in browser', icon: Icons.open_in_browser_rounded, onTap: () => _web(it, link: false)),
    ];
  }

  /// The menu of a file that's only in the cloud.
  Future<void> _onlineMenu(FsItem it, Offset at) {
    final (s, rel) = cloud.find(it.path)!;
    return showFmMenu(
      context,
      at,
      quick: [
        QuickSpec(Icons.content_cut_rounded, 'Cut', () => ctl.copySel(cut: true)),
        QuickSpec(Icons.content_copy_rounded, 'Copy', () => ctl.copySel()),
        QuickSpec(Icons.edit_rounded, 'Rename', _sel.length <= 1 ? () => ctl.startRename(it.path) : null),
        QuickSpec(Icons.delete_outline_rounded, 'Delete from the cloud', ctl.trashSel),
      ],
      [
        MenuSpec('Open', icon: Icons.open_in_new_rounded, shortcut: 'Enter', onTap: ctl.openSelected),
        MenuSpec('Download now', icon: Icons.download_rounded, onTap: () => _fetchFirst(ctl.selection)),
        MenuSpec('Copy to…', icon: Icons.file_copy_outlined, onTap: () => _toFolder(move: false)),
        MenuSpec('Move to…', icon: Icons.drive_file_move_outlined, onTap: () => _toFolder(move: true)),
        ..._cloudItems(it),
        const MenuSpec.divider(),
        MenuSpec('Properties', icon: Icons.info_outline_rounded, shortcut: _k('props'), onTap: () => _onlineProps(it, s, rel)),
      ],
    );
  }

  Future<void> _onlineProps(FsItem it, AccountSync s, String rel) => showOnlineInfo(context, name: it.name, size: it.size, modified: it.modified, account: s.account, where: it.parent, state: s.stateOf(rel) ?? CloudState.online);

  Future<void> _accountMenu(CloudAccount a, Offset at) => showFmMenu(context, at, [
    MenuSpec('Open', icon: Icons.folder_open_rounded, onTap: () => ctl.go(Loc.dir(a.root))),
    MenuSpec('Open in new tab', icon: Icons.tab_rounded, onTap: () => ctl.newTab(Loc.dir(a.root))),
    MenuSpec('Sync now', icon: Icons.sync_rounded, onTap: () => unawaited(cloud.syncNow(a.id))),
    MenuSpec(
      a.paused ? 'Resume' : 'Pause',
      icon: a.paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
      onTap: () {
        a.paused = !a.paused;
        unawaited(cloud.save());
      },
    ),
    const MenuSpec.divider(),
    MenuSpec('Account settings', icon: Icons.tune_rounded, onTap: () => openCloud('acct:${a.id}')),
  ]);
}
