import 'dart:io';

import 'package:path/path.dart' as p;

import '../app.dart';
import 'service.dart';

/// `fluidfiles cloud list` and `fluidfiles cloud sync [account]`, without a window. When the
/// app is open already it does the work, so two never sync at once. Returns the exit code.
Future<int> cloudCommand(List<String> args) async {
  final what = args.firstOrNull, which = args.length > 1 ? args[1] : null;
  if (what != 'sync' && what != 'list') {
    stdout.writeln('fluidfiles cloud list            your accounts\nfluidfiles cloud sync [account]  sync one, or all, now');
    return what == null || what == 'help' || what == '--help' ? 0 : 64;
  }
  await engine.store.load();
  await startCloud();
  if (what == 'list') {
    for (final a in cloud.accounts) {
      stdout.writeln('${a.id}  ${a.kind.short}  ${a.email}${a.nick.isEmpty ? '' : '  (${a.nick})'}\n    ${a.root}');
    }
    if (cloud.accounts.isEmpty) stdout.writeln('No accounts yet. Add one in FluidFiles, in Cloud and backup.');
    await cloud.stop();
    return 0;
  }
  final a = which == null ? null : cloud.accounts.where((x) => x.id == which || x.email == which || x.nick == which).firstOrNull;
  if (which != null && a == null) {
    stderr.writeln('There’s no account “$which”. See: fluidfiles cloud list');
    return 1;
  }
  if (!cloud.mine) {
    await File(p.join(cloud.dir, 'sync-now')).writeAsString('');
    stdout.writeln('FluidFiles is open, so it syncs now.');
    return 0;
  }
  await cloud.syncNow(a?.id);
  // Until nothing moves any more; what waits for something else isn't waited for.
  while (cloud.live.any((j) => j.state == JobState.running || cloud.holdOf(j) == null && j.state == JobState.waiting)) {
    await Future<void>.delayed(const Duration(milliseconds: 300));
  }
  var code = 0;
  for (final x in a == null ? cloud.accounts : [a]) {
    final bad = cloud.syncOf(x.id)?.problem?.message;
    if (bad != null) code = 1;
    stdout.writeln('${x.email}: ${bad ?? 'done'}');
  }
  for (final j in cloud.stuck) {
    code = 1;
    stderr.writeln('${j.rel}: ${j.why}');
  }
  await cloud.stop();
  return code;
}
