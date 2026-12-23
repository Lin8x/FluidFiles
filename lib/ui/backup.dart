import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../app.dart';
import '../cloud/service.dart' show CloudAccount;
import '../core/backup.dart';
import '../core/categories.dart';
import '../core/store.dart';
import '../core/util.dart';
import 'files/fm_cloud.dart' show CloudTile;
import 'layout.dart';
import 'send.dart';
import 'theme.dart';
import 'widgets.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  bool starting = false;

  Future<void> _now() async {
    if (engine.settings.backupPlaces.isEmpty) {
      await showPlaces(context);
      if (engine.settings.backupPlaces.isEmpty) return;
    }
    setState(() => starting = true);
    final t = await engine.backupNow();
    if (!mounted) return;
    setState(() => starting = false);
    if (t == null) return snack(context, engine.settings.lastBackupError ?? 'Couldn’t start the backup.', icon: Icons.error_rounded);
    Navigator.of(context).push(fade(ProgressScreen(t)));
  }

  @override
  Widget build(BuildContext context) {
    return Watch(builder: (context) {
      final pal = context.pal;
      final s = engine.settings;
      final cats = categoriesForThisDevice();
      final inc = engine.backupCatIds;
      final left = cats.where((c) => !inc.contains(c.id)).toList();
      final placeName = s.backupPlaces.isEmpty ? null : s.backupPlaces.map((b) => b.name).join(', ');
      final summary = <Widget>[
          if (s.lastBackupError != null && s.backupPlaces.isNotEmpty) Note(icon: Icons.sync_problem_rounded, kind: NoteKind.err, title: 'The last backup didn’t finish', text: '${s.lastBackupError} It tries again later, or back up now.'),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 18),
            child: Row(children: [
              Ring(fraction: inc.length / cats.length, label: '${(inc.length / cats.length * 100).round()}%'),
              const SizedBox(width: 18),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.lastBackup == null ? 'Not backed up yet' : 'Backed up ${agoText(s.lastBackup!)}', style: TextStyle(fontSize: 18, height: 1.2, fontWeight: FontWeight.w600, color: pal.ink)),
                  const SizedBox(height: 4),
                  Text(left.isEmpty ? 'Everything is included.' : 'All but ${left.map((c) => c.name).join(', ')}.', style: TextStyle(fontSize: 14, color: pal.mut)),
                  if (left.isNotEmpty)
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 36), foregroundColor: pal.p),
                      onPressed: () async {
                        s.backupCats = cats.map((c) => c.id).toList();
                        await engine.save();
                        if (context.mounted) snack(context, '${left.map((c) => c.name).join(', ')} will be backed up');
                      },
                      child: const Text('Include it', style: TextStyle(fontWeight: FontWeight.w600)),
                    ),
                ]),
              ),
            ]),
          ),
          Btn(starting || engine.backingUp ? 'Getting ready…' : 'Back up now', icon: Icons.backup_rounded, big: true, onTap: starting || (engine.current?.active ?? false) ? null : _now),
      ];
      final options = <Widget>[
          Group(children: [
            Row1(icon: Icons.schedule_rounded, title: 'Back up automatically', sub: s.autoBackup ? (isPhone ? 'Once a day, when FluidFiles is open' : 'Every day; missed runs catch up when the app opens') : 'Off', trail: Toggle(s.autoBackup, (v) {
              s.autoBackup = v;
              engine.save();
            })),
            Row1(icon: Icons.save_rounded, title: placeName == null ? 'Choose where backups go' : 'Saved to $placeName', sub: 'Keeps 7 daily, 4 weekly, 6 monthly · only changes are copied', chevron: true, onTap: () => showPlaces(context)),
            Row1(icon: Icons.checklist_rounded, title: 'What’s included', sub: cats.where((c) => inc.contains(c.id)).map((c) => c.name).join(', '), chevron: true, onTap: () => _included(context)),
            if (s.backupFolders.isNotEmpty)
              Row1(icon: Icons.folder_copy_rounded, title: 'Folders you added', sub: s.backupFolders.map(p.basename).join(', '), chevron: true, onTap: () => _folders(context)),
            Row1(icon: Icons.history_rounded, title: 'Restore', sub: 'Everything or some of it, from any date', chevron: true, onTap: () => Navigator.of(context).push(fade(const RestoreScreen()))),
          ]),
          Sub('Backups from your other devices are kept in ${engine.backupHomeLabel}.'),
      ];
      // Two columns when the window has room: what's backed up beside how.
      return LayoutBuilder(builder: (context, box) {
      final columns = box.maxWidth >= Breakpoints.wide;
      return Screen(
        id: 'backup',
        wide: columns,
        fill: false,
        top: const TopBar(title: 'Backup'),
        body: columns
            ? [
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: summary)),
                  const SizedBox(width: 24),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: options)),
                ]),
              ]
            : [...summary, const SizedBox(height: 16), ...options],
      );
      });
    });
  }

  Future<void> _folders(BuildContext context) => showSheet(context, (c) => StatefulBuilder(builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SheetTitle('Folders you added'),
        const Sub('Turn on “Back up this folder” in a folder’s details to add one.'),
        Group(color: c.pal.bg, children: [
          for (final f in engine.settings.backupFolders)
            Row1(icon: Icons.folder_rounded, title: p.basename(f), sub: f, trail: IconBtn(icon: Icons.close_rounded, label: 'Stop backing up', onTap: () async {
              await engine.setFolderBackup(f, false);
              set(() {});
            })),
        ]),
        Btn('Done', big: true, onTap: () => Navigator.of(c).pop()),
      ])));

  Future<void> _included(BuildContext context) => showSheet(context, (c) => StatefulBuilder(builder: (c, set) {
        final cats = categoriesForThisDevice();
        final inc = engine.backupCatIds.toSet();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SheetTitle('What’s included'),
          const Sub('Pick what goes into each backup.'),
          Group(color: c.pal.bg, children: [
            for (final cat in cats)
              Opt(title: cat.name, selected: inc.contains(cat.id), check: true, onTap: () {
                inc.contains(cat.id) ? inc.remove(cat.id) : inc.add(cat.id);
                engine.settings.backupCats = inc.toList();
                engine.save();
                set(() {});
              }),
          ]),
          Btn('Done', big: true, onTap: () => Navigator.of(c).pop()),
        ]);
      }));
}

/// Where backups go: linked devices, or folders such as a USB drive.
Future<void> showPlaces(BuildContext context) => showSheet(context, (c) => const _PlacesSheet());

class _PlacesSheet extends StatefulWidget {
  const _PlacesSheet();
  @override
  State<_PlacesSheet> createState() => _PlacesSheetState();
}

class _PlacesSheetState extends State<_PlacesSheet> {
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final s = engine.settings;
    bool has(String id) => s.backupPlaces.any((b) => b.id == id);
    void toggle(BackupPlace pl) {
      setState(() => has(pl.id) ? s.backupPlaces.removeWhere((b) => b.id == pl.id) : s.backupPlaces.add(pl));
      engine.save();
    }

    final folders = s.backupPlaces.where((b) => b.type == 'folder').toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SheetTitle('Where backups go'),
      const Sub('Add as many as you like. Each backup goes to the first one that’s reachable.'),
      const SizedBox(height: 10),
      Group(color: pal.bg, children: [
        for (final peer in engine.linked)
          Row1(
            icon: deviceIcon(peer.kind, peer.os),
            title: peer.name,
            sub: has(peer.id) ? 'In use · encrypted on the way' : 'A linked ${peer.kind}',
            trail: Icon(has(peer.id) ? Icons.check_circle_rounded : Icons.add_rounded, color: has(peer.id) ? pal.aq : pal.mut),
            onTap: () => toggle(BackupPlace('device', peer.id, peer.name)),
          ),
        for (final a in engine.settings.feature('cloud') ? cloud.accounts : const <CloudAccount>[])
          Row1(
            lead: CloudTile(a.kind, size: 26),
            title: '${a.name} · ${a.email}',
            sub: has(a.id) ? 'In use${a.encrypt ? ' · encrypted' : ''}' : 'A folder of its own there, “FluidFiles Backups”',
            trail: Icon(has(a.id) ? Icons.check_circle_rounded : Icons.add_rounded, color: has(a.id) ? pal.aq : pal.mut),
            onTap: () => toggle(BackupPlace('cloud', a.id, '${a.name} · ${a.email}')),
          ),
        for (final f in folders)
          Row1(icon: Icons.folder_rounded, title: f.name, sub: 'In use · ${f.id}', trail: Icon(Icons.check_circle_rounded, color: pal.aq), onTap: () => toggle(f)),
        Row1(
          icon: Icons.usb_rounded,
          title: 'A USB drive, SD card or folder',
          sub: 'Any folder, including a network share',
          trail: Icon(Icons.add_rounded, color: pal.mut),
          onTap: () async {
            // ignore: deprecated_member_use
            final path = await FilePicker.getDirectoryPath(dialogTitle: 'Pick where backups go');
            if (path == null || has(path)) return;
            toggle(BackupPlace('folder', path, p.basename(path).isEmpty ? path : p.basename(path)));
          },
        ),
      ]),
      if (engine.linked.isEmpty) const Sub('Link a phone or computer by sending to it once, and it shows up here.'),
      Btn('Done', big: true, onTap: () => Navigator.of(context).pop()),
    ]);
  }
}

class RestoreScreen extends StatefulWidget {
  const RestoreScreen({super.key});
  @override
  State<RestoreScreen> createState() => _RestoreScreenState();
}

class _RestoreScreenState extends State<RestoreScreen> {
  BackupPlace? place;
  List<Snapshot>? snaps;
  String? error;
  int sel = 0;
  Set<String>? groups;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    final places = engine.settings.backupPlaces;
    if (places.isNotEmpty) _load(places.first);
  }

  Future<void> _load(BackupPlace pl) async {
    setState(() {
      place = pl;
      snaps = null;
      error = null;
      sel = 0;
      groups = null;
    });
    try {
      final s = await engine.snapshotsAt(pl);
      if (mounted) setState(() => snaps = s);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  Future<void> _pickItems() async {
    final snap = snaps![sel];
    Map<String, int> g;
    try {
      g = await engine.groupsAt(place!, snap.name);
    } catch (e) {
      if (mounted) snack(context, '$e', icon: Icons.error_rounded);
      return;
    }
    if (!mounted) return;
    final chosen = Set.of(groups ?? g.keys);
    await showSheet(context, (c) => StatefulBuilder(builder: (c, set) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SheetTitle('Pick items to restore'),
          Group(color: c.pal.bg, children: [
            for (final e in g.entries)
              Opt(title: e.key, selected: chosen.contains(e.key), check: true, trail: Text(sizeText(e.value), style: TextStyle(color: c.pal.mut, fontSize: 13)), onTap: () => set(() => chosen.contains(e.key) ? chosen.remove(e.key) : chosen.add(e.key))),
          ]),
          Btn('Use these', big: true, onTap: () => Navigator.of(c).pop()),
        ])));
    setState(() => groups = chosen.length == g.length ? null : chosen);
  }

  Future<void> _restore() async {
    setState(() => busy = true);
    try {
      final t = await engine.restore(place!, snaps![sel].name, groups: groups);
      if (!mounted) return;
      if (t != null) {
        Navigator.of(context).pushReplacement(fade(ProgressScreen(t)));
      } else {
        snack(context, 'Asked ${place!.name} to send it back');
      }
    } catch (e) {
      if (mounted) snack(context, '$e', icon: Icons.error_rounded);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final places = engine.settings.backupPlaces;
    return Screen(
      top: const TopBar(title: 'Restore'),
      body: [
        Lede('Pick a day. Files that are newer on this ${engine.kind} are kept.'),
        if (places.length > 1)
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final pl in places)
              ChoiceChip(label: Text(pl.name), selected: place?.id == pl.id, onSelected: (_) => _load(pl), selectedColor: pal.pc, backgroundColor: pal.bg, side: BorderSide(color: place?.id == pl.id ? pal.p : pal.line), labelStyle: TextStyle(color: pal.ink, fontWeight: FontWeight.w600)),
          ]),
        const SizedBox(height: 12),
        if (places.isEmpty)
          Note(icon: Icons.info_rounded, text: 'No backups yet. Choose where backups go, then back up once.', action: 'Choose', onAction: () async {
            await showPlaces(context);
            if (engine.settings.backupPlaces.isNotEmpty) _load(engine.settings.backupPlaces.first);
          })
        else if (error != null)
          Note(icon: Icons.error_rounded, kind: NoteKind.err, text: error!, action: 'Try again', onAction: () => _load(place!))
        else if (snaps == null)
          const Pill('Looking for backups…', spinner: true)
        else if (snaps!.isEmpty)
          Note(icon: Icons.info_rounded, text: 'There are no backups of this ${engine.kind} on ${place!.name} yet.')
        else ...[
          Group(children: [
            for (final (i, s) in snaps!.take(20).indexed)
              Row1(
                lead: Icon(i == sel ? Icons.radio_button_checked_rounded : Icons.radio_button_unchecked_rounded, color: i == sel ? pal.p : pal.mut),
                title: '${dayText(s.when)} · ${timeText(s.when)}${i == 0 ? ' · latest' : ''}',
                sub: '${sizeText(s.bytes)} · ${countText(s.files)} files',
                selected: i == sel,
                onTap: () => setState(() {
                  sel = i;
                  groups = null;
                }),
              ),
          ]),
          Group(children: [
            Row1(icon: Icons.checklist_rounded, title: 'Pick items to restore', sub: groups == null ? 'Everything in that backup' : groups!.join(', '), chevron: true, onTap: _pickItems),
          ]),
        ],
      ],
      foot: [
        if (snaps != null && snaps!.isNotEmpty) Btn(busy ? 'Checking the backup…' : 'Restore ${dayText(snaps![sel].when)}', big: true, onTap: busy ? null : _restore),
      ],
    );
  }
}
