import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'package:path/path.dart' as p;

import 'cloud/service.dart';
import 'core/engine.dart';
import 'core/updates.dart';
import 'core/util.dart';
import 'cloud/power.dart' show onMetered;
import 'files/trash.dart';
import 'ui/files/controller.dart';
import 'ui/files/fm_shell.dart';
import 'ui/files/fm_theme.dart';
import 'ui/layout.dart';
import 'ui/look.dart';
import 'ui/onboarding.dart';
import 'ui/theme.dart';
import 'ui/update.dart';
import 'ui/widgets.dart';
import 'ui/window.dart';

final engine = Engine();
final cloud = CloudService();
final updates = Updates(version: kVersion);

/// Looks for new versions when the app opens (see `Updates`).
Future<void> startUpdates() {
  updates
    ..metered = onMetered
    ..busy = () {
      if (engine.current?.active ?? false) return 'Something is still being sent or received. Try again when it’s done.';
      if (engine.backingUp) return 'A backup is still running. Try again when it’s done.';
      if (_files.currentState?.ops.jobs.isNotEmpty ?? false) return 'Files are still being copied. Try again when it’s done.';
      return null;
    };
  return updates.start(settings: engine.settings, save: engine.save);
}

/// Starts syncing the cloud accounts, if there are any.
Future<void> startCloud({bool run = true}) async {
  final trash = Trash.forThisDevice(appData: p.dirname(engine.store.dir.path));
  cloud
    ..deviceName = engine.settings.deviceName
    ..toTrash = trash.trash;
  engine.cloud = cloud;
  await cloud.start(stateDir: engine.store.dir.path, store: engine.settings.cloud, save: engine.save, run: run);
}

final navKey = GlobalKey<NavigatorState>();

Route<T> fade<T>(Widget page) => PageRouteBuilder<T>(
      pageBuilder: (_, _, _) => page,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      transitionsBuilder: (_, a, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
        child: SlideTransition(position: Tween(begin: const Offset(.04, 0), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)), child: child),
      ),
    );

class FluidApp extends StatefulWidget {
  const FluidApp({super.key});
  @override
  State<FluidApp> createState() => _FluidAppState();
}

class _FluidAppState extends State<FluidApp> with WidgetsBindingObserver {
  Object? _pairShown;
  Object? _offerShown;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    engine.addListener(_onEngine);
    engine.notifier.onTap = _openCurrent;
    updates.addListener(_onUpdates);
  }

  @override
  void didChangePlatformBrightness() => setState(() {});

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) {
      engine.discovery.search();
      engine.maybeAutoBackup();
      unawaitedSafe(updates.checkIfDue());
      _onUpdates();
    }
  }

  bool _asking = false;

  /// Asks about a new version once, when nothing else is open.
  void _onUpdates() {
    final ctx = navKey.currentContext, nav = navKey.currentState;
    if (ctx == null || nav == null || !engine.settings.onboarded) return;
    if (updates.updated case final v?) {
      updates.updated = null;
      snack(ctx, 'Updated to $v', icon: Icons.verified_rounded);
    }
    if (_asking || nav.canPop() || !updates.shouldAsk) return;
    _asking = true;
    showUpdate(ctx).whenComplete(() => _asking = false);
  }

  /// A tap on a notification shows the transfers.
  void _openCurrent() {
    navKey.currentState?.popUntil((r) => r.isFirst);
    _files.currentState?.ctl.go(const Loc.app('activity'));
  }

  void _onEngine() {
    setState(() {});
    final ctx = navKey.currentContext;
    if (ctx == null) return;
    final pp = engine.pairPrompt;
    if (pp != null && _pairShown != pp) {
      _pairShown = pp;
      _showPair(ctx, pp);
    }
    final op = engine.offerPrompt;
    if (op != null && _offerShown != op) {
      _offerShown = op;
      _showOffer(ctx, op);
    }
  }

  Future<void> _showPair(BuildContext ctx, PairPrompt pp) async {
    final yes = await showSheet<bool>(ctx, dismissible: false, (c) {
      final pal = c.pal;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle('Connect ${pp.name}?'),
        const Sub('Check it shows the same number.'),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Text(pp.code, textAlign: TextAlign.center, style: TextStyle(fontSize: 46, fontWeight: FontWeight.w600, letterSpacing: 2, color: pal.ink, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
        Sub('It will be able to send files to this ${engine.kind} and back up here.'),
        const SizedBox(height: 14),
        Btn('Connect', big: true, onTap: () => Navigator.of(c).pop(true)),
        const SizedBox(height: 8),
        Btn('Not this one', kind: BtnKind.text, onTap: () => Navigator.of(c).pop(false)),
      ]);
    });
    if (!pp.answer.isCompleted) pp.answer.complete(yes == true);
    if (yes == true && ctx.mounted) snack(ctx, 'Connected to ${pp.name}', icon: Icons.link_rounded);
  }

  Future<void> _showOffer(BuildContext ctx, OfferPrompt op) async {
    final yes = await showSheet<bool>(ctx, dismissible: false, (c) {
      final enough = op.free < 0 || op.free >= op.bytes;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetTitle('${op.peerName} wants to send'),
        Sub('${op.title} · ${countText(op.files)} files · ${sizeText(op.bytes)}'),
        const SizedBox(height: 8),
        if (op.free >= 0)
          Note(
            icon: enough ? Icons.sd_card_rounded : Icons.sd_card_alert_rounded,
            kind: enough ? NoteKind.info : NoteKind.err,
            text: enough ? 'This ${engine.kind} has ${sizeText(op.free)} free. Enough room.' : 'Only ${sizeText(op.free)} free here. Not enough room for all of it.',
          ),
        Btn('Accept', big: true, onTap: () => Navigator.of(c).pop(true)),
        const SizedBox(height: 8),
        Btn('Decline', kind: BtnKind.text, onTap: () => Navigator.of(c).pop(false)),
      ]);
    });
    if (!op.answer.isCompleted) op.answer.complete(yes == true);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.from(engine.settings.theme, MediaQuery.platformBrightnessOf(context));
    return PalScope(
      pal: pal,
      child: MaterialApp(
        title: 'FluidFiles',
        debugShowCheckedModeBanner: false,
        navigatorKey: navKey,
        theme: pal.theme(),
        // Text size, interface size and the window's shape are worked out once here, for
        // every page, sheet and dialog.
        builder: (context, child) {
          final t = engine.settings.theme, mq = MediaQuery.of(context);
          final text = (mq.textScaler.scale(14) / 14 * pal.textScale).clamp(.8, 2.0);
          return MediaQuery(
            data: mq.copyWith(textScaler: TextScaler.linear(text), disableAnimations: mq.disableAnimations || t.calm),
            child: UiScale(
              scale: t.uiScale / 100,
              child: PalScope(
                pal: pal,
                child: FmTheme(
                  c: FmColors.of(t, mq.platformBrightness),
                  child: AdaptiveLayout(child: WindowFrame(child: child!)),
                ),
              ),
            ),
          );
        },
        home: engine.settings.onboarded ? homeScreen() : const WelcomeScreen(),
      ),
    );
  }
}

final _files = GlobalKey<FileManagerState>(debugLabel: 'files');

/// The first screen after setup: the file manager, on every system.
Widget homeScreen() => FileManager(key: _files);

/// Shows folders and files another app asked to open, as soon as the window is there.
void openFromOutside(List<String> paths, [int tries = 0]) {
  final w = _files.currentState;
  if (w != null) return unawaitedSafe(w.openPaths(paths));
  if (tries < 100) Timer(const Duration(milliseconds: 100), () => openFromOutside(paths, tries + 1));
}

/// Opens quick search, as soon as the window is there.
void quickSearch([int tries = 0]) {
  final w = _files.currentState;
  if (w != null) return w.palette(quick: true);
  if (tries < 100) Timer(const Duration(milliseconds: 100), () => quickSearch(tries + 1));
}

/// Rebuilds when the engine (or a transfer) changes.
class Watch extends StatelessWidget {
  final Listenable? also;
  final WidgetBuilder builder;
  const Watch({super.key, this.also, required this.builder});
  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: also == null ? engine : Listenable.merge([engine, also]), builder: (c, _) => builder(c));
}

void unawaitedSafe(Future<void> f) => unawaited(f.catchError((_) {}));
