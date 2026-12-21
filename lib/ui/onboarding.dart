import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app.dart';
import '../core/discovery.dart';
import '../core/platform.dart';
import 'layout.dart';
import 'shell.dart';
import 'widgets.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final pal = Theme.of(context).colorScheme;
    return Screen(
      body: [
        Expanded(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              // The big logo is decoration: it shrinks on short windows and goes on very short ones.
              if (context.shape.decorations) ...[Logo(size: context.shape.short ? 64 : 112), SizedBox(height: context.shape.short ? 10 : 20)],
              const Title1('Move anything between your devices', center: true),
            ]),
          ),
        ),
        Group(children: [
          for (final (i, t) in [
            (Icons.swap_horiz_rounded, 'Phones and computers, in any direction'),
            (Icons.cloud_done_rounded, 'Backups to your own devices and drives'),
            (Icons.lock_rounded, 'No account. Your files never leave your devices.'),
          ])
            Row1(lead: Icon(i, color: pal.primary), title: t),
        ]),
      ],
      foot: [Btn('Get started', big: true, onTap: () => Navigator.of(context).push(fade(const PermsScreen())))],
    );
  }
}

class _Perm {
  final String id;
  final IconData icon;
  final String title;
  final String why;
  final String button;
  _Perm(this.id, this.icon, this.title, this.why, [this.button = 'Allow']);
}

/// Asks for what each system needs, one row at a time.
class PermsScreen extends StatefulWidget {
  final bool fromSettings;
  const PermsScreen({super.key, this.fromSettings = false});
  @override
  State<PermsScreen> createState() => _PermsScreenState();
}

class _PermsScreenState extends State<PermsScreen> with WidgetsBindingObserver {
  final Set<String> ok = {};
  final Set<String> denied = {};

  List<_Perm> get perms {
    if (Platform.isAndroid) {
      return [
        _Perm('media', Icons.photo_library_rounded, 'Photos, videos and music', 'Copy and back up your gallery'),
        _Perm('files', Icons.folder_open_rounded, 'All files', 'Pick any folder by hand, and save what arrives'),
        _Perm('notif', Icons.notifications_rounded, 'Notifications', 'Show progress while sending'),
      ];
    }
    if (Platform.isMacOS) {
      return [
        _Perm('lan', Icons.lan_rounded, 'Local network', 'Find your phone and other computers'),
        _Perm('notif', Icons.notifications_rounded, 'Notifications', 'Show when it’s done'),
        _Perm('disk', Icons.storage_rounded, 'Full Disk Access (optional)', 'Back up every folder', 'Open'),
      ];
    }
    if (Platform.isWindows) {
      return [
        _Perm('fw', Icons.shield_rounded, 'Private networks', 'If Windows Firewall asks, allow FluidTransfer on private networks so your devices can connect', 'Got it'),
      ];
    }
    return [
      _Perm('fw', Icons.shield_rounded, 'Firewall (only if you use one)', 'Allow TCP and UDP port $kPort, for example: sudo ufw allow $kPort', 'Got it'),
      _Perm('portal', Icons.folder_open_rounded, 'Folders', 'Picked with your system’s file picker. Nothing to allow now.', 'OK'),
    ];
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    if (!Platform.isAndroid) return;
    final media = await Permission.photos.isGranted || await Permission.storage.isGranted;
    final files = await Sys.hasAllFilesAccess();
    final notif = await Permission.notification.isGranted;
    if (!mounted) return;
    setState(() {
      if (media) ok.add('media');
      if (files) ok.add('files');
      if (notif) ok.add('notif');
    });
  }

  Future<void> _ask(_Perm p) async {
    var granted = true;
    switch (p.id) {
      case 'media':
        final r = await [Permission.photos, Permission.videos, Permission.audio, Permission.storage].request();
        granted = r.values.any((s) => s.isGranted || s.isLimited);
      case 'files':
        await Sys.openAllFilesSettings();
        return; // checked again when the app comes back
      case 'notif':
        granted = await engine.notifier.requestPermission();
      case 'lan':
        await engine.discovery.announce(ask: true);
      case 'disk':
        await launchUrl(Uri.parse('x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles'));
    }
    setState(() => (granted ? ok : denied).add(p.id));
  }

  Future<void> _finish() async {
    engine.settings.onboarded = true;
    await engine.save();
    if (!mounted) return;
    final pane = PaneScope.maybeOf(context);
    if (pane != null) {
      pane.onClose();
    } else if (widget.fromSettings) {
      Navigator.of(context).pop();
    } else {
      Navigator.of(context).pushAndRemoveUntil(fade(const AppShell()), (_) => false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Theme.of(context).colorScheme;
    return Screen(
      top: TopBar(title: 'A few permissions', back: widget.fromSettings || Navigator.of(context).canPop()),
      body: [
        const Lede('So FluidTransfer can find your devices and copy your files. You can change these anytime.'),
        Group(children: [
          for (final p in perms)
            Row1(
              icon: p.icon,
              title: p.title,
              subWidget: Text(denied.contains(p.id) ? 'Not allowed. Turn it on later in Settings.' : p.why, style: TextStyle(fontSize: 13, color: denied.contains(p.id) ? const Color(0xFFFFB547) : pal.onSurfaceVariant)),
              trail: ok.contains(p.id) ? Icon(Icons.check_circle_rounded, color: pal.secondary) : Btn(p.button, kind: BtnKind.tonal, small: true, onTap: () => _ask(p)),
            ),
        ]),
        if (Platform.isAndroid) const Sub('Contacts, messages and call history aren’t copied in this version.'),
      ],
      foot: [Btn('Continue', big: true, onTap: _finish)],
    );
  }
}
