import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../app.dart';
import '../../core/engine.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/notes.dart';
import '../../files/ops.dart';
import '../../files/props.dart';
import '../../files/system.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_dialogs.dart';
import 'fm_theme.dart';
import 'fm_views.dart';
import 'fm_widgets.dart';

/// The Properties window: General, Permissions, Details, Checksums and Versions. Nothing
/// changes until OK, and what OK changed can be undone. The button at the bottom opens the
/// system's own window for anything that isn't here.
Future<void> showProperties(BuildContext context, FmController ctl, FileNotes notes, List<FsItem> items) =>
    showFmDialog<void>(context, width: 500, (_) => PropertiesDialog(ctl: ctl, notes: notes, items: items));

class PropertiesDialog extends StatefulWidget {
  final FmController ctl;
  final FileNotes notes;
  final List<FsItem> items;
  const PropertiesDialog({super.key, required this.ctl, required this.notes, required this.items});
  @override
  State<PropertiesDialog> createState() => _PropertiesDialogState();
}

class _PropertiesDialogState extends State<PropertiesDialog> {
  FsItem get it => widget.items.first;
  bool get many => widget.items.length > 1;
  String tab = 'general';

  FileFacts? facts;
  String? factsError;
  (int, int)? size; // bytes, files
  late final note = many ? const FileNote() : widget.notes.of(it.path);
  late final name = TextEditingController(text: many ? '${widget.items.length} items' : it.name);
  late final comment = TextEditingController(text: note.comment);
  late String? tag = note.tag;

  bool? readOnly, hidden;
  int? mode;
  bool deep = false;

  Checksums? sums;
  String? sumsError;
  bool summing = false;
  final against = TextEditingController();

  PhotoInfo? photo;
  final title = TextEditingController(), author = TextEditingController(), rights = TextEditingController();
  bool dropLocation = false, dropAll = false;

  List<FileVersion>? versions;
  bool saving = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    _read();
  }

  Future<void> _read() async {
    try {
      final f = await FileFacts.read(it.path);
      if (!mounted) return;
      setState(() {
        facts = f;
        readOnly = f.readOnly;
        hidden = f.hidden;
        mode = f.mode;
      });
    } on FileSystemException catch (e) {
      if (mounted) setState(() => factsError = e.message);
    }
    var bytes = 0, files = 0;
    for (final x in widget.items) {
      if (x.isDir) {
        final (b, n) = await folderSize(x.path);
        bytes += b;
        files += n;
      } else {
        bytes += x.size;
        files++;
      }
      if (!mounted) return;
    }
    setState(() => size = (bytes, files));
  }

  @override
  void dispose() {
    for (final c in [name, comment, against, title, author, rights]) {
      c.dispose();
    }
    super.dispose();
  }

  void _open(String t) {
    setState(() => tab = t);
    if (t == 'sums' && sums == null && !summing) {
      summing = true;
      checksums(it.path).then(
        (s) {
          if (mounted) setState(() => sums = s);
        },
        onError: (Object _) {
          if (mounted) setState(() => sumsError = 'This file can’t be read.');
        },
      );
    }
    if (t == 'meta' && photo == null) {
      readPhotoInfo(it.path).catchError((_) => const PhotoInfo(editable: false)).then((i) {
        if (!mounted) return;
        setState(() {
          photo = i;
          title.text = i.title;
          author.text = i.author;
          rights.text = i.copyright;
        });
      });
    }
    if (t == 'vers' && versions == null) {
      engine.versionsOf(it.path).catchError((_) => <FileVersion>[]).then((v) {
        if (mounted) setState(() => versions = v);
      });
    }
  }

  /// Applies what was changed. Everything here goes into one Undo step, except a new name,
  /// which has its own.
  Future<void> _ok() async {
    setState(() {
      saving = true;
      problem = null;
    });
    final f = facts, ops = widget.ctl.ops, notes = widget.notes;
    final back = <Future<void> Function()>[];
    var path = it.path;
    try {
      if (!many) {
        if (comment.text.trim() != (note.comment ?? '')) {
          await notes.setComment(path, comment.text);
          back.add(() => notes.setComment(it.path, note.comment));
        }
        if (tag != note.tag) {
          await notes.setTag(path, tag);
          back.add(() => notes.setTag(it.path, note.tag));
        }
        final ph = photo;
        if (ph != null && (dropAll || dropLocation || ph.editable && (title.text.trim() != ph.title || author.text.trim() != ph.author || rights.text.trim() != ph.copyright))) {
          final old = await writePhotoInfo(path, title: title.text, author: author.text, copyright: rights.text, location: dropLocation, all: dropAll);
          back.add(() => File(it.path).writeAsBytes(old, flush: true));
        }
      }
      if (f != null) {
        if (mode != f.mode && mode != null) {
          for (final x in widget.items) {
            final was = (await FileFacts.read(x.path)).mode!;
            await setMode(x.path, mode!, deep: deep && x.isDir);
            back.add(() => setMode(x.path, was));
          }
        } else if (readOnly != f.readOnly && readOnly != null) {
          for (final x in widget.items) {
            final was = await FileFacts.read(x.path);
            await setReadOnly(x.path, readOnly!);
            back.add(() => was.mode != null ? setMode(x.path, was.mode!) : setReadOnly(x.path, was.readOnly));
          }
        }
        if (Platform.isWindows && hidden != f.hidden && hidden != null) {
          for (final x in widget.items) {
            await setHiddenAttribute(x.path, hidden!);
            back.add(() => setHiddenAttribute(x.path, !hidden!));
          }
        }
      }
      if (back.isNotEmpty) {
        ops.didChange('Change of ${many ? '${widget.items.length} items' : '“${it.name}”'}', [for (final x in widget.items) x.path], () async {
          for (final b in back.reversed) {
            await b();
          }
        });
      }
      // The name last: everything above used the old one.
      if (!many) {
        var to = name.text.trim();
        // Outside Windows a file is hidden by a dot in front of its name.
        if (!Platform.isWindows && f != null && hidden != f.hidden) to = hidden! ? '.${to.replaceFirst(RegExp(r'^\.+'), '')}' : to.replaceFirst(RegExp(r'^\.+'), '');
        if (to != it.name) path = await ops.rename(path, to);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      if (back.isNotEmpty || path != it.path) widget.ctl.say('Saved', undo: true);
    } catch (e) {
      // What did change can still be undone.
      if (back.isNotEmpty) {
        ops.didChange('Change of “${it.name}”', [it.path], () async {
          for (final b in back.reversed) {
            await b();
          }
        });
      }
      if (mounted) {
        setState(() {
          saving = false;
          problem = e is FileOpError
              ? e.message
              : e is FileSystemException
              ? e.message
              : 'That couldn’t be saved.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final d = Desk.here;
    final tabs = [
      ('general', 'General'),
      if (!Platform.isAndroid) ('perm', 'Permissions'),
      if (!many && !it.isDir && hasPhotoInfo(it.name)) ('meta', 'Details'),
      if (!many && !it.isDir) ('sums', 'Checksums'),
      if (!many && !it.isDir && engine.settings.feature('backup')) ('vers', 'Versions'),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle(many ? '${widget.items.length} items' : '${it.name} properties'),
        FmTabs(tabs: tabs, value: tab, onChanged: _open),
        const SizedBox(height: 12),
        AnimatedSize(
          duration: context.layoutAnim,
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: context.fit.short ? 0 : 200),
            child: switch (tab) {
              'perm' => _permissions(c, d),
              'meta' => _photo(c),
              'sums' => _checksums(c),
              'vers' => _versions(c),
              _ => _general(c),
            },
          ),
        ),
        if (problem != null || factsError != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(problem ?? factsError!, style: TextStyle(fontSize: 12.5, color: c.err)),
          ),
        FmButtons(
          lead: d.properties.isEmpty
              ? null
              : FmBtn(
                  d.properties,
                  icon: Icons.open_in_new_rounded,
                  onTap: () async {
                    Navigator.of(context).pop();
                    if (!await openSystemProperties([for (final x in widget.items) x.path])) widget.ctl.say('${d.properties} couldn’t be opened.', error: true);
                  },
                ),
          [
            FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
            FmBtn(saving ? 'Saving…' : 'OK', primary: true, onTap: saving ? null : _ok),
          ],
        ),
      ],
    );
  }

  Widget _general(FmColors c) {
    final f = facts;
    final sz = size;
    final kinds = widget.items.map((x) => kindText(x.name, dir: x.isDir)).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SizedBox(width: 52, height: 48, child: Center(child: BigIcon(it, size: 48, badges: false))),
            const SizedBox(width: 12),
            Expanded(
              child: FmField(name, label: 'Name', enabled: !many, onSubmitted: (_) => _ok()),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Facts([
          ('Kind', kinds.length == 1 ? kinds.single : 'Several kinds', null),
          if (!many && !it.isDir)
            (
              'Opens with',
              null,
              OpensWith(
                path: it.path,
                onChange: () async {
                  await chooseApp(context, it.path);
                  if (mounted) setState(() {});
                },
              ),
            ),
          ('Where', it.parent, null),
          ('Size', sz == null ? 'Counting…' : '${fileSize(sz.$1)}${sz.$1 >= 1024 ? ' (${_bytes(sz.$1)} bytes)' : ''}', null),
          if (many || it.isDir) ('Contains', sz == null ? 'Counting…' : '${_bytes(sz.$2)} file${sz.$2 == 1 ? '' : 's'}', null),
          if (!many && f != null) ...[
            if (f.created != null) ('Created', fileDate(f.created!), null),
            ('Modified', fileDate(f.modified), null),
            if (f.opened != null) ('Opened', fileDate(f.opened!), null),
          ],
        ]),
        Divider(height: 17, color: c.line),
        if (f != null) ...[
          if (!Platform.isAndroid) FmCheck('Read-only', readOnly, f.mine ? (v) => setState(() => readOnly = v) : null),
          if (!many || Platform.isWindows) FmCheck(Platform.isWindows ? 'Hidden' : 'Hidden (puts a dot in front of the name)', hidden, (v) => setState(() => hidden = v)),
          Divider(height: 17, color: c.line),
        ],
        if (!many)
          Facts([
            ('Colour tag', null, TagPicker(value: tag, onChanged: (t) => setState(() => tag = t))),
            ('Comments', null, FmField(comment, label: 'Comments', hint: 'Add a comment', maxLines: 4)),
          ]),
      ],
    );
  }

  Widget _permissions(FmColors c, Desk d) {
    final f = facts, m = mode;
    if (f == null) return const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(strokeWidth: 2)));
    if (m == null) {
      return _Hint('Who may open and change this is set in ${d.properties}, on its Security tab.');
    }
    final who = [('${f.owner ?? 'Owner'} (owner)', Icons.person_rounded, 6), ('${f.group ?? 'Group'} (group)', Icons.group_rounded, 3), ('Everyone else', Icons.public_rounded, 0)];
    Widget row(List<Widget> cells, Widget who) => LayoutBuilder(
      builder: (context, box) {
        final w = math.min(context.tall(58), box.maxWidth * .19);
        return Row(children: [Expanded(child: who), for (final x in cells) SizedBox(width: w, child: x)]);
      },
    );
    Widget cell(int bit, String label) => Center(
      child: Checkbox(value: m & (1 << bit) != 0, semanticLabel: label, onChanged: f.mine ? (v) => setState(() => mode = v! ? m | (1 << bit) : m & ~(1 << bit)) : null),
    );
    Widget head(String t) => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(t, maxLines: 1, style: TextStyle(fontSize: 11.5, color: c.mut)),
    );
    final dir = widget.items.any((x) => x.isDir);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 4),
          decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(8)),
          child: Column(
            children: [
              row([head('Read'), head('Change'), head(it.isDir ? 'Open' : 'Run')], const SizedBox()),
              for (final (label, icon, shift) in who)
                row(
                  [cell(shift + 2, '$label can read'), cell(shift + 1, '$label can change'), cell(shift, '$label can run')],
                  Row(
                    children: [
                      Icon(icon, size: 16, color: c.mut),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.ink)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Facts([('Mode', '${modeText(m)}  (${m.toRadixString(8).padLeft(3, '0')})', null)]),
        if (dir) FmCheck('Also change everything inside', deep, f.mine ? (v) => setState(() => deep = v) : null),
        if (deep) const _Hint('Undo puts back this folder’s own permissions, not those of what’s inside.'),
        if (!f.mine) const _Hint('Only its owner can change these.') else _Hint('Special rules and changing the owner are in ${d.properties}.'),
      ],
    );
  }

  Widget _photo(FmColors c) {
    final i = photo;
    if (i == null) return const _Hint('Reading…');
    if (dropAll) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const _Hint('Location, camera, dates, author and comments will be removed when you press OK. The picture itself doesn’t change.'),
        Align(alignment: Alignment.centerLeft, child: FmBtn('Keep them', onTap: () => setState(() => dropAll = false))),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Hint(i.isEmpty && !i.editable ? 'This picture says nothing about itself.' : 'What this picture says about itself, to anyone you send it to.'),
        const SizedBox(height: 6),
        Facts([
          if (i.editable) ...[
            ('Title', null, FmField(title, label: 'Title', hint: 'None')),
            ('Author', null, FmField(author, label: 'Author', hint: 'None')),
            ('Copyright', null, FmField(rights, label: 'Copyright', hint: 'None')),
          ] else ...[
            if (i.title.isNotEmpty) ('Title', i.title, null),
            if (i.author.isNotEmpty) ('Author', i.author, null),
            if (i.copyright.isNotEmpty) ('Copyright', i.copyright, null),
          ],
          if (i.taken != null) ('Taken', i.taken!, null),
          if (i.camera != null) ('Camera', i.camera!, null),
          if (i.software != null) ('Software', i.software!, null),
          if (i.hasLocation) ('Location', dropLocation ? 'Will be removed' : '${i.latitude!.toStringAsFixed(4)}, ${i.longitude!.toStringAsFixed(4)}', null),
        ]),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (i.hasLocation && i.editable) FmBtn(dropLocation ? 'Keep the location' : 'Remove location', icon: Icons.location_off_rounded, onTap: () => setState(() => dropLocation = !dropLocation)),
            if (!i.isEmpty) FmBtn('Remove all personal info', icon: Icons.cleaning_services_rounded, onTap: () => setState(() => dropAll = true)),
          ],
        ),
      ],
    );
  }

  Widget _checksums(FmColors c) {
    final s = sums;
    if (sumsError != null) return _Hint(sumsError!);
    if (s == null) {
      return Column(children: [
        const SizedBox(height: 20),
        LinearProgressIndicator(minHeight: 3, color: c.acc, backgroundColor: c.line),
        const SizedBox(height: 10),
        const _Hint('Reading the whole file…'),
      ]);
    }
    final typed = against.text.trim(), hit = typed.isEmpty ? null : s.match(typed);
    Widget line(String v) => Row(
      children: [
        Expanded(
          child: SelectableText(v, style: TextStyle(fontSize: 11.5, fontFamily: 'monospace', fontFamilyFallback: const ['Roboto Flex'], color: c.ink)),
        ),
        TbButton(icon: Icons.copy_rounded, tooltip: 'Copy', height: 28, onTap: () => Clipboard.setData(ClipboardData(text: v))),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Facts([('MD5', null, line(s.md5)), ('SHA-1', null, line(s.sha1)), ('SHA-256', null, line(s.sha256))]),
        const SizedBox(height: 10),
        FmField(against, label: 'Checksum to compare with', hint: 'Paste a checksum to check this file', onChanged: (_) => setState(() {})),
        if (typed.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(hit != null ? Icons.check_circle_rounded : Icons.cancel_rounded, size: 17, color: hit != null ? c.ok : c.err),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(hit != null ? 'It matches ($hit). This is the same file.' : 'It doesn’t match any of the three.', style: TextStyle(fontSize: 12.5, color: c.ink)),
                ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        Align(
          alignment: Alignment.centerLeft,
          child: FmBtn('Copy all', icon: Icons.copy_all_rounded, onTap: () => Clipboard.setData(ClipboardData(text: 'MD5      ${s.md5}\nSHA-1    ${s.sha1}\nSHA-256  ${s.sha256}'))),
        ),
      ],
    );
  }

  /// Puts an earlier version's content next to the file as a copy, or in its place. What it
  /// replaces goes to the Trash, so nothing is lost.
  Future<void> _bring(FileVersion v, {required bool replace}) async {
    final ctl = widget.ctl;
    Navigator.of(context).pop();
    final stamp = '${v.when.year}-${'${v.when.month}'.padLeft(2, '0')}-${'${v.when.day}'.padLeft(2, '0')}';
    final ext = p.extension(it.name), base = p.basenameWithoutExtension(it.name);
    final box = await Directory(it.parent).createTemp('.fluidfiles-');
    try {
      final f = await File(v.object).copy(p.join(box.path, replace ? it.name : '$base ($stamp)$ext'));
      final r = await ctl.guard(() => ctl.ops.transfer([f.path], it.parent, move: true, fresh: true, ask: (_, _) async => ConflictAnswer(replace ? ConflictChoice.replace : ConflictChoice.keepBoth)));
      if (r != null && r.created.isNotEmpty) ctl.say(replace ? 'Restored “${it.name}” from $stamp' : 'Made “${p.basename(r.created.first)}”', undo: true);
    } on FileSystemException {
      ctl.say('That version can’t be read. Is the backup drive plugged in?', error: true);
    } finally {
      if (await box.exists()) await box.delete(recursive: true);
    }
  }

  Widget _versions(FmColors c) {
    final v = versions;
    if (v == null) return const _Hint('Looking in your backups…');
    if (v.isEmpty) {
      return _Hint(
        engine.settings.backupPlaces.any((b) => b.type == 'folder')
            ? 'No earlier versions. They appear here after a backup that includes this file.'
            : engine.settings.backupPlaces.isEmpty
            ? 'Set up a backup in Settings, and earlier versions show here.'
            : 'Your backups are on another device. Bring files back from Settings › Backup › Restore.',
      );
    }
    return Column(
      children: [
        for (final x in v.take(30))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 6,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.history_rounded, size: 18, color: c.mut),
                    const SizedBox(width: 9),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(fileDate(x.when), style: TextStyle(fontSize: 13, color: c.ink)),
                          Text('${x.place} · ${fileSize(x.size)}', style: TextStyle(fontSize: 11.5, color: c.mut)),
                        ],
                      ),
                    ),
                  ],
                ),
                Wrap(spacing: 6, runSpacing: 6, children: [FmBtn('Make a copy', onTap: () => _bring(x, replace: false)), FmBtn('Restore', onTap: () => _bring(x, replace: true))]),
              ],
            ),
          ),
      ],
    );
  }
}

String _bytes(int n) => n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

class _Hint extends StatelessWidget {
  final String text;
  const _Hint(this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(text, style: TextStyle(fontSize: 12.5, height: 1.4, color: context.fm.mut)),
  );
}

/// Label and value rows. When it's narrow the value goes under its label.
class Facts extends StatelessWidget {
  final List<(String, String?, Widget?)> rows;
  const Facts(this.rows, {super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final c = context.fm;
      final narrow = box.maxWidth < context.tall(300);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (label, text, w) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: () {
                final l = Text(label, style: TextStyle(fontSize: 12.5, color: c.mut));
                final v = w ?? SelectableText(text ?? '', style: TextStyle(fontSize: 12.5, color: c.ink));
                return narrow
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [l, const SizedBox(height: 2), v])
                    : Row(
                        crossAxisAlignment: w == null ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                        children: [
                          SizedBox(width: context.tall(88), child: l),
                          const SizedBox(width: 8),
                          Expanded(child: v),
                        ],
                      );
              }(),
            ),
        ],
      );
    },
  );
}

/// Tabs inside a dialog; they scroll sideways when they don't fit.
class FmTabs extends StatelessWidget {
  final List<(String, String)> tabs;
  final String value;
  final ValueChanged<String> onChanged;
  const FmTabs({super.key, required this.tabs, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(8)),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (id, label) in tabs)
                Semantics(
                  selected: id == value,
                  button: true,
                  child: Material(
                    color: id == value ? c.s2 : Colors.transparent,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      onTap: () => onChanged(id),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12, vertical: context.fit.compact ? 10 : 5),
                        child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: id == value ? c.ink : c.mut)),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The colour tags, as dots to tap.
class TagPicker extends StatelessWidget {
  final String? value;
  final ValueChanged<String?> onChanged;
  const TagPicker({super.key, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Wrap(
      spacing: 4,
      children: [
        for (final t in tagColors.entries)
          Tooltip(
            message: t.key[0].toUpperCase() + t.key.substring(1),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onChanged(value == t.key ? null : t.key),
              child: Padding(
                padding: EdgeInsets.all(context.fit.compact ? 10 : 5),
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: Color(t.value),
                    shape: BoxShape.circle,
                    border: value == t.key ? Border.all(color: c.ink, width: 2.5) : null,
                  ),
                  child: value == t.key ? Icon(Icons.check_rounded, size: 11, color: Colors.white, semanticLabel: '${t.key}, picked') : null,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
