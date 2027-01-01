import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../app.dart';
import '../core/categories.dart';
import '../core/discovery.dart';
import '../core/engine.dart';
import '../core/names.dart';
import '../core/platform.dart';
import '../core/store.dart';
import '../core/transfer.dart';
import '../core/util.dart';
import 'layout.dart';
import 'theme.dart';
import 'widgets.dart';

// ------------------------------------------------------------------ send to

/// "Send to": devices nearby show up by themselves. New ones check a code once.
class SendToScreen extends StatefulWidget {
  final List<String>? paths; // files dropped or chosen on a computer
  const SendToScreen({super.key, this.paths});
  @override
  State<SendToScreen> createState() => _SendToScreenState();
}

class _SendToScreenState extends State<SendToScreen> {
  bool noNetwork = false;

  @override
  void initState() {
    super.initState();
    engine.discovery.search();
    _checkNetwork();
  }

  Future<void> _checkNetwork() async {
    final ifs = await NetworkInterface.list(type: InternetAddressType.IPv4);
    final any = ifs.any((i) => i.addresses.any((a) => !a.isLoopback && a.rawAddress[0] != 169));
    if (mounted) setState(() => noNetwork = !any && engine.usbPeerId == null);
  }

  void _pickLinked(Peer peer) {
    if (widget.paths != null) {
      startSendPaths(context, peer, widget.paths!);
    } else {
      Navigator.of(context).push(fade(ChooseScreen(peer: peer)));
    }
  }

  void _pickNew(Nearby n) {
    final a = engine.pair(host: n.address, port: n.port, fingerprint: n.fingerprint, name: n.name, kind: n.kind);
    Navigator.of(context).push(fade(MatchScreen(attempt: a, onLinked: (peer) {
      if (widget.paths != null) {
        Navigator.of(context).pop();
        startSendPaths(context, peer, widget.paths!);
      } else {
        Navigator.of(context).pushReplacement(fade(ChooseScreen(peer: peer)));
      }
    })));
  }

  @override
  Widget build(BuildContext context) {
    return Watch(also: engine.discovery, builder: (context) {
      final pal = context.pal;
      final d = engine.discovery;
      final nearby = d.devices.values.toList()..sort((a, b) => a.name.compareTo(b.name));
      final usbPeer = engine.usbPeerId == null ? null : engine.store.peers[engine.usbPeerId];
      final away = engine.linked.where((p) => !engine.isOnline(p.id)).toList();
      final searching = d.searching && nearby.isEmpty && usbPeer == null;

      final cards = <Widget>[
        if (usbPeer != null && !nearby.any((n) => n.id == usbPeer.id)) _DevCard(icon: Icons.usb_rounded, name: usbPeer.name, sub: 'Plugged in by cable · fastest', linked: true, onTap: () => _pickLinked(usbPeer)),
        for (final n in nearby)
          if (engine.isLinked(n.id))
            _DevCard(icon: deviceIcon(n.kind, n.os), name: engine.store.peers[n.id]!.name, sub: '${n.os}${engine.usbPeerId == n.id ? ' · plugged in by cable' : ' · on this network'}', linked: true, onTap: () => _pickLinked(engine.store.peers[n.id]!))
          else
            _DevCard(icon: deviceIcon(n.kind, n.os), name: n.name, sub: 'New · you’ll check a code once', linked: false, onTap: () => _pickNew(n)),
      ];

      final shape = context.shape;
      // More columns of devices on wider windows; the picture hides on very short ones.
      final cols = shape.threePane ? 3 : shape == WindowShape.wide ? 2 : 1;
      List<Widget> grid(List<Widget> items) => cols == 1
          ? items
          : [
              for (var i = 0; i < items.length; i += cols)
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (var j = i; j < i + cols; j++) ...[
                    if (j > i) const SizedBox(width: 10),
                    Expanded(child: j < items.length ? items[j] : const SizedBox()),
                  ],
                ]),
            ];
      return Screen(
        id: 'send-to',
        wide: cols > 1,
        top: const TopBar(title: 'Send to'),
        body: [
          if (widget.paths != null) Lede('${widget.paths!.length == 1 ? p.basename(widget.paths!.first) : '${widget.paths!.length} items'}. Pick where it goes.') else const Lede('Open FluidFiles on the other phone or computer and it shows up here.'),
          if (noNetwork)
            Note(icon: Icons.wifi_off_rounded, kind: NoteKind.warn, title: 'Not on a network', text: Platform.isAndroid ? 'Turn on Wi-Fi in your phone’s settings, or plug in a USB cable.' : 'Connect to Wi-Fi or a cable network, or plug in your phone by USB.', action: Platform.isAndroid ? 'Open Wi-Fi settings' : 'Look again', onAction: () async {
              if (Platform.isAndroid) await Sys.openWifiSettings();
              _checkNetwork();
              d.search();
            })
          else if (searching) ...[
            if (shape.decorations) Padding(padding: const EdgeInsets.fromLTRB(0, 10, 0, 18), child: Center(child: DevicesHero(state: HeroState.search, mePhone: isPhone, otherPhone: !isPhone))),
            const Pill('Looking nearby…', live: true),
          ] else if (cards.isEmpty) ...[
            if (shape.decorations) Padding(padding: const EdgeInsets.fromLTRB(0, 6, 0, 10), child: Center(child: DevicesHero(state: HeroState.idle, mePhone: isPhone, otherPhone: !isPhone))),
            Note(icon: Icons.travel_explore_rounded, title: 'Nothing found yet', text: 'Is FluidFiles open on the other device, on the same Wi-Fi? A USB cable works too.', action: 'Look again', onAction: d.search),
          ] else ...[
            const H3('Nearby'),
            ...grid(cards),
            const Padding(padding: EdgeInsets.fromLTRB(0, 4, 0, 10), child: Pill('Still looking…', live: true)),
          ],
          if (away.isNotEmpty && !searching) ...[
            const H3('Not nearby'),
            ...grid([
              for (final peer in away)
                Opacity(opacity: .55, child: _DevCard(icon: deviceIcon(peer.kind, peer.os), name: peer.name, sub: peer.lastSeen == null ? 'Not seen yet' : 'Last seen ${agoText(peer.lastSeen!)}', linked: true, onTap: () => _pickLinked(peer))),
            ]),
          ],
          const Spacer(),
          LinkBtn('Device on another network? Connect by address', onTap: () => Navigator.of(context).push(fade(ConnectAddressScreen(paths: widget.paths)))),
          if (engine.serverError != null) Sub('This device can’t receive right now: port $kPort is in use.', center: true, color: pal.err),
        ],
      );
    });
  }
}

class _DevCard extends StatelessWidget {
  final IconData icon;
  final String name;
  final String sub;
  final bool linked;
  final VoidCallback onTap;
  const _DevCard({required this.icon, required this.name, required this.sub, required this.linked, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: pal.s1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r1)),
        child: InkWell(
          onTap: onTap,
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r1)),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
            child: Row(children: [
              Av(icon),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: pal.ink)),
                  Text(sub, style: TextStyle(fontSize: 15, color: pal.mut)),
                ]),
              ),
              if (linked) Icon(Icons.chevron_right_rounded, color: pal.mut) else IgnorePointer(child: Btn('Connect', kind: BtnKind.tonal, small: true, onTap: () {})),
            ]),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ match code

class MatchScreen extends StatelessWidget {
  final PairAttempt attempt;
  final void Function(Peer) onLinked;
  const MatchScreen({super.key, required this.attempt, required this.onLinked});
  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: attempt,
      builder: (context, _) {
        final pal = context.pal;
        if (attempt.status == 'approved' && attempt.peer != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (attempt.peer == null) return;
            final peer = attempt.peer!;
            attempt.peer = null;
            snack(context, 'Connected to ${peer.name}. Next time it’s one tap.', icon: Icons.link_rounded);
            onLinked(peer);
          });
        }
        if (attempt.status == 'declined' || attempt.status == 'failed') {
          return Screen(
            top: const TopBar(),
            body: [
              BigCheck(icon: Icons.block_rounded, bg: pal.errc, fg: pal.err),
              const Title1('Not connected', center: true),
              Lede(attempt.status == 'declined' ? '${attempt.name} said “Not this one”. Nothing was shared.' : (attempt.error ?? 'Something went wrong.'), center: true),
            ],
            foot: [Btn('Try again', big: true, onTap: () => Navigator.of(context).pop())],
          );
        }
        return Screen(
          top: const TopBar(),
          body: [
            const Title1('Check the code'),
            Lede('Make sure ${attempt.name} shows the same number, then approve it there.'),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(color: pal.s1, borderRadius: BorderRadius.circular(pal.r1)),
              child: Column(children: [
                attempt.code == null
                    ? const Padding(padding: EdgeInsets.all(18), child: CircularProgressIndicator())
                    : Text(attempt.code!, style: TextStyle(fontSize: 38, fontWeight: FontWeight.w600, letterSpacing: 2, color: pal.ink, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(height: 8),
                Pill(attempt.code == null ? 'Connecting…' : 'Waiting for ${attempt.name}', live: true, bg: pal.bg),
              ]),
            ),
            const Sub('If the numbers don’t match, don’t connect.'),
          ],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ connect by address

class ConnectAddressScreen extends StatefulWidget {
  final List<String>? paths;
  const ConnectAddressScreen({super.key, this.paths});
  @override
  State<ConnectAddressScreen> createState() => _ConnectAddressScreenState();
}

class _ConnectAddressScreenState extends State<ConnectAddressScreen> {
  int tab = 0;
  final ctl = TextEditingController();
  String? err;
  List<String> mine = [];

  @override
  void initState() {
    super.initState();
    NetworkInterface.list(type: InternetAddressType.IPv4).then((ifs) {
      if (!mounted) return;
      setState(() => mine = [for (final i in ifs) for (final a in i.addresses) if (!a.isLoopback) a.address]);
    });
  }

  void _connect() {
    var text = ctl.text.trim();
    if (text.isEmpty) return setState(() => err = 'Type the address shown on the other device.');
    var port = kPort;
    final m = RegExp(r'^\[?([^\]]+?)\]?(?::(\d+))?$').firstMatch(text);
    if (m == null) return setState(() => err = 'That doesn’t look like an address.');
    text = m.group(1)!;
    if (m.group(2) != null) port = int.parse(m.group(2)!);
    setState(() => err = null);
    final a = engine.pair(host: text, port: port, name: text);
    Navigator.of(context).push(fade(MatchScreen(attempt: a, onLinked: (peer) {
      Navigator.of(context).popUntil((r) => r.isFirst);
      if (widget.paths != null) {
        startSendPaths(context, peer, widget.paths!);
      } else {
        Navigator.of(context).push(fade(ChooseScreen(peer: peer)));
      }
    })));
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Screen(
      id: 'connect-address',
      top: const TopBar(title: 'Connect another way'),
      body: [
        Seg(labels: const ['Type an address', 'This device'], index: tab, onChanged: (i) => setState(() => tab = i)),
        if (tab == 0) ...[
          const Lede('For devices on another network, like over Tailscale or your own VPN.'),
          const Sub('Address and port'),
          TextField(
            key: const ValueKey('address-field'),
            controller: ctl,
            autofocus: true,
            scrollPadding: const EdgeInsets.all(80),
            keyboardType: TextInputType.url,
            onSubmitted: (_) => _connect(),
            style: TextStyle(fontSize: 19, color: pal.ink),
            decoration: _input(pal, '100.84.12.7:$kPort'),
          ),
          if (err != null) Sub(err!, color: pal.err),
          const Sub('You’ll check a 6-digit code on both devices next.'),
        ] else ...[
          const Lede('Type one of these on the other device.'),
          Group(children: [
            for (final a in mine)
              Row1(
                icon: Icons.lan_rounded,
                title: '$a:${engine.port}',
                trail: IconBtn(icon: Icons.copy_rounded, label: 'Copy', onTap: () {
                  Clipboard.setData(ClipboardData(text: '$a:${engine.port}'));
                  snack(context, 'Copied');
                }),
              ),
            if (mine.isEmpty) const Row1(icon: Icons.wifi_off_rounded, title: 'Not on a network'),
          ]),
          Group(children: [Row1(icon: Icons.fingerprint_rounded, title: 'This device', sub: engine.settings.deviceName)]),
        ],
      ],
      foot: [if (tab == 0) Btn('Connect', big: true, onTap: _connect)],
    );
  }
}

InputDecoration _input(Pal pal, String hint) => InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: pal.mut),
      filled: true,
      fillColor: pal.bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: pal.line, width: 2)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: pal.p, width: 2)),
    );

/// A row of pill-shaped choices.
class Seg extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const Seg({super.key, required this.labels, required this.index, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: pal.s1, borderRadius: BorderRadius.circular(pal.r2)),
      child: Row(children: [
        for (final (i, l) in labels.indexed)
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                height: context.tall(32),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: i == index ? pal.p : Colors.transparent, borderRadius: BorderRadius.circular(pal.r2)),
                child: Text(l, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15, color: i == index ? pal.onP : pal.mut)),
              ),
            ),
          ),
      ]),
    );
  }
}

// ------------------------------------------------------------------ what to send

class ChooseScreen extends StatefulWidget {
  final Peer peer;
  const ChooseScreen({super.key, required this.peer});
  @override
  State<ChooseScreen> createState() => _ChooseScreenState();
}

class _ChooseScreenState extends State<ChooseScreen> {
  final cats = categoriesForThisDevice();
  final Map<String, CategoryScan> scans = {};
  late Set<String> on;
  final List<String> custom = [];
  final Map<String, CategoryScan> customScans = {};
  int? free;
  bool preparing = false;

  @override
  void initState() {
    super.initState();
    on = Set.of(widget.peer.lastPicks ?? cats.map((c) => c.id));
    for (final c in cats) {
      scanCategory(c).then((s) {
        if (mounted) setState(() => scans[c.id] = s);
      });
    }
    engine.peerInfo(widget.peer).then((i) {
      if (mounted && i != null) setState(() => free = (i['free'] as num?)?.toInt());
    });
  }

  int get total => cats.where((c) => on.contains(c.id)).fold(0, (a, c) => a + (scans[c.id]?.bytes ?? 0)) + custom.fold(0, (a, f) => a + (customScans[f]?.bytes ?? 0));
  bool get counting => cats.any((c) => on.contains(c.id) && scans[c.id] == null) || custom.any((f) => customScans[f] == null);

  Future<void> _pickFolder() async {
    // ignore: deprecated_member_use
    final path = await FilePicker.getDirectoryPath(dialogTitle: 'Pick a folder to send');
    if (path == null || custom.contains(path)) return;
    setState(() => custom.add(path));
    final files = await listFiles([path]);
    if (mounted) setState(() => customScans[path] = CategoryScan(files.length, files.fold(0, (a, f) => a + f.size)));
  }

  Future<void> _send() async {
    setState(() => preparing = true);
    final files = <SendFile>[];
    final names = <String>[];
    final paths = <String>[];
    for (final c in cats.where((c) => on.contains(c.id))) {
      final list = await listFiles(c.roots, only: c.only);
      if (list.isEmpty) continue;
      names.add(c.name);
      paths.addAll(c.roots);
      files.addAll(list.map((f) => SendFile(f.path, f.rel, f.size, f.mtime)));
    }
    for (final f in custom) {
      final list = await listFiles([f]);
      names.add(p.basename(f));
      paths.add(f);
      files.addAll(list.map((x) => SendFile(x.path, x.rel, x.size, x.mtime)));
    }
    widget.peer.lastPicks = on.toList();
    await engine.store.savePeers();
    if (!mounted) return;
    setState(() => preparing = false);
    if (files.isEmpty) return snack(context, 'Nothing to send in what you picked.', icon: Icons.info_rounded);
    final title = names.length == 1 ? names.first : '${names.first} + ${names.length - 1} more';
    await startSend(context, widget.peer, files, title, paths);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final all = on.length == cats.length;
    final t = total;
    final tooBig = free != null && free! >= 0 && t > free!;
    return Screen(
      id: 'choose',
      fill: false,
      top: TopBar(title: 'What to send?', action: IconBtn(icon: Icons.tune_rounded, label: 'Transfer options', onTap: () => showTransferOptions(context))),
      body: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text.rich(TextSpan(style: TextStyle(fontSize: 18, color: pal.mut), children: [
            const TextSpan(text: 'To '),
            TextSpan(text: widget.peer.name, style: TextStyle(color: pal.ink, fontWeight: FontWeight.w700)),
            if (free != null && free! >= 0) TextSpan(text: ' · ${sizeText(free!)} free'),
          ])),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 12),
          child: Row(children: [
            Expanded(child: Text('Everything', style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700, color: pal.ink))),
            Toggle(all, (v) => setState(() => on = v ? cats.map((c) => c.id).toSet() : {})),
          ]),
        ),
        LayoutBuilder(builder: (context, box) {
          final cols = (box.maxWidth / 150).floor().clamp(2, 5);
          final w = (box.maxWidth - (cols - 1) * 10) / cols;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final c in cats)
              SizedBox(
                width: w,
                child: _Tile(
                  icon: iconFor[c.icon] ?? Icons.folder_rounded,
                  title: c.name,
                  sub: scans[c.id] == null ? 'Counting…' : scans[c.id]!.files == 0 ? 'Empty' : '${countText(scans[c.id]!.files)} · ${sizeText(scans[c.id]!.bytes)}',
                  on: on.contains(c.id),
                  onTap: () => setState(() => on.contains(c.id) ? on.remove(c.id) : on.add(c.id)),
                ),
              ),
            for (final f in custom)
              SizedBox(
                width: w,
                child: _Tile(icon: Icons.folder_rounded, title: p.basename(f), sub: customScans[f] == null ? 'Your folder · counting…' : 'Your folder · ${sizeText(customScans[f]!.bytes)}', on: true, onTap: () => setState(() => custom.remove(f))),
              ),
            SizedBox(width: w, child: _Tile(icon: Icons.create_new_folder_rounded, title: 'Pick folders', sub: 'Any folder on this ${engine.kind}', on: false, add: true, onTap: _pickFolder)),
          ]);
        }),
        const SizedBox(height: 8),
        Sub('Remembered for ${widget.peer.name} next time.', center: true),
      ],
      foot: [
        if (tooBig) Note(icon: Icons.sd_card_alert_rounded, kind: NoteKind.err, text: 'Not enough space on ${widget.peer.name}. Leave a few things out.'),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(counting ? 'Counting…' : sizeText(t), style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: pal.ink)),
          const SizedBox(width: 12),
          Expanded(child: Text(engine.settings.method == 'ask' ? 'next: pick Wi-Fi or cable' : 'over ${linkLabel(engine.settings.method)}', textAlign: TextAlign.end, style: TextStyle(fontSize: 15, color: pal.mut))),
        ]),
        Btn(preparing ? 'Getting ready…' : 'Send', icon: Icons.arrow_upward_rounded, big: true, onTap: (t > 0 || custom.isNotEmpty) && !tooBig && !preparing ? _send : null),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String sub;
  final bool on;
  final bool add;
  final VoidCallback onTap;
  const _Tile({required this.icon, required this.title, required this.sub, required this.on, required this.onTap, this.add = false});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return Material(
      color: add ? Colors.transparent : on ? pal.pc : pal.s1,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(pal.r2),
        side: BorderSide(color: add ? pal.line : on ? pal.p : Colors.transparent, width: 2),
      ),
      child: InkWell(
        onTap: onTap,
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(pal.r2)),
        child: Container(
          constraints: const BoxConstraints(minHeight: 100),
          padding: const EdgeInsets.all(14),
          child: Stack(children: [
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 26, color: add || on ? pal.p : pal.mut),
              const SizedBox(height: 6),
              Padding(padding: const EdgeInsets.only(right: 22), child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, height: 1.25, color: pal.ink))),
              Text(sub, style: TextStyle(fontSize: 15, color: pal.mut)),
            ]),
            if (!add)
              Positioned(
                top: 0,
                right: 0,
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: on ? pal.p : Colors.transparent, border: Border.all(color: on ? pal.p : pal.line, width: 2)),
                  child: on ? Icon(Icons.check_rounded, size: 18, color: pal.onP) : null,
                ),
              ),
          ]),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ starting a send

/// Sends dropped or chosen files and folders.
///
/// [stay] keeps the open screen: progress shows in the transfers button. Returns the transfer.
Future<Transfer?> startSendPaths(BuildContext context, Peer peer, List<String> paths, {bool stay = false}) async {
  final files = await listFiles(paths);
  if (!context.mounted) return null;
  if (files.isEmpty) {
    snack(context, 'Nothing to send there.', icon: Icons.info_rounded);
    return null;
  }
  final title = paths.length == 1 ? p.basename(paths.first) : '${p.basename(paths.first)} + ${paths.length - 1} more';
  return startSend(context, peer, [for (final f in files) SendFile(f.path, f.rel, f.size, f.mtime)], title, paths, stay: stay);
}

/// Asks how it should travel (unless a choice is saved), then starts and shows progress.
Future<Transfer?> startSend(BuildContext context, Peer peer, List<SendFile> files, String title, List<String> paths, {bool stay = false}) async {
  var link = engine.settings.method;
  if (link == 'ask') {
    final picked = await showSheet<String>(context, (c) => _ViaSheet(peer: peer));
    if (picked == null) return null;
    link = picked;
  }
  if (engine.current != null && engine.current!.active) {
    if (context.mounted) snack(context, 'Wait for the current transfer to finish first.', icon: Icons.info_rounded);
    return null;
  }
  final t = await engine.send(peer, files, title: title, link: link, paths: paths);
  if (!context.mounted) return t;
  if (!stay) {
    unawaited(Navigator.of(context).pushAndRemoveUntil(fade(ProgressScreen(t)), (r) => r.isFirst));
    return t;
  }
  var asked = false;
  void watch() {
    if (t.status == TxStatus.asking && !asked && context.mounted) {
      asked = true;
      askDuplicates(context, t);
    }
    if (!t.active) t.removeListener(watch);
  }

  t.addListener(watch);
  return t;
}

class _ViaSheet extends StatefulWidget {
  final Peer peer;
  const _ViaSheet({required this.peer});
  @override
  State<_ViaSheet> createState() => _ViaSheetState();
}

class _ViaSheetState extends State<_ViaSheet> {
  bool remember = false;
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final cable = engine.usbPeerId == widget.peer.id;
    final best = cable ? 'usb' : 'wifi';
    final rows = [
      ('wifi', 'Wi-Fi', 'Same network', Icons.wifi_rounded, true),
      ('usb', 'USB cable', cable ? 'Plugged in · usually fastest' : (isPhone ? 'Needs the computer to have adb, and USB debugging on' : 'Needs adb, and USB debugging on the phone'), Icons.usb_rounded, true),
      ('tether', 'USB tethering', 'A network over the cable · turn on in the phone’s settings', Icons.settings_ethernet_rounded, true),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetTitle('How should it travel?'),
      Sub('To ${widget.peer.name}. Everything is encrypted either way.'),
      const SizedBox(height: 10),
      Group(color: pal.bg, children: [
        for (final (v, l, s, i, enabled) in rows)
          Opacity(
            opacity: enabled ? 1 : .45,
            child: Row1(
              icon: i,
              title: '$l${v == best ? ' · recommended' : ''}',
              sub: s,
              chevron: enabled,
              onTap: enabled
                  ? () async {
                      if (remember) {
                        engine.settings.method = v;
                        await engine.save();
                      }
                      if (context.mounted) Navigator.of(context).pop(v);
                    }
                  : null,
            ),
          ),
      ]),
      Opt(title: 'Always use my choice', sub: 'Change it later in Settings › Connection type', selected: remember, check: true, onTap: () => setState(() => remember = !remember)),
    ]);
  }
}

/// Transfer options: duplicates, checking, dates, freeing space.
Future<void> showTransferOptions(BuildContext context) => showSheet(context, (c) => const _OptionsSheet());

class _OptionsSheet extends StatefulWidget {
  const _OptionsSheet();
  @override
  State<_OptionsSheet> createState() => _OptionsSheetState();
}

class _OptionsSheetState extends State<_OptionsSheet> {
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final s = engine.settings;
    void set(VoidCallback f) {
      setState(f);
      engine.save();
    }

    Widget dup(String v, String l, String sub) => Opt(title: l, sub: sub, selected: s.dup == v, onTap: () => set(() => s.dup = v));
    Widget ck(bool val, String l, String sub, ValueChanged<bool> f) => Row1(title: l, sub: sub, trail: Toggle(val, (v) => set(() => f(v))));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetTitle('Transfer options'),
      const H3('If a file is already there'),
      Group(color: pal.bg, children: [
        dup('ask', 'Ask me each time', 'Says how many are already there, then you choose'),
        dup('skip', 'Skip it', 'Fastest; nothing is copied twice'),
        dup('both', 'Keep both', 'Adds “(1)” to the new copy'),
        dup('replace', 'Replace if newer', 'Keeps the most recent version'),
      ]),
      const H3('More'),
      Group(color: pal.bg, children: [
        ck(s.verify, 'Check every file after copying', 'Makes sure nothing got corrupted', (v) => s.verify = v),
        ck(s.keepDates, 'Keep folders and dates', 'Files keep their folders and original dates', (v) => s.keepDates = v),
        ck(s.freeUp, 'Free up space afterwards', 'Deletes from this device only after the copy is checked', (v) {
          s.freeUp = v;
          if (v) s.verify = true;
        }),
      ]),
      if (s.freeUp) Note(icon: Icons.warning_rounded, kind: NoteKind.warn, text: 'Files are removed from this ${engine.kind} after they arrive safely.'),
      Btn('Done', big: true, onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

// ------------------------------------------------------------------ progress

/// Asks what to do with files that are already there, then lets the transfer carry on.
Future<void> askDuplicates(BuildContext context, Transfer t) async {
  var remember = false;
  final v = await showSheet<String>(context, dismissible: false, (c) {
    final pal = c.pal;
    return StatefulBuilder(builder: (c, set) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SheetTitle('Some files are already there'),
        Sub('${countText(t.conflicts)} ${t.conflicts == 1 ? 'file is' : 'files are'} already on ${t.peerName}. Nothing is sent until you choose.'),
        const SizedBox(height: 10),
        Group(color: pal.bg, children: [
          for (final (v, l, s, i) in [
            ('skip', 'Skip them', 'Recommended · nothing is copied twice', Icons.fast_forward_rounded),
            ('both', 'Keep both', 'New copies get “(1)” added', Icons.content_copy_rounded),
            ('replace', 'Replace if newer', 'Keeps the most recent version', Icons.published_with_changes_rounded),
          ])
            Row1(icon: i, title: l, sub: s, onTap: () => Navigator.of(c).pop(v)),
        ]),
        Opt(title: 'Do this every time', selected: remember, check: true, onTap: () => set(() => remember = !remember)),
        Btn('Cancel the transfer', kind: BtnKind.text, onTap: () => Navigator.of(c).pop('cancel')),
      ]);
    });
  });
  final choice = v ?? 'cancel';
  if (remember && choice != 'cancel') {
    engine.settings.dup = choice;
    await engine.save();
  }
  if (t.dupChoice != null && !t.dupChoice!.isCompleted) t.dupChoice!.complete(choice);
}

class ProgressScreen extends StatefulWidget {
  final Transfer t;
  const ProgressScreen(this.t, {super.key});
  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  bool asked = false;
  bool left = false;

  @override
  void initState() {
    super.initState();
    widget.t.addListener(_onChange);
  }

  @override
  void dispose() {
    widget.t.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    final t = widget.t;
    if (left || !mounted) return;
    if (t.status == TxStatus.asking && !asked) {
      asked = true;
      _askDup();
    }
    if (t.status == TxStatus.done) {
      left = true;
      Navigator.of(context).pushReplacement(fade(DoneScreen(t)));
    } else if (t.status == TxStatus.canceled) {
      left = true;
      Navigator.of(context).maybePop();
      snack(context, 'Stopped. What already arrived is kept.', icon: Icons.info_rounded);
    }
  }

  Future<void> _askDup() => askDuplicates(context, widget.t);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.t,
      builder: (context, _) {
        final t = widget.t;
        final pal = context.pal;
        final title = t.outgoing
            ? (t.kind == 'backup' ? 'Backing up' : t.kind == 'restore' ? 'Restoring to ${t.peerName}' : 'Sending to ${t.peerName}')
            : (t.kind == 'restore' ? 'Restoring from ${t.peerName}' : t.kind == 'backup' ? 'Backup from ${t.peerName}' : 'Receiving from ${t.peerName}');
        final secs = t.secondsLeft;
        final label = switch (t.status) {
          TxStatus.preparing => 'Getting ready…',
          TxStatus.waiting => 'Waiting for ${t.peerName}',
          TxStatus.asking => 'Waiting for you',
          TxStatus.paused => 'Paused',
          TxStatus.reconnecting => 'Reconnecting…',
          _ when t.total > 0 && t.done >= t.total => 'Finishing up…',
          _ => secs == null ? (t.outgoing ? 'Starting…' : 'Receiving…') : (secs < 60 ? 'Less than a minute left' : 'About ${durationText(secs)} left'),
        };
        if (t.status == TxStatus.failed) {
          return Screen(
            top: const TopBar(),
            body: [
              BigCheck(icon: Icons.error_rounded, bg: pal.errc, fg: pal.err),
              Title1(t.outgoing ? 'Didn’t finish' : 'Stopped', center: true),
              Lede(t.error ?? 'Something went wrong.', center: true),
              if (t.done > 0) Sub('${sizeText(t.done)} of ${sizeText(t.total)} arrived and is kept.', center: true),
            ],
            foot: [Btn('Done', big: true, onTap: () => Navigator.of(context).popUntil((r) => r.isFirst))],
          );
        }
        return Screen(
          top: const TopBar(),
          body: [
            if (t.status == TxStatus.reconnecting) Note(icon: Icons.wifi_off_rounded, kind: NoteKind.warn, title: 'Connection lost', text: 'Nothing is lost. It carries on from ${t.percent}% when ${t.peerName} is back.'),
            Title1(title, center: true),
            WaterCircle(fraction: t.fraction, still: t.status != TxStatus.sending, label: label),
            Wrap(alignment: WrapAlignment.center, spacing: 8, children: [
              for (final s in [
                '${sizeText(t.done)} of ${sizeText(t.total)}',
                if (t.link != 'folder') linkLabel(t.link) else t.peerName,
                if (t.outgoing && t.kind == 'send') t.verify ? 'checking each file' : 'not verifying',
                if (!t.outgoing) '${countText(t.files.length)} files',
              ])
                Text(s, style: TextStyle(fontSize: 15, color: pal.mut)),
            ]),
            const Spacer(),
            Sub(isPhone ? 'You can leave the app. Progress shows in your notifications.' : 'You can keep using your computer. FluidFiles tells you when it’s done.', center: true),
          ],
          foot: t.outgoing
              ? [
                  Btn(t.paused ? 'Resume' : 'Pause', icon: t.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, kind: BtnKind.tonal, big: true, onTap: t.status == TxStatus.sending || t.paused ? () => t.paused ? t.resume() : t.pause() : null),
                  Btn('Cancel', kind: BtnKind.text, onTap: () => engine.cancel(t)),
                ]
              : [Btn('Stop', kind: BtnKind.text, onTap: () => engine.cancel(t))],
        );
      },
    );
  }
}

// ------------------------------------------------------------------ done

class DoneScreen extends StatelessWidget {
  final Transfer t;
  const DoneScreen(this.t, {super.key});

  Future<String> _folder() async {
    if (t.savedTo != null) return t.savedTo!;
    if (Platform.isAndroid) return '$androidStorage/Download';
    final pics = categoriesForThisDevice().first.roots.first;
    return receivedFolder(pics);
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final sender = t.outgoing;
    final groups = t.groups.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final peer = engine.store.peers[t.peerId];
    return Screen(
      top: SizedBox(height: context.shape.short ? 8 : 24),
      body: [
        const BigCheck(),
        Title1(t.kind == 'backup' ? 'Backed up' : t.kind == 'restore' ? 'Restored' : sender ? 'All done' : 'Received', center: true),
        Lede(
          '${sizeText(t.total)} ${sender ? 'is on ${t.peerName}' : 'from ${t.peerName}'}.'
          '${t.verify ? ' Every file was checked.' : ''}'
          '${t.skipped > 0 ? ' ${countText(t.skipped)} already there ${t.skipped == 1 ? 'was' : 'were'} kept as they were.' : ''}',
          center: true,
        ),
        Group(children: [
          for (final g in groups.take(5)) Row1(lead: Icon(Icons.check_circle_rounded, color: pal.aq), title: g.key, trail: Text(sizeText(g.value), style: TextStyle(fontSize: 15, color: pal.mut))),
          if (groups.length > 5) Row1(title: 'and ${groups.length - 5} more'),
        ]),
        if (sender && peer?.kind == 'phone' && t.kind == 'send') LinkBtn('Setting up a new phone? See what’s left', onTap: () => Navigator.of(context).push(fade(const ChecklistScreen()))),
      ],
      foot: [
        if (!sender && t.kind != 'backup' && t.link != 'folder')
          Btn('Open folder', icon: Icons.folder_open_rounded, kind: BtnKind.tonal, big: true, onTap: () async => Sys.openFolder(await _folder())),
        Btn('Done', big: true, onTap: () => Navigator.of(context).popUntil((r) => r.isFirst)),
      ],
    );
  }
}

class ChecklistScreen extends StatefulWidget {
  const ChecklistScreen({super.key});
  @override
  State<ChecklistScreen> createState() => _ChecklistScreenState();
}

class _ChecklistScreenState extends State<ChecklistScreen> {
  static const items = [
    ('connect', 'Connect both phones', null),
    ('photos', 'Move photos, videos and files', null),
    ('apps', 'Reinstall your apps', 'Open each one in your app store'),
    ('sms', 'Move messages and contacts', 'Use your phone’s own backup for now'),
    ('2fa', 'Move authenticator codes', 'Do this in each authenticator app'),
    ('wipe', 'Wipe the old phone', 'Only after everything above'),
  ];
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final done = engine.settings.checklist;
    return Screen(
      top: const TopBar(title: 'New phone'),
      body: [
        Lede('${items.where((i) => done.contains(i.$1)).length} of ${items.length} done'),
        Group(children: [
          for (final (k, t, s) in items)
            Row1(
              lead: Icon(done.contains(k) ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded, color: done.contains(k) ? pal.aq : pal.mut),
              title: t,
              sub: s,
              onTap: () {
                setState(() => done.contains(k) ? done.remove(k) : done.add(k));
                engine.save();
              },
            ),
        ]),
      ],
    );
  }
}

Future<void> waitFor(Duration d) => Future.delayed(d);
