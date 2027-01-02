import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../core/look.dart';
import '../files/kinds.dart';
import 'files/fm_icons.dart';
import 'files/fm_keys.dart';
import 'files/fm_theme.dart';
import 'files/fm_widgets.dart';
import 'layout.dart';
import 'send.dart' show Seg;
import 'settings.dart' show SetPage;
import 'theme.dart';
import 'widgets.dart';
import 'window.dart';

void _set(VoidCallback f) {
  f();
  engine.save();
}

bool _sysLight(BuildContext c) => MediaQuery.platformBrightnessOf(c) == Brightness.light;

// ------------------------------------------------------------------ appearance

/// Settings › Appearance: presets, every colour, text and shapes. Changes show at once.
class LookScreen extends StatelessWidget {
  const LookScreen({super.key});

  Future<void> _saveAs(BuildContext context) async {
    final name = await _ask(context, 'Save this look', 'Its name', 'My theme');
    if (name == null || !context.mounted) return;
    final light = _sysLight(context);
    _set(() => engine.settings.theme.saveAs(name, light));
  }

  Future<void> _export(BuildContext context) async {
    final t = engine.settings.theme;
    final text = t.export(_sysLight(context));
    final out = await FilePicker.saveFile(dialogTitle: 'Save the theme', fileName: 'FluidFiles theme.json', bytes: utf8.encode(text));
    if (out == null) return;
    if (context.mounted) snack(context, 'Theme saved');
  }

  Future<void> _import(BuildContext context) async {
    final r = await FilePicker.pickFiles();
    final path = r.isEmpty ? null : r.first.path;
    if (path == null) return;
    try {
      if (await File(path).length() > 1 << 20) throw const FormatException('This isn’t a theme file.');
      final text = await File(path).readAsString();
      _set(() => engine.settings.theme.import(text));
      if (context.mounted) snack(context, 'Using “${engine.settings.theme.base.name}”');
    } on FormatException catch (e) {
      if (context.mounted) snack(context, e.message, icon: Icons.error_rounded);
    } on FileSystemException {
      if (context.mounted) snack(context, 'That file can’t be read.', icon: Icons.error_rounded);
    }
  }

  @override
  Widget build(BuildContext context) => SetPage('Appearance', (context, s) {
    final t = s.theme, c = FmColors.of(t, MediaQuery.platformBrightnessOf(context));
    Widget grid(Map<String, String> ids) => Group(
      children: [
        Padding(
          padding: const EdgeInsets.all(6),
          child: _Grid(min: 180, children: [for (final e in ids.entries) _ColorRow(id: e.key, label: e.value, color: c.byId(e.key), changed: t.colors.containsKey(e.key))]),
        ),
      ],
    );
    return [
      const H3('Presets'),
      _Grid(
        min: 118,
        gap: 8,
        children: [
          for (final e in {...lookPresets, ...t.saved}.entries)
            _PresetCard(
              preset: e.value,
              on: t.preset == e.key && t.wall != 'system',
              changed: t.preset == e.key && t.colors.isNotEmpty,
              onTap: () => _set(() => t.usePreset(e.key)),
              onRemove: t.saved.containsKey(e.key)
                  ? () => _set(() {
                      t.saved = {...t.saved}..remove(e.key);
                      if (t.preset == e.key) t.usePreset('ff-dark');
                    })
                  : null,
            ),
        ],
      ),
      const SizedBox(height: 10),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          IntrinsicWidth(child: Btn('Save as a preset…', small: true, kind: BtnKind.tonal, icon: Icons.bookmark_add_outlined, onTap: () => _saveAs(context))),
          IntrinsicWidth(child: Btn('Export…', small: true, kind: BtnKind.tonal, icon: Icons.download_rounded, onTap: () => _export(context))),
          IntrinsicWidth(child: Btn('Import…', small: true, kind: BtnKind.tonal, icon: Icons.upload_rounded, onTap: () => _import(context))),
          if (t.colors.isNotEmpty) IntrinsicWidth(child: Btn('Undo my colours', small: true, kind: BtnKind.tonal, icon: Icons.restart_alt_rounded, onTap: () => _set(() => t.colors = {}))),
        ],
      ),
      const SizedBox(height: 10),
      const H3('Colours'),
      grid(lookColors),
      const H3('Kinds of files'),
      grid(lookKinds),
      const H3('Text and shapes'),
      Group(
        children: [
          SettingRow(
            title: 'Light or dark',
            sub: 'Presets set this too. System follows your system.',
            control: SizedBox(
              width: 260,
              child: Seg(labels: const ['Dark', 'Light', 'System'], index: const ['dark', 'light', 'system'].indexOf(t.wall).clamp(0, 2), onChanged: (i) => _set(() => t.wall = const ['dark', 'light', 'system'][i])),
            ),
          ),
          SettingRow(
            title: 'Font',
            control: SelectBtn<String>(
              value: const ['', 'system', 'mono'].contains(t.font) ? t.font : 'other',
              options: [('', 'FluidFiles'), ('system', 'System'), ('mono', 'Fixed width'), ('other', const ['', 'system', 'mono'].contains(t.font) ? 'Another font…' : t.font)],
              onChanged: (v) async {
                if (v != 'other') return _set(() => t.font = v);
                final name = await _ask(context, 'Another font', 'The name of a font that’s installed', t.font);
                if (name != null) _set(() => t.font = name);
              },
            ),
          ),
          _SliderRow(title: 'Text size', value: t.textScale, min: 80, max: 150, onChanged: (v) => _set(() => t.textScale = v)),
          _SliderRow(title: 'Interface size', sub: 'Everything, not only text', value: t.uiScale, min: 80, max: 140, atEnd: true, onChanged: (v) => _set(() => t.uiScale = v)),
          SettingRow(
            title: 'Rows',
            sub: 'Compact fits more',
            control: SizedBox(width: 220, child: Seg(labels: const ['Compact', 'Roomy'], index: t.roomy ? 1 : 0, onChanged: (i) => _set(() => t.roomy = i == 1))),
          ),
          SettingRow(
            title: 'Corners',
            control: SizedBox(width: 240, child: Seg(labels: const ['Square', 'Soft', 'Round'], index: t.corners, onChanged: (i) => _set(() => t.corners = i))),
          ),
          SettingRow(
            title: 'Icons',
            control: SizedBox(width: 220, child: Seg(labels: const ['Filled', 'Outlined'], index: t.filled ? 0 : 1, onChanged: (i) => _set(() => t.filled = i == 0))),
          ),
          SettingRow.toggle(title: 'Pictures as their own icons', sub: 'Photos, videos and PDFs show what’s in them', value: t.thumbs, onChanged: (v) => _set(() => t.thumbs = v)),
          SettingRow.toggle(title: 'Reduce motion', sub: 'Changes happen at once, without animations', value: t.calm, onChanged: (v) => _set(() => t.calm = v)),
        ],
      ),
      Align(
        alignment: Alignment.centerLeft,
        child: Btn('Reset everything here', kind: BtnKind.text, onTap: () => _set(() {
          final n = ThemeSettings(saved: t.saved, ext: t.ext, icons: t.icons, toolbar: t.toolbar, hidden: t.hidden, columnsOff: t.columnsOff, keys: t.keys, winButtons: t.winButtons);
          engine.settings.theme = n;
        })),
      ),
    ];
  });
}

/// Asks for a short text. Null when it's canceled or empty.
Future<String?> _ask(BuildContext context, String title, String hint, String first) async {
  final t = TextEditingController(text: first);
  final v = await showFmDialog<String>(
    context,
    width: 380,
    (c) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle(title),
        FmField(t, hint: hint, label: hint, autofocus: true, onSubmitted: (v) => Navigator.of(c).pop(v)),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(c).pop()), FmBtn('OK', primary: true, onTap: () => Navigator.of(c).pop(t.text))]),
      ],
    ),
  );
  final n = v?.trim() ?? '';
  return n.isEmpty
      ? null
      : n.length > 60
      ? n.substring(0, 60)
      : n;
}

class _Grid extends StatelessWidget {
  final double min, gap;
  final List<Widget> children;
  const _Grid({required this.min, this.gap = 2, required this.children});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final n = ((box.maxWidth + gap) / (context.tall(min) + gap)).floor().clamp(1, 8), w = (box.maxWidth - (n - 1) * gap) / n;
      return Wrap(spacing: gap, runSpacing: gap, children: [for (final x in children) SizedBox(width: w - .01, child: x)]);
    },
  );
}

/// A small picture of a preset: sidebar, a folder, a selected row and a line of text.
class _PresetCard extends StatelessWidget {
  final LookPreset preset;
  final bool on, changed;
  final VoidCallback onTap;
  final VoidCallback? onRemove;
  const _PresetCard({required this.preset, required this.on, required this.changed, required this.onTap, this.onRemove});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final c = FmColors.of(ThemeSettings(wall: preset.light ? 'light' : 'dark', colors: preset.colors), Brightness.dark);
    return Semantics(
      selected: on,
      button: true,
      child: Material(
        color: pal.s1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: on ? pal.p : Colors.transparent, width: on ? 3 : 0),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 76,
                  clipBehavior: Clip.antiAlias,
                  decoration: BoxDecoration(
                    color: c.bg,
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: const Color(0x40808080)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 3, child: ColoredBox(color: c.side)),
                      Expanded(
                        flex: 7,
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(6, 4, 8, 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.folder_rounded, size: 22, color: c.folder),
                              const Spacer(),
                              Container(
                                height: 11,
                                decoration: BoxDecoration(color: c.rowSel, borderRadius: BorderRadius.circular(3)),
                              ),
                              const Spacer(),
                              FractionallySizedBox(
                                widthFactor: .7,
                                child: Container(
                                  height: 4,
                                  decoration: BoxDecoration(color: c.ink.withValues(alpha: .6), borderRadius: BorderRadius.circular(2)),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(changed ? '${preset.name} · changed' : preset.name, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 14, height: 1.25, color: pal.ink)),
                    ),
                    if (onRemove != null)
                      InkWell(
                        onTap: onRemove,
                        child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.close_rounded, size: 16, color: pal.mut, semanticLabel: 'Remove ${preset.name}')),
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
}

class _ColorRow extends StatelessWidget {
  final String id, label;
  final Color color;
  final bool changed;
  const _ColorRow({required this.id, required this.label, required this.color, required this.changed});
  @override
  Widget build(BuildContext context) {
    final pal = context.pal, t = engine.settings.theme;
    return InkWell(
      borderRadius: BorderRadius.circular(7),
      onTap: () async {
        final was = t.colors[id];
        final r = await pickColor(context, label, color, onTry: (x) => _set(() => t.colors[id] = x.toARGB32()));
        // Canceled: back to what it was.
        if (r == null) _set(() => was == null ? t.colors.remove(id) : t.colors[id] = was);
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: context.fit.compact ? Breakpoints.finger : 36),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: Row(
            children: [
              ColorDot(color),
              const SizedBox(width: 9),
              Expanded(
                child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, height: 1.25, color: pal.ink)),
              ),
              if (changed)
                Tooltip(
                  message: 'Reset',
                  child: InkWell(
                    onTap: () => _set(() => t.colors.remove(id)),
                    child: Padding(padding: const EdgeInsets.all(6), child: Icon(Icons.restart_alt_rounded, size: 18, color: pal.mut, semanticLabel: 'Reset $label')),
                  ),
                )
              else
                Text(hexOf(color.toARGB32()), style: TextStyle(fontSize: 12, color: pal.mut)),
            ],
          ),
        ),
      ),
    );
  }
}

class ColorDot extends StatelessWidget {
  final Color color;
  const ColorDot(this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: 26,
    height: 22,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(6),
      border: Border.all(color: context.pal.mut.withValues(alpha: .5)),
    ),
  );
}

class _SliderRow extends StatefulWidget {
  final String title;
  final String? sub;
  final int value, min, max;

  /// Only applies when the finger lifts: the slider itself would move away under it.
  final bool atEnd;
  final ValueChanged<int> onChanged;
  const _SliderRow({required this.title, this.sub, required this.value, required this.min, required this.max, this.atEnd = false, required this.onChanged});
  @override
  State<_SliderRow> createState() => _SliderRowState();
}

class _SliderRowState extends State<_SliderRow> {
  double? drag;
  @override
  Widget build(BuildContext context) {
    final v = drag ?? widget.value.toDouble();
    return SettingRow(
      title: '${widget.title} · ${v.round()}%',
      sub: widget.sub,
      control: SizedBox(
        width: 240,
        child: Slider(
          value: v.clamp(widget.min.toDouble(), widget.max.toDouble()),
          min: widget.min.toDouble(),
          max: widget.max.toDouble(),
          divisions: (widget.max - widget.min) ~/ 5,
          semanticFormatterCallback: (x) => '${x.round()} percent',
          onChanged: (x) {
            setState(() => drag = x);
            if (!widget.atEnd) widget.onChanged(x.round());
          },
          onChangeEnd: (x) {
            drag = null;
            widget.onChanged(x.round());
          },
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ colour picker

/// Picks a colour: a square for shade, a strip for hue, or a typed code. [onTry] hears every
/// change, so the app can show it live. Null when it's canceled.
Future<Color?> pickColor(BuildContext context, String title, Color start, {ValueChanged<Color>? onTry}) => showFmDialog<Color>(context, width: 340, (_) => _Picker(title: title, start: start, onTry: onTry));

class _Picker extends StatefulWidget {
  final String title;
  final Color start;
  final ValueChanged<Color>? onTry;
  const _Picker({required this.title, required this.start, this.onTry});
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  late HSVColor hsv = HSVColor.fromColor(widget.start.withValues(alpha: 1));
  late double alpha = widget.start.a;
  late final code = TextEditingController(text: hexOf(widget.start.toARGB32()));

  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  Color get color => hsv.toColor().withValues(alpha: alpha);

  void _to(HSVColor v, {bool typed = false}) {
    setState(() => hsv = v);
    if (!typed) code.text = hexOf(color.toARGB32());
    widget.onTry?.call(color);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    Widget area(double h, void Function(double x, double y) f, Widget child, String label) => LayoutBuilder(
      builder: (context, box) {
        void at(Offset o) => f((o.dx / box.maxWidth).clamp(0, 1), (o.dy / h).clamp(0, 1));
        return Semantics(
          label: label,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (d) => at(d.localPosition),
            onPanUpdate: (d) => at(d.localPosition),
            child: SizedBox(height: h, width: box.maxWidth, child: child),
          ),
        );
      },
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle(widget.title),
        area(context.fit.short ? 90 : 150, (x, y) => _to(HSVColor.fromAHSV(1, hsv.hue, x, 1 - y)), CustomPaint(painter: _Shade(hsv)), 'Shade'),
        const SizedBox(height: 12),
        area(22, (x, _) => _to(HSVColor.fromAHSV(1, x * 359.9, hsv.saturation == 0 ? 1 : hsv.saturation, hsv.value == 0 ? 1 : hsv.value)), CustomPaint(painter: _Hue(hsv.hue)), 'Hue'),
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 40,
              height: 34,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(7), border: Border.all(color: c.line)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FmField(
                code,
                label: 'Colour code',
                hint: '#0a84ff',
                onChanged: (v) {
                  final n = parseHex(v);
                  if (n == null) return;
                  alpha = Color(n).a;
                  _to(HSVColor.fromColor(Color(n).withValues(alpha: 1)), typed: true);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final x in const [0xFF0A84FF, 0xFF5E5CE6, 0xFFBF5AF2, 0xFFFF375F, 0xFFFF453A, 0xFFFF9F0A, 0xFFFFD60A, 0xFF30D158, 0xFF64D2FF, 0xFFAC8E68, 0xFF8E8E93, 0xFFFFFFFF, 0xFF000000])
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => _to(HSVColor.fromColor(Color(x))),
                child: Container(
                  width: context.fit.compact ? 34 : 24,
                  height: context.fit.compact ? 34 : 24,
                  decoration: BoxDecoration(color: Color(x), shape: BoxShape.circle, border: Border.all(color: c.line)),
                ),
              ),
          ],
        ),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Use it', primary: true, onTap: () => Navigator.of(context).pop(color))]),
      ],
    );
  }
}

class _Shade extends CustomPainter {
  final HSVColor v;
  _Shade(this.v);
  @override
  void paint(Canvas canvas, Size s) {
    final r = Offset.zero & s, rr = RRect.fromRectAndRadius(r, const Radius.circular(8));
    canvas.drawRRect(rr, Paint()..shader = LinearGradient(colors: [Colors.white, HSVColor.fromAHSV(1, v.hue, 1, 1).toColor()]).createShader(r));
    canvas.drawRRect(rr, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Color(0xFF000000)]).createShader(r));
    _knob(canvas, Offset(v.saturation * s.width, (1 - v.value) * s.height), v.toColor());
  }

  @override
  bool shouldRepaint(_Shade o) => o.v != v;
}

class _Hue extends CustomPainter {
  final double hue;
  _Hue(this.hue);
  @override
  void paint(Canvas canvas, Size s) {
    final r = Rect.fromLTWH(0, 4, s.width, s.height - 8);
    canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(7)), Paint()..shader = LinearGradient(colors: [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h % 360, 1, 1).toColor()]).createShader(r));
    _knob(canvas, Offset(hue / 360 * s.width, s.height / 2), HSVColor.fromAHSV(1, hue, 1, 1).toColor());
  }

  @override
  bool shouldRepaint(_Hue o) => o.hue != hue;
}

void _knob(Canvas canvas, Offset at, Color c) {
  canvas.drawCircle(at, 9, Paint()..color = const Color(0x66000000));
  canvas.drawCircle(at, 8, Paint()..color = Colors.white);
  canvas.drawCircle(at, 5.5, Paint()..color = c);
}

// ------------------------------------------------------------------ file icons

/// Settings › File icons: the icon set, and an icon and colour for any file type.
class FileIconsScreen extends StatefulWidget {
  const FileIconsScreen({super.key});
  @override
  State<FileIconsScreen> createState() => _FileIconsScreenState();
}

class _FileIconsScreenState extends State<FileIconsScreen> {
  static const _exts = ['pdf', 'docx', 'xlsx', 'pptx', 'txt', 'md', 'zip', '7z', 'rar', 'jpg', 'mp4', 'mp3', 'flac', 'json', 'html', 'js', 'exe', 'apk', 'epub'];
  final _more = <String>[];

  @override
  Widget build(BuildContext context) => SetPage('File icons', (context, s) {
    final pal = context.pal, t = s.theme, c = FmColors.of(t, MediaQuery.platformBrightnessOf(context));
    ExtIcon now(String e) => t.ext[e] ?? ExtIcon(glyphOf(kindOfName('x.$e')), c.kind(kindOfName('x.$e')).toARGB32());
    return [
      Group(
        children: [
          SettingRow(
            title: 'Icon set',
            control: SelectBtn<String>(
              value: t.icons == 'system' && !Platform.isLinux ? 'app' : t.icons,
              options: [('app', 'FluidFiles colours'), if (Platform.isLinux) ('system', 'System icons'), ('mono', 'One colour')],
              onChanged: (v) => _set(() => t.icons = v),
            ),
          ),
          SettingRow(
            title: 'Folder colour',
            wide: false,
            control: InkWell(
              onTap: () async {
                final r = await pickColor(context, 'Folder colour', c.folder);
                if (r != null) _set(() => t.colors['fold'] = r.toARGB32());
              },
              child: Padding(padding: const EdgeInsets.all(6), child: ColorDot(c.folder)),
            ),
          ),
        ],
      ),
      const H3('By file type'),
      const Sub('Pick any icon and colour. Pictures and videos show what’s in them unless you set an icon here.'),
      Group(
        children: [
          for (final e in {..._exts, ...t.ext.keys, ..._more})
            Builder(
              builder: (context) {
                final n = now(e), mine = t.ext.containsKey(e), g = fileGlyphs[n.glyph] ?? fileGlyphs['file']!;
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  child: Row(
                    children: [
                      Icon(t.filled ? g.$1 : g.$2, size: 24, color: Color(n.color)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('.$e', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: pal.ink)),
                            Text('${kindText('x.$e')}${mine ? ' · yours' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: pal.mut)),
                          ],
                        ),
                      ),
                      if (mine) IconBtn(icon: Icons.restart_alt_rounded, label: 'Reset .$e', onTap: () => _set(() => t.ext = {...t.ext}..remove(e))),
                      IconBtn(
                        icon: Icons.interests_outlined,
                        label: 'Icon for .$e',
                        onTap: () async {
                          final x = await _pickGlyph(context, '.$e', n);
                          if (x != null) _set(() => t.ext = {...t.ext, e: ExtIcon(x, n.color)});
                        },
                      ),
                      Tooltip(
                        message: 'Colour for .$e',
                        child: InkWell(
                          onTap: () async {
                            final x = await pickColor(context, '.$e', Color(n.color));
                            if (x != null) _set(() => t.ext = {...t.ext, e: ExtIcon(n.glyph, x.toARGB32())});
                          },
                          child: Padding(padding: const EdgeInsets.all(8), child: ColorDot(Color(n.color))),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          Row1(
            icon: Icons.add_rounded,
            title: 'Another file type…',
            onTap: () async {
              final v = await _ask(context, 'Another file type', 'Its ending, like “psd”', '');
              final e = v?.toLowerCase().replaceFirst(RegExp(r'^\.+'), '');
              if (e != null && RegExp(r'^[a-z0-9_+-]{1,16}$').hasMatch(e)) setState(() => _more.add(e));
            },
          ),
        ],
      ),
    ];
  });
}

Future<String?> _pickGlyph(BuildContext context, String title, ExtIcon now) => showFmDialog<String>(
  context,
  width: 340,
  (c) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      FmTitle('Icon for $title'),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final g in fileGlyphs.entries)
            Tooltip(
              message: g.key,
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => Navigator.of(c).pop(g.key),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: c.fm.s1,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: g.key == now.glyph ? c.fm.acc : c.fm.line, width: g.key == now.glyph ? 2 : 1),
                  ),
                  child: Icon(engine.settings.theme.filled ? g.value.$1 : g.value.$2, size: 24, color: Color(now.color), semanticLabel: g.key),
                ),
              ),
            ),
        ],
      ),
      FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(c).pop())]),
    ],
  ),
);

// ------------------------------------------------------------------ toolbar and sidebar

/// Settings › Toolbar and sidebar: which buttons, sections and columns show, and shortcuts.
class BarsScreen extends StatelessWidget {
  const BarsScreen({super.key});

  @override
  Widget build(BuildContext context) => SetPage('Toolbar and sidebar', (context, s) {
    final t = s.theme;
    Set<String> flip(Set<String> from, String id) => from.contains(id) ? ({...from}..remove(id)) : {...from, id};
    return [
      // macOS always has its own buttons, and a phone has none.
      if (Platform.isLinux || Platform.isWindows) ...[
        const H3('Window'),
        Group(
          children: [
            SettingRow(
              title: 'Window buttons',
              sub: 'Your desktop can also draw its own title bar',
              control: SelectBtn(
                value: t.winButtons,
                options: [for (final b in windowButtons.entries) (b.key, b.value)],
                onChanged: (v) async {
                  _set(() => t.winButtons = v);
                  if (await AppWindow.instance.setFrame(v == 'system') && context.mounted) snack(context, 'The title bar changes when FluidFiles starts again');
                },
              ),
            ),
          ],
        ),
      ],
      const H3('Toolbar buttons'),
      Group(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: _Grid(min: 140, gap: 6, children: [for (final b in toolbarButtons.entries) FmCheck(b.value, t.toolbar.contains(b.key), (_) => _set(() => t.toolbar = flip(t.toolbar, b.key)))]),
          ),
        ],
      ),
      const Sub('Everything is always in the More menu too.'),
      const H3('Sidebar sections'),
      Group(children: [for (final b in sidebarSections.entries) SettingRow.toggle(title: b.value, value: !t.hidden.contains(b.key), onChanged: (_) => _set(() => t.hidden = flip(t.hidden, b.key)))]),
      const H3('Columns in the Details view'),
      Group(
        children: [
          Padding(
            padding: const EdgeInsets.all(10),
            child: _Grid(min: 140, gap: 6, children: [for (final b in detailColumns.entries) FmCheck(b.value, !t.columnsOff.contains(b.key), (_) => _set(() => t.columnsOff = flip(t.columnsOff, b.key)))]),
          ),
        ],
      ),
      const Sub('Narrow windows show fewer. Status also has to be on in the View menu, except on very wide windows.'),
      const H3('Keyboard shortcuts'),
      Group(children: [for (final c in fmCommands) _KeyRow(c)]),
      if (t.keys.isNotEmpty) Align(alignment: Alignment.centerLeft, child: Btn('Reset all shortcuts', kind: BtnKind.text, onTap: () => _set(() => t.keys = {}))),
    ];
  });
}

class _KeyRow extends StatelessWidget {
  final FmCommand c;
  const _KeyRow(this.c);

  Future<void> _change(BuildContext context) async {
    final t = engine.settings.theme;
    final combo = await showFmDialog<String>(context, width: 380, (_) => _PressKeys(c));
    if (combo == null) return;
    _set(() {
      final next = {...t.keys};
      // A combination does one thing: whatever had it before loses it.
      final had = combo.isEmpty ? null : commandFor(combo, t.keys);
      if (had != null && had.id != c.id) next[had.id] = '';
      combo == keysFor(c.id, const {}) ? next.remove(c.id) : next[c.id] = combo;
      t.keys = next;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pal = context.pal;
    final keys = keysFor(c.id, engine.settings.theme.keys);
    return InkWell(
      onTap: () => _change(context),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(c.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: pal.ink)),
            ),
            const SizedBox(width: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: pal.s2, borderRadius: BorderRadius.circular(6)),
              child: Text(keys.isEmpty ? 'None' : shownKeys(keys), style: TextStyle(fontSize: 13, color: keys.isEmpty ? pal.mut : pal.ink)),
            ),
          ],
        ),
      ),
    );
  }
}

class _PressKeys extends StatefulWidget {
  final FmCommand c;
  const _PressKeys(this.c);
  @override
  State<_PressKeys> createState() => _PressKeysState();
}

class _PressKeysState extends State<_PressKeys> {
  String? combo;

  /// Keys the list itself needs.
  static const _taken = {'Up', 'Down', 'Left', 'Right', 'Enter', 'Home', 'End', 'Tab', 'Shift+Up', 'Shift+Down', 'Shift+Left', 'Shift+Right', 'Shift+Home', 'Shift+End'};

  @override
  Widget build(BuildContext context) {
    final fm = context.fm;
    final x = combo;
    // Plain letters jump to a file by its name.
    final typed = x != null && RegExp(r'^(Shift\+)?.$').hasMatch(x);
    final bad = x != null && (_taken.contains(x) || typed);
    final had = x == null || bad ? null : commandFor(x, engine.settings.theme.keys);
    return Focus(
      autofocus: true,
      onKeyEvent: (_, e) {
        if (e is! KeyDownEvent) return KeyEventResult.handled;
        if (e.logicalKey == LogicalKeyboardKey.escape) return KeyEventResult.ignored;
        final c = comboOf(e.logicalKey);
        if (c != null) setState(() => combo = c);
        return KeyEventResult.handled;
      },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FmTitle('Shortcut for “${widget.c.label}”'),
          Container(
            padding: const EdgeInsets.all(16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: fm.s1, borderRadius: BorderRadius.circular(8)),
            child: Text(x == null ? 'Press the keys' : shownKeys(x), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: x == null ? fm.mut : fm.ink)),
          ),
          const SizedBox(height: 8),
          Text(
            bad
                ? 'The file list needs that one. Try it with ${Platform.isMacOS ? '⌘ or ⌥' : 'Ctrl or Alt'}.'
                : had != null && had.id != widget.c.id
                ? '“${had.label}” uses it now and will lose it.'
                : 'Its usual shortcut is ${shownKeys(keysFor(widget.c.id, const {}))}.',
            style: TextStyle(fontSize: 14, color: bad ? fm.err : fm.mut),
          ),
          FmButtons(
            lead: Wrap(spacing: 8, runSpacing: 8, children: [FmBtn('None', onTap: () => Navigator.of(context).pop('')), FmBtn('Reset', onTap: () => Navigator.of(context).pop(keysFor(widget.c.id, const {})))]),
            [FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Use it', primary: true, onTap: x == null || bad ? null : () => Navigator.of(context).pop(x))],
          ),
        ],
      ),
    );
  }
}

/// Draws the whole app bigger or smaller. The layout sees the size it really has room for,
/// so a larger interface switches to narrower shapes sooner.
class UiScale extends StatelessWidget {
  final double scale;
  final Widget child;
  const UiScale({super.key, required this.scale, required this.child});
  @override
  Widget build(BuildContext context) {
    // The same widgets at every scale, so changing it keeps everything open.
    final mq = MediaQuery.of(context);
    final size = mq.size / scale;
    return FittedBox(
      fit: BoxFit.fill,
      child: SizedBox(
        width: math.max(1, size.width),
        height: math.max(1, size.height),
        child: MediaQuery(
          data: mq.copyWith(size: size, devicePixelRatio: mq.devicePixelRatio * scale, padding: mq.padding / scale, viewPadding: mq.viewPadding / scale, viewInsets: mq.viewInsets / scale, systemGestureInsets: mq.systemGestureInsets / scale),
          child: child,
        ),
      ),
    );
  }
}
