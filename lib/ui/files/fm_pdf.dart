
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../files/pdf.dart';
import '../layout.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// A PDF in Quick Look: one page at a time, to go through and to zoom into. Shows [plain]
/// where the system can't draw it.
class PdfLook extends StatefulWidget {
  final String path;
  final Widget plain;
  const PdfLook(this.path, {super.key, required this.plain});
  @override
  State<PdfLook> createState() => _PdfLookState();
}

class _PdfLookState extends State<PdfLook> {
  PdfPages? _pdf;
  bool _failed = false;
  int _at = 0;
  final _drawn = <int, Uint8List>{};
  final _zoom = TransformationController();

  @override
  void initState() {
    super.initState();
    PdfPages.open(widget.path).then((x) {
      if (!mounted) return;
      setState(() {
        _pdf = x;
        _failed = x == null;
      });
      if (x != null) _draw(0);
    });
  }

  @override
  void dispose() {
    _zoom.dispose();
    super.dispose();
  }

  Future<void> _draw(int i) async {
    final d = _pdf!;
    if (i < 0 || i >= d.count || _drawn.containsKey(i)) return;
    final b = await d.page(i, 1600);
    if (!mounted) return;
    setState(() {
      if (b == null) {
        _failed = _drawn.isEmpty;
        return;
      }
      _drawn[i] = b;
      // The pages nearby are enough to keep.
      _drawn.removeWhere((k, _) => (k - _at).abs() > 4);
    });
  }

  Future<void> _go(int i) async {
    if (i < 0 || i >= _pdf!.count) return;
    setState(() => _at = i);
    _zoom.value = Matrix4.identity();
    await _draw(i);
    if (mounted && _at == i) await _draw(i + 1);
  }

  void _bigger(double by) {
    final now = _zoom.value.getMaxScaleOnAxis(), to = (now * by).clamp(1.0, 8.0);
    final box = context.size ?? Size.zero, mid = Offset(box.width / 2, box.height / 2);
    final at = _zoom.toScene(mid);
    _zoom.value = to == 1
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(mid.dx - at.dx * to, mid.dy - at.dy * to, 0, 1)
            ..scaleByDouble(to, to, 1, 1));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, d = _pdf;
    if (_failed) return widget.plain;
    if (d == null) return const Center(child: SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3)));
    final b = _drawn[_at];
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.pageDown): () => _go(_at + 1),
        const SingleActivator(LogicalKeyboardKey.pageUp): () => _go(_at - 1),
        const SingleActivator(LogicalKeyboardKey.home): () => _go(0),
        const SingleActivator(LogicalKeyboardKey.end): () => _go(d.count - 1),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            Expanded(
              child: Container(
                color: c.bg,
                width: double.infinity,
                child: InteractiveViewer(
                  transformationController: _zoom,
                  maxScale: 8,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Center(
                      child: b == null
                          ? const SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3))
                          : ColoredBox(
                              color: Colors.white,
                              child: Image.memory(b, key: ValueKey('pdf-page-$_at'), fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true, semanticLabel: 'Page ${_at + 1}'),
                            ),
                    ),
                  ),
                ),
              ),
            ),
            if (!context.fit.tiny)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TbButton(icon: Icons.keyboard_arrow_up_rounded, tooltip: 'Page before (Page Up)', onTap: _at > 0 ? () => _go(_at - 1) : null),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text('Page ${_at + 1} of ${d.count}', style: TextStyle(fontSize: 14, color: c.ink)),
                    ),
                    TbButton(icon: Icons.keyboard_arrow_down_rounded, tooltip: 'Next page (Page Down)', onTap: _at < d.count - 1 ? () => _go(_at + 1) : null),
                    const SizedBox(width: 12),
                    TbButton(icon: Icons.zoom_out_rounded, tooltip: 'Smaller', onTap: () => _bigger(1 / 1.5)),
                    TbButton(icon: Icons.zoom_in_rounded, tooltip: 'Bigger', onTap: () => _bigger(1.5)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
