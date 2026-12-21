import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../core/engine.dart';
import '../core/store.dart';
import '../core/util.dart';
import 'backup.dart';
import 'onboarding.dart';
import 'layout.dart';
import 'send.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

const _methods = [
  ('ask', 'Ask each time', 'You pick Wi-Fi, cable or tethering when you send', Icons.help_rounded),
  ('auto', 'Automatic', 'Uses a cable when plugged in, otherwise Wi-Fi', Icons.auto_awesome_rounded),
  ('wifi', 'Same network', 'Both devices on the same Wi-Fi or wired network', Icons.wifi_rounded),
  ('usb', 'USB cable', 'Plug in; needs adb on the computer and USB debugging on the phone', Icons.usb_rounded),
  ('tether', 'USB tethering', 'A network over the cable. Turn on in Settings › Hotspot and tethering', Icons.settings_ethernet_rounded),
];

/// The settings pages that open from the list.
Widget settingsPage(String id) => switch (id) {
      'devices' => const DevicesScreen(),
      'history' => const HistoryScreen(),
      'look' => const LookScreen(),
      'notif' => const NotifScreen(),
      'perms' => const PermsScreen(fromSettings: true),
      'features' => const FeaturesScreen(),
      _ => const AboutScreen(),
    };

/// Settings: the list, and the page picked from it. Side by side when the window has room,
/// one over the other when it doesn't. Which page is open is kept by the app shell, so it
/// stays open when the window changes shape.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  ValueNotifier<String?>? _own;
  ValueNotifier<String?> get _detail => AppShell.maybeOf(context)?.settingsDetail ?? (_own ??= ValueNotifier(null));
  final _listKey = GlobalKey(debugLabel: 'settings-list');
  final _pageKeys = <String, GlobalKey>{};

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shell = AppShell.maybeOf(context);
    final detail = _detail;
    return ValueListenableBuilder<String?>(
      valueListenable: detail,
      builder: (context, id, _) => LayoutBuilder(builder: (context, box) {
        final two = context.shape.twoPane && box.maxWidth >= Breakpoints.listPane * 2;
        void close() => detail.value = null;
        final list = KeyedSubtree(
          key: shell?.settingsListKey ?? _listKey,
          child: _SettingsList(selected: two ? id : null, open: (v) => detail.value = v),
        );
        final page = id == null
            ? null
            : KeyedSubtree(
                key: shell?.detailKey(id) ?? _pageKeys.putIfAbsent(id, GlobalKey.new),
                child: PaneScope(onBack: two ? null : close, onClose: close, child: settingsPage(id)),
              );
        if (two) {
          final pal = context.pal;
          return ColoredBox(
            color: pal.bg,
            child: Row(children: [
              SizedBox(width: box.maxWidth >= 1100 ? Breakpoints.listPane + 60 : Breakpoints.listPane, child: list),
              VerticalDivider(width: 1, thickness: 1, color: pal.line),
              Expanded(
                child: page ??
                    Screen(body: [
                      const Spacer(),
                      Icon(Icons.settings_rounded, size: 48, color: pal.mut),
                      const Sub('Pick a setting to see it here.', center: true),
                      const Spacer(),
                    ]),
              ),
            ]),
          );
        }
        return Stack(fit: StackFit.expand, children: [
          Offstage(offstage: page != null, child: TickerMode(enabled: page == null, child: list)),
          ?page,
        ]);
      }),
    );
  }
}

class _SettingsList extends StatelessWidget {
  final String? selected;
  final void Function(String) open;
  const _SettingsList({required this.selected, required this.open});
  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final s = engine.settings;
      final t = s.theme;
      final sel = selected;
      return Screen(
        id: 'settings-list',
        top: const TopBar(title: 'Settings'),
        body: [
          const H3('This device'),
          Group(children: [
            Row1(lead: const Bub(Icons.badge_rounded), title: 'Name', sub: s.deviceName, chevron: true, onTap: () => _rename(context)),
          ]),
          const H3('Features'),
          Group(children: [
            Row1(
              lead: const Bub(Icons.toggle_on_rounded, second: true),
              title: 'Features',
              sub: '${isDesktop ? (s.fileManager ? 'File manager · ' : 'Simple app · ') : ''}${5 - s.featuresOff.length} of 5 on',
              chevron: true,
              selected: sel == 'features',
              onTap: () => open('features'),
            ),
          ]),
          const H3('Connection'),
          Group(children: [
            Row1(lead: const Bub(Icons.cable_rounded), title: 'Connection type', sub: _methods.firstWhere((m) => m.$1 == s.method, orElse: () => _methods.first).$2, chevron: true, onTap: () => showSheet(context, (c) => const _MethodSheet())),
            Row1(lead: const Bub(Icons.devices_rounded), title: 'Your devices', sub: engine.linked.isEmpty ? 'None yet' : '${engine.linked.length} connected before', chevron: true, selected: sel == 'devices', onTap: () => open('devices')),
            Row1(lead: const Bub(Icons.radar_rounded), title: 'Visible to devices nearby', sub: 'On the networks you’re on', trail: Toggle(s.discoverable, (v) {
              s.discoverable = v;
              engine.save();
            })),
          ]),
          const H3('Transfers'),
          Group(children: [
            Row1(lead: const Bub(Icons.tune_rounded, second: true), title: 'Transfer options', sub: '${const {'ask': 'Ask about duplicates', 'skip': 'Skip duplicates', 'both': 'Keep both copies', 'replace': 'Replace older'}[s.dup]}${s.verify ? ' · verify files' : ''}', chevron: true, onTap: () => showTransferOptions(context)),
            Row1(lead: const Bub(Icons.download_done_rounded, second: true), title: 'Accept from my devices automatically', sub: 'New devices always check a code first', trail: Toggle(s.autoAccept, (v) {
              s.autoAccept = v;
              engine.save();
            })),
            Row1(lead: const Bub(Icons.folder_rounded, second: true), title: 'Where received files are saved', sub: s.save == 'sort' ? (isPhone ? 'Sorted: photos to Pictures, music to Music…' : 'Sorted: photos to Pictures, music to Music…') : 'All in one folder', chevron: true, onTap: () => showSheet(context, (c) => const _SaveSheet())),
            Row1(lead: const Bub(Icons.swap_vert_rounded, second: true), title: 'History', sub: 'What you’ve sent and received', chevron: true, selected: sel == 'history', onTap: () => open('history')),
          ]),
          const H3('Backup'),
          Group(children: [
            Row1(lead: const Bub(Icons.cloud_done_rounded), title: 'Backup', sub: s.autoBackup ? 'Automatic' : 'Manual', chevron: true, onTap: () {
              final shell = AppShell.maybeOf(context);
              shell == null ? Navigator.of(context).push(fade(const BackupScreen())) : shell.select(1);
            }),
          ]),
          const H3('Look and feel'),
          Group(children: [
            Row1(lead: const Bub(Icons.palette_rounded, second: true), title: 'Theme and colours', sub: presets[t.preset]?.$1 ?? 'Custom', chevron: true, selected: sel == 'look', onTap: () => open('look')),
            Row1(lead: const Bub(Icons.wallpaper_rounded, second: true), title: 'Wallpaper', sub: const {'black': 'Black', 'dark': 'Dark', 'light': 'Light', 'system': 'Match system'}[t.wall], chevron: true, onTap: () => open('look')),
          ]),
          const H3('Notifications and permissions'),
          Group(children: [
            Row1(lead: const Bub(Icons.notifications_rounded), title: 'Notifications', sub: 'Progress while sending, and when done', chevron: true, selected: sel == 'notif', onTap: () => open('notif')),
            Row1(lead: const Bub(Icons.verified_user_rounded), title: 'Permissions', sub: 'What FluidTransfer is allowed to do', chevron: true, selected: sel == 'perms', onTap: () => open('perms')),
          ]),
          const H3('Privacy and security'),
          Group(children: [
            Row1(lead: const Bub(Icons.enhanced_encryption_rounded, second: true), title: 'Encryption', sub: 'Always on between your devices (TLS, checked with a 6-digit code)'),
          ]),
          const H3('About'),
          Group(children: [
            Row1(lead: const Bub(Icons.info_rounded), title: 'About and updates', sub: 'Version $kVersion', chevron: true, selected: sel == 'about', onTap: () => open('about')),
            Row1(lead: const Bub(Icons.help_rounded), title: 'Help and feedback', chevron: true, onTap: () => launchUrl(Uri.parse('https://github.com/Lin8x/FluidTransfer#readme'))),
          ]),
        ],
      );
    });
  }

  Future<void> _rename(BuildContext context) async {
    final ctl = TextEditingController(text: engine.settings.deviceName);
    final v = await showSheet<String>(context, (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SheetTitle('Name this device'),
          const Sub('Other devices see this name.'),
          const SizedBox(height: 8),
          TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.of(c).pop(v), style: TextStyle(color: c.pal.ink, fontSize: 17)),
          const SizedBox(height: 16),
          Btn('Save', big: true, onTap: () => Navigator.of(c).pop(ctl.text)),
        ]));
    if (v != null && v.trim().isNotEmpty) {
      engine.settings.deviceName = v.trim();
      await engine.save();
      engine.discovery.announce();
    }
  }
}

class _MethodSheet extends StatefulWidget {
  const _MethodSheet();
  @override
  State<_MethodSheet> createState() => _MethodSheetState();
}

class _MethodSheetState extends State<_MethodSheet> {
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final s = engine.settings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetTitle('Connection type'),
      const Sub('How FluidTransfer reaches your other devices. It doesn’t change your Wi-Fi. Every way is encrypted.'),
      const SizedBox(height: 10),
      Group(color: pal.bg, children: [
        for (final (v, l, sub, i) in _methods)
          Opt(title: '$l${v == 'auto' ? ' (recommended)' : ''}', sub: sub, selected: s.method == v, trail: Icon(i, color: pal.mut), onTap: () {
            setState(() => s.method = v);
            engine.save();
          }),
      ]),
      if (s.method == 'tether') const Note(icon: Icons.info_rounded, text: 'On the phone: Settings › Network › Hotspot and tethering › USB tethering. The computer then connects over the cable.'),
      if (s.method == 'usb') const Note(icon: Icons.info_rounded, text: 'On the phone: turn on Developer options › USB debugging. The computer needs adb (Android platform tools) installed.'),
      const Sub('Wi-Fi Direct and typed addresses: use “Connect by address” on the Send screen for other networks, like a VPN.'),
      Btn('Done', big: true, onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

class _SaveSheet extends StatefulWidget {
  const _SaveSheet();
  @override
  State<_SaveSheet> createState() => _SaveSheetState();
}

class _SaveSheetState extends State<_SaveSheet> {
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final s = engine.settings;
    final sep = Platform.isWindows ? '\\' : '/';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetTitle('Where received files are saved'),
      Sub('When another device sends something to this ${engine.kind}.'),
      const SizedBox(height: 10),
      Group(color: pal.bg, children: [
        Opt(
          title: 'Sort them for me',
          sub: isPhone ? 'Photos to Pictures, videos to Movies, music to Music, everything else to Download (each in a FluidTransfer folder)' : 'Photos to Pictures, videos to Videos, music to Music, everything else to Documents (each in a FluidTransfer folder)',
          selected: s.save == 'sort',
          onTap: () {
            setState(() => s.save = 'sort');
            engine.save();
          },
        ),
        Opt(
          title: 'Keep everything in one folder',
          sub: s.saveFolder ?? 'Downloads${sep}FluidTransfer · you can pick another',
          selected: s.save == 'one',
          onTap: () {
            setState(() => s.save = 'one');
            engine.save();
          },
        ),
      ]),
      if (s.save == 'one')
        Btn('Pick another folder', kind: BtnKind.tonal, onTap: () async {
          // ignore: deprecated_member_use
          final path = await FilePicker.getDirectoryPath(dialogTitle: 'Where received files go');
          if (path == null) return;
          setState(() => s.saveFolder = path);
          engine.save();
        }),
      const SizedBox(height: 8),
      Btn('Done', big: true, onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

// ------------------------------------------------------------------ look and feel

class LookScreen extends StatelessWidget {
  const LookScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final pal = context.pal;
      final t = engine.settings.theme;
      void set(VoidCallback f) {
        f();
        engine.save();
      }

      Widget swatchRow(int current, void Function(int) pick) => Wrap(spacing: 10, runSpacing: 10, children: [
            for (final c in swatches)
              GestureDetector(
                onTap: () => set(() => pick(c)),
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Color(c), shape: BoxShape.circle, border: Border.all(color: current == c ? pal.ink : Colors.transparent, width: 3)),
                ),
              ),
          ]);

      return Screen(
        top: const TopBar(title: 'Look and feel'),
        body: [
          Container(
            padding: const EdgeInsets.all(16),
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(color: pal.s1, borderRadius: BorderRadius.circular(pal.r1)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: pal.p, borderRadius: BorderRadius.circular(pal.r1)),
                child: Row(children: [
                  Container(width: 52, height: 52, decoration: BoxDecoration(color: pal.onP.withValues(alpha: .13), borderRadius: BorderRadius.circular(18)), child: Icon(Icons.arrow_upward_rounded, color: pal.onP, size: 28)),
                  const SizedBox(width: 14),
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Send', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: pal.onP)),
                    Text('Preview', style: TextStyle(fontSize: 14, color: pal.onP.withValues(alpha: .78))),
                  ]),
                ]),
              ),
              const SizedBox(height: 10),
              Row(children: [const Pill('Connected'), const SizedBox(width: 8), Pill(presets[t.preset]?.$1 ?? 'Custom')]),
            ]),
          ),
          const H3('Wallpaper'),
          Row(children: [
            for (final (v, l, bg, fg) in [
              ('black', 'Black', const Color(0xFF000000), const Color(0xFFF2F3F8)),
              ('dark', 'Dark', const Color(0xFF16171C), const Color(0xFFECEEF4)),
              ('light', 'Light', const Color(0xFFFBFBFE), const Color(0xFF16171C)),
              ('system', 'System', const Color(0xFF888888), const Color(0xFFFFFFFF)),
            ])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: GestureDetector(
                    onTap: () => set(() => t.wall = v),
                    child: Container(
                      height: 64,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: v == 'system' ? null : bg,
                        gradient: v == 'system' ? const LinearGradient(colors: [Color(0xFF000000), Color(0xFF000000), Color(0xFFFBFBFE), Color(0xFFFBFBFE)], stops: [0, .5, .5, 1], begin: Alignment.topLeft, end: Alignment.bottomRight) : null,
                        borderRadius: BorderRadius.circular(pal.r2),
                        border: Border.all(color: t.wall == v ? pal.p : pal.line, width: t.wall == v ? 3 : 1),
                      ),
                      child: Text(l, style: TextStyle(color: fg, fontWeight: FontWeight.w600, shadows: v == 'system' ? const [Shadow(blurRadius: 4)] : null)),
                    ),
                  ),
                ),
              ),
          ]),
          const H3('Themes'),
          Wrap(spacing: 10, runSpacing: 10, children: [
            for (final e in presets.entries)
              GestureDetector(
                onTap: () => set(() {
                  t.preset = e.key;
                  t.primary = e.value.$2;
                  t.second = e.value.$3;
                }),
                child: Container(
                  width: 96,
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(color: pal.s1, borderRadius: BorderRadius.circular(pal.r2), border: Border.all(color: t.preset == e.key ? pal.p : Colors.transparent, width: 2)),
                  child: Column(children: [
                    Container(
                      height: 36,
                      decoration: BoxDecoration(color: const Color(0xFF0D0E12), borderRadius: BorderRadius.circular(10)),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Container(width: 18, height: 18, decoration: BoxDecoration(color: Color(e.value.$2), shape: BoxShape.circle)),
                        const SizedBox(width: 6),
                        Container(width: 18, height: 18, decoration: BoxDecoration(color: Color(e.value.$3), shape: BoxShape.circle)),
                      ]),
                    ),
                    const SizedBox(height: 6),
                    Text(e.value.$1, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: pal.ink)),
                  ]),
                ),
              ),
          ]),
          const H3('Main colour'),
          swatchRow(t.primary, (c) {
            t.primary = c;
            t.preset = 'custom';
          }),
          const H3('Second colour'),
          swatchRow(t.second, (c) {
            t.second = c;
            t.preset = 'custom';
          }),
          const H3('Corners'),
          Seg(labels: const ['Square', 'Soft', 'Round'], index: t.corners, onChanged: (i) => set(() => t.corners = i)),
          H3('Text size · ${t.textScale}%'),
          Slider(value: t.textScale.toDouble(), min: 85, max: 130, divisions: 9, onChanged: (v) => set(() => t.textScale = v.round())),
          Group(children: [
            Row1(title: 'Less motion', sub: 'Turns off waves and animations', trail: Toggle(t.calm, (v) => set(() => t.calm = v))),
          ]),
          Btn('Reset to default', kind: BtnKind.text, onTap: () => set(() => engine.settings.theme = ThemeSettings())),
        ],
      );
    });
  }
}

class NotifScreen extends StatelessWidget {
  const NotifScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final s = engine.settings;
      return Screen(
        top: const TopBar(title: 'Notifications'),
        body: [
          Group(children: [
            if (isPhone)
              Row1(title: 'Show progress while sending', sub: 'A live notification that keeps the transfer going in the background', trail: Toggle(s.notifyProgress, (v) {
                s.notifyProgress = v;
                engine.save();
              })),
            Row1(title: 'Tell me when it’s done', sub: 'Or if something needs you', trail: Toggle(s.notifyDone, (v) {
              s.notifyDone = v;
              engine.save();
            })),
          ]),
          Btn('Show me what they look like', icon: Icons.visibility_rounded, kind: BtnKind.tonal, onTap: () async {
            await engine.notifier.requestPermission();
            await engine.notifier.done('All done · 41.4 GB sent', 'Everything is on your other device, every file checked. (This is a sample.)');
          }),
        ],
      );
    });
  }
}

// ------------------------------------------------------------------ features

/// Turns parts of the app on and off. Switched-off features leave the file manager's sidebar,
/// command bar, menus and Status column.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  static const features = [
    ('send', 'Send to nearby devices', 'Nearby, Share and dropping files on a device', Icons.cell_tower_rounded, false),
    ('backup', 'Backup', 'Backups, and the backup status of files', Icons.backup_rounded, false),
    ('convert', 'Convert files', 'Turn files into other formats. Not built yet', Icons.autorenew_rounded, true),
    ('encrypt', 'Encryption', 'Lock files and folders. Not built yet', Icons.lock_rounded, true),
    ('auto', 'Automations', 'Rules that move and back up files by themselves. Not built yet', Icons.bolt_rounded, true),
  ];

  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final s = engine.settings;
      return Screen(
        top: const TopBar(title: 'Features'),
        body: [
          if (isDesktop)
            Group(children: [
              Row1(
                lead: const Bub(Icons.folder_copy_rounded),
                title: 'Open as a file manager',
                sub: 'Browse, copy and send files in one window. Off: the simple Send and Backup screens',
                trail: Toggle(s.fileManager, (v) async {
                  s.fileManager = v;
                  await engine.save();
                  navKey.currentState?.pushAndRemoveUntil(fade(homeScreen()), (_) => false);
                }),
              ),
            ]),
          Group(children: [
            for (final (id, title, sub, icon, preview) in features)
              Row1(
                lead: Bub(icon, second: preview),
                title: title,
                sub: sub,
                trail: Toggle(s.feature(id), (v) {
                  v ? s.featuresOff.remove(id) : s.featuresOff.add(id);
                  engine.save();
                }),
              ),
          ]),
          const Sub('Turning a feature off hides it. Nothing is deleted.', center: true),
        ],
      );
    });
  }
}

// ------------------------------------------------------------------ devices

class DevicesScreen extends StatelessWidget {
  const DevicesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final pal = context.pal;
      final l = engine.linked;
      return Screen(
        top: const TopBar(title: 'Your devices'),
        body: l.isEmpty
            ? [BigCheck(icon: Icons.link_off_rounded, bg: pal.s1, fg: pal.mut), const Lede('None yet. Tap Send and nearby devices show up.', center: true)]
            : [
                Group(children: [
                  for (final d in l)
                    Row1(
                      icon: deviceIcon(d.kind, d.os),
                      title: d.name,
                      sub: engine.isOnline(d.id) ? '${d.os} · online' : (d.lastSeen == null ? d.os : 'Last seen ${agoText(d.lastSeen!)}'),
                      trail: Container(width: 9, height: 9, decoration: BoxDecoration(shape: BoxShape.circle, color: engine.isOnline(d.id) ? pal.aq : pal.line)),
                      onTap: () => showSheet(context, (c) => _DeviceSheet(d)),
                    ),
                ]),
              ],
        foot: const [Sub('New devices show up by themselves when you tap Send and FluidTransfer is open on them.', center: true)],
      );
    });
  }
}

class _DeviceSheet extends StatefulWidget {
  final Peer d;
  const _DeviceSheet(this.d);
  @override
  State<_DeviceSheet> createState() => _DeviceSheetState();
}

class _DeviceSheetState extends State<_DeviceSheet> {
  int step = -1;
  String? fail;
  String? speed;

  Future<void> _test() async {
    setState(() {
      step = 0;
      fail = null;
      speed = null;
    });
    try {
      final (c, r) = await engine.connect(widget.d, 'auto');
      setState(() => step = 2);
      final sw = Stopwatch()..start();
      await c.get('/v1/info');
      sw.stop();
      c.close();
      setState(() {
        step = 4;
        speed = '${linkLabel(r.link)} · answers in ${sw.elapsedMilliseconds} ms';
      });
    } catch (e) {
      setState(() => fail = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final d = widget.d;
    final steps = ['Found it', 'Secure connection', 'It’s the same device you linked', speed ?? 'Speed'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetTitle(d.name),
      Sub(d.os),
      if (step >= 0)
        for (final (i, s) in steps.indexed)
          SizedBox(
            height: 40,
            child: Row(children: [
              if (fail != null && i == step)
                Icon(Icons.error_rounded, color: pal.err)
              else if (i < step || step == 4)
                Icon(Icons.check_circle_rounded, color: pal.aq)
              else if (i == step)
                const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.4))
              else
                Icon(Icons.radio_button_unchecked_rounded, color: pal.mut),
              const SizedBox(width: 12),
              Expanded(child: Text(fail != null && i == step ? fail! : s, style: TextStyle(color: pal.ink))),
            ]),
          ),
      const SizedBox(height: 12),
      Group(color: pal.bg, children: [
        Row1(icon: Icons.network_check_rounded, title: 'Test connection', onTap: _test),
        Row1(icon: Icons.edit_rounded, title: 'Rename', onTap: () async {
          final ctl = TextEditingController(text: d.name);
          final v = await showSheet<String>(context, (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SheetTitle('Rename'),
                TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.of(c).pop(v), style: TextStyle(color: c.pal.ink, fontSize: 17)),
                const SizedBox(height: 16),
                Btn('Save', big: true, onTap: () => Navigator.of(c).pop(ctl.text)),
              ]));
          if (v != null && v.trim().isNotEmpty) {
            await engine.rename(d, v.trim());
            if (mounted) setState(() {});
          }
        }),
        Row1(icon: Icons.link_off_rounded, title: 'Unlink', sub: 'It can’t connect again until you link it again', titleColor: pal.err, onTap: () async {
          await engine.unlink(d);
          if (context.mounted) {
            Navigator.of(context).pop();
            snack(context, 'Unlinked', icon: Icons.link_off_rounded);
          }
        }),
      ]),
    ]);
  }
}

// ------------------------------------------------------------------ history

class HistoryScreen extends StatelessWidget {
  const HistoryScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final pal = context.pal;
      final h = engine.store.history;
      return Screen(
        top: const TopBar(title: 'History'),
        body: h.isEmpty
            ? [BigCheck(icon: Icons.swap_vert_rounded, bg: pal.s1, fg: pal.mut), const Lede('Nothing sent yet.', center: true)]
            : [
                Group(children: [
                  for (final e in h.take(100))
                    Row1(
                      lead: Icon(e.status == 'failed' ? Icons.error_rounded : e.outgoing ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, color: e.status == 'failed' ? pal.err : pal.mut),
                      title: e.title,
                      subWidget: Text.rich(TextSpan(style: TextStyle(fontSize: 13, color: pal.mut), children: [
                        TextSpan(text: '${e.outgoing ? 'To' : 'From'} ${e.peerName} · ${dayText(e.when)} · '),
                        if (e.status == 'failed')
                          TextSpan(text: 'Stopped at ${e.total == 0 ? 0 : (e.bytes / e.total * 100).floor()}%', style: TextStyle(color: pal.err))
                        else if (e.status == 'canceled')
                          const TextSpan(text: 'Canceled')
                        else
                          TextSpan(text: sizeText(e.total)),
                      ])),
                      trail: e.outgoing && !e.backup && e.paths.isNotEmpty && engine.store.peers[e.peerId] != null
                          ? Btn(e.status == 'failed' ? 'Resume' : 'Resend', kind: BtnKind.plain, small: true, onTap: () => startSendPaths(context, engine.store.peers[e.peerId]!, e.paths))
                          : null,
                    ),
                ]),
              ],
      );
    });
  }
}

// ------------------------------------------------------------------ about

class AboutScreen extends StatefulWidget {
  const AboutScreen({super.key});
  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  String state = 'idle'; // idle | checking | found | none | error
  String? latest;
  String? notes;
  String? url;

  Future<void> _check() async {
    setState(() => state = 'checking');
    try {
      final c = HttpClient()..userAgent = 'FluidTransfer/$kVersion';
      final rq = await c.getUrl(Uri.parse('https://api.github.com/repos/Lin8x/FluidTransfer/releases/latest'));
      rq.headers.set('accept', 'application/vnd.github+json');
      final rs = await rq.close().timeout(const Duration(seconds: 10));
      final j = jsonDecode(await rs.transform(utf8.decoder).join()) as Map;
      c.close();
      engine.settings.lastUpdateCheck = DateTime.now();
      await engine.save();
      final tag = '${j['tag_name'] ?? ''}'.replaceFirst('v', '');
      if (tag.isEmpty) throw Exception('no release');
      setState(() {
        latest = tag;
        url = j['html_url'];
        notes = '${j['name'] ?? ''}';
        state = _newer(tag, kVersion) ? 'found' : 'none';
      });
    } catch (_) {
      setState(() => state = 'error');
    }
  }

  bool _newer(String a, String b) {
    List<int> v(String s) => s.split(RegExp(r'[.+-]')).take(3).map((x) => int.tryParse(x) ?? 0).toList();
    final x = v(a), y = v(b);
    for (var i = 0; i < 3; i++) {
      final xi = i < x.length ? x[i] : 0, yi = i < y.length ? y[i] : 0;
      if (xi != yi) return xi > yi;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final s = engine.settings;
    final last = s.lastUpdateCheck;
    final u = switch (state) {
      'checking' => const Pill('Checking…', spinner: true),
      'found' => Note(icon: Icons.system_update_rounded, title: 'Version $latest is ready', text: 'Download it from the release page. Check it with SHA256SUMS if you like.', action: 'Get it', onAction: () => launchUrl(Uri.parse(url!))),
      'none' => const Note(icon: Icons.verified_rounded, kind: NoteKind.ok, text: 'You have the latest version.'),
      'error' => Note(icon: Icons.cloud_off_rounded, kind: NoteKind.warn, text: 'Couldn’t check right now.', action: 'Try again', onAction: _check),
      _ => Btn('Check for updates', kind: BtnKind.tonal, onTap: _check),
    };
    return Screen(
      top: const TopBar(title: 'About and updates'),
      body: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
          child: Column(children: [const Logo(size: 84), const SizedBox(height: 8), Text('FluidTransfer', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: pal.ink))]),
        ),
        Group(children: [
          Row1(title: 'Version', trail: Text(kVersion, style: TextStyle(color: pal.mut))),
          Row1(title: 'Last checked', trail: Text(last == null ? 'Never' : '${dayText(last)}, ${timeText(last)}', style: TextStyle(color: pal.mut))),
          Row1(title: 'This device', sub: '${engine.settings.deviceName} · $osName · port ${engine.port}'),
        ]),
        u,
        const SizedBox(height: 14),
        Group(children: [
          Row1(title: 'Source code', sub: 'github.com/Lin8x/FluidTransfer · Apache-2.0', chevron: true, onTap: () => launchUrl(Uri.parse('https://github.com/Lin8x/FluidTransfer'))),
        ]),
        const Sub('Checking for updates asks GitHub for the latest release. It sends nothing about you.', center: true),
      ],
    );
  }
}
