import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/extras.dart';
import '../../files/hidden.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/thumbs.dart';
import '../layout.dart';
import 'controller.dart';
import 'fm_icons.dart';
import 'fm_pdf.dart';
import 'fm_theme.dart';
import 'fm_views.dart';
import 'fm_widgets.dart';

/// Quick Look: a big look at a file without opening it. The arrow keys go through the folder,
/// Space or Esc closes it.
Future<void> showQuickLook(BuildContext context, FmController ctl, {required VoidCallback? onShare}) {
  final c = context.fm, theme = Theme.of(context);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Close',
    barrierColor: Colors.black.withValues(alpha: .5),
    transitionDuration: MediaQuery.maybeDisableAnimationsOf(context) ?? false ? Duration.zero : const Duration(milliseconds: 140),
    pageBuilder: (_, _, _) => FmTheme(
      c: c,
      child: Theme(data: theme, child: _QuickLook(ctl: ctl, onShare: onShare)),
    ),
  );
}

class _QuickLook extends StatefulWidget {
  final FmController ctl;
  final VoidCallback? onShare;
  const _QuickLook({required this.ctl, required this.onShare});
  @override
  State<_QuickLook> createState() => _QuickLookState();
}

class _QuickLookState extends State<_QuickLook> {
  FmController get ctl => widget.ctl;
  PaneState get pane => ctl.pane;
  late String _path = (pane.focused != null && pane.sel.contains(pane.focus) ? pane.focused! : pane.selected.first).path;

  /// With several selected only those are gone through.
  late final List<String>? _only = pane.sel.length > 1 ? [for (final i in pane.selected) i.path] : null;

  List<FsItem> get _all => _only == null ? pane.visible : pane.visible.where((i) => _only.contains(i.path)).toList();

  void _step(int by) {
    final l = _all;
    if (l.isEmpty) return;
    final i = (l.indexWhere((x) => x.path == _path) + by).clamp(0, l.length - 1);
    setState(() => _path = l[i].path);
    if (_only == null) {
      ctl.selectPaths([_path]);
    }
  }

  void _close() => Navigator.of(context).pop();

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.space when e is KeyDownEvent:
        _close();
      case LogicalKeyboardKey.arrowRight || LogicalKeyboardKey.arrowDown:
        _step(1);
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowUp:
        _step(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter when e is KeyDownEvent:
        _open();
      default:
        return KeyEventResult.ignored; // Esc closes every dialog
    }
    return KeyEventResult.handled;
  }

  void _open() {
    final it = pane.visible.where((i) => i.path == _path).firstOrNull;
    _close();
    if (it != null) ctl.open(it);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, fit = context.fit, l = _all, i = l.indexWhere((x) => x.path == _path);
    if (i < 0) return const SizedBox.shrink();
    final it = l[i];
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, fit.short ? 4 : 10, 8, fit.short ? 4 : 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      it.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink),
                    ),
                    Text(
                      [kindText(it.name, dir: it.isDir), if (!it.isDir) fileSize(it.size), if (it.modified.year > 1970) fileDate(it.modified)].join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: c.mut),
                    ),
                  ],
                ),
              ),
              if (widget.onShare != null)
                TbButton(
                  icon: Icons.ios_share_rounded,
                  label: fit.compact ? null : 'Share',
                  tooltip: 'Share',
                  onTap: () {
                    _close();
                    ctl.selectPaths([it.path]);
                    widget.onShare!();
                  },
                ),
              TbButton(icon: Icons.open_in_new_rounded, label: fit.compact ? null : 'Open', tooltip: 'Open (Enter)', onTap: _open),
              TbButton(icon: Icons.close_rounded, tooltip: 'Close (Space)', onTap: _close),
            ],
          ),
        ),
        Expanded(child: _Look(key: ValueKey(it.path), item: it, ctl: ctl)),
        if (!fit.short)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TbButton(icon: Icons.chevron_left_rounded, tooltip: 'Previous', onTap: i > 0 ? () => _step(-1) : null),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text('${i + 1} of ${l.length}', style: TextStyle(fontSize: 13, color: c.mut)),
                ),
                TbButton(icon: Icons.chevron_right_rounded, tooltip: 'Next', onTap: i < l.length - 1 ? () => _step(1) : null),
              ],
            ),
          ),
      ],
    );
    return Focus(
      autofocus: true,
      onKeyEvent: _key,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: fit.compact ? const BoxConstraints.expand() : BoxConstraints(maxWidth: math.min(1100, fit.w * .86), maxHeight: fit.short ? fit.h - 12 : fit.h * .86),
            child: Material(
              key: const ValueKey('quick-look'),
              color: c.light ? c.bg : c.bar,
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(fit.compact ? 0 : 12),
                side: BorderSide(color: c.line),
              ),
              child: body,
            ),
          ),
        ),
      ),
    );
  }
}

/// What's in the file, as far as the app can show it.
class _Look extends StatefulWidget {
  final FsItem item;
  final FmController ctl;
  const _Look({super.key, required this.item, required this.ctl});
  @override
  State<_Look> createState() => _LookState();
}

class _LookState extends State<_Look> {
  FsItem get it => widget.item;
  String? _text;
  bool _cut = false;
  List<FsItem>? _inside;
  String? _thumb;
  List<List<String>>? _table;
  bool _hex = false;

  static const _textMax = 256 << 10;

  @override
  void initState() {
    super.initState();
    unawaited(_load().catchError((_) {}));
  }

  Future<void> _load() async {
    if (it.online || it.archive != null) return;
    if (it.isDir) {
      final l = (await listFolder(it.path)).where((i) => widget.ctl.showHidden || !i.hidden).toList();
      sortItems(l, SortKey.name, true);
      if (mounted) setState(() => _inside = l);
    } else if (const {Kind.text, Kind.code, Kind.data, Kind.other}.contains(it.kind) || it.ext == 'md' || it.ext == 'csv' || it.ext == 'tsv') {
      final f = await File(it.size > _textMax * 16 ? it.path : await HiddenFolders.readable(it.path)).open();
      try {
        final bytes = await f.read(_textMax);
        if (bytes.take(4096).contains(0)) {
          // Not text: the bytes themselves say something too.
          if (mounted) {
            setState(() {
              _hex = true;
              _text = hexDump(bytes.length > 16 << 10 ? bytes.sublist(0, 16 << 10) : bytes);
              _cut = it.size > 16 << 10;
            });
          }
          return;
        }
        final t = utf8.decode(bytes, allowMalformed: true);
        if (mounted) {
          setState(() {
            _text = t;
            _cut = it.size > _textMax;
            if (it.ext == 'csv' || it.ext == 'tsv') _table = readTable(t);
          });
        }
      } finally {
        await f.close();
      }
    } else {
      final t = await ThumbCache.find(it.path, it.modified);
      if (mounted && t != null) setState(() => _thumb = t);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final Widget plain = LayoutBuilder(
      builder: (_, box) => Center(child: BigIcon(it, size: math.min(220, math.max(24, math.min(box.maxHeight, box.maxWidth) * .6)), badges: false)),
    );
    if (_inside case final l?) {
      if (l.isEmpty) return Center(child: Text('This folder is empty', style: TextStyle(fontSize: 15, color: c.mut)));
      return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: l.length,
        itemExtent: context.tall(28),
        itemBuilder: (_, i) => Row(
          children: [
            FileIcon(l[i], size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(l[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.ink)),
            ),
            if (!l[i].isDir) Text(fileSize(l[i].size), style: TextStyle(fontSize: 13, color: c.mut)),
          ],
        ),
      );
    }
    if (_table case final rows? when rows.isNotEmpty && rows.first.length > 1) {
      final wide = rows.map((r) => r.length).reduce(math.max).clamp(1, 60);
      return Container(
        color: c.bg,
        child: SelectionArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Table(
                defaultColumnWidth: const IntrinsicColumnWidth(),
                border: TableBorder.all(color: c.line),
                children: [
                  for (final (n, r) in rows.indexed)
                    TableRow(
                      decoration: n == 0 ? BoxDecoration(color: c.s1) : null,
                      children: [
                        for (var i = 0; i < wide; i++)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 320),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              child: Text(i < r.length ? r[i] : '', maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: n == 0 ? FontWeight.w600 : null, color: c.ink)),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (_text case final t?) {
      final code = _hex || it.kind != Kind.text && it.ext != 'md';
      return Container(
        color: c.bg,
        child: SelectionArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Text.rich(
              t.isEmpty ? const TextSpan(text: 'This file is empty.') : TextSpan(children: [...(code && !_hex ? colorCode(t, it.ext, c) : [TextSpan(text: t)]), if (_cut) const TextSpan(text: '\n\n… Open the file to see the rest.')]),
              style: TextStyle(fontSize: 15, height: 1.45, color: t.isEmpty ? c.mut : c.ink, fontFamily: code ? 'monospace' : null),
            ),
          ),
        ),
      );
    }
    final file = File(it.path);
    if (it.online || it.archive != null || !FmLook.system) return plain;
    if (it.kind == Kind.image && drawable.contains(it.ext) && it.size > 0) {
      return InteractiveViewer(
        maxScale: 12,
        child: Center(
          child: Image.file(file, fit: BoxFit.contain, cacheWidth: 4096, filterQuality: FilterQuality.medium, gaplessPlayback: true, errorBuilder: (_, _, _) => plain),
        ),
      );
    }
    if (it.ext == 'svg' && it.size < 8 << 20) return Padding(padding: const EdgeInsets.all(16), child: SvgPicture.file(file, placeholderBuilder: (_) => plain));
    if (it.ext == 'pdf') return PdfLook(it.path, key: ValueKey(it.path), plain: _thumb == null ? plain : Center(child: Image.file(File(_thumb!), fit: BoxFit.contain, errorBuilder: (_, _, _) => plain)));
    if (_thumb case final t?) return Center(child: Image.file(File(t), fit: BoxFit.contain, errorBuilder: (_, _, _) => plain));
    return plain;
  }
}

/// Whether Quick Look has something to show: anything but the app's own pages.
bool canQuickLook(PaneState pane) => pane.loc.hasFiles && pane.sel.isNotEmpty && pane.selected.isNotEmpty;

/// "Photos/2024", for lists that show where something is.
String shortPlace(String path, String home) => p.isWithin(home, path) ? p.relative(path, from: home) : path;

final _tokens = RegExp(
  r'''(?<note>/\*[\s\S]*?\*/|<!--[\s\S]*?-->|(?<![:\w])//[^\n]*|(?<=^|\s)#[^\n]*)|(?<text>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)|(?<num>\b\d[\w.]*\b)|(?<word>\b[A-Za-z_]\w*\b)''',
  multiLine: true,
);
const _words = {
  'abstract', 'and', 'as', 'async', 'await', 'bool', 'break', 'case', 'catch', 'char', 'class', 'const', 'continue', 'def', 'default', 'do', 'done', 'double', 'elif', 'else', 'enum', 'esac', 'except', 'export', //
  'extends', 'extern', 'false', 'False', 'fi', 'final', 'finally', 'float', 'fn', 'for', 'from', 'func', 'function', 'get', 'if', 'impl', 'implements', 'import', 'in', 'int', 'interface', 'is', 'lambda', 'let', //
  'long', 'match', 'mod', 'mut', 'namespace', 'new', 'nil', 'None', 'not', 'null', 'or', 'package', 'pass', 'private', 'protected', 'pub', 'public', 'raise', 'return', 'self', 'set', 'short', 'sizeof', 'static', //
  'string', 'String', 'struct', 'super', 'switch', 'then', 'this', 'throw', 'trait', 'true', 'True', 'try', 'type', 'typedef', 'union', 'unsafe', 'unsigned', 'use', 'using', 'var', 'virtual', 'void', 'volatile', 'where', 'while', 'with', 'yield', //
};

/// Code with its comments, texts, numbers and key words in colours. Close enough for a look,
/// in any language.
List<TextSpan> colorCode(String t, String ext, FmColors c) {
  // More than this would take a while to lay out.
  if (t.length > 120000) return [TextSpan(text: t)];
  final out = <TextSpan>[];
  final note = TextStyle(color: c.faint), text = TextStyle(color: c.ok), num = TextStyle(color: c.warn), word = TextStyle(color: c.acc);
  var at = 0;
  for (final m in _tokens.allMatches(t)) {
    final style = m.namedGroup('note') != null
        ? note
        : m.namedGroup('text') != null
        ? text
        : m.namedGroup('num') != null
        ? num
        : _words.contains(m.namedGroup('word'))
        ? word
        : null;
    if (style == null) continue;
    if (m.start > at) out.add(TextSpan(text: t.substring(at, m.start)));
    out.add(TextSpan(text: m[0], style: style));
    at = m.end;
  }
  if (at < t.length) out.add(TextSpan(text: t.substring(at)));
  return out;
}
