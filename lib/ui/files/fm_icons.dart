import 'dart:io';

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
    final Widget sys = look.icons != 'auto' ? fallback : _SystemIcon(item: item, size: size, fallback: fallback);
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
    final big = size > 30;
    return Container(
      width: size,
      height: big ? size * .84 : size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(big ? 6 : 3),
        boxShadow: big ? const [BoxShadow(color: Color(0x4D000000), blurRadius: 3, offset: Offset(0, 1))] : null,
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (video)
            Center(
              child: Icon(Icons.play_circle_fill_rounded, size: size * (big ? .3 : .6), color: Colors.white.withValues(alpha: .9)),
            ),
        ],
      ),
    );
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
    final file = File(f.path);
    final Widget img = f.path.endsWith('.svg')
        ? SvgPicture.file(
            file,
            width: size,
            height: size,
            placeholderBuilder: (_) => SizedBox(width: size, height: size),
          )
        : Image.file(file, width: size, height: size, filterQuality: FilterQuality.medium, errorBuilder: (_, _, _) => fallback);
    return SizedBox(width: size, height: size, child: img);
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
    final glyph = k == Kind.folder ? (Icons.folder_rounded, Icons.folder_outlined) : fileGlyphs[mine?.glyph] ?? fileGlyphs[glyphOf(k)]!;
    final color = onSelection
        ? c.selInk(true)
        : mine != null
        ? Color(mine.color)
        : look.icons == 'mono' && k != Kind.folder
        ? c.mut
        : c.kind(k);
    return Icon(look.filled ? glyph.$1 : glyph.$2, size: size, color: color);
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
