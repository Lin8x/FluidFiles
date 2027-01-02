import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/extras.dart';
import '../../files/item.dart';
import '../../files/search.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_icons.dart';
import 'fm_quicklook.dart' show shortPlace;
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Something the palette can do.
class PaletteEntry {
  final String label, keys;
  final IconData icon;
  final VoidCallback run;

  /// Only shown once something was typed, after the others.
  final bool late;
  const PaletteEntry(this.label, this.icon, this.run, {this.keys = '', this.late = false});
}

/// Ctrl+K: type to find a command, a place or a file, and press Enter.
Future<void> showPalette(BuildContext context, FmController ctl, List<PaletteEntry> commands, {bool quick = false}) => showFmDialog<void>(context, width: 560, (_) => _Palette(ctl: ctl, commands: commands, quick: quick));

class _Palette extends StatefulWidget {
  final FmController ctl;
  final List<PaletteEntry> commands;
  final bool quick;
  const _Palette({required this.ctl, required this.commands, required this.quick});
  @override
  State<_Palette> createState() => _PaletteState();
}

class _PaletteState extends State<_Palette> {
  final _t = TextEditingController();
  int _at = 0;
  List<FsItem> _files = const [];
  DeepSearch? _search;
  Timer? _soon;

  @override
  void dispose() {
    _soon?.cancel();
    _search?.cancel();
    _t.dispose();
    super.dispose();
  }

  List<String> get _last => [...?(widget.ctl.prefs['searched'] as List?)?.cast<String>()];

  void _typed(String q) {
    _search?.cancel();
    _soon?.cancel();
    setState(() {
      _at = 0;
      _files = const [];
    });
    if (q.trim().length < 2) return;
    _soon = Timer(const Duration(milliseconds: 200), () {
      _search = DeepSearch(
        widget.ctl.home,
        q,
        const FindFilter(),
        hidden: false,
        onFound: (l) {
          if (!mounted) return;
          setState(() => _files = [..._files, ...l].take(6).toList());
          if (_files.length >= 6) _search?.cancel();
        },
        onDone: (_) {},
      );
    });
  }

  List<PaletteEntry> get _hits {
    final fits = nameTest(_t.text), q = _t.text.trim().toLowerCase();
    if (widget.quick && q.isEmpty) return const [];
    final l = widget.commands.where((e) => fits(e.label) && (q.isNotEmpty || !e.late)).toList();
    final sum = calculate(q);
    // What starts with it comes first.
    return [
      if (sum != null)
        PaletteEntry('= $sum', Icons.calculate_rounded, () {
          Clipboard.setData(ClipboardData(text: sum));
          widget.ctl.say('Copied $sum');
        }, keys: 'Enter copies it'),
      ...l.where((e) => e.label.toLowerCase().startsWith(q)),
      ...l.where((e) => !e.label.toLowerCase().startsWith(q)),
    ].take(9).toList();
  }

  void _run(int i) {
    final cmds = _hits, q = _t.text.trim();
    if (i >= cmds.length + _files.length) return;
    if (q.isNotEmpty) {
      widget.ctl.prefs['searched'] = [q, ..._last.where((x) => x != q)].take(5).toList();
      widget.ctl.onPrefs?.call();
    }
    Navigator.of(context).pop();
    if (i < cmds.length) return cmds[i].run();
    final f = _files[i - cmds.length];
    f.isDir ? widget.ctl.go(Loc.dir(f.path)) : unawaited(widget.ctl.reveal(f.path));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, cmds = _hits, n = cmds.length + _files.length;
    Widget row(int i, Widget icon, String label, String trail) => Semantics(
      selected: i == _at,
      button: true,
      child: InkWell(
        onTap: () => _run(i),
        borderRadius: BorderRadius.circular(7),
        child: Container(
          height: context.tall(34),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(color: i == _at ? c.sel : null, borderRadius: BorderRadius.circular(7)),
          child: Row(
            children: [
              icon,
              const SizedBox(width: 10),
              Expanded(
                child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.ink)),
              ),
              if (trail.isNotEmpty)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(trail, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.faint)),
                ),
            ],
          ),
        ),
      ),
    );
    return Focus(
      onKeyEvent: (_, e) {
        if (e is KeyUpEvent || n == 0) return KeyEventResult.ignored;
        final by = switch (e.logicalKey) {
          LogicalKeyboardKey.arrowDown => 1,
          LogicalKeyboardKey.arrowUp => -1,
          _ => 0,
        };
        if (by == 0) return KeyEventResult.ignored;
        setState(() => _at = (_at + by) % n);
        return KeyEventResult.handled;
      },
      child: Column(
        key: const ValueKey('fm-palette'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FmField(_t, hint: 'Find a file, folder or command, or type a sum', label: 'Command or file', autofocus: true, onChanged: _typed, onSubmitted: (_) => _run(math.min(_at, math.max(0, n - 1)))),
          if (_t.text.isEmpty && _last.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Last searches', style: TextStyle(fontSize: 13, color: c.mut)),
                  for (final q in _last)
                    FmBtn(q, onTap: () {
                      _t.text = q;
                      _typed(q);
                    }),
                ],
              ),
            ),
          const SizedBox(height: 8),
          for (final (i, e) in cmds.indexed) row(i, Icon(e.icon, size: 20, color: c.mut), e.label, e.keys),
          for (final (i, f) in _files.indexed) row(cmds.length + i, FileIcon(f, size: 17), f.name, shortPlace(p.dirname(f.path), widget.ctl.home)),
          if (n == 0 && _t.text.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('Nothing found', style: TextStyle(fontSize: 14, color: c.mut)),
            ),
        ],
      ),
    );
  }
}
