import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../core/updates.dart';
import 'theme.dart';
import 'widgets.dart';

/// Saves what's open and closes the app; the update's helper opens it again.
Future<void> quitForUpdate() async {
  await engine.store.saveSettings();
  // Cloud sync writes down where it is; what was uploading goes on after the restart.
  if (cloud.started) await cloud.stop().timeout(const Duration(seconds: 5), onTimeout: () {}).catchError((_) {});
  exit(0);
}

void openReleasePage() => unawaited(launchUrl(Uri.parse(updates.release?.page ?? releasesPage), mode: LaunchMode.externalApplication));

/// "Update available": what's new, then the download, then the restart, in one window. Closing
/// it while it downloads lets the download go on; Settings › About and updates has the rest.
Future<void> showUpdate(BuildContext context) async {
  await showSheet<void>(context, (c) => const UpdateSheet());
  // Closed without updating: don't ask about this version again.
  if (updates.release != null) await updates.later();
}

class UpdateSheet extends StatefulWidget {
  const UpdateSheet({super.key});
  @override
  State<UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<UpdateSheet> {
  late final _life = AppLifecycleListener(onResume: _back);

  @override
  void initState() {
    super.initState();
    _life;
  }

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  /// Back from Android's settings: goes on by itself if installing is allowed now.
  Future<void> _back() async {
    if (updates.stage == UpdateStage.permission && await updates.install.allowed() && mounted && updates.stage == UpdateStage.permission) await _go();
  }

  Future<void> _go() async {
    if (!updates.canInstall) {
      openReleasePage();
      Navigator.of(context).pop();
      return;
    }
    final ready = updates.stage == UpdateStage.ready || updates.stage == UpdateStage.permission || await updates.download();
    // Only while this window is open: nobody likes an app that closes out of nowhere.
    if (ready && mounted) await updates.installNow(quitForUpdate);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      final pal = context.pal, r = updates.release, v = r?.version ?? '';
      void close() => Navigator.of(context).pop();
      final (title, body, buttons) = switch (updates.stage) {
        UpdateStage.downloading => (
          'Updating to $v',
          [
            Sub(updates.progress == 0 ? 'Starting the download…' : 'Downloading… ${(updates.progress * 100).round()}%'),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: updates.progress == 0 ? null : updates.progress, minHeight: 6, backgroundColor: pal.s2, color: pal.p, semanticsLabel: 'Download'),
            ),
          ],
          [Btn('Cancel', kind: BtnKind.text, onTap: updates.cancel)],
        ),
        UpdateStage.installing => (
          'Installing $v',
          [
            Sub(updates.install.kind == InstallKind.deb ? 'Your system asks for your password. Then FluidFiles closes and opens again.' : 'FluidFiles closes and opens again by itself.'),
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, backgroundColor: pal.s2, color: pal.p, semanticsLabel: 'Installing')),
          ],
          const <Widget>[],
        ),
        UpdateStage.permission => (
          'Allow FluidFiles to install updates',
          const [Sub('Android asks once. Turn on “Allow from this source”, come back here, and it goes on by itself.')],
          [Btn('Install', big: true, onTap: _go), const SizedBox(height: 8), Btn('Later', kind: BtnKind.text, onTap: close)],
        ),
        UpdateStage.failed => (
          'Couldn’t update',
          [Sub(updates.error ?? '')],
          [
            Btn('Try again', big: true, onTap: r == null ? updates.check : _go),
            const SizedBox(height: 8),
            Btn('Open the download page', kind: BtnKind.text, onTap: openReleasePage),
          ],
        ),
        UpdateStage.available || UpdateStage.ready => (
          'Update available',
          [
            Sub('FluidFiles $v is out. You have ${updates.version}.'),
            if (r!.notes.isNotEmpty) ...[
              const H3('What’s new'),
              for (final n in r.notes.take(5))
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('•  ', style: TextStyle(fontSize: 13.5, height: 1.4, color: pal.mut)),
                    Expanded(child: Text(n, maxLines: 3, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13.5, height: 1.4, color: pal.ink))),
                  ]),
                ),
              if (r.notes.length > 5) Align(alignment: Alignment.centerLeft, child: LinkBtn('See everything that’s new', onTap: openReleasePage)),
            ],
            const SizedBox(height: 6),
            if (updates.error case final e?)
              Note(icon: Icons.hourglass_bottom_rounded, kind: NoteKind.warn, text: e)
            else
              Sub(switch (updates.install.kind) {
                InstallKind.none => 'This copy can’t update itself, so the download page opens.',
                InstallKind.android => 'It’s downloaded and checked first. Then Android asks you to confirm.',
                _ => 'It’s downloaded and checked first. Then FluidFiles closes and opens again by itself.',
              }),
          ],
          [
            Btn(!updates.canInstall ? 'Open the download page' : updates.stage == UpdateStage.available ? 'Update' : Platform.isAndroid ? 'Install' : 'Restart and update', big: true, onTap: _go),
            const SizedBox(height: 8),
            Btn('Later', kind: BtnKind.text, onTap: close),
          ],
        ),
        UpdateStage.idle || UpdateStage.checking => ('Checking for updates', const [Center(child: Pill('Checking…', spinner: true))], const <Widget>[]),
        UpdateStage.latest => ('Up to date', const [Sub('You have the latest version.')], [Btn('Done', big: true, onTap: close)]),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [SheetTitle(title), ...body, if (buttons.isNotEmpty) const SizedBox(height: 16), ...buttons],
      );
    },
  );
}

/// The state of updates in Settings › About and updates.
class UpdateStatus extends StatelessWidget {
  const UpdateStatus({super.key});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) {
      final v = updates.release?.version ?? '';
      void open() => showUpdate(context);
      return switch (updates.stage) {
        UpdateStage.checking => const Pill('Checking…', spinner: true),
        UpdateStage.latest => Note(icon: Icons.verified_rounded, kind: NoteKind.ok, text: 'You have the latest version.', action: 'Check again', onAction: updates.check),
        UpdateStage.available => Note(icon: Icons.system_update_rounded, title: 'Version $v is out', text: updates.release?.notes.firstOrNull ?? 'See what’s new.', action: 'Update', onAction: open),
        UpdateStage.ready || UpdateStage.permission => Note(icon: Icons.system_update_rounded, title: 'Version $v is ready', text: 'It’s downloaded and checked.', action: Platform.isAndroid ? 'Install' : 'Restart and update', onAction: open),
        UpdateStage.downloading => Note(icon: Icons.downloading_rounded, title: 'Downloading version $v', text: '${(updates.progress * 100).round()}%', action: 'Show', onAction: open),
        UpdateStage.installing => Pill('Installing $v…', spinner: true),
        UpdateStage.failed => Note(icon: Icons.cloud_off_rounded, kind: NoteKind.warn, text: updates.error ?? '', action: 'Try again', onAction: updates.release == null ? updates.check : open),
        UpdateStage.idle when updates.notUpdated != null => Note(icon: Icons.info_rounded, kind: NoteKind.warn, text: 'Version ${updates.notUpdated} wasn’t installed. You still have ${updates.version}.', action: 'Try again', onAction: updates.check),
        UpdateStage.idle => Btn('Check for updates', kind: BtnKind.tonal, onTap: updates.check),
      };
    },
  );
}
