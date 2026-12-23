import 'dart:convert';
import 'dart:io';

import 'package:fluidtransfer/core/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('many saves at once never clash, and the last one wins', () async {
    final dir = await Directory.systemTemp.createTemp('ft-store');
    addTearDown(() => dir.delete(recursive: true));
    final store = Store();
    await store.load(override: dir.path);
    final all = <Future<void>>[];
    for (var i = 0; i < 60; i++) {
      store.settings.deviceName = 'Laptop $i';
      all.add(store.saveSettings());
      if (i % 7 == 0) await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    await Future.wait(all);
    expect(jsonDecode(File(p.join(dir.path, 'settings.json')).readAsStringSync())['deviceName'], 'Laptop 59');
    expect(File(p.join(dir.path, 'settings.json.tmp')).existsSync(), isFalse);
    store.settings.deviceName = 'Afterwards';
    await store.saveSettings();
    expect(jsonDecode(File(p.join(dir.path, 'settings.json')).readAsStringSync())['deviceName'], 'Afterwards');
  });
}
