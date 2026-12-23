import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/store.dart';
import '../../core/transfer.dart';
import '../../core/util.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/ops.dart';
import '../send.dart';
import '../layout.dart';
import '../settings.dart' show HistoryScreen;
import '../widgets.dart' show deviceIcon;
import 'fm_bars.dart';
import 'fm_icons.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Hosts one of the app's own screens (Backup, Settings...) inside the file manager, with its
/// own navigator so the screens it opens stay in this pane.
class HostedScreen extends StatelessWidget {
  final Widget root;
  final GlobalKey<NavigatorState> navKey;
  const HostedScreen({super.key, required this.root, required this.navKey});
  @override
  Widget build(BuildContext context) => HeroControllerScope.none(
    child: Navigator(
      key: navKey,
      onGenerateRoute: (s) => PageRouteBuilder(settings: s, pageBuilder: (_, _, _) => root, transitionDuration: Duration.zero),
    ),
  );
}

/// Nearby: a send list of files, then the devices to send them to.
class NearbyView extends StatelessWidget {
  final List<String> sendList;
  final void Function(List<String>) onChange;
  final GlobalKey<NavigatorState> navKey;
  const NearbyView({super.key, required this.sendList, required this.onChange, required this.navKey});

  Future<void> _add() async {
    final r = await FilePicker.pickFiles();
    final picked = [
      for (final f in r)
        if (f.path != null) f.path!,
    ];
    if (picked.isNotEmpty) onChange({...sendList, ...picked}.toList());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final tray = Container(
      margin: const EdgeInsets.fromLTRB(16, 14, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: sendList.isEmpty ? null : c.s1,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.line, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text(
                sendList.isEmpty ? 'Add files to send, or drop them here' : '${sendList.length} to send · pick a device below',
                style: TextStyle(fontSize: 12.5, color: c.ink, fontWeight: FontWeight.w500),
              ),
              Wrap(
                spacing: 6,
                children: [
                  if (sendList.isNotEmpty) FmBtn('Clear', onTap: () => onChange(const [])),
                  FmBtn('Add files', icon: Icons.add_rounded, primary: sendList.isEmpty, onTap: _add),
                ],
              ),
            ],
          ),
          if (sendList.isNotEmpty) ...[
            const SizedBox(height: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 84),
              child: SingleChildScrollView(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final x in sendList)
                      Container(
                        constraints: const BoxConstraints(minHeight: 26),
                        padding: const EdgeInsets.only(left: 6, right: 2),
                        decoration: BoxDecoration(
                          color: c.bg,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: c.line),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            FileIcon(FsItem(path: x, name: p.basename(x), isDir: false, size: 0, modified: DateTime(0)), size: 15),
                            const SizedBox(width: 6),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 180),
                              child: Text(
                                p.basename(x),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: c.ink),
                              ),
                            ),
                            InkWell(
                              onTap: () => onChange([...sendList]..remove(x)),
                              child: Padding(padding: const EdgeInsets.all(5), child: Icon(Icons.close_rounded, size: 14, color: c.faint, semanticLabel: 'Remove')),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
    return LayoutBuilder(
      builder: (context, box) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // In a short window the send list gives most of the height to the devices.
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: box.maxHeight * .45),
            child: SingleChildScrollView(child: tray),
          ),
          Expanded(
            child: HostedScreen(
              key: ValueKey(sendList.join('\n')),
              navKey: navKey,
              root: SendToScreen(paths: sendList.isEmpty ? null : sendList),
            ),
          ),
        ],
      ),
    );
  }
}

/// Every transfer: what's running now, then the history.
class ActivityView extends StatelessWidget {
  final FileOps ops;
  final GlobalKey<NavigatorState> navKey;
  const ActivityView({super.key, required this.ops, required this.navKey});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ops, engine]),
    builder: (context, _) {
      final t = engine.current;
      return LayoutBuilder(
        builder: (context, box) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ops.jobs.isNotEmpty || t != null && t.active)
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * .5),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (t != null && t.active) TransferRow(transfer: t),
                      JobsView(jobs: ops.jobs),
                    ],
                  ),
                ),
              ),
            Expanded(
              child: HostedScreen(navKey: navKey, root: const HistoryScreen()),
            ),
          ],
        ),
      );
    },
  );
}

/// The transfer that's running: what, how far, pause and cancel.
class TransferRow extends StatelessWidget {
  final Transfer transfer;
  const TransferRow({super.key, required this.transfer});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final t = transfer;
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        child: Row(
          children: [
            _Bullet(t.kind == 'backup' ? Icons.backup_rounded : t.outgoing ? Icons.north_east_rounded : Icons.south_west_rounded, c.acc),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.ink)),
                  Text(
                    '${t.outgoing ? 'To' : 'From'} ${t.peerName} · ${t.paused ? 'paused · ' : ''}${t.percent}% of ${fileSize(t.total)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11, color: c.mut),
                  ),
                  const SizedBox(height: 4),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(value: t.percent / 100, minHeight: 3, backgroundColor: c.line, color: c.acc),
                  ),
                ],
              ),
            ),
            if (t.outgoing) TbButton(icon: t.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: t.paused ? 'Resume' : 'Pause', height: 28, onTap: t.paused ? t.resume : t.pause),
            TbButton(icon: Icons.close_rounded, tooltip: 'Cancel', height: 28, onTap: () => engine.cancel(t)),
          ],
        ),
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  final IconData icon;
  final Color color;
  const _Bullet(this.icon, this.color);
  @override
  Widget build(BuildContext context) => Container(
    width: 30,
    height: 30,
    decoration: BoxDecoration(color: context.fm.s2, borderRadius: BorderRadius.circular(8)),
    child: Icon(icon, size: 17, color: color),
  );
}

/// What the transfers button opens: what's running, the last few, and Show all.
class TransfersPopover extends StatelessWidget {
  final FileOps ops;
  final VoidCallback onAll;
  const TransfersPopover({super.key, required this.ops, required this.onAll});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([ops, engine]),
    builder: (context, _) {
      final c = context.fm;
      final t = engine.current;
      final recent = engine.store.history.take(6).toList();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 8),
              Expanded(
                child: Text('Transfers', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.ink)),
              ),
              TextButton(
                onPressed: onAll,
                child: Text('Show all', style: TextStyle(fontSize: 12.5, color: c.acc)),
              ),
            ],
          ),
          if (t != null && t.active) TransferRow(transfer: t),
          if (ops.jobs.isNotEmpty) Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: JobsView(jobs: ops.jobs)),
          for (final e in recent)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  _Bullet(e.backup ? Icons.backup_rounded : e.outgoing ? Icons.north_east_rounded : Icons.south_west_rounded, e.status == 'failed' ? c.err : c.mut),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.ink)),
                        Text(
                          '${e.outgoing ? 'To' : 'From'} ${e.peerName} · ${e.status == 'failed' ? 'didn’t finish' : e.status == 'canceled' ? 'canceled' : fileSize(e.total)} · ${agoText(e.when)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: c.mut),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (recent.isEmpty && ops.jobs.isEmpty && !(t?.active ?? false))
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: Text('Nothing sent or received yet.', style: TextStyle(fontSize: 12.5, color: c.mut)),
            ),
        ],
      );
    },
  );
}

/// One linked device: send to it, back up to it. Browsing its files isn't built yet.
class DeviceView extends StatelessWidget {
  final String id;
  final List<String> selection;
  final void Function(List<String>) openNearby;
  const DeviceView({super.key, required this.id, required this.selection, required this.openNearby});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return ListenableBuilder(
      listenable: engine,
      builder: (context, _) {
        final Peer? peer = engine.store.peers[id];
        if (peer == null) {
          return Center(
            child: Text('This device isn’t linked any more.', style: TextStyle(color: c.mut)),
          );
        }
        final online = engine.isOnline(peer.id);
        return Center(
          child: SingleChildScrollView(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 460),
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(deviceIcon(peer.kind, peer.os), size: 64, color: online ? c.acc : c.mut),
                  const SizedBox(height: 10),
                  Text(
                    peer.name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    online ? '${peer.os} · online' : (peer.lastSeen == null ? '${peer.os} · offline' : 'Offline · last seen ${agoText(peer.lastSeen!)}'),
                    style: TextStyle(fontSize: 12.5, color: c.mut),
                  ),
                  const SizedBox(height: 18),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      FmBtn(
                        selection.isEmpty ? 'Send files…' : 'Send ${selection.length} selected',
                        icon: Icons.send_rounded,
                        primary: true,
                        onTap: !online
                            ? null
                            : () async {
                                if (selection.isNotEmpty) {
                                  await startSendPaths(context, peer, selection);
                                  return;
                                }
                                final r = await FilePicker.pickFiles();
                                final picked = [
                                  for (final f in r)
                                    if (f.path != null) f.path!,
                                ];
                                if (picked.isNotEmpty && context.mounted) await startSendPaths(context, peer, picked);
                              },
                      ),
                      FmBtn('Open Nearby', icon: Icons.cell_tower_rounded, onTap: () => openNearby(selection)),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A page of the app inside the window: a title with buttons, then its content, at a readable
/// width. The buttons go under the title when they don't fit beside it.
class FmPage extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  final List<Widget> children;
  final double maxWidth;
  const FmPage({super.key, required this.title, this.actions = const [], required this.children, this.maxWidth = 980});
  @override
  Widget build(BuildContext context) => ListView(
    key: PageStorageKey('page-$title'),
    padding: EdgeInsets.fromLTRB(context.fit.compact ? 12 : 18, context.fit.short ? 8 : 14, context.fit.compact ? 12 : 18, 24),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 8,
                children: [
                  Text(title, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: context.fm.ink)),
                  Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
                ],
              ),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      ),
    ],
  );
}

/// A rounded surface on a page.
class FmCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const FmCard({super.key, required this.child, this.padding = const EdgeInsets.all(14)});
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: context.fm.s1,
      borderRadius: BorderRadius.circular(10),
      border: Border.all(color: context.fm.line),
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

/// Cards side by side, as many as fit.
class CardGrid extends StatelessWidget {
  final List<Widget> children;
  final double min;
  const CardGrid({super.key, required this.children, this.min = 300});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cols = ((box.maxWidth + 10) / (context.tall(min) + 10)).floor().clamp(1, 4), w = (box.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(spacing: 10, runSpacing: 10, children: [for (final x in children) SizedBox(width: w, child: x)]);
    },
  );
}

class PageHead extends StatelessWidget {
  final String text;
  const PageHead(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 16, 2, 7),
    child: Text(text, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: context.fm.ink)),
  );
}

class PageText extends StatelessWidget {
  final String text;
  const PageText(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Text(text, style: TextStyle(fontSize: 12.5, height: 1.4, color: context.fm.mut));
}
