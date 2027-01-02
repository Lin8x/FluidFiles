import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/extras.dart';
import '../../files/fastio.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../layout.dart';
import '../../files/trash.dart';
import 'controller.dart';
import 'fm_views.dart' show BigIcon;
import 'fm_quicklook.dart' show shortPlace;
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Finds files under [dir] that are exactly the same, and puts the spare ones in the Trash.
Future<void> showDuplicates(BuildContext context, FmController ctl, String dir) => showFmDialog<void>(context, width: 620, (_) => _Duplicates(ctl: ctl, dir: dir));

class _Duplicates extends StatefulWidget {
  final FmController ctl;
  final String dir;
  const _Duplicates({required this.ctl, required this.dir});
  @override
  State<_Duplicates> createState() => _DuplicatesState();
}

class _DuplicatesState extends State<_Duplicates> {
  List<SameFiles>? _all;
  final _off = <String>{};
  bool _busy = false;

  /// Everything in one list, so only the rows in view are drawn.
  List<(SameFiles, int)> _rows = const [];

  @override
  void initState() {
    super.initState();
    unawaited(
      findSame(widget.dir).catchError((_) => <SameFiles>[]).then((l) {
        if (!mounted) return;
        setState(() {
          _all = l;
          _off.addAll([for (final g in l) for (final f in g.files.skip(1)) f.path]);
          _rows = [for (final g in l) for (var i = -1; i < g.files.length; i++) (g, i)];
        });
      }),
    );
  }

  Future<void> _go() async {
    setState(() => _busy = true);
    final ctl = widget.ctl, gone = await ctl.guard(() => ctl.ops.moveToTrash(_off.toList()));
    if (!mounted) return;
    Navigator.of(context).pop();
    if (gone != null && gone.isNotEmpty) ctl.say('Moved ${gone.length} cop${gone.length == 1 ? 'y' : 'ies'} to the $trashName', undo: true);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, l = _all;
    final free = [for (final g in l ?? const <SameFiles>[]) g.size * g.files.where((f) => _off.contains(f.path)).length].fold(0, (a, b) => a + b);
    // Never all of them: one of each has to stay.
    final risky = l?.any((g) => g.files.every((f) => _off.contains(f.path))) ?? false;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Duplicates in ${widget.ctl.locName(Loc.dir(widget.dir))}'),
        Text(
          l == null
              ? 'Looking for files that are the same…'
              : l.isEmpty
              ? 'No two files here are the same.'
              : '${l.length} group${l.length == 1 ? '' : 's'} · ${fileSize(free)} you could free. Files are compared by content, not just name.',
          style: TextStyle(fontSize: 14, color: c.mut),
        ),
        const SizedBox(height: 10),
        if (l == null) LinearProgressIndicator(color: c.acc, backgroundColor: c.s2),
        if (_rows.isNotEmpty)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: context.fit.h * .55),
              child: ListView.builder(
                shrinkWrap: _rows.length < 30,
                itemCount: _rows.length,
                itemBuilder: (context, n) {
                  final (g, i) = _rows[n];
                  if (i < 0) {
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(0, 10, 0, 2),
                      child: Text.rich(
                        TextSpan(
                          text: p.basename(g.files.first.path),
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
                          children: [TextSpan(text: '   ${g.files.length} copies · ${fileSize(g.size)} each', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w400, color: c.mut))],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }
                  final f = g.files[i];
                  return FmCheck(
                    '${shortPlace(f.path, widget.ctl.home)}${i == 0 ? '  (newest)' : ''}',
                    _off.contains(f.path),
                    (v) => setState(() => v ? _off.add(f.path) : _off.remove(f.path)),
                  );
                },
              ),
            ),
          ),
        if (risky)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('Every copy of at least one file is ticked. Leave one of each unticked.', style: TextStyle(fontSize: 14, color: c.warn)),
          ),
        FmButtons([
          FmBtn('Close', onTap: () => Navigator.of(context).pop()),
          if (l != null && l.isNotEmpty) FmBtn('Move ${_off.length} to $trashName', primary: true, onTap: _off.isEmpty || risky || _busy ? null : _go),
        ]),
      ],
    );
  }
}

/// Two files next to each other: whether they're the same, and what's different in their text.
Future<void> showCompare(BuildContext context, FsItem a, FsItem b) => showFmDialog<void>(context, width: 720, (_) => _Compare(a, b));

class _Compare extends StatefulWidget {
  final FsItem a, b;
  const _Compare(this.a, this.b);
  @override
  State<_Compare> createState() => _CompareState();
}

typedef _Compared = ({bool same, List<String> sums, List<DiffLine>? lines});

Future<_Compared> _compare(String a, String b) => Isolate.run(() async {
  final same = sameContent(a, b);
  final sums = [for (final x in [a, b]) '${await sha256.bind(File(x).openRead()).first}'];
  List<DiffLine>? lines;
  if (!same && [a, b].every((x) => File(x).lengthSync() < 2 << 20)) {
    try {
      final l = [for (final x in [a, b]) File(x).readAsLinesSync()];
      if (!l.any((x) => x.take(50).any((s) => s.contains('\x00')))) lines = diffLines(l[0], l[1]);
    } catch (_) {
      // Not text.
    }
  }
  return (same: same, sums: sums, lines: lines);
});

class _CompareState extends State<_Compare> {
  _Compared? _r;
  String? _wrong;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    unawaited(
      _compare(widget.a.path, widget.b.path).then(
        (r) {
          if (mounted) setState(() => _r = r);
        },
        onError: (Object _) {
          if (mounted) setState(() => _wrong = 'One of them couldn’t be read.');
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, r = _r, a = widget.a, b = widget.b;
    Widget side(FsItem it, int n) => Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: c.line),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          children: [
            BigIcon(it, size: 56, badges: false),
            const SizedBox(height: 8),
            Text(it.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.ink)),
            Text('${fileSize(it.size)} · ${fileDate(it.modified)}', textAlign: TextAlign.center, style: TextStyle(fontSize: 13, color: c.mut)),
            if (r != null) Text('SHA-256 ${r.sums[n].substring(0, 8)}…${r.sums[n].substring(56)}', style: TextStyle(fontSize: 12.5, fontFamily: 'monospace', color: c.faint)),
          ],
        ),
      ),
    );
    final lines = r?.lines;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FmTitle('Compare', icon: Icons.compare_rounded),
        if (!_show) IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [side(a, 0), const SizedBox(width: 10), side(b, 1)])),
        const SizedBox(height: 10),
        Text(
          _wrong ??
              (r == null
                  ? 'Comparing…'
                  : r.same
                  ? 'Both files are exactly the same.'
                  : a.size == b.size
                  ? 'Same size, different content.'
                  : 'Different size and content.'),
          style: TextStyle(fontSize: 15, color: c.ink),
        ),
        if (_show && lines != null)
          Flexible(
            child: Container(
              margin: const EdgeInsets.only(top: 10),
              constraints: BoxConstraints(maxHeight: context.fit.h * .55),
              decoration: BoxDecoration(
                color: c.bg,
                border: Border.all(color: c.line),
              ),
              child: ListView.builder(
                shrinkWrap: lines.length < 30,
                itemCount: lines.length,
                itemBuilder: (_, i) {
                  final (s, t) = lines[i];
                  return Container(
                    color: s == 0 ? null : (s < 0 ? c.err : c.ok).withValues(alpha: .16),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
                    child: Text('${s == 0 ? ' ' : s < 0 ? '−' : '+'} $t', style: TextStyle(fontSize: 13, fontFamily: 'monospace', color: c.ink)),
                  );
                },
              ),
            ),
          ),
        FmButtons([
          FmBtn('Close', onTap: () => Navigator.of(context).pop()),
          if (lines != null) FmBtn(_show ? 'Hide differences' : 'Show differences', primary: true, onTap: () => setState(() => _show = !_show)),
        ]),
      ],
    );
  }
}
