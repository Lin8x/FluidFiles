import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/notes.dart';
import '../layout.dart';
import 'fm_theme.dart';
import 'fm_views.dart';
import 'fm_widgets.dart';

/// The big preview, smaller in short windows so the rows below it show.
double _previewH(BuildContext context) => context.fit.short ? 90 : 190;

/// A round quick action under the preview.
class QuickAction {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  const QuickAction(this.icon, this.label, this.onTap);
}

/// The Details pane, laid out like Finder's preview pane: a big preview, the name, kind and
/// size, Information rows, Status rows and round quick actions.
class DetailsPane extends StatefulWidget {
  final FmHost host;
  final List<QuickAction> Function(List<FsItem> sel) actions;
  final List<(String, Widget)> Function(BuildContext context, FsItem it) statusRows;
  final FileNotes notes;

  /// "Back up this folder" for a folder, or null when it doesn't apply.
  final Widget? Function(FsItem dir) backupRow;

  /// Opened over the files: a panel at the side, or a sheet in the phone layout.
  final bool over;
  const DetailsPane({super.key, required this.host, required this.actions, required this.statusRows, required this.notes, required this.backupRow, this.over = false});
  @override
  State<DetailsPane> createState() => _DetailsPaneState();
}

class _DetailsPaneState extends State<DetailsPane> {
  bool more = false;

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final ctl = widget.host.ctl;
    final pn = ctl.pane;
    final sel = pn.selected;
    final kids = <Widget>[];
    if (sel.length == 1) {
      final it = sel.first;
      final rec = pn.trash[it.path];
      kids.addAll([
        _Preview(item: it),
        Text(
          rec?.name ?? it.name,
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink, height: 1.3),
        ),
        const SizedBox(height: 2),
        Text(
          it.isDir
              ? 'Folder${widget.host.folderCount(it) != null ? ' · ${sizeCell(widget.host, it)}' : ''}'
              : '${kindText(it.name)}${it.ext.isNotEmpty && kindOfName(it.name) != Kind.other ? ' (${it.ext.toUpperCase()})' : ''} · ${fileSize(it.size)}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.mut),
        ),
        _H5(
          'Information',
          trailing: TextButton(
            onPressed: () => setState(() => more = !more),
            style: TextButton.styleFrom(minimumSize: Size.zero, padding: const EdgeInsets.symmetric(horizontal: 4), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            child: Text(more ? 'Show less' : 'Show more', style: TextStyle(fontSize: 14, color: c.acc)),
          ),
        ),
        if (rec != null) ...[_Row('Deleted', fileDate(rec.deletedAt)), _Row('From', p.dirname(rec.originalPath))],
        if (it.modified.year > 1970) _Row('Modified', fileDate(it.modified)),
        if (it.kind == Kind.image && it.archive == null) _Dimensions(it.path),
        if (it.archive != null) _Row('Inside', p.basename(it.archive!)),
        if (more && it.archive == null) ...[_Accessed(it.path), _Row('Where', it.parent), if (it.isLink) _Link(it.path)],
      ]);
      final backup = it.isDir && it.archive == null && rec == null ? widget.backupRow(it) : null;
      final st = widget.statusRows(context, it);
      if (st.isNotEmpty) {
        kids.add(const _H5('Status'));
        for (final (l, v) in st) {
          kids.add(_Row(l, null, value: v));
        }
      }
      if (backup != null) kids.add(backup);
      if (it.archive == null && rec == null) kids.add(_Comment(key: ValueKey(it.path), path: it.path, notes: widget.notes));
    } else if (sel.length > 1) {
      final bytes = sel.fold<int>(0, (a, i) => a + i.size);
      final dirs = sel.where((i) => i.isDir).length;
      kids.addAll([
        SizedBox(
          height: _previewH(context),
          child: Stack(
            alignment: Alignment.center,
            children: [for (final (i, it) in sel.take(3).indexed) Transform.rotate(angle: (i - 1) * .12, child: BigIcon(it, size: math.min(92, _previewH(context) * .6)))],
          ),
        ),
        Text(
          '${sel.length} items',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
        ),
        Text(
          [if (bytes > 0) fileSize(bytes), if (dirs > 0) '$dirs folder${dirs == 1 ? '' : 's'}'].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.mut),
        ),
      ]);
    } else {
      final l = pn.loc;
      kids.addAll([
        SizedBox(
          height: _previewH(context),
          child: Center(
            child: l.isDir
                ? BigIcon(FsItem(path: l.path!, name: ctl.locName(l), isDir: true, size: 0, modified: DateTime(0)), size: math.min(160, _previewH(context) * .9), badges: false)
                : Icon(
                    l.kind == 'trash'
                        ? Icons.delete_outline_rounded
                        : l.kind == 'recent'
                        ? Icons.schedule_rounded
                        : Icons.folder_rounded,
                    size: math.min(104, _previewH(context) * .65),
                    color: c.folder,
                  ),
          ),
        ),
        Text(
          ctl.locName(l),
          maxLines: 4,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: c.ink),
        ),
        Text(
          '${pn.visible.length} item${pn.visible.length == 1 ? '' : 's'}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14, color: c.mut),
        ),
        if (l.isDir) ...[const _H5('Information'), _Row('Where', p.dirname(l.path!) == l.path ? '—' : p.dirname(l.path!))],
      ]);
    }
    final acts = widget.actions(sel);
    if (acts.isNotEmpty) {
      kids.add(
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Wrap(alignment: WrapAlignment.center, spacing: 2, runSpacing: 6, children: [for (final a in acts.take(4)) _Qa(a)]),
        ),
      );
    }
    final fit = context.fit;
    final list = ListView(key: const PageStorageKey('fm-details'), shrinkWrap: widget.over && fit.compact, padding: EdgeInsets.fromLTRB(18, fit.short ? 8 : 20, 18, 22), children: kids);
    final body = widget.over
        ? Stack(
            children: [
              list,
              Positioned(
                right: 6,
                top: 4,
                child: TbButton(icon: Icons.close_rounded, tooltip: 'Close details', onTap: () => ctl.toggleOver(false)),
              ),
            ],
          )
        : list;
    if (widget.over && fit.compact) return body;
    return Container(
      width: widget.over ? math.min(context.tall(310), fit.w * .92) : fit.detailsWidth,
      decoration: BoxDecoration(
        color: widget.over ? c.float : c.bg,
        borderRadius: widget.over ? BorderRadius.circular(16) : null,
        border: widget.over ? null : Border(left: BorderSide(color: c.line)),
        boxShadow: widget.over ? c.shadow : null,
      ),
      child: Material(type: MaterialType.transparency, child: body),
    );
  }
}

/// A note on the file, saved as soon as you leave the field.
class _Comment extends StatefulWidget {
  final String path;
  final FileNotes notes;
  const _Comment({super.key, required this.path, required this.notes});
  @override
  State<_Comment> createState() => _CommentState();
}

class _CommentState extends State<_Comment> {
  late String _was = widget.notes.of(widget.path).comment ?? '';
  late final _t = TextEditingController(text: _was);
  final _focus = FocusNode();
  late bool open = _was.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus) _save();
    });
  }

  void _save() {
    if (_t.text == _was) return;
    _was = _t.text;
    widget.notes.setComment(widget.path, _was);
  }

  @override
  void dispose() {
    _save();
    _t.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: open
        ? Focus(
            focusNode: _focus,
            child: FmField(_t, hint: 'Add a comment', label: 'Comment', maxLines: 5, autofocus: _was.isEmpty),
          )
        : Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => open = true),
              icon: Icon(Icons.add_comment_outlined, size: 17, color: context.fm.acc),
              label: Text('Add a comment', style: TextStyle(fontSize: 14, color: context.fm.acc)),
            ),
          ),
  );
}

class _H5 extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const _H5(this.text, {this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 16, bottom: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: context.fm.ink),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class _Row extends StatelessWidget {
  final String label;
  final String? text;
  final Widget? value;
  const _Row(this.label, this.text, {this.value});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: c.mut)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child:
                  value ??
                  SelectableText(
                    text ?? '',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 14, color: c.ink),
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Qa extends StatelessWidget {
  final QuickAction a;
  const _Qa(this.a);
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return SizedBox(
      width: context.tall(64),
      child: InkWell(
        onTap: a.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: c.s2, shape: BoxShape.circle),
                child: Icon(a.icon, size: 22, color: c.acc),
              ),
              const SizedBox(height: 5),
              Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: c.ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Preview extends StatelessWidget {
  final FsItem item;
  const _Preview({required this.item});
  @override
  Widget build(BuildContext context) => SizedBox(
    height: _previewH(context),
    child: Center(child: BigIcon(item, size: item.kind.visual ? math.min(220, _previewH(context) * 1.16) : math.min(160, _previewH(context) * .9))),
  );
}

final _dims = <String, Future<String?>>{};

/// "4032 × 3024", read from the image's header without decoding all of it.
class _Dimensions extends StatelessWidget {
  final String path;
  const _Dimensions(this.path);
  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: _dims.putIfAbsent(path, () async {
      try {
        final buf = await ui.ImmutableBuffer.fromFilePath(path);
        final d = await ui.ImageDescriptor.encoded(buf);
        final s = '${d.width} × ${d.height}';
        d.dispose();
        buf.dispose();
        return s;
      } catch (_) {
        return null;
      }
    }),
    builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : _Row('Dimensions', snap.data),
  );
}

class _Accessed extends StatelessWidget {
  final String path;
  const _Accessed(this.path);
  @override
  Widget build(BuildContext context) => FutureBuilder<FileStat>(
    future: FileStat.stat(path),
    builder: (context, snap) {
      final st = snap.data;
      if (st == null) return const SizedBox.shrink();
      return Column(children: [_Row('Changed', fileDate(st.changed)), _Row('Opened', fileDate(st.accessed)), _Row('Permissions', st.modeString())]);
    },
  );
}

class _Link extends StatelessWidget {
  final String path;
  const _Link(this.path);
  @override
  Widget build(BuildContext context) => FutureBuilder<String>(future: Link(path).target(), builder: (context, snap) => snap.data == null ? const SizedBox.shrink() : _Row('Links to', snap.data));
}
