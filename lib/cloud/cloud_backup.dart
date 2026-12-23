part of 'service.dart';

/// Backups kept in a cloud account, laid out like the ones in a folder (see [BackupRepo]):
/// each file once, named by its SHA-256, and a list for every day.
class CloudBackup {
  final CloudService service;
  final CloudAccount account;
  final String device;
  CloudBackup(this.service, this.account, this.device);

  String get _top => '$backupsName/$device';
  String get _end => account.encrypt ? cryptEnding : '';
  Future<CloudProvider> _prov() async => service._syncs[account.id]?.provider() ?? (throw const CloudError('This account isn’t signed in.'));

  Future<void> _put(CloudProvider prov, File f, String to, Wire w) async {
    if (!account.encrypt) {
      await prov.upload(to, f, w);
      return;
    }
    final (_, key, salt) = await service._key(account);
    final tmp = await service._temp(service._syncs[account.id]!, to);
    try {
      await sealFile(f.path, tmp.path, key, salt);
      await prov.upload('$to$cryptEnding', tmp, w);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<void> _get(CloudProvider prov, RemoteItem i, File to, Wire w) async {
    if (!i.path.endsWith(cryptEnding)) return prov.download(i, to, w);
    final (pw, key, salt) = await service._key(account);
    final tmp = await service._temp(service._syncs[account.id]!, i.path);
    try {
      await prov.download(i, tmp, w);
      await openSealed(tmp.path, to.path, password: pw, key: key, salt: salt);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<List<RemoteItem>> _list(CloudProvider prov, String dir) async => await prov.stat(dir) == null ? const [] : prov.list(dir);

  static String _bare(RemoteItem i) => i.name.endsWith(cryptEnding) ? i.name.substring(0, i.name.length - cryptEnding.length) : i.name;

  /// Every object that's there: its SHA-256 and where.
  Future<Map<String, RemoteItem>> _objects(CloudProvider prov) async {
    final dirs = await _list(prov, '$_top/objects'), out = <String, RemoteItem>{};
    for (var i = 0; i < dirs.length; i += 6) {
      for (final l in await Future.wait([for (final d in dirs.skip(i).take(6)) if (d.isDir) prov.list(d.path)])) {
        for (final o in l) {
          out[_bare(o)] = o;
        }
      }
    }
    return out;
  }

  Wire wire({required void Function(int n) onBytes, required Future<void> Function() gate}) => _GateWire(limits: [service._global, service._limitsOf(account).$1], onBytes: onBytes, gate: gate);

  /// Puts up what isn't there yet, then today's list, then removes what no list needs.
  Future<void> run(List<BackupItem> items, Map<String, String> sources, {required Wire w, required void Function(int bytes) onHad, required String deviceName}) async {
    final prov = await _prov(), have = await _objects(prov), seen = <String>{};
    for (final i in items) {
      if (!seen.add(i.sha) || have.containsKey(i.sha)) {
        onHad(i.size);
        continue;
      }
      await w.count(0);
      await _put(prov, File(sources[i.sha]!), '$_top/objects/${i.sha.substring(0, 2)}/${i.sha}', w);
    }
    final when = DateTime.now(), s = Snapshot(snapshotName(when), when, items.fold(0, (a, i) => a + i.size), items.length);
    final tmp = await service._temp(service._syncs[account.id]!, 'snapshot');
    try {
      final quiet = Wire();
      await tmp.writeAsString(jsonEncode({'name': deviceName}));
      await prov.upload('$_top/device.json', tmp, quiet);
      await tmp.writeAsString(jsonEncode({...s.toJson(), 'items': [for (final i in items) i.toJson()]}));
      await _put(prov, tmp, '$_top/snapshots/${s.name}.json', quiet);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
    await _prune(prov);
  }

  Future<Map> _read(CloudProvider prov, RemoteItem i) async {
    final tmp = await service._temp(service._syncs[account.id]!, i.path);
    try {
      await _get(prov, i, tmp, Wire());
      return await Isolate.run(() => jsonDecode(File(tmp.path).readAsStringSync()) as Map);
    } finally {
      if (await tmp.exists()) await tmp.delete();
    }
  }

  Future<void> _prune(CloudProvider prov) async {
    final files = await _list(prov, '$_top/snapshots');
    final all = <(Snapshot, Map, RemoteItem)>[];
    for (final f in files) {
      final j = await _read(prov, f);
      all.add((Snapshot.fromJson(j), j, f));
    }
    final keep = BackupRepo.keepers([for (final x in all) x.$1]..sort((a, b) => b.when.compareTo(a.when)));
    if (all.every((x) => keep.contains(x.$1.name))) return;
    final needed = {for (final (s, j, _) in all) if (keep.contains(s.name)) for (final i in j['items'] as List) (i as Map)['sha'] as String};
    for (final (s, _, f) in all) {
      if (!keep.contains(s.name)) await prov.delete(f.path, dir: false);
    }
    for (final o in (await _objects(prov)).entries) {
      if (!needed.contains(o.key)) await prov.delete(o.value.path, dir: false);
    }
  }

  Future<List<Snapshot>> snapshots() async {
    final prov = await _prov();
    return [for (final f in await _list(prov, '$_top/snapshots')) Snapshot.fromJson(await _read(prov, f))]..sort((a, b) => b.when.compareTo(a.when));
  }

  Future<List<BackupItem>> items(String snapshot) async {
    final prov = await _prov();
    final f = (await _list(prov, '$_top/snapshots')).where((i) => _bare(i) == '$snapshot.json').firstOrNull;
    if (f == null) throw const CloudError('That backup isn’t there any more.');
    return [for (final i in (await _read(prov, f))['items'] as List) BackupItem.fromJson(i as Map)];
  }

  Future<void> fetch(String sha, File to, Wire w) async {
    final prov = await _prov(), at = '$_top/objects/${sha.substring(0, 2)}/$sha';
    final i = await prov.stat('$at$_end') ?? await prov.stat(_end.isEmpty ? '$at$cryptEnding' : at);
    if (i == null) throw const CloudError('A file of this backup is missing in the cloud.');
    await _get(prov, i, to, w);
  }
}

class _GateWire extends Wire {
  final Future<void> Function() gate;
  _GateWire({super.limits, super.onBytes, required this.gate});
  @override
  Future<void> count(int bytes) async {
    await gate();
    await super.count(bytes);
  }
}
