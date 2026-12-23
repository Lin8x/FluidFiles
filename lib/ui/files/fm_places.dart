import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app.dart';
import '../../files/drives.dart';
import '../../files/kinds.dart';
import '../../files/netplaces.dart';
import '../../files/network.dart';
import '../widgets.dart' show SettingRow, deviceIcon;
import 'controller.dart';
import 'fm_apps.dart';
import 'fm_drives.dart';
import 'fm_sidebar.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

class _RefreshBtn extends StatelessWidget {
  final bool busy;
  final VoidCallback onTap;
  const _RefreshBtn(this.busy, this.onTap);
  @override
  Widget build(BuildContext context) => FmBtn(busy ? 'Looking…' : 'Refresh', icon: Icons.refresh_rounded, onTap: busy ? null : onTap);
}

class _CardHead extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  const _CardHead(this.icon, this.title, this.sub);
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: c.s2, borderRadius: BorderRadius.circular(10)),
          child: Icon(icon, size: 21, color: c.ink),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink)),
              Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.mut)),
            ],
          ),
        ),
      ],
    );
  }
}

/// This computer: its drives with how full they are, and linked devices.
class ComputerPage extends StatelessWidget {
  final SidebarHost host;
  final void Function(String path) onSpace;
  const ComputerPage({super.key, required this.host, required this.onSpace});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([host.drives, engine]),
    builder: (context, _) {
      final c = context.fm;
      final s = engine.settings;
      Widget drive(Drive d) {
        final known = d.mounted && d.total > 0 && d.free >= 0;
        return FmCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _CardHead(driveIcons[d.icon] ?? driveIcon(d.kind), d.name, known ? '${fileSize(d.free)} free of ${fileSize(d.total)}' : d.mounted ? 'Ready' : driveNote(d)),
              if (known) ...[
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: d.usedFraction, minHeight: 6, backgroundColor: c.line, color: d.usedFraction > .9 ? c.err : c.acc, semanticsLabel: '${(d.usedFraction * 100).round()}% used'),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  FmBtn(d.locked ? 'Unlock…' : d.mounted || d.kind == DriveKind.folder || d.kind == DriveKind.network ? 'Open' : 'Mount and open', icon: d.locked ? Icons.lock_open_rounded : Icons.folder_open_rounded, onTap: () => host.openDrive(d)),
                  if (d.mounted) FmBtn('See what takes space', icon: Icons.donut_large_rounded, onTap: () => onSpace(d.path)),
                  if (d.mounted && d.canUnmount) FmBtn('Unmount', icon: Icons.eject_rounded, onTap: () => host.unmountDrive(d)),
                  if (d.removable && d.mounted && !Platform.isAndroid) FmBtn('Eject', icon: Icons.eject_rounded, onTap: () => host.ejectDrive(d)),
                ],
              ),
            ],
          ),
        );
      }

      final peers = engine.linked;
      return FmPage(
        title: 'This ${engine.kind}',
        actions: [_RefreshBtn(host.drives.scanning, host.drives.refresh), FmBtn('Add drive…', icon: Icons.add_rounded, onTap: host.addDrive)],
        children: [
          const PageText('Drives show up here on their own when you plug them in: USB drives, SD cards, phones and disk images.'),
          const PageHead('Drives'),
          CardGrid(children: [for (final d in host.drives.drives) drive(d)]),
          if (peers.isNotEmpty) ...[
            const PageHead('Connected devices'),
            FmCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final d in peers)
                    _LinkRow(icon: deviceIcon(d.kind, d.os), title: d.name, sub: engine.isOnline(d.id) ? '${d.os} · online' : '${d.os} · offline', onTap: () => host.ctl.go(Loc.app('device:${d.id}'))),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          FmCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingRow.toggle(
                  title: 'Find new drives by itself',
                  sub: 'They show in the sidebar as soon as you plug them in',
                  value: s.driveAuto,
                  onChanged: (v) {
                    s.driveAuto = v;
                    host.drives.setAuto(v);
                    engine.save();
                  },
                ),
                SettingRow.toggle(
                  title: 'Open new drives',
                  sub: 'In a new tab',
                  value: s.driveOpen,
                  onChanged: (v) {
                    s.driveOpen = v;
                    engine.save();
                  },
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

class _LinkRow extends StatelessWidget {
  final IconData icon;
  final String title, sub;
  final VoidCallback onTap;
  const _LinkRow({required this.icon, required this.title, required this.sub, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(icon, size: 20, color: c.mut),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink)),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.mut)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, size: 18, color: c.faint),
          ],
        ),
      ),
    );
  }
}

/// Network: computers, storage and media servers found nearby, with their shared folders.
class NetworkPage extends StatefulWidget {
  final NetworkFinder finder;
  final List<NetPlace> places;

  /// Opens a share, signing in when it's needed.
  final Future<void> Function(String url) onOpen;
  final VoidCallback onConnect;
  const NetworkPage({super.key, required this.finder, required this.places, required this.onOpen, required this.onConnect});
  @override
  State<NetworkPage> createState() => _NetworkPageState();
}

class _NetworkPageState extends State<NetworkPage> {
  Set<String>? can;

  @override
  void initState() {
    super.initState();
    NetConnector.can().then((v) {
      if (mounted) setState(() => can = v);
    });
    // Fresh when the page opens; not again for every visit.
    final last = widget.finder.last;
    if (engine.settings.netAuto && (last == null || DateTime.now().difference(last) > const Duration(minutes: 2))) {
      WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(widget.finder.scan()));
    }
  }

  static IconData _icon(NetKind k) => switch (k) {
    NetKind.pc => Icons.desktop_windows_rounded,
    NetKind.mac => Icons.laptop_mac_rounded,
    NetKind.server => Icons.dns_rounded,
    NetKind.nas => Icons.storage_rounded,
    NetKind.media => Icons.tv_rounded,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.finder, engine]),
    builder: (context, _) {
      final f = widget.finder, s = engine.settings;
      final opens = can?.isNotEmpty ?? true;
      return FmPage(
        title: 'Network',
        actions: [_RefreshBtn(f.scanning, f.scan), if (opens) FmBtn('Connect to server', icon: Icons.add_link_rounded, primary: true, onTap: widget.onConnect)],
        children: [
          PageText(
            opens
                ? 'Computers, storage and media servers on your network. Open a shared folder and it stays in the sidebar.'
                : 'What’s on your network. Android doesn’t let apps open network folders; to move files, use Nearby with FluidFiles on the other device.',
          ),
          const PageHead('Computers and devices'),
          if (f.devices.isEmpty)
            FmCard(
              child: Row(
                children: [
                  if (f.scanning)
                    SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: context.fm.acc))
                  else
                    Icon(Icons.travel_explore_rounded, size: 20, color: context.fm.mut),
                  const SizedBox(width: 12),
                  Expanded(
                    child: PageText(f.scanning || f.last == null ? 'Looking on your network…' : 'Nothing found. Is file sharing on, and are you on the same network?${opens ? ' You can also type an address with “Connect to server”.' : ''}'),
                  ),
                ],
              ),
            )
          else
            CardGrid(
              children: [
                for (final d in f.devices)
                  FmCard(
                    key: ValueKey(d.host),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _CardHead(_icon(d.kind), d.name, [d.kind.label, if (d.protos.isNotEmpty) d.protos.keys.map((x) => x == 'webdavs' ? 'WebDAV' : x == 'webdav' ? 'WebDAV' : x.toUpperCase()).toSet().join(', ')].join(' · ')),
                        if (d.opens && opens) ...[const SizedBox(height: 10), _Shares(device: d, places: widget.places, onOpen: widget.onOpen)],
                        if (d.page != null) ...[
                          const SizedBox(height: 10),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FmBtn('Open its page', icon: Icons.open_in_new_rounded, onTap: () => launchUrl(d.page!)),
                          ),
                        ],
                      ],
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 14),
          FmCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingRow.toggle(
                  title: 'Look for network places automatically',
                  sub: 'When you open this page, and again when you join another network',
                  value: s.netAuto,
                  onChanged: (v) {
                    s.netAuto = v;
                    f.watchNetwork(v);
                    engine.save();
                  },
                ),
                if (opens)
                  SettingRow.toggle(
                    title: 'Connect saved places at start',
                    sub: 'The ones you ticked “Connect when FluidFiles starts” for',
                    value: s.netReconnect,
                    onChanged: (v) {
                      s.netReconnect = v;
                      engine.save();
                    },
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// The shared folders of one device, asked for when it's first shown.
class _Shares extends StatefulWidget {
  final NetDevice device;
  final List<NetPlace> places;
  final Future<void> Function(String url) onOpen;
  const _Shares({required this.device, required this.places, required this.onOpen});
  @override
  State<_Shares> createState() => _SharesState();
}

class _SharesState extends State<_Shares> {
  List<(String, String)>? shares;
  NetError? error;
  String? opening;
  final user = TextEditingController(), pass = TextEditingController();
  bool signing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final l = await sharesOf(widget.device, user: user.text.trim().isEmpty ? null : user.text.trim(), password: pass.text.isEmpty ? null : pass.text);
      if (mounted) {
        setState(() {
          shares = l;
          error = null;
          signing = false;
        });
      }
    } on NetError catch (e) {
      if (mounted) setState(() => error = e);
    } catch (_) {
      if (mounted) setState(() => error = const NetError('It didn’t say which folders it shares.'));
    }
  }

  Future<void> _open(String url) async {
    setState(() => opening = url);
    await widget.onOpen(url);
    if (mounted) setState(() => opening = null);
  }

  @override
  Widget build(BuildContext context) {
    final e = error, l = shares;
    if (e != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageText(e.message),
          if (e.signIn && !signing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FmBtn('Sign in…', onTap: () => setState(() => signing = true)),
              ),
            ),
          if (signing) ...[
            const SizedBox(height: 8),
            FmField(user, label: 'Name', hint: 'Name'),
            const SizedBox(height: 6),
            FmField(pass, label: 'Password', hint: 'Password', obscure: true, onSubmitted: (_) => _load()),
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: FmBtn('Show folders', primary: true, onTap: _load)),
          ],
        ],
      );
    }
    if (l == null) return const PageText('Asking for its folders…');
    if (l.isEmpty) return const PageText('It has no shared folders.');
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        for (final (name, url) in l)
          FmChip(opening == url ? 'Connecting…' : name, icon: Icons.folder_shared_rounded, on: widget.places.any((x) => x.url == url && x.path != null), onTap: opening != null ? null : () => _open(url)),
      ],
    );
  }
}
