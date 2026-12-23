import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/drives.dart';
import '../../files/kinds.dart';
import '../../files/mounting.dart';
import '../../files/volumes.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Icons for drives added by hand.
const driveIcons = <String, IconData>{
  'disk': Icons.storage_rounded,
  'folder': Icons.folder_special_rounded,
  'usb': Icons.usb_rounded,
  'card': Icons.sd_card_rounded,
  'network': Icons.lan_rounded,
  'backup': Icons.backup_rounded,
  'games': Icons.sports_esports_rounded,
  'music': Icons.library_music_rounded,
  'videos': Icons.movie_rounded,
  'photos': Icons.photo_library_rounded,
  'work': Icons.work_rounded,
};

/// What a drive's row says about it when it isn't open.
String driveNote(Drive d) => [
  d.locked ? 'Locked' : d.kind == DriveKind.network || d.kind == DriveKind.folder ? 'Not there now' : d.kind == DriveKind.disc ? 'No disc' : 'Not mounted',
  if (d.total > 0) fileSize(d.total),
  if (fsName(d.fs).isNotEmpty && !d.name.contains(fsName(d.fs))) fsName(d.fs),
].join(' · ');

/// The password of an encrypted drive. Null when it's given up.
Future<String?> askDrivePassword(BuildContext context, String name, String? problem) => showFmDialog<String>(context, width: 380, (_) => _Password(name, problem));

class _Password extends StatefulWidget {
  final String name;
  final String? problem;
  const _Password(this.name, this.problem);
  @override
  State<_Password> createState() => _PasswordState();
}

class _PasswordState extends State<_Password> {
  final t = TextEditingController();
  @override
  void dispose() {
    t.dispose();
    super.dispose();
  }

  void _ok() {
    if (t.text.isNotEmpty) Navigator.of(context).pop(t.text);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FmTitle('Unlock “${widget.name}”', icon: Icons.lock_rounded),
      Text(widget.problem ?? 'This drive is encrypted. Type its password.', style: TextStyle(fontSize: 12.5, color: widget.problem == null ? context.fm.mut : context.fm.err)),
      const SizedBox(height: 10),
      FmField(t, label: 'Password', hint: 'Password', obscure: true, autofocus: true, onSubmitted: (_) => _ok()),
      FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Unlock', primary: true, onTap: _ok)]),
    ],
  );
}

/// Rename a drive added by hand and pick its icon.
Future<void> editPin(BuildContext context, DrivePin pin, VoidCallback done) => showFmDialog<void>(context, width: 420, (_) => _Edit(pin, done));

class _Edit extends StatefulWidget {
  final DrivePin pin;
  final VoidCallback done;
  const _Edit(this.pin, this.done);
  @override
  State<_Edit> createState() => _EditState();
}

class _EditState extends State<_Edit> {
  late final name = TextEditingController(text: widget.pin.name);
  late String icon = widget.pin.icon;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FmTitle('Name and icon'),
      FmField(name, label: 'Name', hint: 'Name', autofocus: true),
      const SizedBox(height: 10),
      _Icons(icon, (v) => setState(() => icon = v)),
      FmButtons([
        FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
        FmBtn('OK', primary: true, onTap: () {
          widget.pin
            ..name = name.text.trim()
            ..icon = icon;
          Navigator.of(context).pop();
          widget.done();
        }),
      ]),
    ],
  );
}

class _Icons extends StatelessWidget {
  final String value;
  final ValueChanged<String> onChanged;
  const _Icons(this.value, this.onChanged);
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 4,
    runSpacing: 4,
    children: [for (final e in driveIcons.entries) TbButton(icon: e.value, tooltip: 'Icon: ${e.key}', pressed: value == e.key, onTap: () => onChanged(value == e.key ? '' : e.key))],
  );
}

/// Add drive: mount a partition, or keep a folder in the list.
Future<void> showAddDrive(BuildContext context, DriveWatcher drives, {required VoidCallback save, required void Function(String path) onOpen, required void Function(String text, {bool error}) say}) =>
    showFmDialog<void>(context, width: 520, (_) => _AddDrive(drives, save, onOpen, say));

class _AddDrive extends StatefulWidget {
  final DriveWatcher drives;
  final VoidCallback save;
  final void Function(String path) onOpen;
  final void Function(String text, {bool error}) say;
  const _AddDrive(this.drives, this.save, this.onOpen, this.say);
  @override
  State<_AddDrive> createState() => _AddDriveState();
}

class _AddDriveState extends State<_AddDrive> {
  /// null: choosing; then the partitions, one partition, the fstab line, or a folder.
  String? step;
  List<Partition>? parts;
  Partition? part;
  String? line, problem;
  bool custom = false, startup = false, readOnly = false, all = false, busy = false;
  String icon = '';
  final at = TextEditingController(), name = TextEditingController(), pass = TextEditingController();

  @override
  void dispose() {
    at.dispose();
    name.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _list() async {
    setState(() {
      step = 'parts';
      problem = null;
    });
    try {
      final l = await listPartitions();
      if (mounted) setState(() => parts = l);
    } catch (e) {
      if (mounted) setState(() => problem = e is DriveError ? e.message : 'Your system didn’t list its partitions.');
    }
  }

  Future<void> _folder() async {
    // ignore: deprecated_member_use
    final x = await FilePicker.getDirectoryPath(dialogTitle: 'Pick a folder to keep under Drives');
    if (x == null || !mounted) return;
    setState(() {
      step = 'folder';
      at.text = x;
      name.text = p.basename(x);
      icon = 'folder';
    });
  }

  void _pin(DrivePin x) {
    widget.drives.pins
      ..removeWhere((o) => x.uuid.isNotEmpty ? o.uuid == x.uuid : o.uuid.isEmpty && p.equals(o.path, x.path))
      ..add(x);
    widget.save();
  }

  Future<void> _addFolder() async {
    final path = at.text.trim();
    if (!p.isAbsolute(path) || !await Directory(path).exists()) {
      if (mounted) setState(() => problem = 'There’s no folder at “$path”.');
      return;
    }
    _pin(DrivePin(p.normalize(path), name.text.trim(), icon: icon));
    await widget.drives.refresh();
    if (mounted) Navigator.of(context).pop();
    widget.say('Added “${name.text.trim().isEmpty ? p.basename(path) : name.text.trim()}” to Drives');
  }

  String get _dir => custom || Platform.isWindows ? _tidy(at.text.trim()) : '';
  static String _tidy(String s) => Platform.isWindows && RegExp(r'^[A-Za-z]:?$').hasMatch(s) ? '${s[0].toUpperCase()}:\\' : s;

  /// Checks first; a startup entry is shown before anything is written.
  Future<void> _next() async {
    setState(() => problem = null);
    final x = part!;
    if (custom || Platform.isWindows) {
      final bad = await badMountPoint(_dir);
      if (bad != null) return setState(() => problem = bad);
    }
    if (startup && line == null) {
      final l = await fstabLine(x, _dir, readOnly: readOnly);
      return setState(() => line = l);
    }
    await _mount();
  }

  Future<void> _mount() async {
    final x = part!;
    setState(() => busy = true);
    try {
      if (line != null) await addToFstab(x.uuid, line!, _dir);
      final pin = DrivePin(_dir, name.text.trim(), uuid: Platform.isWindows ? '' : x.uuid, icon: icon, readOnly: readOnly);
      if (Platform.isWindows) {
        await mountAt(x.device, _dir, readOnly: readOnly);
        // A letter lists itself; a folder has to be kept.
        if (_dir.length > 3) _pin(pin);
        await widget.drives.refresh();
      } else {
        _pin(pin);
        await widget.drives.refresh(quiet: true);
        final d = widget.drives.drives.where((d) => d.uuid == x.uuid).firstOrNull;
        if (d == null) throw DriveError('It couldn’t be found again. Is it still plugged in?');
        if (!d.mounted) await widget.drives.mount(d, password: pass.text.isEmpty ? null : pass.text);
      }
      final now = Platform.isWindows ? _dir : widget.drives.drives.where((d) => d.uuid == x.uuid).firstOrNull?.path ?? '';
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.say('Mounted “${name.text.trim().isEmpty ? x.name : name.text.trim()}”${line != null ? '. It’s mounted at startup from now on.' : ''}');
      if (now.isNotEmpty) widget.onOpen(now);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        problem = e is DriveError ? e.message : '$e';
        line = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final trouble = problem == null ? null : Padding(padding: const EdgeInsets.only(top: 8), child: Text(problem!, style: TextStyle(fontSize: 12.5, height: 1.4, color: c.err)));
    Widget text(String t) => Text(t, style: TextStyle(fontSize: 12.5, height: 1.4, color: c.mut));
    Widget row(IconData i, String title, String sub, VoidCallback? f, {bool dim = false}) => Opacity(
      opacity: dim ? .6 : 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: f,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            children: [
              Icon(i, size: 21, color: c.mut),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w500, color: c.ink)),
                    Text(sub, style: TextStyle(fontSize: 12, color: c.mut)),
                  ],
                ),
              ),
              if (f != null) Icon(Icons.chevron_right_rounded, size: 18, color: c.faint),
            ],
          ),
        ),
      ),
    );
    Widget back(VoidCallback f) => FmBtn('Back', onTap: busy ? null : f);
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 10, bottom: 4), child: Text(t, style: TextStyle(fontSize: 12, color: c.mut)));
    final List<Widget> kids;
    if (step == null) {
      kids = [
        const FmTitle('Add drive'),
        if (!Platform.isAndroid) row(Icons.storage_rounded, 'Mount a partition', Platform.isWindows ? 'Give it a letter, or put it in an empty folder' : 'Also ones that are usually hidden, and at a place you choose, like /mnt/data', _list),
        row(Icons.folder_special_rounded, 'Add a folder as a drive', 'Keeps any folder in the list, like something you mounted at /mnt yourself', _folder),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop())]),
      ];
    } else if (step == 'folder') {
      kids = [
        const FmTitle('Add a folder as a drive'),
        label('Folder'),
        FmField(at, label: 'Folder', hint: '/mnt/data'),
        label('Name'),
        FmField(name, label: 'Name', hint: 'Name'),
        label('Icon'),
        _Icons(icon, (v) => setState(() => icon = v)),
        ?trouble,
        FmButtons([back(() => setState(() => step = problem = null)), FmBtn('Add', primary: true, onTap: _addFolder)]),
      ];
    } else if (part == null) {
      final l = parts;
      kids = [
        const FmTitle('Mount a partition'),
        if (l == null && problem == null) text('Looking at your disks…'),
        for (final x in l ?? const <Partition>[])
          if (all || !x.hidden)
            row(
              x.locked ? Icons.lock_rounded : Icons.storage_rounded,
              x.name,
              [x.device.startsWith(r'\\') ? null : x.device, fsName(x.fs), if (x.size > 0) fileSize(x.size), x.at.isEmpty ? 'not mounted' : 'at ${x.at}'].nonNulls.where((s) => s.isNotEmpty).join(' · '),
              x.at.isNotEmpty
                  ? null
                  : () => setState(() {
                      part = x;
                      name.text = x.label;
                      problem = null;
                      if (at.text.isEmpty && !Platform.isWindows) at.text = '${Platform.isMacOS ? '/Volumes' : '/mnt'}/${x.label.isEmpty ? 'data' : x.label.replaceAll(RegExp(r'[^\w.-]+'), '-').toLowerCase()}';
                    }),
              dim: x.at.isNotEmpty,
            ),
        if (l != null && l.any((x) => x.hidden)) FmCheck('Show the system’s partitions too (EFI, recovery…)', all, (v) => setState(() => all = v)),
        ?trouble,
        FmButtons([back(() => setState(() => step = problem = null))]),
      ];
    } else if (line != null) {
      kids = [
        const FmTitle('Mount it at every startup?'),
        text('This line is added to /etc/fstab. The system checks it first, and the file as it is now is kept beside it. If the drive is missing one day, the computer still starts.'),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(8), border: Border.all(color: c.line)),
          child: SelectableText(line!, style: TextStyle(fontSize: 12, fontFamily: 'monospace', color: c.ink)),
        ),
        const SizedBox(height: 8),
        text('Your system asks for your password. If the drive doesn’t mount this way, the line is taken out again.'),
        ?trouble,
        FmButtons([back(() => setState(() => line = null)), FmBtn(busy ? 'Working…' : 'Add line and mount', primary: true, onTap: busy ? null : _mount)]),
      ];
    } else {
      final x = part!;
      kids = [
        FmTitle('Mount “${x.name}”'),
        if (Platform.isWindows) ...[
          label('Letter or empty folder'),
          FmField(at, label: 'Letter or empty folder', hint: r'E:  or  C:\Mount\Data', autofocus: true),
          const SizedBox(height: 6),
          text('Windows asks for an administrator. It stays there after a restart.'),
        ] else ...[
          FmCheck('Choose where it’s mounted', custom, (v) => setState(() {
            custom = v;
            if (!v) startup = false;
          })),
          if (custom) ...[
            FmField(at, label: 'Where', hint: Platform.isMacOS ? '/Volumes/Data' : '/mnt/data'),
            const SizedBox(height: 6),
            text('The folder is made if it isn’t there.${Platform.isLinux ? ' Your system asks for your password.' : ''}'),
          ] else
            text('Your system picks the usual place, in ${Platform.isMacOS ? '/Volumes' : '/media or /run/media'}.'),
          if (Platform.isLinux && custom && x.uuid.isNotEmpty && !x.locked) FmCheck('Mount it at startup', startup, (v) => setState(() => startup = v)),
          FmCheck('Read-only: nothing on it can be changed', readOnly, (v) => setState(() => readOnly = v)),
        ],
        if (x.locked) ...[label('Password of the drive'), FmField(pass, label: 'Password', hint: 'Password', obscure: true)],
        if (!Platform.isWindows || _dir.length > 3) ...[
          label('Name in the list'),
          FmField(name, label: 'Name', hint: x.name),
          label('Icon'),
          _Icons(icon, (v) => setState(() => icon = v)),
        ],
        ?trouble,
        FmButtons([back(() => setState(() => part = problem = null)), FmBtn(busy ? 'Mounting…' : startup ? 'Next' : 'Mount', primary: true, onTap: busy ? null : _next)]),
      ];
    }
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: kids);
  }
}

/// The right-click menu of a drive, on top of what every folder has.
List<MenuSpec> driveMenu(BuildContext context, Drive d, DriveWatcher drives, {required VoidCallback onOpen, required VoidCallback onEject, required VoidCallback onUnmount, required VoidCallback save, required void Function(String text, {bool error}) say, required bool startup}) {
  final pin = drives.pinOf(d);
  return [
    MenuSpec(d.locked ? 'Unlock…' : d.mounted || d.kind == DriveKind.folder ? 'Open' : 'Mount and open', icon: d.locked ? Icons.lock_open_rounded : Icons.open_in_new_rounded, onTap: onOpen),
    if (d.mounted && d.canUnmount) MenuSpec('Unmount', icon: Icons.eject_rounded, onTap: onUnmount),
    if (d.mounted && d.removable && !Platform.isAndroid) MenuSpec('Eject', icon: Icons.eject_rounded, onTap: onEject),
    if (startup)
      MenuSpec('Mount at startup', icon: Icons.restart_alt_rounded, checked: true, onTap: () async {
        try {
          await removeFromFstab(d.uuid);
          say('It isn’t mounted at startup any more');
        } on DriveError catch (e) {
          say(e.message, error: true);
        }
      }),
    if (pin != null) ...[
      const MenuSpec.divider(),
      MenuSpec('Name and icon…', icon: Icons.edit_rounded, onTap: () => editPin(context, pin, () {
        save();
        unawaited(drives.refresh());
      })),
      MenuSpec(pin.uuid.isEmpty ? 'Remove from Drives' : 'Forget name and place', icon: Icons.close_rounded, onTap: () {
        drives.pins.remove(pin);
        save();
        unawaited(drives.refresh());
      }),
    ],
  ];
}

