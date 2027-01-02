import 'dart:io';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../files/ops.dart';
import '../../files/pdf.dart';
import 'controller.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// Turns pictures, PDFs, videos and sound into other kinds of files.
Future<void> showConvert(BuildContext context, FmController ctl, List<String> paths, String dir) async {
  final to = convertChoices(paths);
  if (to.isEmpty) return;
  await showFmDialog<void>(context, width: 460, (_) => _ConvertDialog(ctl: ctl, paths: paths, dir: dir, choices: to));
}

const _names = {'jpg': 'JPG', 'png': 'PNG', 'webp': 'WebP', 'pdf': 'PDF, one file', 'mp4': 'MP4', 'mp3': 'MP3', 'm4a': 'M4A', 'flac': 'FLAC', 'wav': 'WAV'};

class _ConvertDialog extends StatefulWidget {
  final FmController ctl;
  final List<String> paths, choices;
  final String dir;
  const _ConvertDialog({required this.ctl, required this.paths, required this.dir, required this.choices});
  @override
  State<_ConvertDialog> createState() => _ConvertDialogState();
}

class _ConvertDialogState extends State<_ConvertDialog> {
  late String to = widget.choices.first;
  int? side;
  int quality = 1;
  bool keep = true, noPlace = false;

  bool get _seen => !const {'mp3', 'm4a', 'flac', 'wav'}.contains(to);

  Future<void> _go() async {
    final ctl = widget.ctl, l = widget.paths;
    Navigator.of(context).pop();
    final r = await ctl.guard(
      () => ctl.ops.convert(
        l,
        widget.dir,
        ConvertPlan(to, side: _seen ? side : null, quality: quality, keep: keep, noPlace: noPlace),
        pages: (pdf, into) => drawPages(pdf, into, side ?? const [2400, 1600, 1000][quality]),
        picture: readBySystem,
      ),
    );
    if (r == null) return;
    final bad = r.failed.length, badText = bad == 1 ? '“${p.basename(r.failed.single)}” couldn’t be read' : '$bad files couldn’t be read';
    if (r.made.isEmpty) return ctl.say('$badText.', error: true);
    ctl.say('Made ${r.made.length == 1 ? '“${p.basename(r.made.single)}”' : '${r.made.length} files'}${bad == 0 ? '' : '. $badText'}', undo: true);
    if (ctl.here != null && p.equals(ctl.here!, widget.dir)) {
      await ctl.load(ctl.pane, keepSel: true);
      ctl.selectPaths(r.made);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, n = widget.paths.length;
    Widget label(String t) => Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Text(t, style: TextStyle(fontSize: 14, color: c.mut)),
    );
    Widget chips<T>(List<(T, String)> l, T on, void Function(T v) pick) => Wrap(spacing: 6, runSpacing: 6, children: [for (final (v, t) in l) FmChip(t, on: v == on, onTap: () => setState(() => pick(v)))]);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('Convert ${n == 1 ? '“${p.basename(widget.paths.single)}”' : '$n files'}', icon: Icons.sync_alt_rounded),
        label('To'),
        chips([for (final x in widget.choices) (x, to == 'mp4' || widget.choices.first != 'mp4' || x != 'mp3' ? _names[x]! : 'MP3, sound only')], to, (v) => to = v),
        if (_seen) ...[
          label('Size'),
          chips([(null, 'As it is'), (2048, 'Up to 2048 px'), (1080, 'Up to 1080 px')], side, (v) => side = v),
        ],
        if (!const {'png', 'flac', 'wav'}.contains(to)) ...[
          label('Quality'),
          chips([(0, 'Best'), (1, 'Good'), (2, 'Small files')], quality, (v) => quality = v),
        ],
        const SizedBox(height: 10),
        FmCheck('Keep the originals', keep, (v) => setState(() => keep = v)),
        if (_seen && to != 'pdf') FmCheck('Remove location', noPlace, (v) => setState(() => noPlace = v)),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Convert', primary: true, onTap: _go)]),
      ],
    );
  }
}

/// Draws every page of [pdf] as a picture in [into].
Future<List<String>> drawPages(String pdf, String into, int width) async {
  final d = await PdfPages.open(pdf);
  if (d == null) return const [];
  final out = <String>[];
  for (var i = 0; i < d.count; i++) {
    final b = await d.page(i, width);
    if (b == null) return const [];
    final f = File(p.join(into, '${'$i'.padLeft(5, '0')}.png'));
    await f.writeAsBytes(b);
    out.add(f.path);
  }
  return out;
}

/// Reads a picture with what the system or FFmpeg can, such as HEIC.
Future<String?> readBySystem(String path, String into) async {
  final out = File(p.join(into, 'picture.png'));
  try {
    final codec = await ui.instantiateImageCodecFromBuffer(await ui.ImmutableBuffer.fromFilePath(path));
    final im = (await codec.getNextFrame()).image;
    final b = await im.toByteData(format: ui.ImageByteFormat.png);
    im.dispose();
    codec.dispose();
    if (b != null) {
      await out.writeAsBytes(b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes));
      return out.path;
    }
  } catch (_) {
    // Not one the system knows.
  }
  if (Ffmpeg.path case final f?) {
    try {
      final r = await Process.run(f, ['-nostdin', '-y', '-v', 'error', '-i', path, '-frames:v', '1', out.path]);
      if (r.exitCode == 0 && await out.exists()) return out.path;
    } on ProcessException {
      return null;
    }
  }
  return null;
}
