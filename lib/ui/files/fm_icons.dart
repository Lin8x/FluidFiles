import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../core/look.dart';
import '../../files/icon_theme.dart';
import '../../files/item.dart';
import '../../files/kinds.dart';
import '../../files/thumbs.dart';
import 'fm_theme.dart';

/// Icons to pick from for a file type: filled and outlined.
const fileGlyphs = <String, (IconData, IconData)>{
  'document': (Icons.description_rounded, Icons.description_outlined),
  'article': (Icons.article_rounded, Icons.article_outlined),
  'pdf': (Icons.picture_as_pdf_rounded, Icons.picture_as_pdf_outlined),
  'table': (Icons.table_chart_rounded, Icons.table_chart_outlined),
  'slides': (Icons.slideshow_rounded, Icons.slideshow_outlined),
  'image': (Icons.image_rounded, Icons.image_outlined),
  'movie': (Icons.movie_rounded, Icons.movie_outlined),
  'music': (Icons.music_note_rounded, Icons.music_note_outlined),
  'archive': (Icons.folder_zip_rounded, Icons.folder_zip_outlined),
  'code': (Icons.code_rounded, Icons.code_outlined),
  'data': (Icons.data_object_rounded, Icons.data_object_outlined),
  'book': (Icons.menu_book_rounded, Icons.menu_book_outlined),
  'app': (Icons.apps_rounded, Icons.apps_outlined),
  'terminal': (Icons.terminal_rounded, Icons.terminal_outlined),
  'file': (Icons.insert_drive_file_rounded, Icons.insert_drive_file_outlined),
  'star': (Icons.star_rounded, Icons.star_outline_rounded),
  'heart': (Icons.favorite_rounded, Icons.favorite_outline_rounded),
  'bolt': (Icons.bolt_rounded, Icons.bolt_outlined),
  'lock': (Icons.lock_rounded, Icons.lock_outline_rounded),
  'receipt': (Icons.receipt_long_rounded, Icons.receipt_long_outlined),
};

/// The glyph a kind of file has unless another was picked.
String glyphOf(Kind k) => switch (k) {
  Kind.image => 'image',
  Kind.video => 'movie',
  Kind.audio => 'music',
  Kind.pdf => 'pdf',
  Kind.doc => 'document',
  Kind.sheet => 'table',
  Kind.slides => 'slides',
  Kind.data => 'data',
  Kind.ebook => 'book',
  Kind.archive => 'archive',
  Kind.app => 'app',
  Kind.code => 'code',
  Kind.text => 'article',
  _ => 'file',
};

/// Whether to use the system's icons and real thumbnails (off in screen tests, so they look
/// the same on every machine).
abstract final class FmLook {
  static bool system = true;
}

/// A file's icon: a real thumbnail for pictures (and for anything the system already made a
/// thumbnail of), the system icon theme's icon on Linux, or the app's own coloured icons.
class FileIcon extends StatelessWidget {
  final FsItem item;
  final double size;
  final bool onSelection; // drawn on a blue selected row
  const FileIcon(this.item, {super.key, this.size = 18, this.onSelection = false});

  @override
  Widget build(BuildContext context) {
    final look = engine.settings.theme;
    final fallback = _AppIcon(item: item, size: size, onSelection: onSelection, look: look);
    // An icon picked for this file type wins over everything, thumbnails too.
    if (!FmLook.system || !item.isDir && look.ext.containsKey(item.ext)) return fallback;
    final Widget sys = look.icons != 'system' ? fallback : _SystemIcon(item: item, size: size, fallback: fallback);
    if (item.isDir || item.online || item.archive != null || !look.thumbs) return sys;
    final k = item.kind;
    if (k == Kind.image && drawable.contains(item.ext) && item.size > 0 && item.size < maxThumbSource) {
      return _fileImage(item.path, size, sys, video: false);
    }
    if (k == Kind.image && item.ext == 'svg' && item.size < 4 << 20) {
      return SizedBox(
        width: size,
        height: size,
        child: SvgPicture.file(File(item.path), width: size, height: size, placeholderBuilder: (_) => sys),
      );
    }
    return _CachedThumb(item: item, size: size, fallback: sys);
  }
}

/// A photo or video that fills whatever room it gets: the picture itself, a thumbnail the system
/// already made, or else a soft tile.
class PhotoFill extends StatefulWidget {
  final FsItem item;
  const PhotoFill(this.item, {super.key});
  @override
  State<PhotoFill> createState() => _PhotoFillState();
}

class _PhotoFillState extends State<PhotoFill> {
  String? _path;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(PhotoFill old) {
    super.didUpdateWidget(old);
    if (old.item.path != widget.item.path || old.item.modified != widget.item.modified) {
      _path = null;
      _look();
    }
  }

  Future<void> _look() async {
    final it = widget.item;
    if (!FmLook.system || it.online || it.archive != null) return;
    if (it.kind == Kind.image && drawable.contains(it.ext) && it.size > 0 && it.size < maxThumbSource) {
      _path = it.path;
      return;
    }
    final t = await ThumbCache.find(it.path, it.modified);
    if (mounted && t != null && it.path == widget.item.path) setState(() => _path = t);
  }

  @override
  Widget build(BuildContext context) {
    final it = widget.item, soft = DecoratedBox(decoration: BoxDecoration(gradient: _tint(it.name)));
    if (_path case final path?) {
      final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
      return Image.file(
        File(path),
        fit: BoxFit.cover,
        cacheWidth: (260 * dpr).round().clamp(64, 1024),
        filterQuality: FilterQuality.medium,
        gaplessPlayback: true,
        frameBuilder: (_, child, frame, sync) => frame == null && !sync ? soft : child,
        errorBuilder: (_, _, _) => soft,
      );
    }
    return soft;
  }
}

/// A picture drawn as its own thumbnail; [fallback] until it's decoded, or if it can't be.
Widget _fileImage(String path, double size, Widget fallback, {required bool video}) => Builder(
  builder: (context) {
    final dpr = MediaQuery.maybeDevicePixelRatioOf(context) ?? 1;
    return Image.file(
      File(path),
      fit: BoxFit.cover,
      cacheWidth: (size * dpr * 1.2).round().clamp(16, 1024),
      filterQuality: FilterQuality.medium,
      gaplessPlayback: true,
      frameBuilder: (context, child, frame, sync) => frame == null && !sync ? fallback : _Thumb(size: size, video: video, child: child),
      errorBuilder: (_, _, _) => fallback,
    );
  },
);

/// Thumbnails sit in a rounded tile, a little shorter than wide like a photo.
class _Thumb extends StatelessWidget {
  final double size;
  final bool video;
  final Widget child;
  const _Thumb({required this.size, required this.video, required this.child});
  @override
  Widget build(BuildContext context) {
    final big = size > 40;
    final frame = Container(
      width: size,
      height: size * (big ? .84 : .8),
      padding: EdgeInsets.all(big ? math.min(4, size * .04) : 1),
      decoration: BoxDecoration(
        color: _paper,
        borderRadius: BorderRadius.circular(big ? 6 : 4),
        boxShadow: [BoxShadow(color: const Color(0x52000000), blurRadius: big ? 6 : 2, offset: Offset(0, big ? 2 : 1))],
      ),
      child: ClipRRect(borderRadius: BorderRadius.circular(3), child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (video)
            Center(
              child: Icon(Icons.play_circle_fill_rounded, size: size * (big ? .3 : .6), color: Colors.white.withValues(alpha: .9)),
            ),
        ],
      )),
    );
    return big ? frame : SizedBox(width: size, height: size, child: Center(child: frame));
  }
}

/// A thumbnail another app already made (videos, PDFs...), else the icon.
class _CachedThumb extends StatefulWidget {
  final FsItem item;
  final double size;
  final Widget fallback;
  const _CachedThumb({required this.item, required this.size, required this.fallback});
  @override
  State<_CachedThumb> createState() => _CachedThumbState();
}

class _CachedThumbState extends State<_CachedThumb> {
  String? _thumb;

  @override
  void initState() {
    super.initState();
    _look();
  }

  @override
  void didUpdateWidget(_CachedThumb old) {
    super.didUpdateWidget(old);
    if (old.item.path != widget.item.path || old.item.modified != widget.item.modified) {
      _thumb = null;
      _look();
    }
  }

  Future<void> _look() async {
    final want = widget.item.kind == Kind.video || widget.item.kind == Kind.image || widget.item.kind == Kind.pdf || widget.size > 40;
    if (!want) return;
    final t = await ThumbCache.find(widget.item.path, widget.item.modified);
    if (mounted && t != null) setState(() => _thumb = t);
  }

  @override
  Widget build(BuildContext context) {
    final t = _thumb;
    if (t == null) return widget.fallback;
    return _fileImage(t, widget.size, widget.fallback, video: widget.item.kind == Kind.video);
  }
}

/// The icon theme's icon for this file (Linux), else [fallback].
class _SystemIcon extends StatelessWidget {
  final FsItem item;
  final double size;
  final Widget fallback;
  const _SystemIcon({required this.item, required this.size, required this.fallback});
  @override
  Widget build(BuildContext context) {
    final sys = SystemIcons.instance;
    if (sys == null) return fallback;
    final f = sys.lookup(sys.namesFor(item.name, dir: item.isDir, special: SystemIcons.special[item.path]), size);
    if (f == null) return fallback;
    final file = File(f.path), room = size;
    final inner = room > 40 ? room * .8 : room;
    final Widget img = f.path.endsWith('.svg')
        ? SvgPicture.file(
            file,
            width: inner,
            height: inner,
            placeholderBuilder: (_) => SizedBox(width: inner, height: inner),
          )
        : Image.file(file, width: inner, height: inner, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => fallback);
    if (room == inner) return SizedBox(width: inner, height: inner, child: img);
    return SizedBox(width: room, height: room * .84, child: Center(child: img));
  }
}

/// The app's own icons: a folder, a coloured kind icon, or a soft tile for pictures and videos.
class _AppIcon extends StatelessWidget {
  final FsItem item;
  final double size;
  final bool onSelection;
  final ThemeSettings look;
  const _AppIcon({required this.item, required this.size, required this.onSelection, required this.look});

  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    final k = item.kind, mine = item.isDir ? null : look.ext[item.ext];
    if (mine == null && k.visual && look.icons != 'mono' && look.thumbs) return _Tile(name: item.name, size: size, video: k == Kind.video);
    final big = size > 40, h = big ? size * .84 : size;
    if (k == Kind.folder) {
      final mark = _marks[item.name];
      final w = math.min(size, h / 54 * 64);
      return SizedBox(
        width: size,
        height: h,
        child: Center(
          child: CustomPaint(
            size: Size(w, w * 54 / 64),
            painter: _FolderPainter(c.folder, big),
            child: !big || mark == null
                ? null
                : SizedBox(
                    width: w,
                    height: w * 54 / 64,
                    child: Padding(
                      padding: EdgeInsets.only(top: h * .13),
                      child: Icon(mark, size: h * .34, color: Color.lerp(c.folder, const Color(0xFF0B2C4A), .38)!.withValues(alpha: .8)),
                    ),
                  ),
          ),
        ),
      );
    }
    final glyph = fileGlyphs[mine?.glyph] ?? fileGlyphs[glyphOf(k)]!;
    final color = mine != null
        ? Color(mine.color)
        : look.icons == 'mono'
        ? const Color(0xFF7C8088)
        : c.kind(k);
    final ph = big ? h : size, pw = ph * 46 / 58, ext = item.ext.toUpperCase();
    return SizedBox(
      width: size,
      height: h,
      child: Center(
        child: CustomPaint(
          size: Size(pw, ph),
          painter: _PagePainter(big),
          child: SizedBox(
            width: pw,
            height: ph,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: EdgeInsets.only(bottom: big ? ph * .06 : 0, top: big ? 0 : ph * .08),
                  child: Icon(look.filled ? glyph.$1 : glyph.$2, size: ph * (big ? .42 : .52), color: color),
                ),
                if (ph > 54 && ext.isNotEmpty && ext.length < 6)
                  Positioned(
                    bottom: ph * .08,
                    child: ExcludeSemantics(
                      child: Text(ext, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: ph * .1, height: 1, fontWeight: FontWeight.w700, color: const Color(0xFF8A8D95))),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _paper = Color(0xFFFBFBFD);

/// What's drawn on the folders every system has.
const _marks = <String, IconData>{
  'Documents': Icons.description_rounded,
  'Downloads': Icons.download_rounded,
  'Download': Icons.download_rounded,
  'Pictures': Icons.image_rounded,
  'DCIM': Icons.photo_camera_rounded,
  'Music': Icons.music_note_rounded,
  'Videos': Icons.movie_rounded,
  'Movies': Icons.movie_rounded,
  'Desktop': Icons.desktop_windows_rounded,
  'Applications': Icons.apps_rounded,
  'FluidFiles': Icons.cell_tower_rounded,
};

class _FolderPainter extends CustomPainter {
  final Color color;
  final bool shadow;
  const _FolderPainter(this.color, this.shadow);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    const r = Radius.circular(6), r5 = Radius.circular(5);
    final back = Path()
      ..moveTo(3, 10)
      ..arcToPoint(const Offset(9, 4), radius: r)
      ..lineTo(22.5, 4)
      ..arcToPoint(const Offset(26.8, 5.8), radius: r)
      ..lineTo(30, 9)
      ..lineTo(55, 9)
      ..arcToPoint(const Offset(61, 15), radius: r)
      ..lineTo(61, 25)
      ..lineTo(3, 25)
      ..close();
    final front = RRect.fromLTRBAndCorners(3, 15, 61, 51, topLeft: r5, topRight: r5, bottomLeft: r, bottomRight: r);
    if (shadow) canvas.drawShadow(Path()..addRRect(front), const Color(0x99000000), 2.5, false);
    canvas.drawPath(back, Paint()..color = Color.lerp(color, const Color(0xFF0A3050), .24)!);
    canvas.drawRRect(front, Paint()..color = color);
    canvas.save();
    canvas.clipRRect(front);
    // Light along the top edge, a little shade at the bottom.
    canvas.drawDRRect(front, front.shift(const Offset(0, 1.6)), Paint()..color = const Color(0x73FFFFFF));
    canvas.drawRect(const Rect.fromLTRB(3, 38, 61, 51), Paint()..color = const Color(0x1704233D));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FolderPainter old) => old.color != color || old.shadow != shadow;
}

class _PagePainter extends CustomPainter {
  final bool shadow;
  const _PagePainter(this.shadow);
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 46, size.height / 58);
    const r = Radius.circular(4);
    final page = Path()
      ..moveTo(5, 1)
      ..lineTo(29, 1)
      ..lineTo(41, 13)
      ..lineTo(41, 53)
      ..arcToPoint(const Offset(37, 57), radius: r)
      ..lineTo(5, 57)
      ..arcToPoint(const Offset(1, 53), radius: r)
      ..lineTo(1, 5)
      ..arcToPoint(const Offset(5, 1), radius: r)
      ..close();
    canvas.translate(2, 0);
    if (shadow) canvas.drawShadow(page, const Color(0x99000000), 2.5, false);
    canvas.drawPath(page, Paint()..color = _paper);
    canvas.drawPath(
      page,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = const Color(0x29000000),
    );
    canvas.drawPath(
      Path()
        ..moveTo(29, 1)
        ..lineTo(41, 13)
        ..lineTo(32, 13)
        ..arcToPoint(const Offset(29, 10), radius: const Radius.circular(3))
        ..close(),
      Paint()..color = const Color(0xFFD5D8DE),
    );
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.shadow != shadow;
}

/// The mockup's photo-like tile: a soft gradient picked from the name.
class _Tile extends StatelessWidget {
  final String name;
  final double size;
  final bool video;
  const _Tile({required this.name, required this.size, required this.video});

  @override
  Widget build(BuildContext context) {
    return _Thumb(
      size: size,
      video: video,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: _tint(name),
        ),
      ),
    );
  }
}

/// A soft colour of its own for each picture that can't be shown.
LinearGradient _tint(String name) {
  const hues = [205.0, 28, 150, 195, 15, 222, 165, 38];
  final h = hues[name.codeUnits.fold<int>(0, (a, ch) => a + ch) % hues.length].toDouble();
  Color hsl(double hue, double s, double l) => HSLColor.fromAHSL(1, hue % 360, s, l).toColor();
  return LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hsl(h, .34, .64), hsl(h + 22, .28, .44), hsl(h + 38, .24, .28)], stops: const [0, .55, 1]);
}
