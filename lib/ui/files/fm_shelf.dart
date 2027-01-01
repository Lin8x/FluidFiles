import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/item.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_drag.dart';
import 'fm_icons.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// The shelf: files collected from any folder, to copy or move to one place together.
class ShelfBar extends StatefulWidget {
  final FmController ctl;
  const ShelfBar({super.key, required this.ctl});
  @override
  State<ShelfBar> createState() => _ShelfBarState();
}

class _ShelfBarState extends State<ShelfBar> {
  final _items = <String, Future<FsItem?>>{};

  @override
  Widget build(BuildContext context) {
    final c = context.fm, ctl = widget.ctl, l = ctl.shelf, here = ctl.here != null, short = context.fit.short;
    _items.removeWhere((k, _) => !l.contains(k));
    return FmDropTarget(
      accepts: (_) => true,
      onDrop: (d) => ctl.toShelf(d.paths),
      builder: (context, dropping) => Container(
        margin: EdgeInsets.fromLTRB(14, 0, 14, context.fit.compact ? 4 : 10),
        padding: EdgeInsets.fromLTRB(16, short ? 4 : 8, 8, short ? 4 : 10),
        decoration: BoxDecoration(color: dropping ? c.drop : c.s1, borderRadius: BorderRadius.circular(16)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      text: 'Shelf',
                      style: TextStyle(fontWeight: FontWeight.w700, color: c.ink),
                      children: [
                        TextSpan(
                          text: '   ${l.isEmpty ? 'Drop files here from any folder, then put them all in one place' : '${l.length} item${l.length == 1 ? '' : 's'}'}',
                          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: c.mut),
                        ),
                      ],
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
                if (l.isNotEmpty) TbButton(icon: Icons.clear_all_rounded, tooltip: 'Clear the shelf', height: 32, onTap: ctl.clearShelf),
                TbButton(icon: Icons.close_rounded, tooltip: 'Close the shelf', height: 32, onTap: ctl.toggleShelf),
              ],
            ),
            if (l.isNotEmpty) ...[
              SizedBox(height: short ? 2 : 6),
              Row(
                children: [
                  Expanded(
                    child: SizedBox(
                      height: context.tall(36),
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: l.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 7),
                        itemBuilder: (context, i) => _chip(context, c, l[i]),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  FmBtn('Copy here', onTap: here ? () => ctl.shelfHere(move: false) : null),
                  const SizedBox(width: 8),
                  FmBtn('Move here', primary: true, onTap: here ? () => ctl.shelfHere(move: true) : null),
                  const SizedBox(width: 6),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _chip(BuildContext context, FmColors c, String path) => Tooltip(
    message: path,
    child: Container(
      constraints: const BoxConstraints(maxWidth: 250),
      padding: const EdgeInsets.only(left: 10),
      decoration: BoxDecoration(color: c.s2, borderRadius: BorderRadius.circular(9)),
      child: FutureBuilder(
        future: _items[path] ??= FsItem.stat(path),
        builder: (context, s) {
          final gone = s.connectionState == ConnectionState.done && s.data == null;
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              FileIcon(s.data ?? FsItem(path: path, name: p.basename(path), isDir: false, size: 0, modified: DateTime(0)), size: 22),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  p.basename(path),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, color: gone ? c.faint : c.ink, decoration: gone ? TextDecoration.lineThrough : null),
                ),
              ),
              InkWell(
                onTap: () => widget.ctl.offShelf(path),
                customBorder: const CircleBorder(),
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: Icon(Icons.close_rounded, size: 17, color: c.mut, semanticLabel: 'Take ${p.basename(path)} off the shelf'),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

// ------------------------------------------------------------------ folders from a list

/// The folders a typed list asks for: one on each line, "a/b" for a folder in a folder.
List<String> folderList(String text) => {
  for (final line in text.split('\n'))
    if ([for (final x in line.split(RegExp(r'[/\\]'))) if (x.trim().isNotEmpty) x.trim()] case final l when l.isNotEmpty) l.join('/'),
}.toList();

Future<void> showFolderList(BuildContext context, FmController ctl) => showFmDialog<void>(context, width: 480, (_) => _FolderList(ctl));

class _FolderList extends StatefulWidget {
  final FmController ctl;
  const _FolderList(this.ctl);
  @override
  State<_FolderList> createState() => _FolderListState();
}

class _FolderListState extends State<_FolderList> {
  final text = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> _go(List<String> l) async {
    setState(() => busy = true);
    final ok = await widget.ctl.newFolders(l);
    if (!mounted) return;
    ok ? Navigator.of(context).pop() : setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, l = folderList(text.text);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FmTitle('New folders from a list', icon: Icons.create_new_folder_rounded),
        Text('One name on each line. A slash makes a folder inside.', style: TextStyle(fontSize: 14, color: c.mut)),
        const SizedBox(height: 10),
        FmField(text, label: 'Names of the folders', hint: '2027/January\n2027/February\nReceipts', maxLines: 9, autofocus: true, onChanged: (_) => setState(() {})),
        FmButtons([
          FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
          FmBtn(l.length > 1 ? 'Make ${l.length} folders' : 'Make folders', primary: true, onTap: l.isEmpty || busy ? null : () => _go(l)),
        ]),
      ],
    );
  }
}

// ------------------------------------------------------------------ workspaces

Future<void> showSpaces(BuildContext context, FmController ctl) => showFmDialog<void>(context, width: 480, (_) => _Spaces(ctl));

class _Spaces extends StatefulWidget {
  final FmController ctl;
  const _Spaces(this.ctl);
  @override
  State<_Spaces> createState() => _SpacesState();
}

class _SpacesState extends State<_Spaces> {
  final name = TextEditingController();

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _save() {
    final n = name.text.trim();
    if (n.isEmpty) return;
    if (!widget.ctl.saveSpace(n)) return widget.ctl.say('There’s no folder open to keep.');
    setState(name.clear);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, ctl = widget.ctl, n = ctl.tabs.length, typed = name.text.trim();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FmTitle('Workspaces', icon: Icons.workspaces_outline),
        Text('A workspace is a set of tabs you open together. This window has $n tab${n == 1 ? '' : 's'}.', style: TextStyle(fontSize: 14, color: c.mut)),
        const SizedBox(height: 8),
        for (final MapEntry(key: k, value: v) in ctl.spaces.entries)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(k, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                      Text('${v.length} tab${v.length == 1 ? '' : 's'}', style: TextStyle(fontSize: 13, color: c.mut)),
                    ],
                  ),
                ),
                FmBtn('Open', onTap: () {
                  Navigator.of(context).pop();
                  ctl.openSpace(k);
                }),
                TbButton(icon: Icons.close_rounded, tooltip: 'Remove “$k”', height: 34, onTap: () => setState(() => ctl.removeSpace(k))),
              ],
            ),
          ),
        const SizedBox(height: 10),
        FmField(name, label: 'Name', hint: 'Name for the tabs that are open', onChanged: (_) => setState(() {}), onSubmitted: (_) => _save()),
        FmButtons([
          FmBtn('Close', onTap: () => Navigator.of(context).pop()),
          FmBtn(ctl.spaces.containsKey(typed) ? 'Replace “$typed”' : 'Save these tabs', primary: true, onTap: typed.isEmpty ? null : _save),
        ]),
      ],
    );
  }
}
