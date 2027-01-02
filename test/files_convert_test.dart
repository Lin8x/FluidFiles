import 'dart:io';
import 'dart:typed_data';

import 'package:fluidtransfer/files/ops.dart';
import 'package:fluidtransfer/files/pdf.dart';
import 'package:fluidtransfer/files/trash.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// Converting real pictures, PDFs and sound.
void main() {
  late Directory tmp;
  late FileOps ops;
  late String a;
  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ff-conv');
    a = p.join(tmp.path, 'Trip');
    await Directory(a).create();
    ops = FileOps(Trash(p.join(tmp.path, 'Trash')));
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<Converted?> go(List<String> l, ConvertPlan plan) => ops.convert(
    l,
    a,
    plan,
    pages: (pdf, into) async {
      final d = (await PdfPages.open(pdf))!;
      return [
        for (var i = 0; i < d.count; i++) (File(p.join(into, '$i.png'))..writeAsBytesSync((await d.page(i, 600))!)).path,
      ];
    },
    picture: (_, _) async => null,
  );

  String photo(String name, {int w = 400, int h = 200}) {
    final im = img.fill(img.Image(width: w, height: h), color: img.ColorRgb8(200, 80, 40));
    im.exif.imageIfd['Artist'] = 'Demo';
    im.exif.gpsIfd.setGpsLocation(latitude: 12.5, longitude: 45.25);
    final f = File(p.join(a, name))..writeAsBytesSync(img.encodeJpg(im));
    return f.path;
  }

  test('pictures: another kind, a smaller size and no location', () async {
    final x = photo('one.jpg'), y = photo('two.jpg', w: 100, h: 50);
    expect(img.decodeJpgExif(File(x).readAsBytesSync())!.gpsIfd.isEmpty, isFalse);
    final r = await go([x, y], const ConvertPlan('png', side: 200));
    expect(r!.made.map(p.basename), ['one.png', 'two.png']);
    final one = img.decodePng(File(r.made.first).readAsBytesSync())!;
    expect((one.width, one.height), (200, 100));
    expect(img.decodePng(File(r.made.last).readAsBytesSync())!.width, 100, reason: 'never made larger');
    await ops.undo();
    expect(Directory(a).listSync(), hasLength(2));

    final s = await go([x], const ConvertPlan('jpg', noPlace: true, keep: false));
    expect(s!.made.map(p.basename), ['one.jpg'], reason: 'the original went to the Trash');
    final e = img.decodeJpgExif(File(s.made.single).readAsBytesSync());
    expect(e?.gpsIfd.isEmpty ?? true, isTrue);
    expect('${e?.imageIfd['Artist']}', contains('Demo'), reason: 'the rest stays');
    await ops.undo();
    expect(img.decodeJpgExif(File(x).readAsBytesSync())!.gpsIfd.isEmpty, isFalse, reason: 'the original is back');

    final w = await go([x], const ConvertPlan('webp', quality: 2));
    expect(img.decodeWebP(File(w!.made.single).readAsBytesSync())!.width, 400);
  });

  test('see-through parts become white in a JPG', () {
    final im = img.Image(width: 8, height: 8, numChannels: 4);
    final out = img.decodeJpg(writePicture(im, 'jpg', 0))!;
    expect(out.getPixel(4, 4).r, greaterThan(250));
  });

  test('a file that isn’t a picture is left out, and its original stays', () async {
    final x = photo('one.jpg'), bad = (File(p.join(a, 'bad.jpg'))..writeAsBytesSync(Uint8List(900))).path;
    final r = await go([x, bad], const ConvertPlan('png', keep: false));
    expect(r!.failed, [bad]);
    expect(Directory(a).listSync().map((f) => p.basename(f.path)).toSet(), {'one.png', 'bad.jpg'});
  });

  final poppler = Platform.isLinux && Process.runSync('which', ['pdftoppm']).exitCode == 0;
  test('pictures in one PDF, and its pages as pictures again', () async {
    final l = [photo('1.jpg'), photo('2.jpg', w: 50, h: 100)];
    final r = await go(l, const ConvertPlan('pdf'));
    expect(p.basename(r!.made.single), 'Trip.pdf');
    final info = Process.runSync('pdfinfo', [r.made.single]);
    expect('${info.stderr}', isEmpty);
    expect(pagesIn('${info.stdout}'), 2);
    final back = await go([r.made.single], const ConvertPlan('png'));
    expect(back!.made.map(p.basename), ['Trip 1.png', 'Trip 2.png']);
    final one = img.decodePng(File(back.made.first).readAsBytesSync())!;
    expect(one.width / one.height, closeTo(2, .05));
    expect(one.getPixel(300, 150).r, closeTo(200, 12));
  }, skip: poppler ? false : 'no Poppler here');

  test('sound, with FFmpeg', () async {
    await Ffmpeg.find();
    final wav = p.join(a, 'Song.wav');
    Process.runSync(Ffmpeg.path!, ['-v', 'error', '-f', 'lavfi', '-i', 'sine=duration=1', wav]);
    expect(convertChoices([wav]), contains('mp3'));
    final r = await go([wav], const ConvertPlan('mp3'));
    expect(r!.failed, isEmpty);
    expect(File(r.made.single).lengthSync(), greaterThan(1000));
  }, skip: !Platform.isLinux || Process.runSync('which', ['ffmpeg']).exitCode != 0);
}
