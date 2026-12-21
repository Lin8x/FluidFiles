import 'package:material_ui/material_ui.dart';

import '../../files/item.dart';
import '../../files/kinds.dart';
import 'fm_theme.dart';

/// A file's icon: a folder, a coloured kind icon, or a soft tile for pictures and videos.
class FileIcon extends StatelessWidget {
  final FsItem item;
  final double size;
  final bool onSelection; // drawn on a blue selected row
  const FileIcon(this.item, {super.key, this.size = 18, this.onSelection = false});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final k = item.kind;
    if (k == Kind.folder) return Icon(Icons.folder_rounded, size: size, color: onSelection ? Colors.white : c.folder);
    if (k.visual) return _Tile(name: item.name, size: size, video: k == Kind.video);
    return Icon(k.icon, size: size, color: onSelection ? Colors.white : k.color);
  }
}

/// The mockup's photo-like tile: a soft gradient picked from the name.
class _Tile extends StatelessWidget {
  final String name;
  final double size;
  final bool video;
  const _Tile({required this.name, required this.size, required this.video});

  @override
  Widget build(BuildContext context) {
    const hues = [205.0, 28, 150, 195, 15, 222, 165, 38];
    final h = hues[name.codeUnits.fold<int>(0, (a, ch) => a + ch) % hues.length].toDouble();
    Color hsl(double hue, double s, double l) => HSLColor.fromAHSL(1, hue % 360, s, l).toColor();
    return Container(
      width: size,
      height: size * (size > 30 ? .84 : 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size > 30 ? 6 : 3),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hsl(h, .34, .64), hsl(h + 22, .28, .44), hsl(h + 38, .24, .28)], stops: const [0, .55, 1]),
      ),
      child: video ? Icon(Icons.play_arrow_rounded, size: size * .6, color: Colors.white) : null,
    );
  }
}
