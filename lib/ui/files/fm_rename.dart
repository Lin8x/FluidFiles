import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/item.dart';
import '../../files/ops.dart';
import '../../files/rename.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Rename many files at once, with a look at the new names first.
Future<void> showRenameAll(BuildContext context, FmController ctl, List<FsItem> items) => showFmDialog<void>(context, width: 600, (_) => _RenameAll(ctl: ctl, items: items));

class _RenameAll extends StatefulWidget {
  final FmController ctl;
  final List<FsItem> items;
  const _RenameAll({required this.ctl, required this.items});
  @override
  State<_RenameAll> createState() => _RenameAllState();
}

class _RenameAllState extends State<_RenameAll> {
  final find = TextEditingController(), repl = TextEditingController(), pattern = TextEditingController(text: '{name}'), start = TextEditingController(text: '1');
  NameCase letters = NameCase.keep;
  bool busy = false;

  @override
  void dispose() {
    for (final t in [find, repl, pattern, start]) {
      t.dispose();
    }
    super.dispose();
  }

  Map<String, String> get _plan => renamePlan(widget.items, find: find.text, replace: repl.text, pattern: pattern.text, start: (int.tryParse(start.text.trim()) ?? 1).clamp(0, 1 << 40), letters: letters);

  Future<void> _go() async {
    setState(() => busy = true);
    final ok = await widget.ctl.renameAll(_plan);
    if (!mounted) return;
    ok ? Navigator.of(context).pop() : setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, plan = _plan, twins = renameTwins(plan);
    final mine = {for (final i in widget.items) i.path}, taken = {for (final i in widget.ctl.pane.all) if (!mine.contains(i.path)) i.path};
    String? wrong(FsItem it) {
      final name = plan[it.path]!;
      if (FileOps.checkName(name) case final e?) return e;
      if (twins.contains(it.path)) return 'Used twice';
      return taken.contains(p.join(it.parent, name)) ? 'Already here' : null;
    }

    final bad = widget.items.any((i) => wrong(i) != null), same = widget.items.every((i) => plan[i.path] == i.name);
    Widget field(String label, TextEditingController t, String hint, {bool focus = false}) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: c.mut)),
        const SizedBox(height: 4),
        FmField(t, hint: hint, label: label, autofocus: focus, onChanged: (_) => setState(() {})),
      ],
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Rename ${widget.items.length} items', icon: Icons.edit_rounded),
        LayoutBuilder(
          builder: (_, box) {
            final w = box.maxWidth > 420 ? (box.maxWidth - 10) / 2 : box.maxWidth;
            return Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final f in [
                  field('Find', find, 'Text to replace', focus: true),
                  field('Replace with', repl, 'Nothing: takes it out'),
                  field('Pattern', pattern, '{name} {n} {date}'),
                  field('Start numbers at', start, '1'),
                ])
                  SizedBox(width: w, child: f),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final x in ['{name}', '{name} {n}', '{date} {name}', '${p.basename(widget.ctl.here ?? 'File')} {n}'])
              FmChip(x, on: pattern.text == x, onTap: () => setState(() => pattern.text = x)),
            for (final (v, l) in const [(NameCase.keep, 'Keep case'), (NameCase.lower, 'lowercase'), (NameCase.upper, 'UPPERCASE')]) FmChip(l, on: letters == v, onTap: () => setState(() => letters = v)),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          constraints: BoxConstraints(maxHeight: context.fit.short ? 120 : 240),
          decoration: BoxDecoration(
            border: Border.all(color: c.line),
            borderRadius: BorderRadius.circular(9),
          ),
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: widget.items.length,
            itemBuilder: (_, i) {
              final it = widget.items[i], to = plan[it.path]!, no = wrong(it);
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(it.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, color: c.mut)),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Icon(Icons.arrow_forward_rounded, size: 14, color: c.faint),
                    ),
                    Expanded(
                      child: Text(
                        no == null ? to : '$to · $no',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, fontWeight: to == it.name ? null : FontWeight.w600, color: no != null ? c.err : c.ink),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn(busy ? 'Renaming…' : 'Rename', primary: true, onTap: busy || bad || same ? null : _go)]),
      ],
    );
  }
}
