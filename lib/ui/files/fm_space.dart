import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/drives.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/space.dart';
import '../layout.dart';
import '../widgets.dart' show SelectBtn;
import '../../files/trash.dart';
import 'fm_apps.dart';
import 'fm_icons.dart';
import 'fm_props.dart' show FmTabs;
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// "See what takes space": a tree of folders by size, a treemap, the largest files and what
/// each file type takes. It fills in while the scan runs.
class SpacePage extends StatefulWidget {
  final SpaceScan scan;
  final List<Drive> drives;
  final void Function(String path) onRoot;
  final void Function(String path) onOpen, onReveal;

  /// Moves something to the Trash; true when it went.
  final Future<bool> Function(String path) onTrash;
  const SpacePage({super.key, required this.scan, required this.drives, required this.onRoot, required this.onOpen, required this.onReveal, required this.onTrash});
  @override
  State<SpacePage> createState() => _SpacePageState();
}

class _SpacePageState extends State<SpacePage> {
  SpaceNode? _at; // the folder shown, below the scan's root
  final _open = <SpaceNode>{};
  String tab = 'files';
  final _treeScroll = ScrollController();

  @override
  void didUpdateWidget(SpacePage old) {
    super.didUpdateWidget(old);
    if (old.scan != widget.scan) {
      _at = null;
      _open.clear();
    }
  }

  @override
  void dispose() {
    _treeScroll.dispose();
    super.dispose();
  }

  /// The folder shown now. A rescan makes new nodes, so it's looked up by its path.
  SpaceNode get at {
    final a = _at, root = widget.scan.tree;
    if (a == null) return root;
    var top = a;
    while (top.parent != null) {
      top = top.parent!;
    }
    if (top == root) return a;
    SpaceNode? n = root;
    for (final part in p.split(p.relative(a.path, from: root.path))) {
      n = n?.kids[part];
    }
    return n ?? root;
  }

  void _go(SpaceNode n) => setState(() {
    _at = n;
    if (_treeScroll.hasClients) _treeScroll.jumpTo(0);
  });

  FsItem _item(SpaceNode n) => FsItem(path: n.path, name: n.name, isDir: n.isDir, size: n.size, modified: DateTime(0));

  Future<void> _trash(SpaceNode n) async {
    if (await widget.onTrash(n.path)) widget.scan.removed(n);
  }

  void _menu(SpaceNode n, Offset at) => showFmMenu(context, at, [
    if (n.isDir) MenuSpec('Look inside', icon: Icons.donut_large_rounded, onTap: () => _go(n)),
    MenuSpec('Open', icon: Icons.open_in_new_rounded, onTap: () => widget.onOpen(n.path)),
    MenuSpec('Show in folder', icon: Icons.folder_open_rounded, onTap: () => widget.onReveal(n.path)),
    const MenuSpec.divider(),
    MenuSpec('Move to $trashName', icon: Icons.delete_outline_rounded, danger: true, onTap: () => _trash(n)),
  ]);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.scan,
    builder: (context, _) {
      final c = context.fm;
      final s = widget.scan, here = at;
      final drives = [for (final d in widget.drives) if (d.mounted) d];
      final crumbs = <SpaceNode>[];
      for (SpaceNode? n = here; n != null; n = n.parent) {
        crumbs.insert(0, n);
      }
      return FmPage(
        title: 'Space',
        maxWidth: 1400,
        actions: [
          SelectBtn<String>(
            label: 'Drive or folder',
            value: s.root,
            options: [if (!drives.any((d) => d.path == s.root)) (s.root, p.basename(s.root).isEmpty ? s.root : p.basename(s.root)), for (final d in drives) (d.path, d.name)],
            onChanged: widget.onRoot,
          ),
          if (s.scanning) FmBtn('Stop', icon: Icons.stop_rounded, onTap: s.stop) else FmBtn('Rescan', icon: Icons.refresh_rounded, onTap: s.start),
        ],
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (i, n) in crumbs.indexed) ...[
                if (i > 0) Icon(Icons.chevron_right_rounded, size: 17, color: c.faint),
                InkWell(
                  borderRadius: BorderRadius.circular(5),
                  onTap: n == here ? null : () => _go(n),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 5, vertical: context.fit.compact ? 9 : 3),
                    child: Text(
                      i > 0 ? n.name : drives.where((d) => d.path == n.name).firstOrNull?.name ?? (p.basename(n.name).isEmpty ? n.name : p.basename(n.name)),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, color: c.ink),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 4),
          PageText(
            s.error ??
                [
                  fileSize(here.size),
                  '${_n(here.files)} file${here.files == 1 ? '' : 's'}',
                  if (s.scanning) 'still looking…' else if (s.took > Duration.zero) 'scanned in ${(s.took.inMilliseconds / 1000).toStringAsFixed(1)} s',
                  if (!s.scanning && s.denied > 0) '${_n(s.denied)} folder${s.denied == 1 ? '' : 's'} couldn’t be read',
                ].join(' · '),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 3,
            child: s.scanning ? LinearProgressIndicator(value: s.progress, minHeight: 3, color: c.acc, backgroundColor: c.line) : null,
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) {
              final side = box.maxWidth >= 760;
              final h = context.fit.short ? 220.0 : (side ? math.max(320.0, context.fit.h * .46) : 280.0);
              final tree = SizedBox(height: h, child: FmCard(padding: EdgeInsets.zero, child: _tree(c, here, box.maxWidth / (side ? 2 : 1))));
              final map = SizedBox(height: side ? h : math.max(220, h * .85), child: _map(c, here));
              return side
                  ? Row(children: [Expanded(flex: 11, child: tree), const SizedBox(width: 10), Expanded(flex: 10, child: map)])
                  : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tree, const SizedBox(height: 10), map]);
            },
          ),
          const SizedBox(height: 14),
          FmTabs(tabs: const [('files', 'Largest files'), ('types', 'By file type')], value: tab, onChanged: (t) => setState(() => tab = t)),
          const SizedBox(height: 8),
          FmCard(padding: const EdgeInsets.symmetric(vertical: 4), child: tab == 'files' ? _files(c, here) : _types(c)),
        ],
      );
    },
  );

  // ------------------------------------------------------------ the tree

  Widget _tree(FmColors c, SpaceNode here, double width) {
    final rows = <(SpaceNode?, int, int, int)>[]; // node (or null for small files), depth, size, files
    void add(SpaceNode dir, int depth) {
      for (final n in dir.sorted) {
        rows.add((n, depth, n.size, n.files));
        if (n.isDir && _open.contains(n)) add(n, depth + 1);
      }
      if (dir.smallFiles > 0) rows.add((null, depth, dir.smallSize, dir.smallFiles));
    }

    add(here, 0);
    final text = context.tall(1);
    final wide = width / text > 420, h = context.tall(context.fit.compact ? Breakpoints.finger : 28);
    final total = math.max(1, here.size);
    Widget cell(String t, double w, {bool head = false}) => SizedBox(
      width: w * text,
      child: Text(t, textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: head ? 12.5 : 13, color: head ? c.faint : c.mut, fontFeatures: const [FontFeature.tabularFigures()])),
    );
    final bar = wide ? 96.0 : 62.0;
    return Column(
      children: [
        Container(
          height: context.tall(26),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.line))),
          child: Row(
            children: [
              Expanded(child: Text('Name', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.faint))),
              SizedBox(width: bar * text, child: Text(wide ? '% of folder' : '%', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: c.faint))),
              const SizedBox(width: 6),
              cell('Size', 66, head: true),
              if (wide) cell('Files', 62, head: true),
            ],
          ),
        ),
        Expanded(
          child: rows.isEmpty
              ? Center(child: PageText(widget.scan.scanning ? 'Looking…' : 'This folder is empty.'))
              : Scrollbar(
                  controller: _treeScroll,
                  child: ListView.builder(
                    controller: _treeScroll,
                    itemExtent: h,
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final (n, depth, size, files) = rows[i];
                      final f = size / total;
                      return InkWell(
                        onTap: n == null || !n.isDir ? null : () => setState(() => _open.contains(n) ? _open.remove(n) : _open.add(n)),
                        onDoubleTap: n == null || !n.isDir ? null : () => _go(n),
                        onSecondaryTapUp: n == null ? null : (d) => _menu(n, d.globalPosition),
                        onLongPress: n == null ? null : () => _menu(n, (context.findRenderObject() as RenderBox).localToGlobal(Offset(60, h))),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            children: [
                              // Deep folders stop moving in before the name runs out of room.
                              SizedBox(width: math.min(depth * 14.0, width * .22)),
                              SizedBox(
                                width: 18,
                                child: n?.isDir ?? false ? Icon(_open.contains(n) ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 20, color: c.mut) : null,
                              ),
                              if (n != null) FileIcon(_item(n), size: 17) else Icon(Icons.more_horiz_rounded, size: 20, color: c.faint),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  n?.name ?? 'Small files',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 14, color: n == null ? c.mut : c.ink),
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: bar * text,
                                height: context.tall(15),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(3),
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      ColoredBox(color: c.s2),
                                      FractionallySizedBox(alignment: Alignment.centerLeft, widthFactor: f.clamp(0, 1), child: ColoredBox(color: c.acc.withValues(alpha: .55))),
                                      Padding(
                                        padding: const EdgeInsets.only(left: 4),
                                        child: Align(
                                          alignment: Alignment.centerLeft,
                                          child: Text('${(f * 100).toStringAsFixed(1)}%', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, height: 1.1, color: c.ink)),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              cell(fileSize(size), 66),
                              if (wide) cell(_n(files), 62),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ the treemap

  Widget _map(FmColors c, SpaceNode here) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) {
            final boxes = treemap(here, Offset.zero & box.biggest, head: context.tall(15));
            SpaceNode? hit(Offset o) {
              SpaceNode? n;
              for (final b in boxes) {
                if (b.rect.contains(o)) n = b.node; // the deepest one comes last
              }
              return n;
            }

            SpaceNode? folder(Offset o) => boxes.where((b) => b.depth == 0 && b.node.isDir && b.rect.contains(o)).firstOrNull?.node;
            return Semantics(
              label: 'Map of what takes space. The largest: ${here.sorted.take(3).map((n) => '${n.name}, ${fileSize(n.size)}').join('; ')}',
              child: _MapHover(
                hit: hit,
                child: GestureDetector(
                  // A click goes into the top folder under it, or shows the file.
                  onTapUp: (d) {
                    final f = folder(d.localPosition), n = hit(d.localPosition);
                    if (f != null) {
                      _go(f);
                    } else if (n != null) {
                      widget.onReveal(n.path);
                    }
                  },
                  onSecondaryTapUp: (d) {
                    final n = hit(d.localPosition);
                    if (n != null) _menu(n, d.globalPosition);
                  },
                  onLongPressStart: (d) {
                    final n = hit(d.localPosition);
                    if (n != null) _menu(n, d.globalPosition);
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: CustomPaint(size: box.biggest, painter: _MapPainter(boxes, c, MediaQuery.textScalerOf(context), DefaultTextStyle.of(context).style)),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 6),
      Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final k in const [Kind.image, Kind.video, Kind.audio, Kind.doc, Kind.archive, Kind.app])
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: c.kind(k), borderRadius: BorderRadius.circular(2)),
                ),
                const SizedBox(width: 4),
                Text(k.label, style: TextStyle(fontSize: 12.5, color: c.mut)),
              ],
            ),
        ],
      ),
    ],
  );

  // ------------------------------------------------------------ the lists

  Widget _files(FmColors c, SpaceNode here) {
    bool inside(SpaceNode? n) {
      for (; n != null; n = n.parent) {
        if (n == here) return true;
      }
      return false;
    }

    final l = widget.scan.largest.where(inside).take(50).toList();
    if (l.isEmpty) return const Padding(padding: EdgeInsets.all(14), child: PageText('No big files here.'));
    return Column(
      children: [
        for (final n in l)
          InkWell(
            key: ValueKey(n.path),
            onTap: () => widget.onOpen(n.path),
            onSecondaryTapUp: (d) => _menu(n, d.globalPosition),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
              child: Row(
                children: [
                  FileIcon(_item(n), size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(n.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.ink)),
                        Text(n.parent!.path, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.mut)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(fileSize(n.size), style: TextStyle(fontSize: 13, color: c.mut)),
                  TbButton(icon: Icons.folder_open_rounded, tooltip: 'Show in folder', onTap: () => widget.onReveal(n.path)),
                  TbButton(icon: Icons.delete_outline_rounded, tooltip: 'Move to $trashName', onTap: () => _trash(n)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _types(FmColors c) {
    final l = widget.scan.exts.values.where((e) => e.bytes > 0).toList()..sort((a, b) => b.bytes.compareTo(a.bytes));
    if (l.isEmpty) return const Padding(padding: EdgeInsets.all(14), child: PageText('Nothing here yet.'));
    return Column(
      children: [
        for (final e in l.take(40))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            child: Row(
              children: [
                FileIcon(FsItem(path: '/x.${e.ext}', name: e.ext.isEmpty ? 'x' : 'x.${e.ext}', isDir: false, size: 0, modified: DateTime(0)), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(e.ext.isEmpty ? 'No extension' : '.${e.ext}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.ink)),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(value: e.bytes / l.first.bytes, minHeight: 4, color: c.acc, backgroundColor: c.line),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Flexible(
                  flex: 0,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(fileSize(e.bytes), style: TextStyle(fontSize: 13, color: c.ink)),
                      Text('${_n(e.files)} file${e.files == 1 ? '' : 's'}', style: TextStyle(fontSize: 12.5, color: c.mut)),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

String _n(int n) => n.toString().replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]},');

/// Says what's under the pointer.
class _MapHover extends StatefulWidget {
  final SpaceNode? Function(Offset) hit;
  final Widget child;
  const _MapHover({required this.hit, required this.child});
  @override
  State<_MapHover> createState() => _MapHoverState();
}

class _MapHoverState extends State<_MapHover> {
  SpaceNode? n;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onHover: (e) {
      final x = widget.hit(e.localPosition);
      if (x != n) setState(() => n = x);
    },
    onExit: (_) => setState(() => n = null),
    child: Stack(
      children: [
        widget.child,
        if (n case final n?)
          Positioned(
            left: 6,
            right: 6,
            bottom: 6,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xD9000000), borderRadius: BorderRadius.circular(6)),
                child: Text('${n.path} · ${fileSize(n.size)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, color: Colors.white)),
              ),
            ),
          ),
      ],
    ),
  );
}

class _MapPainter extends CustomPainter {
  final List<SpaceBox> boxes;
  final FmColors c;
  final TextScaler scaler;
  final TextStyle style;
  _MapPainter(this.boxes, this.c, this.scaler, this.style);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = c.s1);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..color = const Color(0x73000000);
    for (final b in boxes) {
      if (b.node.isDir) {
        canvas.drawRect(b.rect, Paint()..color = (c.light ? Colors.black : Colors.white).withValues(alpha: .04));
      } else {
        final k = c.kind(kindOfName(b.node.name));
        canvas.drawRect(
          b.rect,
          Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color.lerp(k, Colors.white, .2)!, Color.lerp(k, Colors.black, .3)!]).createShader(b.rect),
        );
      }
      canvas.drawRect(b.rect.deflate(.5), edge);
    }
    // Names of the top folders and files, where there's room for them.
    for (final b in boxes.where((b) => b.depth == 0 && b.rect.width > 44 && b.rect.height > scaler.scale(18))) {
      final onColor = !b.node.isDir;
      final t = TextPainter(
        text: TextSpan(
          text: b.node.name,
          style: style.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: onColor ? Colors.white : c.ink, shadows: onColor ? const [Shadow(blurRadius: 2, color: Color(0x99000000))] : null),
          children: [TextSpan(text: '  ${fileSize(b.node.size)}', style: const TextStyle(fontWeight: FontWeight.w400))],
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: b.rect.width - 8);
      t.paint(canvas, b.rect.topLeft + const Offset(4, 1));
      t.dispose();
    }
  }

  @override
  bool shouldRepaint(_MapPainter o) => o.boxes != boxes || o.c != c || o.scaler != scaler;
}
