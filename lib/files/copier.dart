import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'fastio.dart';

/// One thing to copy: a file, a link or a folder with everything in it.
typedef CopyItem = ({String src, String dst, bool isDir, bool isLink});

/// How a copy went: the items that are whole, by number, and the files that were skipped.
typedef CopyRun = ({Set<int> done, List<String> failed, String? error});

/// Copies [items] on background isolates, several small files at once.
///
/// [ready] gets the bytes it takes before anything is written, and says whether to go on.
/// With [again], files that are whole already are left as they are.
/// [trouble] is asked about each file that can't be copied: retry, skip, skipAll or stop.
Future<CopyRun> copyTree(
  List<CopyItem> items,
  CopyControl ctl, {
  required Future<bool> Function(int bytes) ready,
  required Future<String> Function(String path, String message) trouble,
  void Function(String name)? onName,
  bool verify = false,
  bool again = false,
}) async {
  final rx = ReceivePort(), end = Completer<void>();
  final whole = <int>{}, failed = <String>[];
  String? error;
  Object? thrown;
  SendPort? to;
  void stopped() {
    if (!end.isCompleted) end.complete();
  }

  rx.listen((m) async {
    switch (m) {
      case final SendPort x:
        to = x;
      case ('ready', final int bytes):
        try {
          to!.send(await ready(bytes));
        } catch (e) {
          thrown = e;
          to!.send(false);
        }
      case ('name', final String n):
        onName?.call(n);
      case ('items', final List<int> l):
        whole.addAll(l);
      case ('failed', final String x):
        failed.add(x);
      case ('trouble', final String x, final String why):
        var a = 'stop';
        try {
          a = await trouble(x, why);
        } finally {
          to!.send(a);
        }
      case ('end', final String? e):
        error = e;
        stopped();
      case null:
        // It ended without saying so.
        if (!end.isCompleted) error = 'The copy stopped unexpectedly.';
        stopped();
    }
  });
  try {
    await Isolate.spawn(_main, (rx.sendPort, items, ctl.address, ctl.slots, verify, again), onExit: rx.sendPort);
    await end.future;
  } finally {
    rx.close();
  }
  if (thrown case final e?) throw e;
  return (done: whole, failed: failed, error: error);
}

/// How many isolates copy at once: one for a turning disk, which would only jump around.
int copyWorkers(String src, String dst) {
  if (Platform.isLinux && (_turns(src) || _turns(dst))) return 1;
  // Windows was slower with four than with two each time it was timed.
  if (Platform.isWindows) return 2;
  return (Platform.numberOfProcessors ~/ 2).clamp(2, 4);
}

bool _turns(String path) {
  try {
    // The longest mount point above the path, and its drive.
    var dev = '', at = '';
    for (final l in File('/proc/mounts').readAsLinesSync()) {
      final f = l.split(' ');
      if (f.length < 2) continue;
      final m = f[1].replaceAll(r'\040', ' ');
      if (m.length >= at.length && (path == m || path.startsWith(m == '/' ? '/' : '$m/'))) {
        at = m;
        dev = f[0];
      }
    }
    if (!dev.startsWith('/dev/')) return false;
    final sys = Directory('/sys/class/block/${File(dev).resolveSymbolicLinksSync().split('/').last}').resolveSymbolicLinksSync();
    for (final d in [sys, File(sys).parent.path]) {
      final f = File('$d/queue/rotational');
      if (f.existsSync()) return f.readAsStringSync().trim() == '1';
    }
  } catch (_) {}
  return false;
}

String whyNot(Object e) => e is FileSystemException ? (e.osError?.message ?? e.message) : '$e';

class _Work {
  final String src, dst, kind; // file | dir | link | bad
  final int item, size;
  _Work(this.src, this.dst, this.kind, this.item, [this.size = 0]);
}

/// Everything in [src], folders before what's in them. A folder that can't be read is 'bad'.
void _scan(String src, String dst, int item, List<_Work> out) {
  final List<RawEntry> kids;
  try {
    kids = listRaw(src);
  } catch (_) {
    out.add(_Work(src, dst, 'bad', item));
    return;
  }
  out.add(_Work(src, dst, 'dir', item));
  final sep = Platform.pathSeparator, a = src.endsWith(sep) ? src : '$src$sep';
  for (final e in kids) {
    final from = '$a${e.name}', to = '$dst$sep${e.name}';
    if (e.isLink) {
      out.add(_Work(from, to, 'link', item));
    } else if (e.isDir) {
      _scan(from, to, item, out);
    } else {
      out.add(_Work(from, to, 'file', item, e.size));
    }
  }
}

const _batchFiles = 64, _batchBytes = 16 << 20;

Future<void> _main((SendPort, List<CopyItem>, int, int, bool, bool) a) async {
  final (reply, items, address, slots, verify, again) = a;
  final ctl = CopyControl.at(address, slots), mine = slots - 1;
  final rx = ReceivePort(), heard = StreamIterator(rx);
  reply.send(rx.sendPort);
  Future<Object?> answer() async => await heard.moveNext() ? heard.current : null;

  final work = <_Work>[];
  for (final (i, x) in items.indexed) {
    if (x.isLink) {
      work.add(_Work(x.src, x.dst, 'link', i));
    } else if (x.isDir) {
      _scan(x.src, x.dst, i, work);
    } else {
      var size = 0;
      try {
        size = File(x.src).lengthSync();
      } catch (_) {}
      work.add(_Work(x.src, x.dst, 'file', i, size));
    }
  }
  reply.send(('ready', work.fold<int>(0, (n, w) => n + w.size)));
  if (await answer() != true) {
    rx.close();
    return reply.send(('end', null));
  }

  String? error;
  var skipAll = false;
  final dirs = <int, List<_Work>>{}, open = <int, int>{}; // per item: its folders, and what's still to do
  for (final w in work) {
    open[w.item] = (open[w.item] ?? 0) + 1;
  }
  final whole = <int>[];
  void finished(_Work w) {
    if ((open[w.item] = open[w.item]! - 1) > 0) return;
    // Folders last: one that's read-only couldn't be filled.
    for (final d in (dirs.remove(w.item) ?? const <_Work>[]).reversed) {
      try {
        copyMode(d.src, d.dst);
      } catch (_) {}
    }
    whole.add(w.item);
    if (whole.length >= 256) {
      reply.send(('items', [...whole]));
      whole.clear();
    }
  }

  /// False when it was stopped halfway.
  bool one(_Work w) {
    switch (w.kind) {
      case 'dir':
        Directory(w.dst).createSync(recursive: true);
        (dirs[w.item] ??= []).add(w);
      case 'link':
        if (again && FileSystemEntity.isLinkSync(w.dst)) return true;
        Link(w.dst).createSync(Link(w.src).targetSync());
      case 'bad':
        // Fails again with the reason, unless it can be read by now.
        final more = <_Work>[];
        listRaw(w.src, details: false);
        _scan(w.src, w.dst, w.item, more);
        for (final x in more) {
          if (x.kind == 'bad') throw FileSystemException('It can’t be read', x.src);
          if (!one(x)) return false;
        }
      default:
        return copyOne(w.src, w.dst, ctl, mine, verify: verify, again: again);
    }
    return true;
  }

  /// Asks about [w], and tries again as long as that's the answer.
  Future<void> failed(_Work w, String why) async {
    while (!ctl.stopped) {
      var what = 'skip';
      if (!skipAll) {
        reply.send(('trouble', w.src, why));
        what = '${await answer()}';
      }
      if (ctl.stopped) return;
      if (what == 'retry') {
        try {
          if (!one(w)) return;
          return finished(w);
        } catch (e) {
          why = whyNot(e);
          continue;
        }
      }
      if (what == 'stop') {
        error = '“${w.src.split(Platform.pathSeparator).last}” couldn’t be copied. $why';
        return ctl.stop();
      }
      if (what == 'skipAll') skipAll = true;
      reply.send(('failed', w.src));
      return finished(w);
    }
  }

  final files = work.where((w) => w.kind == 'file').length;
  final pool = files < 24 ? null : await _Pool.start(ctl, slots - 1, verify, again);
  var batch = <_Work>[], bytes = 0;
  final bad = <(_Work, String)>[];
  Future<void> flush() async {
    if (batch.isEmpty) return;
    final b = batch;
    batch = [];
    bytes = 0;
    reply.send(('name', b.last.src.split(Platform.pathSeparator).last));
    await pool!.give([for (final w in b) (w.src, w.dst)], (wrong) {
      for (final (i, w) in b.indexed) {
        wrong[i] == null ? finished(w) : bad.add((w, wrong[i]!));
      }
    });
  }

  for (final w in work) {
    if (!ctl.go()) break;
    if (pool != null && w.kind == 'file') {
      batch.add(w);
      bytes += w.size;
      if (batch.length >= _batchFiles || bytes >= _batchBytes) await flush();
      while (bad.isNotEmpty && !ctl.stopped) {
        final (x, why) = bad.removeLast();
        await failed(x, why);
      }
      continue;
    }
    if (w.kind == 'file') reply.send(('name', w.src.split(Platform.pathSeparator).last));
    try {
      if (!one(w)) break;
      finished(w);
    } catch (e) {
      await failed(w, whyNot(e));
    }
  }
  if (pool != null) {
    if (!ctl.stopped) await flush();
    await pool.idle();
    while (bad.isNotEmpty && !ctl.stopped) {
      final (x, why) = bad.removeLast();
      await failed(x, why);
    }
    pool.close();
  }
  reply.send(('items', whole));
  reply.send(('end', error));
  rx.close();
}

/// Isolates that copy batches of files.
class _Pool {
  final _rx = ReceivePort();
  final _free = <SendPort>[];
  final _all = <SendPort>[];
  final _then = <int, void Function(Map<int, String> wrong)>{};
  var _n = 0;
  Completer<void>? _wake;

  static Future<_Pool> start(CopyControl ctl, int n, bool verify, bool again) async {
    final pool = _Pool(), up = Completer<void>();
    pool._rx.listen((m) {
      switch (m) {
        case final SendPort x:
          pool._all.add(x);
          pool._free.add(x);
          if (pool._all.length == n) up.complete();
        case (final SendPort from, final int id, final Map<int, String> wrong):
          pool._then.remove(id)!(wrong);
          pool._free.add(from);
      }
      pool._wake?.complete();
      pool._wake = null;
    });
    for (var i = 0; i < n; i++) {
      await Isolate.spawn(_copies, (pool._rx.sendPort, ctl.address, ctl.slots, i, verify, again));
    }
    await up.future;
    return pool;
  }

  Future<void> _next() => (_wake ??= Completer<void>()).future;

  /// Waits for a free one, and hands it [files].
  Future<void> give(List<(String, String)> files, void Function(Map<int, String> wrong) then) async {
    while (_free.isEmpty) {
      await _next();
    }
    _then[_n] = then;
    _free.removeLast().send((_n++, files));
  }

  Future<void> idle() async {
    while (_then.isNotEmpty) {
      await _next();
    }
  }

  void close() {
    for (final p in _all) {
      p.send(null);
    }
    _rx.close();
  }
}

void _copies((SendPort, int, int, int, bool, bool) a) {
  final (reply, address, slots, slot, verify, again) = a;
  final ctl = CopyControl.at(address, slots), rx = ReceivePort();
  reply.send(rx.sendPort);
  rx.listen((m) {
    if (m == null) return rx.close();
    final (id, files) = m as (int, List<(String, String)>);
    final wrong = <int, String>{};
    for (final (i, (src, dst)) in files.indexed) {
      try {
        if (!copyOne(src, dst, ctl, slot, verify: verify, again: again)) wrong[i] = 'Stopped';
      } catch (e) {
        wrong[i] = whyNot(e);
      }
    }
    reply.send((rx.sendPort, id, wrong));
  });
}
