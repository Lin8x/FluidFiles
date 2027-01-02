import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../core/engine.dart';
import '../core/names.dart';
import '../core/store.dart';
import '../core/util.dart';
import '../files/apps.dart';
import '../files/archives.dart';
import '../files/kinds.dart';
import '../files/organize.dart';
import '../files/places.dart';
import '../files/quick_key.dart';
import '../files/system.dart';
import '../files/trash.dart';
import 'files/fm_cloud.dart' show BackupMoved;
import 'layout.dart';
import 'look.dart';
import 'onboarding.dart';
import 'send.dart';
import 'theme.dart';
import 'update.dart';
import 'widgets.dart';

const _methods = [
  ('ask', 'Ask each time', 'You pick Wi-Fi, cable or tethering when you send', Icons.help_rounded),
  ('auto', 'Automatic', 'Uses a cable when plugged in, otherwise Wi-Fi', Icons.auto_awesome_rounded),
  ('wifi', 'Same network', 'Both devices on the same Wi-Fi or wired network', Icons.wifi_rounded),
  ('usb', 'USB cable', 'Plug in; needs adb on the computer and USB debugging on the phone', Icons.usb_rounded),
  ('tether', 'USB tethering', 'A network over the cable. Turn on in Settings › Hotspot and tethering', Icons.settings_ethernet_rounded),
];

/// One section of Settings: its id, name, icon, and the feature it belongs to.
class SettingsSection {
  final String id, name;
  final IconData icon;
  final String? feature;
  final Widget Function() page;

  /// The colour of its little tile.
  final Color tile;
  const SettingsSection(this.id, this.name, this.icon, this.page, {this.feature, this.tile = const Color(0xFF8E8E93)});
}

final settingsSections = <SettingsSection>[
  SettingsSection('features', 'Features', Icons.toggle_on_outlined, () => const FeaturesScreen(), tile: const Color(0xFF34A853)),
  SettingsSection('backup', 'Backup', Icons.backup_outlined, () => const BackupMoved(), feature: 'backup', tile: const Color(0xFF0A84FF)),
  SettingsSection('devices', 'Your devices', Icons.devices_rounded, () => const DevicesScreen(), tile: const Color(0xFF5E5CE6)),
  SettingsSection('auto', 'Automations', Icons.bolt_rounded, () => const AutomationsScreen(), feature: 'auto', tile: const Color(0xFFFF9F0A)),
  SettingsSection('receive', 'Receiving', Icons.download_rounded, () => const ReceivingScreen(), tile: const Color(0xFF0A84FF)),
  SettingsSection('conn', 'Connection', Icons.wifi_rounded, () => const ConnectionScreen(), tile: const Color(0xFF0A84FF)),
  SettingsSection('privacy', 'Privacy', Icons.shield_outlined, () => const PrivacyScreen(), tile: const Color(0xFF2F7CF6)),
  SettingsSection('look', 'Appearance', Icons.palette_outlined, () => const LookScreen(), tile: const Color(0xFF32ADE6)),
  SettingsSection('icons', 'File icons', Icons.interests_outlined, () => const FileIconsScreen(), tile: const Color(0xFF5E5CE6)),
  SettingsSection('copying', 'Copying', Icons.file_copy_outlined, () => const CopyingScreen(), tile: const Color(0xFF34A853)),
  SettingsSection('bars', 'Toolbar and sidebar', Icons.dashboard_customize_outlined, () => const BarsScreen()),
  SettingsSection('integr', 'System integration', Icons.ads_click_rounded, () => const IntegrationScreen()),
  SettingsSection('types', 'File types', Icons.extension_outlined, () => const FileTypesScreen()),
  SettingsSection('notif', 'Notifications', Icons.notifications_outlined, () => const NotifScreen(), tile: const Color(0xFFFF453A)),
  SettingsSection('about', 'About and updates', Icons.info_outline_rounded, () => const AboutScreen()),
];

/// Settings. With room, the sections are listed beside the open one. On narrow windows it
/// works like a phone: the list of sections, then one section with a way back. The open
/// section is kept by the window, so it stays open when the window changes shape.
class SettingsScreen extends StatefulWidget {
  final ValueNotifier<String?> section;
  const SettingsScreen({super.key, required this.section});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _listKey = GlobalKey(debugLabel: 'settings-list');
  final _pageKeys = <String, GlobalKey>{};

  @override
  Widget build(BuildContext context) {
    final sec = widget.section;
    return ListenableBuilder(
      listenable: Listenable.merge([sec, engine]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          final pal = context.pal;
          final two = box.maxWidth >= Breakpoints.pagePanes;
          final shown = [for (final s in settingsSections) if (s.feature == null || engine.settings.feature(s.feature!)) s];
          final open = shown.where((s) => s.id == sec.value).firstOrNull ?? (two ? shown.first : null);
          void close() => sec.value = null;
          final list = KeyedSubtree(
            key: _listKey,
            child: _SectionList(sections: shown, selected: two ? open?.id : null, big: !two, open: (v) => sec.value = v),
          );
          final page = open == null
              ? null
              : KeyedSubtree(
                  key: _pageKeys.putIfAbsent(open.id, GlobalKey.new),
                  child: PaneScope(onBack: two ? null : close, onClose: close, child: open.page()),
                );
          return ColoredBox(
            color: pal.bg,
            child: two
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: box.maxWidth >= 900 ? 236 : 212, child: list),
                      VerticalDivider(width: 1, thickness: 1, color: pal.line),
                      Expanded(child: page!),
                    ],
                  )
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      Offstage(offstage: page != null, child: TickerMode(enabled: page == null, child: list)),
                      ?page,
                    ],
                  ),
          );
        },
      ),
    );
  }
}

class _SectionList extends StatelessWidget {
  final List<SettingsSection> sections;
  final String? selected;

  /// The phone layout: taller rows with an arrow.
  final bool big;
  final void Function(String) open;
  const _SectionList({required this.sections, required this.selected, required this.big, required this.open});

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    return ListView(
      key: const PageStorageKey<String>('scroll:settings-list'),
      padding: EdgeInsets.symmetric(horizontal: big ? 12 : 10, vertical: 14),
      children: [
        for (final s in sections) ...[
          if (s.id == 'receive') const SizedBox(height: 12),
          Semantics(
            selected: selected == s.id,
            child: Material(
              color: selected == s.id ? pal.p : Colors.transparent,
              borderRadius: BorderRadius.circular(pal.r2),
              child: InkWell(
                onTap: () => open(s.id),
                borderRadius: BorderRadius.circular(pal.r2),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: big ? 52 : 38),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    child: Row(
                      children: [
                        Container(
                          width: big ? 30 : 26,
                          height: big ? 30 : 26,
                          decoration: BoxDecoration(color: s.tile, borderRadius: BorderRadius.circular(7)),
                          child: Icon(s.icon, size: big ? 20 : 18, color: Colors.white),
                        ),
                        SizedBox(width: big ? 14 : 11),
                        Expanded(
                          child: Text(s.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: big ? 16.5 : 15, fontWeight: selected == s.id ? FontWeight.w500 : FontWeight.w400, color: selected == s.id ? pal.onP : pal.ink)),
                        ),
                        if (big) Icon(Icons.chevron_right_rounded, size: 22, color: pal.mut),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// A settings page: a title, then groups of rows. Rebuilds when a setting changes.
class SetPage extends StatelessWidget {
  final String title;
  final List<Widget> Function(BuildContext context, Settings s) rows;
  const SetPage(this.title, this.rows, {super.key});
  @override
  Widget build(BuildContext context) => Watch(
    builder: (context) => Screen(id: 'set-$title', fill: false, top: TopBar(title: title), body: rows(context, engine.settings)),
  );
}

void _set(VoidCallback f) {
  f();
  engine.save();
}

Future<void> _rename(BuildContext context) async {
  final ctl = TextEditingController(text: engine.settings.deviceName);
  final v = await showSheet<String>(
    context,
    (c) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SheetTitle('Name this device'),
        const Sub('Other devices see this name.'),
        const SizedBox(height: 8),
        TextField(
          controller: ctl,
          autofocus: true,
          onSubmitted: (v) => Navigator.of(c).pop(v),
          style: TextStyle(color: c.pal.ink, fontSize: 16.5),
        ),
        const SizedBox(height: 16),
        Btn('Save', big: true, onTap: () => Navigator.of(c).pop(ctl.text)),
      ],
    ),
  );
  if (v != null && v.trim().isNotEmpty) {
    engine.settings.deviceName = v.trim();
    await engine.save();
    engine.discovery.announce();
  }
}

class ReceivingScreen extends StatelessWidget {
  const ReceivingScreen({super.key});
  @override
  Widget build(BuildContext context) => SetPage('Receiving', (context, s) => [
    Group(children: [
      Row1(icon: Icons.folder_rounded, title: 'Where received files are saved', sub: s.save == 'sort' ? 'Sorted: photos to Pictures, music to Music…' : s.saveFolder ?? 'All in one folder', chevron: true, onTap: () => showSheet(context, (c) => const _SaveSheet())),
      SettingRow(
        title: 'If a file is already there',
        sub: 'Also used when you send',
        control: SelectBtn(value: s.dup, options: const [('ask', 'Ask me each time'), ('skip', 'Skip it'), ('both', 'Keep both'), ('replace', 'Replace if newer')], onChanged: (v) => _set(() => s.dup = v)),
      ),
      SettingRow.toggle(title: 'Accept from my devices without asking', sub: 'New devices always check a code first', value: s.autoAccept, onChanged: (v) => _set(() => s.autoAccept = v)),
      SettingRow.toggle(title: 'Check every file after it arrives', sub: 'Makes sure nothing got corrupted', value: s.verify, onChanged: (v) => _set(() => s.verify = v)),
      SettingRow.toggle(title: 'Keep folders and dates', value: s.keepDates, onChanged: (v) => _set(() => s.keepDates = v)),
    ]),
    Group(children: [
      Row1(icon: Icons.swap_vert_rounded, title: 'History', sub: 'What you’ve sent and received', chevron: true, onTap: () => Navigator.of(context).push(fade(const HistoryScreen()))),
    ]),
  ]);
}

class ConnectionScreen extends StatelessWidget {
  const ConnectionScreen({super.key});
  @override
  Widget build(BuildContext context) => SetPage('Connection', (context, s) => [
    Group(children: [
      Row1(icon: Icons.cable_rounded, title: 'How to connect', sub: _methods.firstWhere((m) => m.$1 == s.method, orElse: () => _methods.first).$2, chevron: true, onTap: () => showSheet(context, (c) => const _MethodSheet())),
      Row1(icon: Icons.lan_rounded, title: 'Connect by address', sub: 'For devices on another network, like a VPN', chevron: true, onTap: () => Navigator.of(context).push(fade(const ConnectAddressScreen()))),
    ]),
    const Sub('FluidFiles never changes your Wi-Fi. Every way is encrypted.'),
  ]);
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});
  @override
  Widget build(BuildContext context) => SetPage('Privacy', (context, s) => [
    Group(children: [
      Row1(icon: Icons.badge_rounded, title: 'This device’s name', sub: s.deviceName, chevron: true, onTap: () => _rename(context)),
      SettingRow.toggle(icon: Icons.radar_rounded, title: 'Visible to devices nearby', sub: 'On the networks you’re on', value: s.discoverable, onChanged: (v) => _set(() => s.discoverable = v)),
      const Row1(icon: Icons.lock_rounded, title: 'Encrypted between your devices', sub: 'Always on. Devices check each other’s keys with a 6-digit code.'),
    ]),
    Group(children: [
      Row1(icon: Icons.verified_user_rounded, title: 'Permissions', sub: 'What FluidFiles is allowed to do', chevron: true, onTap: () => Navigator.of(context).push(fade(const PermsScreen(fromSettings: true)))),
      Row1(
        icon: Icons.delete_sweep_rounded,
        title: 'Clear history',
        sub: '${engine.store.history.length} transfer${engine.store.history.length == 1 ? '' : 's'}',
        onTap: engine.store.history.isEmpty
            ? null
            : () async {
                final yes = await showSheet<bool>(context, (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const SheetTitle('Clear the history?'),
                  const Sub('The list of what you’ve sent and received is removed. The files stay.'),
                  const SizedBox(height: 14),
                  Btn('Clear', big: true, onTap: () => Navigator.of(c).pop(true)),
                  const SizedBox(height: 8),
                  Btn('Cancel', kind: BtnKind.text, onTap: () => Navigator.of(c).pop(false)),
                ]));
                if (yes != true) return;
                engine.store.history.clear();
                await engine.store.saveHistory();
                await engine.save();
              },
      ),
    ]),
  ]);
}

/// How files are copied and moved on this device.
class CopyingScreen extends StatelessWidget {
  const CopyingScreen({super.key});
  @override
  Widget build(BuildContext context) => SetPage('Copying', (context, s) {
    void put(String k, Object v) => _set(() => s.fm[k] = v);
    return [
      Group(children: [
        SettingRow.toggle(title: 'Check every copy', sub: 'Reads it back and compares it with the original. Takes about twice as long.', value: s.fm['copyCheck'] == true, onChanged: (v) => put('copyCheck', v)),
        SettingRow(
          title: 'Speed limit',
          sub: 'Leaves room for other programs',
          control: SelectBtn(value: (s.fm['copyLimit'] as num?)?.toInt() ?? 0, options: const [(0, 'Full speed'), (100000000, '100 MB a second'), (20000000, '20 MB a second'), (5000000, '5 MB a second')], onChanged: (v) => put('copyLimit', v)),
        ),
        SettingRow(
          title: 'Several copies',
          sub: 'One after another is faster on hard disks',
          control: SelectBtn(value: s.fm['copyInTurn'] == true, options: const [(false, 'At the same time'), (true, 'One after another')], onChanged: (v) => put('copyInTurn', v)),
        ),
        SettingRow.toggle(title: 'Go on after a restart', sub: 'A copy that was cut off starts again where it stopped', value: s.fm['copyGoOn'] != false, onChanged: (v) => put('copyGoOn', v)),
        SettingRow.toggle(title: 'Ask before moving to the $trashName', value: s.fm['askTrash'] == true, onChanged: (v) => put('askTrash', v)),
      ]),
    ];
  });
}

/// Which menus and windows open: the app's, or the system's own.
class IntegrationScreen extends StatelessWidget {
  const IntegrationScreen({super.key});
  @override
  Widget build(BuildContext context) => SetPage('System integration', (context, s) {
    final d = Desk.here, phone = d == Desk.android;
    return [
      Group(children: [
        Row1(title: 'This ${engine.kind}', sub: 'Found automatically. Decides which system menus and windows open.', trail: Text(d.label, style: TextStyle(fontSize: 15, color: context.pal.mut))),
        SettingRow(
          title: phone ? 'Touch and hold opens' : 'Right-click opens',
          sub: phone ? 'The other one is always at the bottom of the menu' : 'The other one is always at the bottom of the menu, or Shift+right-click',
          control: SelectBtn(value: s.rightClick, options: [('app', 'FluidFiles menu'), ('system', '${d.label} menu')], onChanged: (v) => _set(() => s.rightClick = v)),
        ),
        if (d == Desk.win11)
          SettingRow(
            title: 'Windows menu style',
            sub: 'Match Windows, or always show the full classic menu',
            control: SelectBtn(value: s.winMenu, options: const [('auto', 'Match Windows'), ('new', 'New Windows 11 menu'), ('classic', 'Classic menu with everything')], onChanged: (v) => _set(() => s.winMenu = v)),
          ),
        if (d.properties.isNotEmpty)
          SettingRow(
            title: 'Properties opens',
            control: SelectBtn(value: s.propsOpens, options: [('app', 'FluidFiles Properties'), ('system', d.properties)], onChanged: (v) => _set(() => s.propsOpens = v)),
          ),
        SettingRow.toggle(title: 'Open with one click', sub: 'A click opens files and folders. ${Platform.isMacOS ? '⌘-click' : 'Ctrl+click'} or a box selects them.', value: s.fm['oneClick'] ?? false, onChanged: (v) => _set(() => s.fm['oneClick'] = v)),
        SettingRow.toggle(title: 'Open the last tabs again', sub: 'FluidFiles starts with the folders that were open', value: s.fm['restoreTabs'] ?? true, onChanged: (v) => _set(() => s.fm['restoreTabs'] = v)),
        if (QuickKey.possible) const _QuickSearchRow(),
        SettingRow.toggle(title: 'Offer the system menu', sub: '“Show more options” at the bottom of the FluidFiles menu', value: s.feature('osmenu'), onChanged: (v) => _set(() => v ? s.featuresOff.remove('osmenu') : s.featuresOff.add('osmenu'))),
      ]),
    ];
  });
}

/// Quick search from any program. Says which keys open it, or why none do.
class _QuickSearchRow extends StatefulWidget {
  const _QuickSearchRow();
  @override
  State<_QuickSearchRow> createState() => _QuickSearchRowState();
}

class _QuickSearchRowState extends State<_QuickSearchRow> {
  bool _busy = false;
  late bool _failed = engine.settings.fm['quickKey'] == true && QuickKey.keys == null;

  Future<void> _turn(bool on) async {
    setState(() => _busy = true);
    final ok = await QuickKey.set(on);
    _set(() => engine.settings.fm['quickKey'] = on && ok);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _failed = on && !ok;
    });
  }

  @override
  Widget build(BuildContext context) => SettingRow.toggle(
    title: 'Quick search from any program',
    sub: _busy
        ? 'Waiting for the system…'
        : _failed
        ? Platform.isLinux
              ? 'Your desktop didn’t give FluidFiles the keys. In its shortcut settings you can give keys to “Quick search” of FluidFiles yourself.'
              : 'Another program already uses ${Platform.isMacOS ? '⌥Space' : 'Alt+Space'}. Close it or change its keys, then try again.'
        : QuickKey.keys != null
        ? 'Opens with ${QuickKey.keys} while FluidFiles is running'
        : '${Platform.isMacOS ? '⌥Space' : 'Alt+Space'} opens it while FluidFiles is running',
    value: engine.settings.fm['quickKey'] == true,
    onChanged: _busy ? (_) {} : (v) => unawaited(_turn(v)),
  );
}

/// What opens what, and every archive format.
class FileTypesScreen extends StatefulWidget {
  const FileTypesScreen({super.key});
  @override
  State<FileTypesScreen> createState() => _FileTypesScreenState();
}

class _FileTypesScreenState extends State<FileTypesScreen> {
  static const _common = ['jpg', 'png', 'heic', 'mp4', 'mkv', 'mp3', 'flac', 'pdf', 'docx', 'xlsx', 'pptx', 'txt', 'html', 'json', 'epub', 'zip'];
  final _apps = <String, List<AppRef>>{};
  ArcTools? _tools;
  final _more = <String>[];

  @override
  void initState() {
    super.initState();
    ArcTools.find().then((t) {
      if (mounted) setState(() => _tools = t);
    });
    _load([..._common, ..._chosen]);
  }

  Iterable<String> get _chosen => ((engine.settings.openWith['ext'] as Map?) ?? const {}).keys.cast<String>();

  Future<void> _load(Iterable<String> exts) async {
    for (final e in exts) {
      if (_apps.containsKey(e)) continue;
      final l = await SystemApps.instance.appsFor(p.join(homePath, 'file.$e'));
      if (!mounted) return;
      setState(() => _apps[e] = l);
    }
  }

  Future<void> _add() async {
    final ctl = TextEditingController();
    final v = await showSheet<String>(context, (c) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetTitle('Another file type'),
      const Sub('Type the ending, like “psd”.'),
      const SizedBox(height: 8),
      TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.of(c).pop(v), style: TextStyle(color: c.pal.ink, fontSize: 16.5)),
      const SizedBox(height: 16),
      Btn('Add', big: true, onTap: () => Navigator.of(c).pop(ctl.text)),
    ]));
    final e = (v ?? '').trim().toLowerCase().replaceFirst(RegExp(r'^\.+'), '');
    if (!RegExp(r'^[a-z0-9_+-]{1,16}$').hasMatch(e)) return;
    setState(() => _more.add(e));
    await _load([e]);
  }

  @override
  Widget build(BuildContext context) => SetPage('File types', (context, s) {
    final pal = context.pal;
    final choices = OpenChoices(s.openWith, engine.save);
    final exts = {..._common, ..._chosen, ..._more};
    return [
      Sub('Everything opens with what ${Desk.here.label} picks, unless you change it here or in “Open with”.'),
      Group(children: [
        for (final e in exts)
          SettingRow(
            title: '.$e',
            sub: kindText('file.$e'),
            control: Builder(builder: (context) {
              final apps = _apps[e] ?? const <AppRef>[], mine = choices.forExt(e);
              final arc = isArchiveName('file.$e');
              final sys = arc && s.arcFolders ? 'FluidFiles (opens like a folder)' : 'System default${apps.isEmpty ? '' : ' (${apps.first.name})'}';
              final all = {...apps, ?mine};
              return SelectBtn<AppRef?>(label: 'Opens .$e files', value: mine, options: [(null, sys), for (final a in all) (a, a.name)], onChanged: (a) => choices.setExt(e, a));
            }),
          ),
        Row1(icon: Icons.add_rounded, title: 'Another file type…', onTap: _add),
      ]),
      const H3('Archives'),
      Group(children: [
        SettingRow.toggle(title: 'Open archives like folders', sub: 'Off: they open in your archive app', value: s.arcFolders, onChanged: (v) => _set(() => s.arcFolders = v)),
        SettingRow(
          title: 'After extracting',
          control: SelectBtn(value: s.arcAfter, options: [('open', 'Open the new folder'), ('stay', 'Stay here'), ('trash', 'Move the archive to the $trashName')], onChanged: (v) => _set(() => s.arcAfter = v)),
        ),
      ]),
      Group(children: [
        for (final f in arcFormats)
          if (_tools case final t?)
            Row1(
              title: f.label,
              sub: t.canOpen(f) || f.create ? 'Open, extract${f.create || (f.exts.contains('7z') && t.sevenZip != null) ? ', create' : ''}' : Platform.isAndroid ? 'Not on Android. FluidFiles on a computer can open them.' : 'Install 7-Zip to open these',
              trail: Icon(t.canOpen(f) ? Icons.check_circle_rounded : Icons.remove_circle_outline_rounded, size: 20, color: t.canOpen(f) ? pal.p : pal.mut, semanticLabel: t.canOpen(f) ? 'Works here' : 'Doesn’t work here'),
            ),
      ]),
    ];
  });
}

/// Rules that run by themselves: folders that keep themselves organized.
class AutomationsScreen extends StatelessWidget {
  const AutomationsScreen({super.key});

  Future<void> _add() async {
    // ignore: deprecated_member_use
    final dir = await FilePicker.getDirectoryPath(dialogTitle: 'Pick a folder to keep organized');
    if (dir == null || engine.settings.organize.any((r) => p.equals('${r['dir']}', dir))) return;
    _set(() => engine.settings.organize = [...engine.settings.organize, OrganizeRule(dir, OrganizeBy.kind).toJson()]);
  }

  @override
  Widget build(BuildContext context) => SetPage('Automations', (context, s) {
    final rules = [for (final r in s.organize) ?OrganizeRule.fromJson(r)];
    void save() => _set(() => s.organize = [for (final r in rules) r.toJson()]);
    return [
      const Sub('New files in these folders are sorted into subfolders while FluidFiles is open. Files that were already there stay put, and you can undo each one.'),
      Group(children: [
        for (final r in rules)
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: Row(children: [
              Expanded(
                child: SettingRow(
                  icon: Icons.auto_awesome_mosaic_rounded,
                  title: p.basename(r.dir),
                  sub: r.dir,
                  control: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(
                      child: SelectBtn(
                        value: r.by,
                        options: [for (final b in OrganizeBy.values) (b, 'By ${b.label.toLowerCase()}')],
                        onChanged: (v) {
                          r.by = v;
                          save();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Toggle(r.on, (v) {
                      r.on = v;
                      save();
                    }),
                  ]),
                ),
              ),
              IconBtn(
                icon: Icons.close_rounded,
                label: 'Remove this rule',
                onTap: () {
                  rules.remove(r);
                  save();
                },
              ),
            ]),
          ),
        Row1(icon: Icons.add_rounded, title: 'Keep a folder organized…', onTap: _add),
      ]),
    ];
  });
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
      const Sub('How FluidFiles reaches your other devices. It doesn’t change your Wi-Fi. Every way is encrypted.'),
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
          sub: isPhone ? 'Photos to Pictures, videos to Movies, music to Music, everything else to Download (each in a FluidFiles folder)' : 'Photos to Pictures, videos to Videos, music to Music, everything else to Documents (each in a FluidFiles folder)',
          selected: s.save == 'sort',
          onTap: () {
            setState(() => s.save = 'sort');
            engine.save();
          },
        ),
        Opt(
          title: 'Keep everything in one folder',
          sub: s.saveFolder ?? 'Downloads$sep$appName · you can pick another',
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

/// Turns parts of the app on and off. What's off leaves the sidebar, menus and Settings.
class FeaturesScreen extends StatelessWidget {
  const FeaturesScreen({super.key});

  static const features = [
    ('send', 'Send and receive', 'Nearby, Share and dropping files on a device', Icons.cell_tower_rounded),
    ('backup', 'Backup', 'Back up folders and phones, and see earlier versions', Icons.backup_rounded),
    ('cloud', 'Cloud accounts', 'Nextcloud, S3, SFTP and others, synced with a folder here', Icons.cloud_rounded),
    ('auto', 'Automations', 'Folders that keep themselves organized', Icons.bolt_rounded),
    ('osmenu', 'System menus', '“Show more options” opens the system’s own menu', Icons.ads_click_rounded),
  ];

  @override
  Widget build(BuildContext context) => SetPage('Features', (context, s) => [
    const Sub('Turn on only what you want. With everything off it’s still a fast file manager.'),
    Group(children: [
      for (final (id, title, sub, icon) in features)
        SettingRow.toggle(icon: icon, title: title, sub: sub, value: s.feature(id), onChanged: (v) => _set(() => v ? s.featuresOff.remove(id) : s.featuresOff.add(id))),
    ]),
    const Sub('Turning something off hides it. Nothing is deleted.'),
  ]);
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
        foot: const [Sub('New devices show up by themselves when you tap Send and FluidFiles is open on them.', center: true)],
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
                TextField(controller: ctl, autofocus: true, onSubmitted: (v) => Navigator.of(c).pop(v), style: TextStyle(color: c.pal.ink, fontSize: 16.5)),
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
                      subWidget: Text.rich(TextSpan(style: TextStyle(fontSize: 15, color: pal.mut), children: [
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

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) => Watch(
    also: updates,
    builder: (context) {
      final pal = context.pal, s = engine.settings, last = s.lastUpdateCheck;
      return Screen(
        fill: false,
        top: const TopBar(title: 'About and updates'),
        body: [
          Padding(
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 18),
            child: Column(children: [const Logo(size: 84), const SizedBox(height: 8), Text('FluidFiles', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: pal.ink))]),
          ),
          Group(children: [
            Row1(title: 'Version', trail: Text(kVersion, style: TextStyle(color: pal.mut))),
            Row1(title: 'Last checked', trail: Text(last == null ? 'Never' : '${dayText(last)}, ${timeText(last)}', style: TextStyle(color: pal.mut))),
            SettingRow(
              title: 'Updates',
              sub: s.updates == 'off' ? 'Only when you press Check for updates' : 'Looks when you open FluidFiles',
              control: SelectBtn(
                label: 'Updates',
                value: s.updates,
                options: const [('ask', 'Ask first'), ('auto', 'Download, then ask'), ('off', 'Off')],
                onChanged: (v) => _set(() => s.updates = v),
              ),
            ),
            Row1(title: 'This device', sub: '${s.deviceName} · $osName · port ${engine.port}'),
          ]),
          const UpdateStatus(),
          const SizedBox(height: 14),
          Group(children: [
            Row1(title: 'Source code', sub: 'github.com/Lin8x/FluidFiles · Apache-2.0', chevron: true, onTap: () => launchUrl(Uri.parse('https://github.com/Lin8x/FluidFiles'))),
          ]),
          const Sub('Checking for updates asks GitHub for the latest release. It sends nothing about you.', center: true),
        ],
      );
    },
  );
}
