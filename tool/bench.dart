// Times the file work without a window, on throwaway files it makes and deletes itself:
//   dart compile exe tool/bench.dart -o build/bench && build/bench build
// "before" is how FluidFiles 0.6.2 did it, kept here to compare with.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:fluidtransfer/files/copier.dart';
import 'package:fluidtransfer/files/fastio.dart';

final _results = <String>[];

Future<void> time(String what, FutureOr<Object?> Function() run, {int times = 3, FutureOr<void> Function()? before}) async {
  final all = <double>[];
  for (var i = 0; i < times; i++) {
    await before?.call();
    final w = Stopwatch()..start();
    await run();
    all.add(w.elapsedMicroseconds / 1000);
  }
  all.sort();
  final line = '${what.padRight(46)} ${all[all.length ~/ 2].toStringAsFixed(1).padLeft(9)} ms';
  _results.add(line);
  stdout.writeln(line);
}

Future<void> main(List<String> args) async {
  final small = args.length > 1 ? int.parse(args[1]) : 10000;
  final root = Directory(args.isEmpty ? Directory.systemTemp.path : args.first).createTempSync('ff-bench-');
  final sep = Platform.pathSeparator;
  try {
    stdout.writeln('${Platform.operatingSystem}, ${Platform.numberOfProcessors} threads, $small small files, middle of 3 runs');
    final src = Directory('${root.path}${sep}small')..createSync(), rnd = Random(7);
    final bytes = List.generate(64 << 10, (_) => rnd.nextInt(256));
    for (var i = 0; i < small; i++) {
      File('${src.path}${sep}IMG_${i * 37 % small} (${i % 9}).jpg').writeAsBytesSync(bytes.sublist(0, 200 + i * 7 % 16000));
    }
    await time('open folder, before', () => _oldList(src.path));
    await time('open folder, now', () => Isolate.run(() => listRaw(src.path)));
    final names = [for (final e in listRaw(src.path)) e.name];
    await time('sort by name, before', () => [...names]..sort(_oldCompare));
    await time('sort by name, now', () {
      final k = {for (final n in names) n: sortKeyOf(n)};
      return [...names]..sort((a, b) => k[a]!.compareTo(k[b]!));
    });

    final dst = '${root.path}${sep}copy';
    void clear() {
      if (Directory(dst).existsSync()) Directory(dst).deleteSync(recursive: true);
    }

    await time('copy $small small files, before', () => _oldCopy(src.path, dst), before: clear);
    for (final n in {1, 2, 4, 6, 8}) {
      await time('copy $small small files, now, $n at once', () => _copy(src.path, dst, n), before: clear);
    }
    clear();
    final big = File('${root.path}${sep}big.bin'), out = big.openSync(mode: FileMode.write);
    for (var i = 0; i < 1024 * 8; i++) {
      out.writeFromSync(bytes);
    }
    out.closeSync();
    final to = '${root.path}${sep}big2.bin';
    void gone() {
      if (File(to).existsSync()) File(to).deleteSync();
    }

    await time('copy one 512 MB file, before', () => File(big.path).openRead().pipe(File(to).openWrite()), before: gone);
    await time('copy one 512 MB file, now', () => _copy(big.path, to, 1, dir: false), before: gone);
  } finally {
    root.deleteSync(recursive: true);
  }
  final sum = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (sum != null) File(sum).writeAsStringSync('```\n${_results.join('\n')}\n```\n', mode: FileMode.append);
}

Future<void> _copy(String src, String dst, int n, {bool dir = true}) async {
  final ctl = CopyControl(n + 1);
  final r = await copyTree([(src: src, dst: dst, isDir: dir, isLink: false)], ctl, ready: (_) async => true, trouble: (a, b) async => throw StateError('$a $b'));
  ctl.free();
  if (r.done.length != 1 || r.error != null) throw StateError('${r.error}');
}

Future<List<Object>> _oldList(String dir) async {
  final out = <Object>[];
  await Future.wait([
    for (final e in await Directory(dir).list(followLinks: false).toList())
      () async {
        await FileSystemEntity.isLink(e.path);
        out.add(await FileStat.stat(e.path));
      }(),
  ]);
  return out;
}

final _digits = RegExp(r'(\d+)|(\D+)');
int _oldCompare(String a, String b) {
  final x = _digits.allMatches(a.toLowerCase()).toList(), y = _digits.allMatches(b.toLowerCase()).toList();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final s = x[i].group(0)!, t = y[i].group(0)!;
    final ns = x[i].group(1), nt = y[i].group(1);
    int c;
    if (ns != null && nt != null) {
      c = BigInt.parse(ns).compareTo(BigInt.parse(nt));
      if (c == 0) c = ns.length.compareTo(nt.length);
    } else {
      c = s.compareTo(t);
    }
    if (c != 0) return c;
  }
  final c = x.length.compareTo(y.length);
  return c != 0 ? c : a.compareTo(b);
}

Future<void> _oldCopy(String src, String dst) async {
  await Directory(dst).create();
  await for (final e in Directory(src).list()) {
    await FileStat.stat(e.path);
  }
  await Isolate.run(() async {
    await for (final e in Directory(src).list()) {
      final to = '$dst${Platform.pathSeparator}${e.path.split(Platform.pathSeparator).last}', tmp = File('$to.ftpart');
      await Directory(dst).create(recursive: true);
      final out = tmp.openWrite();
      await out.addStream(File(e.path).openRead());
      await out.close();
      await tmp.rename(to);
      await File(to).setLastModified(await File(e.path).lastModified());
      copyMode(e.path, to);
    }
  });
}
