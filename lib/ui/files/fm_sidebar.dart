import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/names.dart';
import '../../core/store.dart';
import '../widgets.dart' show deviceIcon;
import 'controller.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// What the sidebar asks the window to do with things dropped on it.
abstract class SidebarHost {
  FmController get ctl;
  Future<void> dropPaths(List<String> paths, String dir);
  Future<void> dropOnTrash(List<String> paths);
  Future<void> dropOnDevice(List<String> paths, Peer peer);
  void dropOnNearby(List<String> paths);
  int get activityCount;
  bool get backupWarning;
}

/// The places on the left: FluidFiles, Favourites, Devices, Drives, then Trash and Settings.
/// As an icon rail ([rail]) only the icons show, with names in tooltips.
class FmSidebar extends StatelessWidget {
  final SidebarHost host;
  final bool rail;
  const FmSidebar({super.key, required this.host, this.rail = false});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = host.ctl;
    final s = engine.settings;
    final cur = ctl.pane.loc;
    final d = ctl.dirs;
    Widget head(String t) => rail ? const SizedBox(height: 10) : _Head(t);
    Widget place(Loc l, String label, IconData icon, {Widget? trail, bool dim = false, String? tip, VoidCallback? onTap}) => _Item(
      label: label,
      icon: icon,
      rail: rail,
      current: cur == l,
      trail: trail,
      dim: dim,
      tooltip: tip,
      onTap: onTap ?? () => ctl.go(l),
      onDrop: l.isDir ? (paths) => host.dropPaths(paths, l.path!) : null,
      dropKey: l.isDir ? l.path : null,
    );
    final received = _receivedFolder(d);
    final count = host.activityCount;
    final peers = engine.linked;
    return Container(
      width: rail ? 58 : 212,
      decoration: BoxDecoration(
        color: c.side,
        border: Border(right: BorderSide(color: c.line)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              key: const PageStorageKey('fm-sidebar'),
              padding: const EdgeInsets.fromLTRB(6, 6, 6, 12),
              children: [
                head('FluidFiles'),
                if (s.feature('send'))
                  _Item(
                    label: 'Nearby',
                    icon: Icons.cell_tower_rounded,
                    rail: rail,
                    current: cur == const Loc.app('nearby'),
                    onTap: () => ctl.go(const Loc.app('nearby')),
                    onDrop: (paths) async => host.dropOnNearby(paths),
                  ),
                place(const Loc.app('activity'), 'Activity', Icons.swap_vert_rounded, trail: count > 0 ? _Badge('$count') : null),
                if (s.feature('backup')) place(const Loc.app('backup'), 'Backup', Icons.backup_rounded, trail: host.backupWarning ? _Dot(c.warn) : null),
                place(const Loc.app('devices'), 'Your devices', Icons.devices_rounded),
                if (s.feature('auto')) place(const Loc.app('auto'), 'Automations', Icons.bolt_rounded),
                head('Favourites'),
                if (Platform.isLinux) place(const Loc.recent(), 'Recent', Icons.schedule_rounded),
                place(Loc.dir(ctl.home), 'Home', Icons.home_rounded),
                for (final (k, label, icon) in const [
                  ('desktop', 'Desktop', Icons.desktop_windows_rounded),
                  ('documents', 'Documents', Icons.description_rounded),
                  ('downloads', 'Downloads', Icons.download_rounded),
                  ('pictures', 'Pictures', Icons.image_rounded),
                  ('music', 'Music', Icons.music_note_rounded),
                  ('videos', 'Videos', Icons.movie_rounded),
                ])
                  if (d[k] != null && Directory(d[k]!).existsSync()) place(Loc.dir(d[k]!), label, icon),
                if (received != null) place(Loc.dir(received), 'Received', Icons.download_done_rounded),
                if (peers.isNotEmpty) head('Devices'),
                for (final peer in peers)
                  _Item(
                    label: peer.name,
                    icon: deviceIcon(peer.kind, peer.os),
                    rail: rail,
                    current: cur == Loc.app('device:${peer.id}'),
                    dim: !engine.isOnline(peer.id),
                    tooltip: engine.isOnline(peer.id) ? '${peer.name} · online. Drop files here to send them.' : '${peer.name} · offline',
                    trail: engine.isOnline(peer.id) ? _Dot(c.ok) : null,
                    onTap: () => ctl.go(Loc.app('device:${peer.id}')),
                    onDrop: (paths) => host.dropOnDevice(paths, peer),
                  ),
                if (ctl.drives.isNotEmpty) head('Drives'),
                for (final dr in ctl.drives)
                  _Item(
                    label: dr.name,
                    icon: dr.removable ? Icons.usb_rounded : Icons.storage_rounded,
                    rail: rail,
                    current: cur == Loc.dir(dr.path),
                    tooltip: dr.total > 0 ? '${dr.name}: ${_gb(dr.free)} free of ${_gb(dr.total)}' : dr.name,
                    below: dr.total > 0 && !rail ? _Capacity(dr.usedFraction) : null,
                    onTap: () => ctl.go(Loc.dir(dr.path)),
                    onDrop: (paths) => host.dropPaths(paths, dr.path),
                    dropKey: dr.path,
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: c.line),
          Padding(
            padding: const EdgeInsets.fromLTRB(6, 6, 6, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Item(
                  label: 'Trash',
                  icon: ctl.trashCount > 0 ? Icons.delete_rounded : Icons.delete_outline_rounded,
                  rail: rail,
                  current: cur == const Loc.trash(),
                  onTap: () => ctl.go(const Loc.trash()),
                  onDrop: host.dropOnTrash,
                  dropKey: 'trash',
                ),
                place(const Loc.app('settings'), 'Settings', Icons.settings_rounded),
              ],
            ),
          ),
        ],
      ),
    );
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

class _Head extends StatelessWidget {
  final String text;
  const _Head(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
    child: Text(
      text,
      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: context.fm.faint, letterSpacing: .1),
    ),
  );
}

class _Item extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool rail, current, dim;
  final Widget? trail, below;
  final String? tooltip;
  final VoidCallback onTap;
  final Future<void> Function(List<String> paths)? onDrop;
  final String? dropKey;
  const _Item({
    required this.label,
    required this.icon,
    required this.rail,
    required this.current,
    required this.onTap,
    this.dim = false,
    this.trail,
    this.below,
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
        color: dropping ? c.drop : (current ? c.s2 : Colors.transparent),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: dropping ? BorderSide(color: c.selBorder) : BorderSide.none,
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(6),
          hoverColor: c.hover,
          splashFactory: NoSplash.splashFactory,
          child: Container(
            height: below == null ? 28 : 34,
            padding: EdgeInsets.symmetric(horizontal: rail ? 0 : 8),
            child: rail
                ? Center(child: Icon(icon, size: 18, color: current ? c.acc : c.mut))
                : Row(
                    children: [
                      Icon(icon, size: 17, color: current ? c.acc : c.mut),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: c.ink),
                            ),
                            if (below != null) Padding(padding: const EdgeInsets.only(top: 3), child: below!),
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
        : DragTarget<FmDrag>(
            onWillAcceptWithDetails: (d) => dropKey == null || d.data.paths.every((x) => !p.equals(x, dropKey!) && !p.equals(p.dirname(x), dropKey!)),
            onAcceptWithDetails: (d) => onDrop!(d.data.paths),
            builder: (context, cand, _) => tile(cand.isNotEmpty),
          );
    w = Semantics(button: true, selected: current, label: label, child: w);
    return Padding(
      padding: const EdgeInsets.only(bottom: 1),
      child: rail || tooltip != null ? Tooltip(message: tooltip ?? label, waitDuration: const Duration(milliseconds: 400), child: w) : w,
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  const _Badge(this.text);
  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 18),
    height: 16,
    padding: const EdgeInsets.symmetric(horizontal: 5),
    alignment: Alignment.center,
    decoration: BoxDecoration(color: context.fm.acc, borderRadius: BorderRadius.circular(8)),
    child: Text(
      text,
      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: Colors.white),
    ),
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
