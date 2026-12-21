@Tags(['golden'])
library;

import 'package:fluidtransfer/app.dart';
import 'package:fluidtransfer/ui/send.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/harness.dart';

/// Screenshots of the main screens at each window shape, compared with test/goldens/.
/// Made-up device and history (see support/harness.dart). After a deliberate change:
///   flutter test --update-goldens --tags golden
void main() {
  setUpAll(setUpFakeDevice);
  tearDownAll(tearDownFakeDevice);

  for (final MapEntry(key: shape, value: size) in shapeSizes.entries) {
    group(shape.name, () {
      testWidgets('welcome', (tester) async {
        engine.settings.onboarded = false;
        addTearDown(() => engine.settings.onboarded = true);
        await pumpApp(tester, size);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${shape.name}_welcome.png'));
      });

      testWidgets('home', (tester) async {
        await pumpApp(tester, size);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${shape.name}_home.png'));
      });

      testWidgets('send to', (tester) async {
        await pumpApp(tester, size);
        shell(tester).navKeys[0].currentState!.push(MaterialPageRoute(builder: (_) => const SendToScreen()));
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${shape.name}_send_to.png'));
      });

      testWidgets('backup', (tester) async {
        await pumpApp(tester, size);
        shell(tester).select(1);
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${shape.name}_backup.png'));
      });

      testWidgets('settings', (tester) async {
        await pumpApp(tester, size);
        shell(tester).select(2);
        shell(tester).settingsDetail.value = 'look';
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/${shape.name}_settings.png'));
      });
    });
  }
}
