import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'cloud/command.dart';
import 'cloud/oauth.dart';
import 'files/apps.dart';
import 'files/drives.dart';
import 'files/hidden.dart';

Future<void> main([List<String> args = const []]) async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    if (args.firstOrNull == 'cloud') exit(await cloudCommand(args.sublist(1)));
    await engine.init();
    shellChannel.setMethodCallHandler((call) async {
      // The system calls: a drive came or went, or a sign-in in the browser is done.
      if (call.method == 'devicesChanged') DriveWatcher.deviceChanged?.call();
      if (call.method == 'link') finishSignIn(Uri.parse('${call.arguments}'));
    });
    await HiddenFolders.init();
    unawaited(HiddenFolders.clearCopies());
    unawaited(startCloud());
    runApp(const FluidApp());
    unawaited(startUpdates());
  }, (e, st) => debugPrint('FluidFiles: $e'));
}
