import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../cloud/service.dart';
import '../../core/names.dart';
import '../../core/store.dart';
import '../../files/drives.dart';
import '../../files/netplaces.dart';
import '../layout.dart';
import '../widgets.dart' show deviceIcon;
import '../window.dart';
import '../../files/trash.dart';
import 'controller.dart';
import 'fm_cloud.dart';
import 'fm_drag.dart';
import 'fm_drives.dart';
import 'fm_theme.dart';
import 'fm_tree.dart';
import 'fm_widgets.dart';

/// What the sidebar asks the window to do.
abstract class SidebarHost {
  FmController get ctl;
  Future<void> dropPaths(List<String> paths, String dir);
  Future<void> dropOnTrash(List<String> paths);
  Future<void> dropOnDevice(List<String> paths, Peer peer);
  void dropOnNearby(List<String> paths);

  /// The menu of a place that is a folder (or the Trash).
  void placeMenu(Loc l, Offset at);
  DriveWatcher get drives;
  List<NetPlace> get places;
  Future<void> openDrive(Drive d);
  Future<void> ejectDrive(Drive d);
  Future<void> unmountDrive(Drive d);
  void driveMenuAt(Drive d, Offset at);
  void addDrive();
  Future<void> openPlace(NetPlace pl);
  void networkMenu(NetPlace pl, Offset at);
  void cloudMenu(CloudAccount a, Offset at);
  void openCloud([String? view]);

  /// Hides the sidebar; the toolbar brings it back.
  void toggleSidebar();
}

IconData driveIcon(DriveKind k) => switch (k) {
  DriveKind.system || DriveKind.disk => Icons.storage_rounded,
  DriveKind.usb => Icons.usb_rounded,
  DriveKind.card => Icons.sd_card_rounded,
  DriveKind.phone => Icons.smartphone_rounded,
  DriveKind.network => Icons.lan_rounded,
  DriveKind.folder => Icons.folder_special_rounded,
  DriveKind.image || DriveKind.disc => Icons.album_rounded,
};

/// The places on the left: Favourites, Devices, Drives and Network, then Trash and Settings.
/// It floats beside the files, with the window's buttons in its top row. As an icon rail ([rail]) only the icons show, with names in tooltips; in the phone layout
/// ([drawer]) it slides in with taller rows.
class FmSidebar extends StatelessWidget {
  final SidebarHost host;
  final bool rail, drawer;
  const FmSidebar({super.key, required this.host, this.rail = false, this.drawer = false});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = host.ctl;
    final fit = context.fit;
    final cur = ctl.pane.loc;
    final d = ctl.dirs;
    _Item pinned(String path) => _Item(
      label: ctl.locName(Loc.dir(path)),
      icon: Icons.folder_rounded,
      rail: rail,
      big: drawer,
      current: cur == Loc.dir(path),
      onTap: () => ctl.go(Loc.dir(path)),
      onMenu: (at) => host.placeMenu(Loc.dir(path), at),
      onDrop: (paths) => host.dropPaths(paths, path),
      dropKey: path,
    );
    Widget head(String t, {Widget? trail}) => rail ? Divider(height: 13, indent: 10, endIndent: 10, color: c.line) : _Head(t, trail: trail);
    _Item place(Loc l, String label, IconData icon) => _Item(
      label: label,
      icon: icon,
      rail: rail,
      big: drawer,
      current: cur == l || cur.isArc && l.isDir && p.equals(p.dirname(cur.path!), l.path!),
      onTap: () => ctl.go(l),
      onMenu: l.isDir || l.kind == 'trash' ? (at) => host.placeMenu(l, at) : null,
      onDrop: l.isDir ? (paths) => host.dropPaths(paths, l.path!) : null,
      dropKey: l.isDir ? l.path : null,
    );
    final received = _receivedFolder(d);
    final peers = engine.linked;
    final drives = host.drives;
    final send = engine.settings.feature('send');
    final hide = engine.settings.theme.hidden;
    final accounts = engine.settings.feature('cloud'), backup = engine.settings.feature('backup');
    final corner = BorderRadius.circular(14);
    return Container(
      width: drawer
          ? null
          : rail
          ? Breakpoints.railWidth
          : fit.large
          ? Breakpoints.sidebarWide
          : Breakpoints.sidebarWidth,
      margin: drawer ? null : EdgeInsets.fromLTRB(fit.short ? 6 : Breakpoints.sideGap, fit.short ? 6 : Breakpoints.sideGap, 0, fit.short ? 6 : Breakpoints.sideGap),
      decoration: BoxDecoration(
        // A breath of the accent at the top, as if light came through.
        gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.alphaBlend(c.acc.withValues(alpha: .05), c.side), c.side], stops: const [0, .4]),
        borderRadius: drawer ? null : corner,
        border: drawer ? Border(right: BorderSide(color: c.line)) : Border.all(color: c.line),
        boxShadow: drawer ? null : [BoxShadow(color: Colors.black.withValues(alpha: c.light ? .06 : .22), blurRadius: 10, offset: const Offset(0, 2))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!drawer)
            _SideTop(host: host, rail: rail)
          else if (ctl.tree)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
              child: Wrap(spacing: 6, children: [FmChip('Places', onTap: () => ctl.setTree(false)), const FmChip('Folders', on: true)]),
            ),
          Expanded(
            child: ctl.tree && !rail ? FolderTree(ctl: ctl, onDrop: host.dropPaths, onMenu: host.placeMenu, big: drawer) : ListView(
              key: const PageStorageKey('fm-sidebar'),
              padding: EdgeInsets.fromLTRB(10, drawer ? 10 : 0, 10, 12),
              children: [
                if (!hide.contains('fav')) ...[
                // Folders dropped on the heading become favourites.
                if (!rail)
                  FmDropTarget(
                    accepts: (d) => d.external && d.paths.isEmpty || d.paths.any((x) => !ctl.isPinned(x) && FileSystemEntity.isDirectorySync(x)),
                    onDrop: (d) => ctl.pin(d.paths),
                    builder: (context, dropping) => DecoratedBox(
                      decoration: BoxDecoration(color: dropping ? c.drop : null, borderRadius: BorderRadius.circular(9)),
                      child: head('Favourites'),
                    ),
                  ),
                place(const Loc.recent(), 'Recent', Icons.schedule_rounded),
                place(Loc.dir(ctl.home), ctl.locName(Loc.dir(ctl.home)), Platform.isAndroid ? Icons.smartphone_rounded : Icons.home_rounded),
                for (final (k, label, icon) in const [
                  ('desktop', 'Desktop', Icons.desktop_windows_rounded),
                  ('camera', 'Camera', Icons.photo_camera_rounded),
                  ('documents', 'Documents', Icons.description_rounded),
                  ('downloads', 'Downloads', Icons.download_rounded),
                  ('pictures', 'Pictures', Icons.image_rounded),
                  ('music', 'Music', Icons.music_note_rounded),
                  ('videos', 'Videos', Icons.movie_rounded),
                ])
                  if (d[k] != null && Directory(d[k]!).existsSync()) place(Loc.dir(d[k]!), label, icon),
                for (final x in ctl.pins) pinned(x),
                if (received != null) place(Loc.dir(received), 'Received', Icons.download_done_rounded),
                ],
                if (ctl.savedSearches.isNotEmpty) ...[
                  head('Smart folders'),
                  for (final s in ctl.savedSearches)
                    _Item(
                      label: '${s['name']}',
                      icon: Icons.saved_search_rounded,
                      rail: rail,
                      big: drawer,
                      current: false,
                      onTap: () => ctl.openSearch(s),
                      onMenu: (at) => showFmMenu(context, at, [MenuSpec('Open', icon: Icons.open_in_new_rounded, onTap: () => ctl.openSearch(s)), MenuSpec('Remove', icon: Icons.close_rounded, onTap: () => ctl.forgetSearch(s))]),
                    ),
                ],
                if (!hide.contains('devices')) ...[
                if (send || peers.isNotEmpty) head('Devices'),
                if (send)
                  _Item(
                    label: 'Nearby',
                    icon: Icons.cell_tower_rounded,
                    rail: rail,
                    big: drawer,
                    current: cur == const Loc.app('nearby'),
                    onTap: () => ctl.go(const Loc.app('nearby')),
                    onDrop: (paths) async => host.dropOnNearby(paths),
                  ),
                for (final peer in peers)
                  _Item(
                    label: peer.name,
                    icon: deviceIcon(peer.kind, peer.os),
                    rail: rail,
                    big: drawer,
                    current: cur == Loc.app('device:${peer.id}'),
                    dim: !engine.isOnline(peer.id),
                    tooltip: engine.isOnline(peer.id) ? '${peer.name} · online. Drop files here to send them.' : '${peer.name} · offline',
                    trail: engine.isOnline(peer.id) ? _Dot(c.ok) : null,
                    onTap: () => ctl.go(Loc.app('device:${peer.id}')),
                    onDrop: send ? (paths) => host.dropOnDevice(paths, peer) : null,
                  ),
                ],
                if (!hide.contains('cloud') && (accounts || backup)) ..._cloud(context, head, cur),
                if (!hide.contains('drives')) ...[
                head('Drives', trail: _Refresh(busy: drives.scanning, onTap: () => drives.refresh())),
                place(const Loc.app('pc'), 'This ${engine.kind}', Platform.isAndroid ? Icons.phone_android_rounded : Icons.computer_rounded),
                for (final dr in drives.drives)
                  _Item(
                    label: dr.name,
                    icon: driveIcons[dr.icon] ?? driveIcon(dr.kind),
                    rail: rail,
                    big: drawer,
                    dim: !dr.mounted,
                    current: dr.mounted && cur == Loc.dir(dr.path),
                    tooltip: !dr.mounted
                        ? '${dr.name}: ${driveNote(dr)}. Click to ${dr.locked ? 'unlock' : 'open'} it.'
                        : dr.total > 0 && dr.free >= 0
                        ? '${dr.name}: ${_gb(dr.free)} free of ${_gb(dr.total)}'
                        : dr.name,
                    below: dr.mounted && dr.total > 0 && dr.free >= 0 && !rail && !fit.short ? _Capacity(dr.usedFraction) : null,
                    trail: dr.locked
                        ? _Small(Icons.lock_outline_rounded, 'Unlock ${dr.name}', () => host.openDrive(dr))
                        : !dr.mounted && dr.kind != DriveKind.folder && dr.kind != DriveKind.network && dr.kind != DriveKind.disc
                        ? _Small(Icons.play_circle_outline_rounded, 'Mount ${dr.name}', () => host.openDrive(dr))
                        : dr.canUnmount
                        ? _Small(Icons.eject_rounded, 'Unmount ${dr.name}', () => host.unmountDrive(dr))
                        : dr.removable && dr.mounted && !Platform.isAndroid
                        ? _Small(Icons.eject_rounded, 'Eject ${dr.name}', () => host.ejectDrive(dr))
                        : null,
                    onTap: () => host.openDrive(dr),
                    onMenu: (at) => host.driveMenuAt(dr, at),
                    onDrop: dr.mounted ? (paths) => host.dropPaths(paths, dr.path) : null,
                    dropKey: dr.mounted ? dr.path : null,
                  ),
                _Item(label: 'Add drive…', icon: Icons.add_rounded, rail: rail, big: drawer, current: false, onTap: host.addDrive),
                ],
                if (!hide.contains('network')) ...[
                head('Network'),
                place(const Loc.app('network'), 'Network', Icons.lan_rounded),
                for (final pl in host.places)
                  _Item(
                    label: pl.name,
                    icon: Icons.folder_shared_rounded,
                    rail: rail,
                    big: drawer,
                    dim: pl.path == null,
                    current: pl.path != null && cur == Loc.dir(pl.path!),
                    tooltip: pl.path == null ? '${pl.name}: click to connect' : pl.url,
                    onTap: () => host.openPlace(pl),
                    onMenu: (at) => host.networkMenu(pl, at),
                    onDrop: pl.path == null ? null : (paths) => host.dropPaths(paths, pl.path!),
                    dropKey: pl.path,
                  ),
                ],
              ],
            ),
          ),
          Divider(height: 1, indent: 14, endIndent: 14, color: c.line),
          Padding(
            padding: EdgeInsets.fromLTRB(10, fit.short ? 3 : 7, 10, fit.short ? 3 : 9),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Item(
                  label: trashName,
                  icon: ctl.trashCount > 0 ? Icons.delete_rounded : Icons.delete_outline_rounded,
                  rail: rail,
                  big: drawer,
                  current: cur == const Loc.trash(),
                  onTap: () => ctl.go(const Loc.trash()),
                  onMenu: (at) => host.placeMenu(const Loc.trash(), at),
                  onDrop: host.dropOnTrash,
                  dropKey: 'trash',
                ),
                if (!drawer) place(const Loc.app('settings'), 'Settings', Icons.settings_rounded),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Cloud and backup: the page, then each account with its top folders.
  List<Widget> _cloud(BuildContext context, Widget Function(String t, {Widget? trail}) head, Loc cur) {
    final c = context.fm, ctl = host.ctl, u = UploadSum.now();
    final accounts = engine.settings.feature('cloud') ? cloud.accounts : const <CloudAccount>[];
    return [
      head('Cloud and backup'),
      _Item(
        label: 'Uploads and backup',
        icon: Icons.cloud_upload_outlined,
        rail: rail,
        big: drawer,
        current: cur == const Loc.app('cloud'),
        trail: u.live > 0
            ? _Count(u.live)
            : u.stuck > 0 || engine.settings.lastBackupError != null && engine.settings.backupPlaces.isNotEmpty
            ? _Dot(c.warn)
            : null,
        tooltip: u.title,
        onTap: () => host.openCloud(),
      ),
      for (final a in accounts) ...[
        _Item(
          label: a.name,
          icon: Icons.cloud_rounded,
          lead: CloudTile(a.kind, size: drawer ? 24 : 21),
          rail: rail,
          big: drawer,
          current: cur == Loc.dir(a.root),
          tooltip: '${a.kind.label} · ${a.email}${cloud.syncOf(a.id)?.problem == null ? '' : '\n${cloud.syncOf(a.id)!.problem!.message}'}',
          below: rail ? null : Text(a.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, height: 1.2, color: c.faint)),
          lines: 2,
          trail: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (cloud.syncOf(a.id)?.problem != null) Padding(padding: const EdgeInsets.only(right: 4), child: _Dot(c.warn)),
              _Small(a.unfolded ? Icons.expand_more_rounded : Icons.chevron_right_rounded, a.unfolded ? 'Fold ${a.name}' : 'Unfold ${a.name}', () {
                a.unfolded = !a.unfolded;
                cloud.save();
              }),
            ],
          ),
          onTap: () => ctl.go(Loc.dir(a.root)),
          onMenu: (at) => host.cloudMenu(a, at),
          onDrop: (paths) => host.dropPaths(paths, a.root),
          dropKey: a.root,
        ),
        if (a.unfolded && !rail)
          for (final f in _tops(a))
            Padding(
              padding: EdgeInsets.only(left: drawer ? 22 : 16),
              child: _Item(
                label: p.basename(f),
                icon: Icons.folder_outlined,
                rail: false,
                big: drawer,
                current: cur == Loc.dir(f),
                onTap: () => ctl.go(Loc.dir(f)),
                onMenu: (at) => host.placeMenu(Loc.dir(f), at),
                onDrop: (paths) => host.dropPaths(paths, f),
                dropKey: f,
              ),
            ),
      ],
      if (engine.settings.feature('cloud')) _Item(label: 'Add account', icon: Icons.add_rounded, rail: rail, big: drawer, current: false, onTap: () => showAddAccount(context, say: ctl.say)),
    ];
  }

  /// An account's top folders, the first dozen of them.
  static List<String> _tops(CloudAccount a) {
    final s = cloud.syncOf(a.id);
    if (s == null) return const [];
    final l = [for (final e in s.index.entries) if (e.value.dir && !e.key.contains('/') && !e.key.startsWith('.') && !a.ignores(e.key, dir: true)) e.key]..sort((x, y) => x.toLowerCase().compareTo(y.toLowerCase()));
    return [for (final n in l.take(12)) s.abs(n)];
  }

  String? _receivedFolder(Map<String, String> d) {
    final s = engine.settings;
    final dl = d['downloads'];
    final candidates = [if (s.save == 'one' && s.saveFolder != null) s.saveFolder!, if (dl != null) receivedFolder(dl), if (d['documents'] != null) receivedFolder(d['documents']!)];
    for (final x in candidates) {
      if (Directory(x).existsSync()) return x;
    }
    return null;
  }

  static String _gb(int b) => b >= 1 << 40 ? '${(b / (1 << 40)).toStringAsFixed(1)} TB' : '${(b / (1 << 30)).round()} GB';
}

/// The sidebar's top row: room for the window's buttons, folders as a tree, and hiding the sidebar.
class _SideTop extends StatelessWidget {
  final SidebarHost host;
  final bool rail;
  const _SideTop({required this.host, required this.rail});
  @override
  Widget build(BuildContext context) {
    final ctl = host.ctl, short = context.fit.short;
    return ListenableBuilder(
      listenable: AppWindow.instance,
      builder: (context, _) {
        final left = AppWindow.instance.room(engine.settings.theme.uiScale / 100).$1;
        if (rail) return WindowHandle(child: SizedBox(height: left > 0 ? (short ? 28 : 40) : 8));
        return WindowHandle(
          child: SizedBox(
            height: short ? 36 : 46,
            child: Row(
              children: [
                SizedBox(width: left),
                const Spacer(),
                TbButton(icon: Icons.account_tree_outlined, height: 30, pressed: ctl.tree, tooltip: ctl.tree ? 'Show places' : 'Show folders as a tree', onTap: () => ctl.setTree(!ctl.tree)),
                TbButton(icon: Icons.view_sidebar_outlined, mirror: true, height: 30, tooltip: 'Hide the sidebar', onTap: host.toggleSidebar),
                const SizedBox(width: 8),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Head extends StatelessWidget {
  final String text;
  final Widget? trail;
  const _Head(this.text, {this.trail});
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(9, context.fit.short ? 6 : 14, 4, 4),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.fm.faint, letterSpacing: .1),
          ),
        ),
        ?trail,
      ],
    ),
  );
}

/// A small button at the end of a sidebar row.
class _Small extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const _Small(this.icon, this.label, this.onTap);
  @override
  Widget build(BuildContext context) {
    final big = context.fit.compact;
    return Tooltip(
      message: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: SizedBox(
          width: big ? 42 : 26,
          height: big ? 42 : 26,
          child: Icon(icon, size: big ? 22 : 18, color: context.fm.mut, semanticLabel: label),
        ),
      ),
    );
  }
}

/// Looks for drives and network places again; turns while it looks.
class _Refresh extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;
  const _Refresh({required this.busy, required this.onTap});
  @override
  Widget build(BuildContext context) => busy
      ? Padding(
          padding: const EdgeInsets.all(5),
          child: SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 1.6, color: context.fm.mut)),
        )
      : _Small(Icons.refresh_rounded, 'Look for drives again', onTap);
}

class _Item extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool rail, current, dim, big;
  final Widget? trail, below, lead;
  final int lines;
  final String? tooltip;
  final VoidCallback onTap;
  final Future<void> Function(List<String> paths)? onDrop;
  final void Function(Offset at)? onMenu;
  final String? dropKey;
  const _Item({
    required this.label,
    required this.icon,
    required this.rail,
    required this.current,
    required this.onTap,
    this.dim = false,
    this.big = false,
    this.onMenu,
    this.trail,
    this.below,
    this.lead,
    this.lines = 1,
    this.tooltip,
    this.onDrop,
    this.dropKey,
  });

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    Widget tile(bool dropping) => Opacity(
      opacity: dim ? .45 : 1,
      child: Material(
        color: dropping ? c.drop : (current ? c.here : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(9),
          side: dropping ? BorderSide(color: c.selBorder) : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          onSecondaryTapUp: onMenu == null ? null : (d) => onMenu!(d.globalPosition),
          onLongPress: onMenu == null
              ? null
              : () {
                  final box = context.findRenderObject() as RenderBox?;
                  onMenu!(box?.localToGlobal(box.size.center(Offset.zero)) ?? Offset.zero);
                },
          borderRadius: BorderRadius.circular(9),
          hoverColor: c.hover,
          splashFactory: NoSplash.splashFactory,
          child: Container(
            height: context.tall(big ? 48 : rail ? (context.fit.short ? 34 : 42) : lines == 2 ? 48 : context.fit.short ? 30 : below == null ? 34 : 42),
            padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 9),
            child: rail
                ? Center(child: lead ?? Icon(icon, size: context.fit.short ? 22 : 24, color: c.acc))
                : Row(
                    children: [
                      lead ?? Icon(icon, size: big ? 24 : 21, color: c.acc),
                      SizedBox(width: big ? 13 : 10),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: big ? 16.5 : 15, height: 1.2, fontWeight: current ? FontWeight.w600 : FontWeight.w400, color: c.ink),
                            ),
                            if (below != null) Padding(padding: EdgeInsets.only(top: lines == 2 ? 1 : 3), child: below!),
                          ],
                        ),
                      ),
                      ?trail,
                    ],
                  ),
          ),
        ),
      ),
    );
    Widget w = onDrop == null
        ? tile(false)
        : FmDropTarget(
            dir: dropKey == 'trash' ? null : dropKey,
            accepts: (d) => dropKey == null || d.paths.every((x) => !p.equals(x, dropKey!) && !p.equals(p.dirname(x), dropKey!)),
            onDrop: (d) => onDrop!(d.paths),
            builder: (context, dropping) => tile(dropping),
          );
    w = Semantics(button: true, selected: current, label: label, child: w);
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: rail || tooltip != null ? Tooltip(message: tooltip ?? label, waitDuration: const Duration(milliseconds: 400), child: w) : w,
    );
  }
}

class _Count extends StatelessWidget {
  final int n;
  const _Count(this.n);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
    decoration: BoxDecoration(color: context.fm.sel, borderRadius: BorderRadius.circular(9)),
    child: Text(n > 999 ? '999+' : '$n', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.fm.ink)),
  );
}

class _Dot extends StatelessWidget {
  final Color color;
  const _Dot(this.color);
  @override
  Widget build(BuildContext context) => Container(
    width: 7,
    height: 7,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class _Capacity extends StatelessWidget {
  final double used;
  const _Capacity(this.used);
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 3,
        child: LinearProgressIndicator(value: used, backgroundColor: c.line, color: used > .9 ? c.warn : c.mut),
      ),
    );
  }
}
