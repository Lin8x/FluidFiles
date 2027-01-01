import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/item.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_drag.dart';
import 'fm_theme.dart';

/// Home and every drive as a tree of folders. The way to the open folder is unfolded.
class FolderTree extends StatefulWidget {
  final FmController ctl;
  final Future<void> Function(List<String> paths, String dir) onDrop;
  final void Function(Loc l, Offset at) onMenu;
  final bool big;
  const FolderTree({super.key, required this.ctl, required this.onDrop, required this.onMenu, this.big = false});
  @override
  State<FolderTree> createState() => _FolderTreeState();
}

class _FolderTreeState extends State<FolderTree> {
  final _open = <String>{};
  final _kids = <String, List<FsItem>>{};
  Loc? _shown;

  FmController get ctl => widget.ctl;
  List<String> get _roots => [ctl.home, for (final d in ctl.drives) if (d.mounted && !p.equals(d.path, ctl.home)) d.path];

  Future<void> _read(String dir) async {
    try {
      final l = [for (final i in await listFolder(dir)) if (i.isDir) i];
      if (mounted) setState(() => _kids[dir] = l);
    } catch (_) {
      if (mounted) setState(() => _kids[dir] = const []);
    }
  }

  void _toggle(String dir) {
    setState(() => _open.remove(dir) || _open.add(dir));
    if (_open.contains(dir)) unawaited(_read(dir));
  }

  /// Unfolds everything above the open folder.
  void _reveal() {
    final l = ctl.pane.loc;
    if (_shown == l) return;
    _shown = l;
    if (!l.isDir) return;
    final root = _roots.where((r) => p.equals(r, l.path!) || p.isWithin(r, l.path!)).fold<String?>(null, (a, b) => a == null || b.length > a.length ? b : a);
    if (root == null) return;
    for (var d = p.equals(root, l.path!) ? root : p.dirname(l.path!); ; d = p.dirname(d)) {
      if (_open.add(d) || !_kids.containsKey(d)) unawaited(_read(d));
      if (p.equals(d, root) || p.dirname(d) == d) break;
    }
  }

  @override
  Widget build(BuildContext context) {
    _reveal();
    final c = context.fm, rows = <(String, String, int)>[];
    void add(String path, String name, int depth) {
      rows.add((path, name, depth));
      if (!_open.contains(path)) return;
      for (final k in _kids[path] ?? const <FsItem>[]) {
        if (ctl.showHidden || !k.hidden) add(k.path, k.name, depth + 1);
      }
    }

    for (final r in _roots) {
      add(r, ctl.locName(Loc.dir(r)), 0);
    }
    return ListView.builder(
      key: const PageStorageKey('fm-tree'),
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 12),
      itemExtent: context.tall(widget.big ? 48 : 34),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final (path, name, depth) = rows[i];
        final now = ctl.pane.loc == Loc.dir(path), empty = _kids[path]?.isEmpty ?? false, open = _open.contains(path);
        return FmDropTarget(
          dir: path,
          accepts: (d) => d.paths.every((x) => !p.equals(x, path) && !p.isWithin(x, path)),
          onDrop: (d) => widget.onDrop(d.paths, path),
          builder: (context, dropping) => Material(
            color: dropping
                ? c.drop
                : now
                ? c.here
                : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
            child: InkWell(
              borderRadius: BorderRadius.circular(9),
              hoverColor: c.hover,
              onTap: () => ctl.go(Loc.dir(path)),
              onDoubleTap: null,
              onSecondaryTapDown: (d) => widget.onMenu(Loc.dir(path), d.globalPosition),
              child: Padding(
                padding: EdgeInsets.only(left: (depth.clamp(0, 9) * 12).toDouble(), right: 6),
                child: Row(
                  children: [
                    if (empty)
                      const SizedBox(width: 24)
                    else
                      InkWell(
                        onTap: () => _toggle(path),
                        borderRadius: BorderRadius.circular(5),
                        child: SizedBox(
                          width: 24,
                          height: double.infinity,
                          child: Icon(open ? Icons.expand_more_rounded : Icons.chevron_right_rounded, size: 18, color: c.mut, semanticLabel: open ? 'Fold $name' : 'Unfold $name'),
                        ),
                      ),
                    Icon(depth > 0 ? Icons.folder_rounded : p.equals(path, ctl.home) ? Icons.home_rounded : Icons.storage_rounded, size: widget.big ? 24 : 20, color: depth > 0 ? c.folder : c.acc),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: widget.big ? 16.5 : 15, color: c.ink)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
