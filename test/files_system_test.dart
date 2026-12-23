import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:fluidtransfer/files/apps.dart';
import 'package:fluidtransfer/files/props.dart';
import 'package:fluidtransfer/files/system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

/// Open with, Properties and the system's menus, on made-up apps and real files.
void main() {
  late Directory tmp;
  late Map<String, String> env;
  String at(String rel) => p.join(tmp.path, rel);
  void write(String rel, String text) => File(at(rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ft-sys');
    env = {'HOME': at('home'), 'XDG_DATA_DIRS': at('share'), 'XDG_CONFIG_DIRS': at('etc'), 'XDG_CURRENT_DESKTOP': 'KDE'};
    write('share/mime/globs2', '50:image/jpeg:*.jpg\n50:text/plain:*.txt\n50:application/x-compressed-tar:*.tar.gz\n');
    String app(String name, String exec, String mime, [String more = '']) => '[Desktop Entry]\nType=Application\nName=$name\nExec=$exec\nMimeType=$mime\n$more';
    write('share/applications/viewer.desktop', app('Viewer', 'viewer %U', 'image/jpeg;'));
    write('share/applications/paint.desktop', app('Paint', 'paint %f', 'image/jpeg;image/png;'));
    write('share/applications/kde/edit.desktop', app('Editor', 'edit %F', 'text/plain;'));
    write('share/applications/secret.desktop', app('Secret', 'secret %f', 'image/jpeg;', 'NoDisplay=true\n'));
    write('home/.config/mimeapps.list', '[Default Applications]\nimage/jpeg=paint.desktop;\n');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('Open with', () {
    test('the system’s choice comes first, then the others', () async {
      final a = LinuxApps(env: env, xdgMime: (_) async => '');
      expect((await a.defaultFor('/x/a.jpg'))?.name, 'Paint');
      expect((await a.appsFor('/x/a.jpg')).map((e) => e.name), ['Paint', 'Viewer']);
      expect((await a.appsFor('/x/a.txt')).map((e) => e.id), ['kde-edit.desktop']);
      expect((await a.all()).map((e) => e.name), ['Editor', 'Paint', 'Viewer']);
    });

    test('the most exact remembered choice wins', () {
      var saved = 0;
      final c = OpenChoices({}, () => saved++);
      const one = AppRef('one', 'One'), two = AppRef('two', 'Two'), three = AppRef('three', 'Three');
      c.remember('/x/a.jpg', OpenScope.once, one);
      expect(c.of('/x/a.jpg'), isNull);
      c.remember('/x/a.jpg', OpenScope.kind, three);
      expect(c.of('/y/b.png'), three, reason: 'every picture');
      c.remember('/x/a.jpg', OpenScope.ext, two);
      expect(c.of('/y/b.jpg'), two);
      expect(c.of('/y/b.png'), three);
      c.remember('/x/a.jpg', OpenScope.file, one);
      expect(c.of('/x/a.jpg'), one);
      expect(c.of('/y/b.jpg'), two);
      c.forget('/x/a.jpg');
      expect(c.of('/x/a.jpg'), isNull);
      expect(saved, 4);
    });

    test('Exec lines never go through a shell', () {
      expect(execArgs('app --new "two words" %U', ['/a b.txt']), [
        ['app', '--new', 'two words', 'file:///a%20b.txt'],
      ]);
      expect(execArgs('app %f', [r'/a;rm -rf $HOME', '/b']), [
        ['app', r'/a;rm -rf $HOME'],
        ['app', '/b'],
      ]);
      expect(execArgs('app %i %c', ['/a'], name: 'My App', icon: 'ic').single, ['app', '--icon', 'ic', 'My App', '/a']);
    });
  });

  test('Dolphin service menus that fit the file', () async {
    write('share/kio/servicemenus/turn.desktop', '[Desktop Entry]\nType=Service\nMimeType=image/*;\nActions=left;\nX-KDE-Submenu=Pictures\n\n[Desktop Action left]\nName=Turn &left\nExec=turn %F\n');
    write('share/kio/servicemenus/two.desktop', '[Desktop Entry]\nMimeType=all/all;\nX-KDE-RequiredNumberOfUrls=2\nActions=diff;\n[Desktop Action diff]\nName=Compare\nExec=diff %F\n');
    write('a.jpg', '');
    write('b.txt', '');
    Future<String> mime(String x) async => x.endsWith('jpg') ? 'image/jpeg' : 'text/plain';
    final one = await desktopActions([at('a.jpg')], Desk.kde, env: env, mimeOf: mime);
    expect(one.map((a) => (a.group, a.name)), [('Pictures', 'Turn left')]);
    final two = await desktopActions([at('a.jpg'), at('b.txt')], Desk.kde, env: env, mimeOf: mime);
    expect(two.map((a) => a.name), ['Compare']);
  });

  test('ShowItemProperties reaches the file manager over D-Bus', () async {
    final daemon = DBusServer();
    final addr = await daemon.listenAddress(DBusAddress.unix(dir: tmp));
    final fake = DBusClient(addr);
    final obj = _FakeFileManager();
    await fake.requestName('org.freedesktop.FileManager1');
    await fake.registerObject(obj);
    final me = DBusClient(addr);
    expect(await fileManagerCall('ShowItemProperties', ['/tmp/a b.txt'], bus: me), isTrue);
    expect(obj.calls, [('ShowItemProperties', 'file:///tmp/a%20b.txt')]);
    expect(await fileManagerCall('Nope', ['/x'], bus: me), isFalse);
    await me.close();
    await fake.close();
    await daemon.close();
  });

  group('Properties', () {
    test('read-only and permissions really change', () async {
      write('d/x.txt', 'hi');
      Process.runSync('chmod', ['644', at('d/x.txt')]);
      final f = at('d/x.txt');
      expect(modeText((await FileFacts.read(f)).mode!), 'rw-r--r--');
      await setReadOnly(f, true);
      expect((await FileFacts.read(f)).readOnly, isTrue);
      expect(() => File(f).writeAsStringSync('no'), throwsA(isA<FileSystemException>()), skip: Platform.environment['USER'] == 'root');
      await setReadOnly(f, false);
      expect((await FileFacts.read(f)).mode, 0x1a4);
      await setMode(at('d'), 0x1ed, deep: true);
      expect(modeText((await FileFacts.read(at('d'))).mode!), 'rwxr-xr-x');
      expect(modeText((await FileFacts.read(f)).mode!), 'rw-r--r--', reason: 'a document doesn’t become a program');
      expect((await FileFacts.read(f)).owner, isNotEmpty);
    });

    test('checksums, and comparing one', () async {
      write('x', 'abc');
      final c = await checksums(at('x'));
      expect(c.md5, '900150983cd24fb0d6963f7d28e17f72');
      expect(c.sha1, 'a9993e364706816aba3e25717850c26c9cd0d89d');
      expect(c.sha256, 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad');
      expect(c.match(' 900150983CD24FB0D6963F7D28E17F72  x\n'), 'MD5');
      expect(c.match('nope'), isNull);
    });

    test('folder size', () async {
      write('d/a', '12345');
      write('d/s/b', '123');
      expect(await folderSize(at('d')), (8, 2));
    });

    test('photo details: edit, remove the location, remove everything', () async {
      final im = img.Image(width: 8, height: 6);
      img.fill(im, color: img.ColorRgb8(200, 30, 40));
      im.exif.imageIfd
        ..make = 'Demo'
        ..model = 'Cam 1'
        ..orientation = 6;
      im.exif.gpsIfd
        ..data[1] = img.IfdValueAscii('N')
        ..data[2] = img.IfdValueRational.list([img.Rational(38, 1), img.Rational(30, 1), img.Rational(0, 1)])
        ..data[3] = img.IfdValueAscii('W')
        ..data[4] = img.IfdValueRational.list([img.Rational(9, 1), img.Rational(15, 1), img.Rational(0, 1)]);
      final f = File(at('p.jpg'))..writeAsBytesSync(img.encodeJpg(im));
      final pixels = img.decodeJpg(f.readAsBytesSync())!.getBytes();
      var i = await readPhotoInfo(f.path);
      expect(i.camera, 'Demo Cam 1');
      expect(i.latitude, closeTo(38.5, .001));
      expect(i.longitude, closeTo(-9.25, .001));
      await writePhotoInfo(f.path, title: 'Beach', author: 'Alex');
      i = await readPhotoInfo(f.path);
      expect((i.title, i.author, i.hasLocation), ('Beach', 'Alex', true));
      final before = await writePhotoInfo(f.path, location: true);
      i = await readPhotoInfo(f.path);
      expect((i.title, i.hasLocation, i.camera), ('Beach', false, 'Demo Cam 1'));
      await writePhotoInfo(f.path, all: true);
      expect((await readPhotoInfo(f.path)).isEmpty, isTrue);
      final after = img.decodeJpg(f.readAsBytesSync())!;
      expect(after.exif.imageIfd.orientation ?? 6, 6, reason: 'it must not end up sideways');
      expect(after.getBytes(), pixels, reason: 'the picture is not re-encoded');
      f.writeAsBytesSync(before);
      expect((await readPhotoInfo(f.path)).hasLocation, isTrue, reason: 'what Undo puts back');
    });

    test('PNG details can be removed', () async {
      final im = img.Image(width: 4, height: 4)..textData = {'Title': 'Secret', 'Author': 'Alex'};
      final f = File(at('p.png'))..writeAsBytesSync(img.encodePng(im));
      expect((await readPhotoInfo(f.path)).title, 'Secret');
      await writePhotoInfo(f.path, all: true);
      expect((await readPhotoInfo(f.path)).isEmpty, isTrue);
      expect(img.decodePng(f.readAsBytesSync())!.width, 4);
    });
  });
}

class _FakeFileManager extends DBusObject {
  final calls = <(String, String)>[];
  _FakeFileManager() : super(DBusObjectPath('/org/freedesktop/FileManager1'));
  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall m) async {
    if (m.name != 'ShowItemProperties') return DBusMethodErrorResponse.unknownMethod();
    calls.add((m.name, m.values.first.asStringArray().single));
    return DBusMethodSuccessResponse();
  }
}
