part of 'ops.dart';

/// What files are turned into.
class ConvertPlan {
  /// jpg, png, webp or pdf; mp4, mp3, m4a, flac or wav.
  final String to;

  /// The longest side at most, in pixels. Null keeps the size.
  final int? side;

  /// 0 best, 1 good, 2 small files.
  final int quality;

  /// Otherwise the originals go to the Trash.
  final bool keep;
  final bool noPlace;
  const ConvertPlan(this.to, {this.side, this.quality = 1, this.keep = true, this.noPlace = false});
}

/// Pictures the app reads itself.
const _ownPictures = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'bmp', 'tif', 'tiff', 'ico'};

/// The system reads these on some devices, and newer versions of FFmpeg do.
const _otherPictures = {'heic', 'heif', 'avif'};

/// FFmpeg, which does video and sound. Null when it isn't on this device.
class Ffmpeg {
  static String? path;
  static Future<void>? _looked;
  static Future<void> find() => _looked ??= () async {
    if (Platform.isAndroid || Platform.isIOS) return;
    // Programs started from the Dock don't have Homebrew's in reach.
    for (final x in ['ffmpeg', if (Platform.isMacOS) ...['/opt/homebrew/bin/ffmpeg', '/usr/local/bin/ffmpeg']]) {
      try {
        if ((await Process.run(x, ['-version'], environment: cleanEnvironment(), includeParentEnvironment: false)).exitCode == 0) {
          path = x;
          return;
        }
      } on ProcessException {
        continue;
      }
    }
  }();
}

/// What [paths] can be turned into here. Empty when they have nothing in common.
List<String> convertChoices(List<String> paths) {
  if (paths.isEmpty) return const [];
  final ext = {for (final x in paths) p.extension(x).replaceFirst('.', '').toLowerCase()};
  final others = Ffmpeg.path != null || Platform.isMacOS || Platform.isAndroid;
  if (ext.every((e) => _ownPictures.contains(e) || others && _otherPictures.contains(e))) return const ['jpg', 'png', 'webp', 'pdf'];
  if (ext.length == 1 && ext.single == 'pdf') return const ['jpg', 'png', 'webp'];
  if (Ffmpeg.path == null) return const [];
  final kinds = {for (final x in paths) kindOfName(p.basename(x))};
  if (kinds.length != 1) return const [];
  return switch (kinds.single) {
    Kind.video => const ['mp4', 'mp3'],
    Kind.audio => const ['mp3', 'm4a', 'flac', 'wav'],
    _ => const [],
  };
}

typedef Converted = ({List<String> made, List<String> failed});

extension ConvertOps on FileOps {
  /// Turns [paths] into other files in [destDir], with one Undo. Null when it was canceled.
  ///
  /// [pages] draws the pages of a PDF, and [picture] reads a picture the app can't read itself;
  /// both as PNG files in the folder they're given.
  Future<Converted?> convert(
    List<String> paths,
    String destDir,
    ConvertPlan plan, {
    required Future<List<String>> Function(String pdf, String into) pages,
    required Future<String?> Function(String path, String into) picture,
  }) async {
    final stage = await _stage(destDir), failed = <String>{};
    try {
      final box = await Directory(p.join(stage.path, 'in')).create(), out = await Directory(p.join(stage.path, 'out')).create();
      final media = !const {'jpg', 'png', 'webp', 'pdf'}.contains(plan.to);
      final work = <(String from, String file, String name)>[];
      for (final (i, x) in paths.indexed) {
        final ext = p.extension(x).toLowerCase(), name = p.basenameWithoutExtension(x), at = await HiddenFolders.readable(x);
        if (media || _ownPictures.contains(ext.replaceFirst('.', ''))) {
          work.add((x, at, name));
          continue;
        }
        final own = await Directory(p.join(box.path, '$i')).create();
        if (ext == '.pdf') {
          final l = await pages(at, own.path);
          if (l.isEmpty) failed.add(x);
          for (final (n, f) in l.indexed) {
            work.add((x, f, l.length == 1 ? name : '$name ${'${n + 1}'.padLeft('${l.length}'.length, '0')}'));
          }
        } else {
          final f = await picture(at, own.path);
          f == null ? failed.add(x) : work.add((x, f, name));
        }
      }
      if (work.isEmpty) return (made: const <String>[], failed: failed.toList());
      final title = 'Converting ${paths.length == 1 ? '“${p.basename(paths.single)}”' : '${paths.length} files'}';
      final (bytes, _) = await sizeMany([for (final w in work) w.$2]);
      final one = plan.to == 'pdf' ? (paths.length == 1 ? work.first.$3 : p.basename(p.dirname(paths.first))) : null;
      if (!await _job(title, bytes, _convertMain, (work, out.path, plan.to, plan.side, plan.quality, plan.noPlace, one, Ffmpeg.path), onNote: (x) => failed.add(x as String))) return null;
      final made = [await for (final x in out.list()) x.path]..sort();
      if (made.isEmpty) return (made: const <String>[], failed: failed.toList());
      final r = await asOne(title, () async {
        final gone = [for (final x in paths) if (!failed.contains(x)) x];
        if (!plan.keep && gone.isNotEmpty) await moveToTrash(gone);
        return transfer(made, destDir, move: true, ask: (_, _) async => const ConflictAnswer(ConflictChoice.keepBoth, forAll: true), fresh: true);
      });
      return (made: r.created, failed: failed.toList());
    } finally {
      await _clear(stage);
    }
  }
}

typedef _ConvertArgs = (List<(String, String, String)> work, String out, String to, int? side, int quality, bool noPlace, String? one, String? ffmpeg);

Future<void> _convertMain((SendPort, _ConvertArgs) a) async {
  final (port, (work, out, to, side, quality, noPlace, one, ffmpeg)) = a;
  final media = !const {'jpg', 'png', 'webp', 'pdf'}.contains(to);
  PdfWriter? pdf;
  var done = 0;
  try {
    if (to == 'pdf') pdf = PdfWriter(p.join(out, '$one.pdf'));
    for (final (from, file, name) in work) {
      Stop.check();
      port.send((done, p.basename(from)));
      await Future<void>.delayed(Duration.zero);
      final size = File(file).lengthSync();
      try {
        var dst = p.join(out, '$name.$to');
        for (var i = 2; File(dst).existsSync(); i++) {
          dst = p.join(out, numberedName('$name.$to', i));
        }
        if (media) {
          final pr = await Process.start(ffmpeg!, ffmpegArgs(file, dst, to, side, quality, noPlace), environment: cleanEnvironment(), includeParentEnvironment: false);
          port.send(pr.pid);
          pr.stdout.drain<void>().ignore();
          pr.stderr.drain<void>().ignore();
          if (await pr.exitCode != 0) {
            if (File(dst).existsSync()) File(dst).deleteSync();
            throw const FormatException('FFmpeg can’t read this');
          }
        } else {
          final im = readPicture(File(file).readAsBytesSync(), side: side);
          if (im == null) throw const FormatException('not a picture');
          if (pdf != null) {
            pdf.add(im, quality);
          } else {
            File(dst).writeAsBytesSync(writePicture(im, to, quality, noPlace: noPlace));
          }
        }
      } catch (_) {
        port.send(('note', from));
      }
      done += size;
    }
    pdf?.close();
    port.send('done');
  } catch (e) {
    pdf?.drop();
    port.send(_tell(e));
  }
}

/// How FFmpeg is asked.
List<String> ffmpegArgs(String src, String dst, String to, int? side, int quality, bool noPlace) => [
  '-nostdin', '-y', '-v', 'error', '-i', src, //
  if (noPlace) ...['-map_metadata', '-1'],
  ...switch (to) {
    'mp4' => [
      '-map', '0:v:0', '-map', '0:a:0?', //
      // Its sides have to be even numbers.
      '-vf', side == null ? 'scale=trunc(iw/2)*2:trunc(ih/2)*2' : "scale=w='min(iw,$side)':h='min(ih,$side)':force_original_aspect_ratio=decrease:force_divisible_by=2",
      '-c:v', 'libx264', '-crf', '${const [18, 23, 29][quality]}', '-pix_fmt', 'yuv420p', '-c:a', 'aac', '-movflags', '+faststart',
    ],
    'mp3' => ['-vn', '-c:a', 'libmp3lame', '-q:a', '${const [0, 2, 6][quality]}'],
    'm4a' => ['-vn', '-c:a', 'aac', '-b:a', const ['256k', '160k', '96k'][quality]],
    _ => ['-vn'],
  },
  dst,
];

/// Reads a picture, the right way up and no larger than [side].
img.Image? readPicture(Uint8List b, {int? side}) {
  var im = img.decodeImage(b);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  if (side != null && math.max(im.width, im.height) > side) {
    final wide = im.width >= im.height;
    im = img.copyResize(im, width: wide ? side : null, height: wide ? null : side, interpolation: img.Interpolation.average);
  }
  return im;
}

/// JPG has no see-through parts: they become white.
img.Image _solid(img.Image im) {
  im = im.frames.first;
  if (!im.hasAlpha) return im;
  final x = img.Image(width: im.width, height: im.height)..exif = im.exif;
  img.fill(x, color: img.ColorRgb8(255, 255, 255));
  return img.compositeImage(x, im);
}

Uint8List writePicture(img.Image im, String to, int quality, {bool noPlace = false}) {
  if (noPlace) {
    im.exif.imageIfd.sub.directories.remove('gps');
    im.exif.imageIfd.data.remove(0x8825);
    im.textData = null;
  }
  final q = const [95, 84, 60][quality];
  return switch (to) {
    'png' => img.encodePng(im),
    'webp' => img.encodeWebP(im, lossless: quality == 0, quality: q),
    _ => img.encodeJpg(_solid(im), quality: q),
  };
}

/// Puts pictures in one PDF, each on a page of its own shape.
class PdfWriter {
  final RandomAccessFile _f;
  final _at = <int, int>{}; // where each object starts
  final _pages = <int>[];
  int _n = 2;
  PdfWriter(String path) : _f = File(path).openSync(mode: FileMode.write) {
    _f.writeFromSync([...ascii.encode('%PDF-1.4\n%'), 0xe2, 0xe3, 0xcf, 0xd3, 10]);
  }

  void _object(int id, String head, [Uint8List? data]) {
    _at[id] = _f.positionSync();
    _f.writeStringSync('$id 0 obj\n$head\n');
    if (data != null) {
      _f.writeStringSync('stream\n');
      _f.writeFromSync(data);
      _f.writeStringSync('\nendstream\n');
    }
    _f.writeStringSync('endobj\n');
  }

  void add(img.Image im, int quality) {
    // No camera details in there.
    final flat = _solid(im)..exif = img.ExifData(), b = img.encodeJpg(flat, quality: const [95, 84, 60][quality]);
    // The longer side is that of an A4 page.
    final k = 842 / math.max(flat.width, flat.height), w = (flat.width * k).toStringAsFixed(2), h = (flat.height * k).toStringAsFixed(2);
    final pic = ++_n, draw = ++_n, page = ++_n;
    final how = ascii.encode('q $w 0 0 $h 0 0 cm /P Do Q');
    _object(pic, '<< /Type /XObject /Subtype /Image /Width ${flat.width} /Height ${flat.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${b.length} >>', b);
    _object(draw, '<< /Length ${how.length} >>', how);
    _object(page, '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $w $h] /Resources << /XObject << /P $pic 0 R >> >> /Contents $draw 0 R >>');
    _pages.add(page);
  }

  /// Lets go of a file that won't be finished.
  void drop() {
    try {
      _f.closeSync();
    } on FileSystemException {
      // closed already
    }
  }

  void close() {
    if (_pages.isEmpty) {
      final path = _f.path;
      _f.closeSync();
      return File(path).deleteSync();
    }
    _object(1, '<< /Type /Catalog /Pages 2 0 R >>');
    _object(2, '<< /Type /Pages /Count ${_pages.length} /Kids [${_pages.map((x) => '$x 0 R').join(' ')}] >>');
    final x = _f.positionSync();
    _f.writeStringSync('xref\n0 ${_n + 1}\n0000000000 65535 f \n');
    for (var i = 1; i <= _n; i++) {
      _f.writeStringSync('${'${_at[i]}'.padLeft(10, '0')} 00000 n \n');
    }
    _f.writeStringSync('trailer\n<< /Size ${_n + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n');
    _f.closeSync();
  }
}
