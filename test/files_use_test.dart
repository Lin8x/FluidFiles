import 'dart:convert';
import 'dart:io';

import 'package:fluidtransfer/files/in_use.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Which program has a file open, asked from the system itself.
void main() {
  test('reads what lsof prints', () {
    final l = lsofUsers('p12\ncPreview\nf3\np40\ncme\n', 40);
    expect([for (final x in l) (x.pid, x.name)], [(12, 'Preview')]);
  });

  test('finds the program that has a file open, and closes it', () async {
    final tmp = await Directory(Directory.systemTemp.resolveSymbolicLinksSync()).createTemp('ff-use');
    final f = File(p.join(tmp.path, 'Budget.txt'));
    await f.writeAsString('1');
    expect(await usersOf(f.path), isEmpty);
    // Another program that keeps it open.
    final holder = Platform.isWindows
        ? await Process.start('powershell', ['-NoProfile', '-Command', r"$f=[IO.File]::Open($env:HELD,'Open','Read','None'); 'open'; Start-Sleep 60"], environment: {'HELD': f.path})
        : await Process.start('sh', ['-c', r'exec 3<"$HELD"; echo open; exec sleep 60'], environment: {'HELD': f.path});
    await holder.stdout.transform(utf8.decoder).transform(const LineSplitter()).firstWhere((x) => x.contains('open'));
    expect([for (final x in await usersOf(f.path)) x.pid], [holder.pid]);
    expect([for (final x in await usersOf(tmp.path)) x.pid], [holder.pid], reason: 'the folder it is in');
    if (Platform.isWindows) {
      // Nothing there may be closed from a build server's session; only check that it's blocked.
      expect(() => f.renameSync(p.join(tmp.path, 'x.txt')), throwsA(predicate(isInUse)));
      holder.kill();
      await holder.exitCode;
    } else {
      expect(await askToClose((await usersOf(f.path)).single), isTrue);
    }
    expect(await usersOf(f.path), isEmpty);
    await tmp.delete(recursive: true);
  }, skip: Platform.isAndroid);
}
