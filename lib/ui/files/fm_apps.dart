import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/store.dart';
import '../../core/util.dart';
import '../../files/item.dart';
import '../../files/ops.dart';
import '../backup.dart';
import '../send.dart';
import '../settings.dart';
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
          Row(
            children: [
              Icon(Icons.send_rounded, size: 17, color: c.mut),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  sendList.isEmpty ? 'Add files to send, or drop them here' : '${sendList.length} to send · pick a device below',
                  style: TextStyle(fontSize: 12.5, color: c.ink, fontWeight: FontWeight.w500),
                ),
              ),
              FmBtn('Add files', icon: Icons.add_rounded, onTap: _add),
              if (sendList.isNotEmpty) ...[const SizedBox(width: 6), FmBtn('Clear', onTap: () => onChange(const []))],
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
                        height: 26,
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
                              child: Icon(Icons.close_rounded, size: 14, color: c.faint, semanticLabel: 'Remove'),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        tray,
        Expanded(
          child: HostedScreen(
            key: ValueKey(sendList.join('\n')),
            navKey: navKey,
            root: SendToScreen(paths: sendList.isEmpty ? null : sendList),
          ),
        ),
      ],
    );
  }
}

/// Activity: copies in progress here, the transfer in progress, then the history.
class ActivityView extends StatelessWidget {
  final FileOps ops;
  final GlobalKey<NavigatorState> navKey;
  const ActivityView({super.key, required this.ops, required this.navKey});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return ListenableBuilder(
      listenable: Listenable.merge([ops, engine]),
      builder: (context, _) {
        final t = engine.current;
        final busy = t != null && t.active;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (ops.jobs.isNotEmpty || busy)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'In progress',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    if (busy)
                      ListenableBuilder(
                        listenable: t,
                        builder: (context, _) => ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(t.outgoing ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, color: c.acc),
                          title: Text('${t.outgoing ? (t.kind == 'backup' ? 'Backing up' : 'Sending') : 'Receiving'} ${t.title}', style: TextStyle(color: c.ink, fontSize: 13)),
                          subtitle: LinearProgressIndicator(value: t.percent / 100, backgroundColor: c.line, color: c.acc),
                          trailing: Text('${t.percent}%', style: TextStyle(color: c.mut, fontSize: 12)),
                          onTap: () => Navigator.of(context, rootNavigator: true).push(fade(ProgressScreen(t))),
                        ),
                      ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: JobsView(jobs: ops.jobs),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: HostedScreen(navKey: navKey, root: const HistoryScreen()),
            ),
          ],
        );
      },
    );
  }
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
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(deviceIcon(peer.kind, peer.os), size: 64, color: online ? c.acc : c.mut),
                  const SizedBox(height: 10),
                  Text(
                    peer.name,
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
                                if (selection.isNotEmpty) return startSendPaths(context, peer, selection);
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
                  const SizedBox(height: 18),
                  Text(
                    'Browsing the files on ${peer.name} from here isn’t built yet. Drop files on it in the sidebar to send them.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: c.faint),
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

/// Automations: a placeholder until rules are built (the mockup's examples, switched off).
class AutomationsView extends StatelessWidget {
  const AutomationsView({super.key});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    const ideas = [
      (Icons.photo_camera_rounded, 'New photos on my phone', 'Copy them to Pictures on this computer'),
      (Icons.download_rounded, 'Files older than 30 days in Downloads', 'Move them to the Trash'),
      (Icons.backup_rounded, 'Every night at 2 AM', 'Back up Documents'),
    ];
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Text(
          'Automations',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: c.ink),
        ),
        const SizedBox(height: 4),
        Text('Rules that move, copy and back up files by themselves. Not built yet: these are examples of what’s planned.', style: TextStyle(fontSize: 12.5, color: c.mut)),
        const SizedBox(height: 14),
        for (final (icon, trigger, then) in ideas)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: c.s1,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.line),
            ),
            child: Row(
              children: [
                Icon(icon, color: c.mut),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trigger,
                        style: TextStyle(fontSize: 13, color: c.ink, fontWeight: FontWeight.w500),
                      ),
                      Text(then, style: TextStyle(fontSize: 12, color: c.mut)),
                    ],
                  ),
                ),
                const Switch(value: false, onChanged: null),
              ],
            ),
          ),
      ],
    );
  }
}

Widget backupView(GlobalKey<NavigatorState> k) => HostedScreen(navKey: k, root: const BackupScreen());
Widget devicesView(GlobalKey<NavigatorState> k) => HostedScreen(navKey: k, root: const DevicesScreen());
Widget settingsView(GlobalKey<NavigatorState> k) => HostedScreen(navKey: k, root: const SettingsScreen());
