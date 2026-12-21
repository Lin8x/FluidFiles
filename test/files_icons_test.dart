import 'dart:io';

import 'package:fluidtransfer/files/icon_theme.dart';
import 'package:fluidtransfer/files/thumbs.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// System icons from a made-up icon theme and MIME database, laid out like a real one.
void main() {
  late Directory tmp;
  late Map<String, String> env;

  void write(String rel, String text) {
    final f = File(p.join(tmp.path, rel));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ft-icons');
    env = {'HOME': p.join(tmp.path, 'home'), 'XDG_DATA_DIRS': p.join(tmp.path, 'share'), 'XDG_DATA_HOME': p.join(tmp.path, 'home', '.local', 'share')};
    write('share/mime/globs2', '# made up\n50:application/pdf:*.pdf\n50:image/jpeg:*.jpg\n50:application/gzip:*.gz\n55:application/x-compressed-tar:*.tar.gz\n50:text/x-makefile:Makefile\n');
    write('share/mime/generic-icons', 'application/x-compressed-tar:package-x-generic\n');
    write(
      'share/icons/Cool/index.theme',
      '[Icon Theme]\nName=Cool\nInherits=hicolor\nDirectories=mimes/16,mimes/scalable,places/scalable\n\n[mimes/16]\nSize=16\nContext=MimeTypes\nType=Fixed\n\n[mimes/scalable]\nSize=64\nContext=MimeTypes\nType=Scalable\n\n[places/scalable]\nSize=64\nContext=Places\nType=Scalable\n',
    );
    write('share/icons/Cool/mimes/16/application-pdf.png', 'png');
    write('share/icons/Cool/mimes/scalable/application-pdf.svg', '<svg/>');
    write('share/icons/Cool/mimes/scalable/package-x-generic.svg', '<svg/>');
    write('share/icons/Cool/places/scalable/folder.svg', '<svg/>');
    write('share/icons/hicolor/index.theme', '[Icon Theme]\nName=Hicolor\nDirectories=mimes/48\n\n[mimes/48]\nSize=48\nContext=MimeTypes\nType=Threshold\n');
    write('share/icons/hicolor/mimes/48/image-jpeg.png', 'png');
    write('share/icons/hicolor/mimes/48/text-x-generic.png', 'png');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('finds the MIME type, then the theme’s icon, following Inherits', () async {
    final s = (await SystemIcons.load(themeOverride: 'Cool', env: env))!;
    expect(s.theme, 'Cool');
    expect(s.mimeOf('Report.PDF'), 'application/pdf');
    expect(s.mimeOf('backup.tar.gz'), 'application/x-compressed-tar', reason: 'the longest extension wins');
    expect(s.mimeOf('Makefile'), 'text/x-makefile');
    expect(p.basename(s.lookup(s.namesFor('a.pdf'), 16)!.path), 'application-pdf.svg', reason: 'the full-colour scalable design, even small');
    expect(p.basename(s.lookup(s.namesFor('a.pdf'), 96)!.path), 'application-pdf.svg', reason: 'scalable when big');
    expect(p.basename(s.lookup(s.namesFor('x.tar.gz'), 96)!.path), 'package-x-generic.svg', reason: 'the generic icon');
    expect(s.lookup(s.namesFor('photo.jpg'), 48)!.path, contains('hicolor'), reason: 'inherited from hicolor');
    expect(p.basename(s.lookup(s.namesFor('what.zzz'), 48)!.path), 'text-x-generic.png');
    expect(p.basename(s.lookup(s.namesFor('Docs', dir: true), 48)!.path), 'folder.svg');
  });

  test('thumbnail cache keys are the MD5 of the file URI', () {
    // The example from the freedesktop.org thumbnail spec.
    expect(ThumbCache.uriKey('/home/jens/photos/me.png'), 'c6ee772d9e49320e97ec29a7eb5b1697');
  });
}
