import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'app.dart';

Future<void> main() async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    await engine.init();
    runApp(const FluidApp());
  }, (e, st) => debugPrint('FluidTransfer: $e'));
}
