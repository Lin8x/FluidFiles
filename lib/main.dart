import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'app.dart';
import 'core/categories.dart' show androidStorage;
import 'core/platform.dart';
import 'cloud/command.dart';
import 'cloud/oauth.dart';
import 'core/handover.dart';
import 'files/apps.dart';
import 'files/clipboard.dart';
import 'files/drives.dart';
import 'files/hidden.dart';
import 'files/quick_key.dart';
import 'ui/window.dart';

Future<void> main([List<String> args = const []]) async {
  runZonedGuarded(() async {
    WidgetsFlutterBinding.ensureInitialized();
    if (args.firstOrNull == 'cloud') exit(await cloudCommand(args.sublist(1)));
    final asked = pathsIn(args);
    final state = p.join((await getApplicationSupportDirectory()).path, 'state');
    final door = Platform.isLinux || Platform.isWindows ? Handover(state) : null;
    // FluidFiles is open already: the folder shows there.
    final search = args.contains('--quick-search');
    if ((asked.isNotEmpty || search) && door != null && await door.give(asked, search: search, pass: Platform.environment['XDG_ACTIVATION_TOKEN'])) exit(0);
    androidStorage = await Sys.storageRoot() ?? androidStorage;
    await engine.init();
    shellChannel.setMethodCallHandler((call) async {
      // The system calls: a drive came or went, or a sign-in in the browser is done.
      if (call.method == 'devicesChanged') DriveWatcher.deviceChanged?.call();
      if (call.method == 'open') openFromOutside((call.arguments as List).cast<String>());
      if (call.method == 'link') finishSignIn(Uri.parse('${call.arguments}'));
    });
    await HiddenFolders.init();
    unawaited(HiddenFolders.clearCopies());
    unawaited(startCloud());
    await AppWindow.instance.init();
    runApp(const FluidApp());
    if (Platform.isMacOS) asked.addAll(await shellChannel.invokeListMethod<String>('opened').catchError((_) => null) ?? const []);
    if (asked.isNotEmpty) openFromOutside(asked);
    unawaited(
      door?.listen((paths, search, pass) {
        if (paths.isNotEmpty) openFromOutside(paths);
        unawaited(FileClipboard.instance.raise(pass));
        if (search) quickSearch();
      }),
    );
    if (search) quickSearch();
    QuickKey.pressed = (pass) {
      if (pass != null) unawaited(FileClipboard.instance.raise(pass));
      quickSearch();
    };
    if (engine.settings.fm['quickKey'] == true) unawaited(QuickKey.set(true));
    unawaited(startUpdates());
  }, (e, st) => debugPrint('FluidFiles: $e'));
}
