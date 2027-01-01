import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../files/apps.dart';
import '../../files/archives.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/netplaces.dart';
import '../../files/notes.dart';
import '../../files/ops.dart';
import '../../files/organize.dart';
import '../../files/programs.dart' show opensBySystem;
import '../../files/system.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

OpenChoices get openChoices => OpenChoices(engine.settings.openWith, engine.save);

/// Whether double-clicking this opens it like a folder.
bool opensLikeFolder(FsItem it) {
  if (it.isDir) return false;
  final mine = openChoices.of(it.path);
  if (mine != null) return mine == AppRef.self;
  return engine.settings.arcFolders && it.kind == Kind.archive && isArchiveName(it.name) && !opensBySystem(it.name);
}

/// Opens a file with [app]; false when that failed.
Future<bool> openIn(String path, AppRef app) => SystemApps.instance.openWith(path, app);

// ------------------------------------------------------------------ open with

/// The app that opens a file now, with a button to change it.
class OpensWith extends StatelessWidget {
  final String path;
  final VoidCallback onChange;
  const OpensWith({super.key, required this.path, required this.onChange});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final mine = openChoices.of(path);
    final folder = mine == null && engine.settings.arcFolders && isArchiveName(p.basename(path)) && !opensBySystem(path);
    return Row(
      children: [
        Expanded(
          child: FutureBuilder<AppRef?>(
            future: mine != null || folder ? Future.value(mine ?? AppRef.self) : SystemApps.instance.defaultFor(path),
            builder: (context, s) => Text(
              s.data?.name ?? (s.connectionState == ConnectionState.done ? 'No app yet' : '…'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: c.ink),
            ),
          ),
        ),
        TextButton(
          onPressed: onChange,
          child: Text('Change…', style: TextStyle(fontSize: 12.5, color: c.acc)),
        ),
      ],
    );
  }
}

/// "Open … with": the apps for this file, and how long to remember the choice.
Future<void> chooseApp(BuildContext context, String path) => showFmDialog<void>(context, width: 440, (_) => _OpenWithDialog(path));

class _OpenWithDialog extends StatefulWidget {
  final String path;
  const _OpenWithDialog(this.path);
  @override
  State<_OpenWithDialog> createState() => _OpenWithDialogState();
}

class _OpenWithDialogState extends State<_OpenWithDialog> {
  List<AppRef>? apps, all;
  AppRef? system, pick;
  OpenScope scope = OpenScope.file;
  final find = TextEditingController();
  String? problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sys = await SystemApps.instance.defaultFor(widget.path);
    final l = await SystemApps.instance.appsFor(widget.path);
    if (!mounted) return;
    setState(() {
      system = sys;
      apps = [if (isArchiveName(p.basename(widget.path))) AppRef.self, ...l];
      pick = openChoices.of(widget.path) ?? apps!.firstOrNull;
    });
  }

  @override
  void dispose() {
    find.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final a = pick!;
    openChoices.remember(widget.path, scope, a);
    if (a == AppRef.self) {
      Navigator.of(context).pop();
      return;
    }
    if (await openIn(widget.path, a)) {
      if (mounted) Navigator.of(context).pop();
    } else if (mounted) {
      setState(() => problem = '${a.name} couldn’t be started.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final name = p.basename(widget.path), ext = extOf(name), kind = kindOfName(name);
    final q = find.text.trim().toLowerCase();
    final list = all == null ? apps : all!.where((a) => a.name.toLowerCase().contains(q)).toList();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Open “$name” with'),
        if (all != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: FmField(find, hint: 'Find an app', label: 'Find an app', autofocus: true, onChanged: (_) => setState(() {}))),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: context.fit.short ? 130 : 260),
          child: list == null
              ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
              : list.isEmpty
              ? Padding(padding: const EdgeInsets.all(16), child: Text('No app for this was found.', style: TextStyle(fontSize: 12.5, color: c.mut)))
              : ListView(
                  shrinkWrap: true,
                  children: [
                    for (final a in list.take(200))
                      _Choice(
                        title: a.name,
                        sub: a == system
                            ? 'What ${Desk.here.label} uses now'
                            : a == AppRef.self
                            ? 'Opens it like a folder'
                            : null,
                        on: a == pick,
                        onTap: () => setState(() => pick = a),
                      ),
                  ],
                ),
        ),
        if (all == null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: Icon(Icons.apps_rounded, size: 16, color: c.acc),
              label: Text('Another app…', style: TextStyle(fontSize: 12.5, color: c.acc)),
              onPressed: () async {
                // Windows and Android have their own list of every app.
                if (Platform.isWindows || Platform.isAndroid) {
                  if (await SystemApps.instance.chooser(widget.path) && context.mounted) Navigator.of(context).pop();
                  return;
                }
                final l = await SystemApps.instance.all();
                if (mounted) setState(() => all = l);
              },
            ),
          ),
        const SizedBox(height: 6),
        Text('Remember this for', style: TextStyle(fontSize: 12.5, color: c.mut)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (s, l) in [
              (OpenScope.once, 'Just this time'),
              (OpenScope.file, 'This file'),
              if (ext.isNotEmpty) (OpenScope.ext, 'All .$ext files'),
              if (kind != Kind.other) (OpenScope.kind, 'Every ${kind.label.toLowerCase()}'),
            ])
              FmChip(l, on: scope == s, onTap: () => setState(() => scope = s)),
          ],
        ),
        if (problem != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(problem!, style: TextStyle(fontSize: 12.5, color: c.err))),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn(pick == AppRef.self ? 'Save' : 'Open', primary: true, onTap: pick == null ? null : _go)]),
      ],
    );
  }
}

class _Choice extends StatelessWidget {
  final String title;
  final String? sub;
  final bool on;
  final VoidCallback onTap;
  const _Choice({required this.title, this.sub, required this.on, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Semantics(
      selected: on,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(7),
        child: Container(
          constraints: BoxConstraints(minHeight: context.fit.compact ? Breakpoints.finger : 36),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(color: on ? c.sel : null, borderRadius: BorderRadius.circular(7)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.ink)),
                    if (sub != null) Text(sub!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11.5, color: c.mut)),
                  ],
                ),
              ),
              if (on) Icon(Icons.check_circle_rounded, size: 17, color: c.acc),
            ],
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ organize

/// Organize: sorts files into subfolders, with a preview. Returns nothing; it does the work.
Future<void> showOrganize(BuildContext context, FmController ctl, FileNotes notes, String dir, {required List<FsItem> all, required List<FsItem> sel}) =>
    showFmDialog<void>(context, width: 560, (_) => _OrganizeDialog(ctl: ctl, notes: notes, dir: dir, all: all, sel: sel));

class _OrganizeDialog extends StatefulWidget {
  final FmController ctl;
  final FileNotes notes;
  final String dir;
  final List<FsItem> all, sel;
  const _OrganizeDialog({required this.ctl, required this.notes, required this.dir, required this.all, required this.sel});
  @override
  State<_OrganizeDialog> createState() => _OrganizeDialogState();
}

class _OrganizeDialogState extends State<_OrganizeDialog> {
  OrganizeBy by = OrganizeBy.kind;
  late bool onlySel = widget.sel.where((i) => !i.isDir).length > 1;
  bool keep = false, busy = false;
  Map<String, List<String>>? plan;
  int _gen = 0;

  static const _icons = {
    OrganizeBy.kind: Icons.category_rounded,
    OrganizeBy.ext: Icons.description_rounded,
    OrganizeBy.month: Icons.calendar_month_rounded,
    OrganizeBy.year: Icons.event_rounded,
    OrganizeBy.size: Icons.straighten_rounded,
    OrganizeBy.letter: Icons.sort_by_alpha_rounded,
    OrganizeBy.tag: Icons.sell_rounded,
    OrganizeBy.source: Icons.devices_rounded,
  };

  @override
  void initState() {
    super.initState();
    _plan();
  }

  Future<void> _plan() async {
    final gen = ++_gen;
    final r = await organizePlan(onlySel ? widget.sel : widget.all, by, widget.notes);
    if (mounted && gen == _gen) setState(() => plan = r);
  }

  Future<void> _go() async {
    final pl = plan!, ctl = widget.ctl;
    setState(() => busy = true);
    final n = await ctl.guard(() => ctl.ops.organize(widget.dir, pl));
    if (keep) {
      final s = engine.settings;
      s.organize = [
        for (final r in s.organize)
          if (!p.equals('${r['dir']}', widget.dir)) r,
        OrganizeRule(widget.dir, by).toJson(),
      ];
      await engine.save();
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    if (n != null) ctl.say('Sorted $n file${n == 1 ? '' : 's'} into ${pl.length} folder${pl.length == 1 ? '' : 's'}${keep ? '. New files will be sorted too' : ''}', undo: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final count = plan?.values.fold<int>(0, (a, l) => a + l.length);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Organize ${widget.ctl.locName(Loc.dir(widget.dir))}', icon: Icons.auto_awesome_mosaic_rounded),
        Text(count == null ? 'Sort files into folders by' : 'Sort $count file${count == 1 ? '' : 's'} into folders by', style: TextStyle(fontSize: 12.5, color: c.mut)),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, box) {
            final cols = (box.maxWidth / context.tall(128)).floor().clamp(1, 4), w = (box.maxWidth - (cols - 1) * 6) / cols;
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final b in OrganizeBy.values)
                  SizedBox(
                    width: w,
                    child: Semantics(
                      selected: b == by,
                      button: true,
                      child: Material(
                        color: b == by ? c.sel : c.s1,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                          side: BorderSide(color: b == by ? c.acc : c.line),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9),
                          onTap: () {
                            setState(() => by = b);
                            _plan();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(9),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(_icons[b], size: 18, color: b == by ? c.acc : c.mut),
                                const SizedBox(height: 3),
                                Text(b.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: c.ink)),
                                Text(b.example, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: c.faint)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        Text('Preview', style: TextStyle(fontSize: 12.5, color: c.mut)),
        const SizedBox(height: 6),
        if (plan == null)
          const SizedBox(height: 24)
        else if (plan!.isEmpty)
          Text('There are no files to sort here.', style: TextStyle(fontSize: 12.5, color: c.faint))
        else
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in plan!.entries.take(24)) FmChip('${e.key}  ${e.value.length}', icon: Icons.folder_rounded),
              if (plan!.length > 24) FmChip('and ${plan!.length - 24} more'),
            ],
          ),
        const SizedBox(height: 10),
        if (widget.sel.any((i) => !i.isDir))
          FmCheck('Only the selected files', onlySel, (v) {
            setState(() => onlySel = v);
            _plan();
          }),
        if (engine.settings.feature('auto')) FmCheck('Keep doing this for new files', keep, (v) => setState(() => keep = v)),
        Text('Folders stay where they are. You can undo it in one step.', style: TextStyle(fontSize: 12, color: c.faint)),
        FmButtons([
          FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
          FmBtn(busy ? 'Sorting…' : 'Organize', primary: true, onTap: busy || (plan?.isEmpty ?? true) ? null : _go),
        ]),
      ],
    );
  }
}

// ------------------------------------------------------------------ archives

/// Asks for an archive's password. Null when the person gives up.
Future<String?> askArchivePassword(BuildContext context, String archive, bool wrong) => showFmDialog<String>(context, width: 380, (c) => _Password(p.basename(archive), wrong));

class _Password extends StatefulWidget {
  final String name;
  final bool wrong;
  const _Password(this.name, this.wrong);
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
      FmTitle('“${widget.name}” is protected', icon: Icons.lock_rounded),
      Text(widget.wrong ? 'That password isn’t right. Try again.' : 'Type its password. It’s remembered until you close FluidFiles.', style: TextStyle(fontSize: 12.5, color: widget.wrong ? context.fm.err : context.fm.mut)),
      const SizedBox(height: 10),
      FmField(t, label: 'Password', obscure: true, autofocus: true, onSubmitted: (_) => _ok()),
      FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Open', primary: true, onTap: _ok)]),
    ],
  );
}

/// Compress: a name, a format, and for ZIP a password.
Future<void> showCompress(BuildContext context, FmController ctl, List<String> paths, String dir) async {
  final formats = await compressFormats();
  if (!context.mounted) return;
  await showFmDialog<void>(context, width: 420, (_) => _CompressDialog(ctl: ctl, paths: paths, dir: dir, formats: formats));
}

class _CompressDialog extends StatefulWidget {
  final FmController ctl;
  final List<String> paths, formats;
  final String dir;
  const _CompressDialog({required this.ctl, required this.paths, required this.dir, required this.formats});
  @override
  State<_CompressDialog> createState() => _CompressDialogState();
}

class _CompressDialogState extends State<_CompressDialog> {
  late final name = TextEditingController(text: widget.paths.length == 1 ? p.basenameWithoutExtension(widget.paths.first) : p.basename(widget.dir));
  final pass = TextEditingController();
  late String format = widget.formats.first;
  int level = 6;
  bool lock = false;

  @override
  void dispose() {
    name.dispose();
    pass.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final ctl = widget.ctl, n = name.text.trim(), pw = lock && format == 'zip' && pass.text.isNotEmpty ? pass.text : null;
    Navigator.of(context).pop();
    final out = await ctl.guard(() => ctl.ops.compress(widget.paths, widget.dir, n, format, level: level, password: pw));
    if (out == null) return;
    ctl.say('Made “${p.basename(out)}”', undo: true);
    if (ctl.here != null && p.equals(ctl.here!, widget.dir)) {
      await ctl.load(ctl.pane, keepSel: true);
      ctl.selectPaths([out]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    Widget label(String t) => Padding(padding: const EdgeInsets.only(top: 12, bottom: 6), child: Text(t, style: TextStyle(fontSize: 12.5, color: c.mut)));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Compress ${widget.paths.length == 1 ? '“${p.basename(widget.paths.first)}”' : '${widget.paths.length} items'}', icon: Icons.folder_zip_rounded),
        FmField(name, label: 'Name', autofocus: true, onSubmitted: (_) => _go()),
        label('Format'),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final f in widget.formats) FmChip(f == '7z' ? '7z' : f.toUpperCase(), on: f == format, onTap: () => setState(() => format = f))]),
        if (format != 'tar') ...[
          label('Size'),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final (l, t) in const [(1, 'Fastest'), (6, 'Balanced'), (9, 'Smallest')]) FmChip(t, on: level == l, onTap: () => setState(() => level = l))]),
        ],
        if (format == 'zip') ...[
          const SizedBox(height: 8),
          FmCheck('Protect with a password', lock, (v) => setState(() => lock = v)),
          if (lock) FmField(pass, label: 'Password', hint: 'Password', obscure: true),
        ],
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Compress', primary: true, onTap: _go)]),
      ],
    );
  }
}

// ------------------------------------------------------------------ network

/// What was typed in "Connect to server".
class ConnectAnswer {
  final String url;
  final String? user, password, letter;
  final bool keep, remember, atStart;
  const ConnectAnswer(this.url, {this.user, this.password, this.letter, this.keep = true, this.remember = false, this.atStart = false});
}

/// Connect to server, or signing in to a place that wants a name ([url] given). [connect]
/// does the work; the window stays open and says so when it fails.
Future<void> showConnect(BuildContext context, {String? url, String? user, bool signIn = false, required Future<void> Function(ConnectAnswer a) connect}) =>
    showFmDialog<void>(context, width: 440, (_) => _ConnectDialog(url: url, user: user, signIn: signIn, connect: connect));

class _ConnectDialog extends StatefulWidget {
  final String? url, user;
  final bool signIn;
  final Future<void> Function(ConnectAnswer a) connect;
  const _ConnectDialog({this.url, this.user, required this.signIn, required this.connect});
  @override
  State<_ConnectDialog> createState() => _ConnectDialogState();
}

class _ConnectDialogState extends State<_ConnectDialog> {
  late final addr = TextEditingController(text: widget.url ?? '');
  late final user = TextEditingController(text: widget.user ?? '');
  final pass = TextEditingController();
  late bool named = widget.signIn;
  bool keep = true, remember = false, atStart = false, map = false, busy = false;
  String? problem;

  @override
  void dispose() {
    addr.dispose();
    user.dispose();
    pass.dispose();
    super.dispose();
  }

  /// The last free drive letter, like Explorer picks.
  static String _letter() {
    for (var c = 90; c > 68; c--) {
      final l = '${String.fromCharCode(c)}:';
      if (!Directory('$l\\').existsSync()) return l;
    }
    return 'Z:';
  }

  Future<void> _go() async {
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final (u, typed) = parseNetAddress(addr.text);
      final who = named && user.text.trim().isNotEmpty ? user.text.trim() : typed;
      await widget.connect(ConnectAnswer(u, user: who, password: named && pass.text.isNotEmpty ? pass.text : null, keep: keep, remember: remember, atStart: atStart, letter: map ? _letter() : null));
      if (mounted) Navigator.of(context).pop();
    } on NetError catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        problem = e.message;
        if (e.signIn) named = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle(widget.signIn ? 'Sign in to ${Uri.tryParse(widget.url ?? '')?.host ?? 'the server'}' : 'Connect to server', icon: Icons.add_link_rounded),
        if (!widget.signIn) ...[
          FmField(addr, label: 'Address', hint: r'smb://nas/Media  or  \\NAS\Media  or  sftp://me@server', autofocus: true, onSubmitted: (_) => _go()),
          const SizedBox(height: 8),
          FutureBuilder<Set<String>>(
            future: NetConnector.can(),
            builder: (context, s) => Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final x in netSchemes)
                  if (s.data?.contains(x) ?? true)
                    FmChip(
                      '$x://',
                      on: addr.text.startsWith('$x://'),
                      onTap: () => setState(() {
                        addr.text = '$x://${addr.text.replaceFirst(RegExp(r'^\w+://'), '')}';
                        addr.selection = TextSelection.collapsed(offset: addr.text.length);
                      }),
                    ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          FmCheck('It needs a name and password', named, (v) => setState(() => named = v)),
        ],
        if (named) ...[
          const SizedBox(height: 4),
          FmField(user, label: 'Name', hint: 'Name', autofocus: widget.signIn),
          const SizedBox(height: 8),
          FmField(pass, label: 'Password', hint: 'Password', obscure: true, onSubmitted: (_) => _go()),
          FmCheck('Remember the password in this ${engine.kind}’s keychain', remember, (v) => setState(() => remember = v)),
        ],
        FmCheck('Add to the sidebar', keep, (v) => setState(() => keep = v)),
        if (keep && Platform.isWindows) FmCheck('Map as a drive (${_letter()})', map, (v) => setState(() => map = v)),
        if (keep) FmCheck('Connect when FluidFiles starts', atStart, (v) => setState(() => atStart = v)),
        if (problem != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(problem!, style: TextStyle(fontSize: 12.5, color: c.err))),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn(busy ? 'Connecting…' : 'Connect', primary: true, onTap: busy ? null : _go)]),
      ],
    );
  }
}
