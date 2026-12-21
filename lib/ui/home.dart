import 'dart:io';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../core/store.dart';
import '../core/transfer.dart';
import '../core/util.dart';
import 'backup.dart';
import 'send.dart';
import 'layout.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool dragging = false;

  void _sendPaths(List<String> paths) {
    if (paths.isEmpty) return;
    Navigator.of(context).push(fade(SendToScreen(paths: paths)));
  }

  Future<void> _choose() async {
    final r = await FilePicker.pickFiles();
    _sendPaths([for (final f in r) if (f.path != null) f.path!]);
  }

  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final pal = context.pal;
      final online = engine.linked.where((p) => engine.isOnline(p.id)).toList();
      final Peer? other = online.isNotEmpty ? online.first : null;
      final t = engine.current;
      final mine = t != null && t.active;
      final s = engine.settings;
      final backupFailed = s.lastBackupError != null && s.backupPlaces.isNotEmpty;

      final sendCard = mine
          ? _Action(
              primary: true,
              icon: null,
              title: '${t.outgoing ? (t.kind == 'backup' ? 'Backing up' : 'Sending') : 'Receiving'}… ${t.percent}%',
              sub: 'Tap to see progress',
              onTap: () => Navigator.of(context).push(fade(ProgressScreen(t))),
              listen: t,
            )
          : _Action(primary: true, icon: Icons.arrow_upward_rounded, title: 'Send', sub: 'To a phone or computer', chevron: true, onTap: () => Navigator.of(context).push(fade(const SendToScreen())));
      final backupSub = s.backupPlaces.isEmpty
          ? 'Choose where backups go'
          : backupFailed
              ? 'The last backup didn’t finish'
              : s.lastBackup == null
                  ? 'Not backed up yet'
                  : 'Last backup ${agoText(s.lastBackup!)}';
      final backupCard = _Action(
        icon: backupFailed ? Icons.sync_problem_rounded : Icons.cloud_done_rounded,
        iconColor: backupFailed ? pal.err : pal.aq,
        title: 'Back up',
        sub: backupSub,
        subColor: backupFailed ? pal.err : null,
        chevron: true,
        onTap: () {
          final shell = AppShell.maybeOf(context);
          shell == null ? Navigator.of(context).push(fade(const BackupScreen())) : shell.select(1);
        },
      );

      Widget conn;
      if (engine.usbFlash && engine.usbPeerId != null) {
        conn = _ConnBar(icon: Icons.usb_rounded, title: 'Now using the USB cable', sub: 'Usually faster than Wi-Fi', flash: true);
      } else if (other != null) {
        final viaUsb = engine.usbPeerId == other.id;
        conn = _ConnBar(icon: viaUsb ? Icons.usb_rounded : Icons.wifi_rounded, title: 'Connected to ${other.name}', sub: 'Over ${viaUsb ? 'USB cable' : 'Wi-Fi'}');
      } else {
        conn = _ConnBar(icon: Icons.radar_rounded, title: 'Ready when you are', sub: 'Tap Send and it finds your devices nearby', plain: true);
      }

      final shape = context.shape;
      final hero = DevicesHero(state: other != null ? HeroState.linked : HeroState.idle, mePhone: isPhone, otherPhone: other?.kind == 'phone' || (other == null && !isPhone));
      final drop = isDesktop
          ? _DropZone(
              dragging: dragging,
              text: other != null ? 'Or drop files and folders here to send them to ${other.name}' : 'Or drop files and folders here, then pick where they go',
              onChoose: _choose,
            )
          : null;
      final actions = <Widget>[conn, sendCard, backupCard, if (drop != null) ...[const SizedBox(height: 12), drop]];

      // Same parts in every shape; only where they sit changes.
      final List<Widget> body;
      if (!shape.decorations) {
        // Very short: the picture goes first, the actions keep the height.
        body = [
          conn,
          if (MediaQuery.sizeOf(context).width >= Breakpoints.medium)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Expanded(child: sendCard), const SizedBox(width: 12), Expanded(child: backupCard)])
          else ...[sendCard, backupCard],
          if (drop != null) ...[const SizedBox(height: 12), drop],
        ];
      } else if (shape == WindowShape.narrowTall || shape == WindowShape.medium) {
        body = [Expanded(child: Center(child: hero)), ...actions];
      } else {
        // Side by side: the picture, the actions and, on very wide windows, recent transfers.
        body = [
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(child: Center(child: Padding(padding: const EdgeInsets.all(12), child: hero))),
              const SizedBox(width: 28),
              SizedBox(width: 420, child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: actions)),
              if (shape.threePane) ...[const SizedBox(width: 28), const SizedBox(width: Breakpoints.sidePane, child: _Recent())],
            ]),
          ),
        ];
      }

      final screen = Screen(
        id: 'home',
        wide: true,
        top: AnimatedContainer(
          duration: context.layoutAnim,
          height: shape.short ? 48 : 60,
          child: Row(children: [
            const SizedBox(width: 20),
            Logo(size: shape.short ? 24 : 30),
            const SizedBox(width: 10),
            Expanded(child: Text('FluidTransfer', style: TextStyle(fontSize: shape.short ? 18 : 21, fontWeight: FontWeight.w600, color: pal.ink))),
            const SizedBox(width: 8),
          ]),
        ),
        body: body,
      );
      if (!isDesktop) return screen;
      return DropTarget(
        onDragEntered: (_) => setState(() => dragging = true),
        onDragExited: (_) => setState(() => dragging = false),
        onDragDone: (d) {
          setState(() => dragging = false);
          _sendPaths([for (final f in d.files) f.path]);
        },
        child: screen,
      );
    });
  }
}

class _ConnBar extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  final bool plain;
  final bool flash;
  const _ConnBar({required this.icon, required this.title, required this.sub, this.plain = false, this.flash = false});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 400),
      padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
      decoration: BoxDecoration(color: plain ? pal.s1 : flash ? mix(pal.aq, pal.bg, .32) : pal.aqc, borderRadius: BorderRadius.circular(pal.r2)),
      child: Row(children: [
        Icon(icon, color: pal.aq),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: pal.ink)),
            Text(sub, style: TextStyle(fontSize: 13, color: pal.mut)),
          ]),
        ),
      ]),
    );
  }
}

class _Action extends StatelessWidget {
  final bool primary;
  final IconData? icon;
  final Color? iconColor;
  final String title;
  final String sub;
  final Color? subColor;
  final bool chevron;
  final VoidCallback onTap;
  final Transfer? listen;
  const _Action({this.primary = false, required this.icon, this.iconColor, required this.title, required this.sub, this.subColor, this.chevron = false, required this.onTap, this.listen});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final fg = primary ? pal.onP : pal.ink;
    final short = context.shape.short;
    Widget card() => Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: primary ? pal.p : pal.s1,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r1)),
            child: InkWell(
              onTap: onTap,
              customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r1)),
              child: Padding(
                padding: EdgeInsets.all(short ? 12 : 18),
                child: Row(children: [
                  Container(
                    width: short ? 44 : 52,
                    height: short ? 44 : 52,
                    decoration: BoxDecoration(color: fg.withValues(alpha: .13), borderRadius: BorderRadius.circular(18)),
                    child: icon == null ? Padding(padding: const EdgeInsets.all(15), child: CircularProgressIndicator(strokeWidth: 2.6, color: fg)) : Icon(icon, size: 28, color: iconColor ?? fg),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(listen == null ? title : title.replaceFirst(RegExp(r'\d+%'), '${listen!.percent}%'), style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600, color: fg)),
                      Text(sub, style: TextStyle(fontSize: 14, color: subColor ?? fg.withValues(alpha: .78))),
                    ]),
                  ),
                  if (chevron) Icon(Icons.chevron_right_rounded, color: fg),
                ]),
              ),
            ),
          ),
        );
    return listen == null ? card() : ListenableBuilder(listenable: listen!, builder: (_, _) => card());
  }
}

class _DropZone extends StatelessWidget {
  final bool dragging;
  final String text;
  final VoidCallback onChoose;
  const _DropZone({required this.dragging, required this.text, required this.onChoose});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
      decoration: BoxDecoration(
        color: dragging ? pal.pc : Colors.transparent,
        border: Border.all(color: dragging ? pal.p : pal.line, width: 2),
        borderRadius: BorderRadius.circular(pal.r1),
      ),
      child: Row(children: [
        Icon(Icons.upload_rounded, color: pal.p),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: TextStyle(fontSize: 14, color: pal.mut))),
        const SizedBox(width: 8),
        Btn('Choose', kind: BtnKind.tonal, small: true, onTap: onChoose),
      ]),
    );
  }
}

/// The last few transfers, beside the actions on very wide windows.
class _Recent extends StatelessWidget {
  const _Recent();
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final h = engine.store.history.take(5).toList();
    void all() {
      final shell = AppShell.maybeOf(context);
      if (shell == null) return;
      shell.settingsDetail.value = 'history';
      shell.select(2);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisAlignment: MainAxisAlignment.center, children: [
      const H3('Recent'),
      if (h.isEmpty)
        Group(children: [Row1(icon: Icons.swap_vert_rounded, title: 'Nothing sent yet', sub: 'Your transfers show up here')])
      else
        Group(children: [
          for (final e in h)
            Row1(
              lead: Icon(e.status == 'failed' ? Icons.error_rounded : e.outgoing ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, color: e.status == 'failed' ? pal.err : pal.mut),
              title: e.title,
              sub: '${e.outgoing ? 'To' : 'From'} ${e.peerName} · ${dayText(e.when)}',
            ),
        ]),
      Align(alignment: Alignment.centerRight, child: Btn('See all', kind: BtnKind.plain, small: true, onTap: all)),
    ]);
  }
}

String platformWord() => Platform.isAndroid ? 'phone' : 'computer';
