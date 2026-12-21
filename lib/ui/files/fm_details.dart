import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/item.dart';
import '../../files/kinds.dart';
import 'fm_theme.dart';
import 'fm_views.dart';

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
  const DetailsPane({super.key, required this.host, required this.actions, required this.statusRows});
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
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink, height: 1.3),
        ),
        const SizedBox(height: 2),
        Text(
          it.isDir
              ? 'Folder${widget.host.folderCount(it) != null ? ' · ${sizeCell(widget.host, it)}' : ''}'
              : '${kindText(it.name)}${it.ext.isNotEmpty && kindOfName(it.name) != Kind.other ? ' (${it.ext.toUpperCase()})' : ''} · ${fileSize(it.size)}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: c.mut),
        ),
        _H5(
          'Information',
          trailing: TextButton(
            onPressed: () => setState(() => more = !more),
            style: TextButton.styleFrom(minimumSize: Size.zero, padding: const EdgeInsets.symmetric(horizontal: 4), tapTargetSize: MaterialTapTargetSize.shrinkWrap),
            child: Text(more ? 'Show less' : 'Show more', style: TextStyle(fontSize: 11.5, color: c.acc)),
          ),
        ),
        if (rec != null) ...[_Row('Deleted', fileDate(rec.deletedAt)), _Row('From', p.dirname(rec.originalPath))],
        _Row('Modified', fileDate(it.modified)),
        if (it.kind == Kind.image) _Dimensions(it.path),
        if (more) ...[_Accessed(it.path), _Row('Where', it.parent), if (it.isLink) _Link(it.path)],
      ]);
      final st = widget.statusRows(context, it);
      if (st.isNotEmpty) {
        kids.add(const _H5('Status'));
        for (final (l, v) in st) {
          kids.add(_Row(l, null, value: v));
        }
      }
    } else if (sel.length > 1) {
      final bytes = sel.fold<int>(0, (a, i) => a + i.size);
      final dirs = sel.where((i) => i.isDir).length;
      kids.addAll([
        SizedBox(
          height: 160,
          child: Stack(
            alignment: Alignment.center,
            children: [for (final (i, it) in sel.take(3).indexed) Transform.rotate(angle: (i - 1) * .12, child: BigIcon(it, size: 92))],
          ),
        ),
        Text(
          '${sel.length} items',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
        ),
        Text(
          [if (bytes > 0) fileSize(bytes), if (dirs > 0) '$dirs folder${dirs == 1 ? '' : 's'}'].join(' · '),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: c.mut),
        ),
      ]);
    } else {
      final l = pn.loc;
      kids.addAll([
        SizedBox(
          height: 160,
          child: Center(
            child: Icon(
              l.kind == 'trash'
                  ? Icons.delete_outline_rounded
                  : l.kind == 'recent'
                  ? Icons.schedule_rounded
                  : Icons.folder_rounded,
              size: 104,
              color: c.folder,
            ),
          ),
        ),
        Text(
          ctl.locName(l),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
        ),
        Text(
          '${pn.visible.length} item${pn.visible.length == 1 ? '' : 's'}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: c.mut),
        ),
        if (l.isDir) ...[const _H5('Information'), _Row('Where', p.dirname(l.path!) == l.path ? '—' : p.dirname(l.path!))],
      ]);
    }
    final acts = widget.actions(sel);
    if (acts.isNotEmpty) {
      kids.add(
        Padding(
          padding: const EdgeInsets.only(top: 14),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (final a in acts.take(4)) _Qa(a)]),
        ),
      );
    }
    return Container(
      width: 264,
      decoration: BoxDecoration(
        color: c.side,
        border: Border(left: BorderSide(color: c.line)),
      ),
      child: ListView(padding: const EdgeInsets.fromLTRB(14, 16, 14, 18), children: kids),
    );
  }
}

class _H5 extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const _H5(this.text, {this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 2),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: context.fm.ink),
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
      padding: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: c.mut)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child:
                  value ??
                  SelectableText(
                    text ?? '',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 12, color: c.ink),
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
      width: 58,
      child: InkWell(
        onTap: a.onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Column(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(color: c.s2, shape: BoxShape.circle),
                child: Icon(a.icon, size: 18, color: c.ink),
              ),
              const SizedBox(height: 5),
              Text(
                a.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: c.ink),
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
    height: 168,
    child: Center(child: BigIcon(item, size: item.kind.visual ? 200 : 120)),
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
