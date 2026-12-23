import 'package:material_ui/material_ui.dart';

import '../../cloud/service.dart' show CloudState;
import '../../core/util.dart';
import '../../files/item.dart';
import '../../files/status.dart';
import 'fm_cloud.dart' show cloudLook;
import 'fm_theme.dart';

/// Backup and encryption state for every file shown, for the Status column, icon badges,
/// the Details pane and the status bar.
class FmStatus extends InheritedWidget {
  final BackupScope? backup;
  final EncryptionService encryption;
  final bool showBackup, showLock;

  /// How a file of a cloud folder stands; null elsewhere. [cloudTick] changes when any does.
  final CloudState? Function(String path)? cloud;
  final int cloudTick;
  const FmStatus({super.key, required this.backup, required this.encryption, required this.showBackup, required this.showLock, this.cloud, this.cloudTick = 0, required super.child});

  static FmStatus? of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FmStatus>();

  BackupState? backupOf(FsItem it) => showBackup ? backup?.stateOf(it) : null;
  Lock? lockOf(FsItem it) => showLock ? encryption.stateOf(it.path) : null;

  CloudState? cloudOf(FsItem it) => it.archive != null ? null : cloud?.call(it.path);

  @override
  bool updateShouldNotify(FmStatus old) =>
      old.cloudTick != cloudTick ||
      old.backup?.last != backup?.last ||
      old.backup?.running != backup?.running ||
      old.backup?.roots.length != backup?.roots.length ||
      old.showBackup != showBackup ||
      old.showLock != showLock ||
      old.encryption != encryption;
}

/// The icon for a backup state: a quiet grey cloud when backed up, blue while backing up,
/// amber only when the backup is old (draft 12).
(IconData, Color) backupLook(BackupState s, FmColors c) => switch (s) {
  BackupState.ok => (Icons.cloud_done_outlined, c.mut),
  BackupState.sync => (Icons.sync_rounded, c.acc),
  BackupState.old => (Icons.cloud_outlined, c.warn),
  BackupState.none => (Icons.cloud_off_outlined, c.faint),
};

(IconData, String) lockLook(Lock s) => switch (s) {
  Lock.locked => (Icons.lock_rounded, 'Locked'),
  Lock.unlocked => (Icons.lock_open_rounded, 'Unlocked'),
};

/// A small mark after the name in lists: online-only, or on its way.
class CloudMark extends StatelessWidget {
  final FsItem item;
  final bool onSelection;
  const CloudMark(this.item, {super.key, this.onSelection = false});
  @override
  Widget build(BuildContext context) {
    final s = FmStatus.of(context)?.cloudOf(item);
    if (s == null || s == CloudState.local) return const SizedBox.shrink();
    final (icon, color) = cloudLook(s, context.fm);
    return Padding(
      padding: const EdgeInsets.only(left: 5),
      child: Tooltip(message: s.label, child: Icon(icon, size: 14, color: onSelection ? Colors.white : color, semanticLabel: s.label)),
    );
  }
}

/// The Status column: icons, and words when there's room.
class StatusCell extends StatelessWidget {
  final FsItem item;
  final bool onSelection;
  final bool words;
  const StatusCell({super.key, required this.item, this.onSelection = false, this.words = true});

  @override
  Widget build(BuildContext context) {
    final st = FmStatus.of(context);
    if (st == null) return const SizedBox.shrink();
    final c = context.fm;
    final b = st.backupOf(item);
    final l = st.lockOf(item), cl = st.cloudOf(item);
    if (b == null && l == null && cl == null) return const SizedBox.shrink();
    final kids = <Widget>[];
    String? word;
    if (cl != null) {
      final (icon, color) = cloudLook(cl, c);
      kids.add(_Spin(on: cl == CloudState.busy, child: Icon(icon, size: 15, color: onSelection ? Colors.white : color, semanticLabel: cl.label)));
      word = cl == CloudState.local ? null : cl.label;
    }
    if (l != null) {
      final (icon, label) = lockLook(l);
      kids.add(Icon(icon, size: 15, color: onSelection ? Colors.white : c.ink, semanticLabel: label));
      word ??= label;
    }
    if (b != null) {
      final (icon, color) = backupLook(b, c);
      kids.add(
        _Spin(
          on: b == BackupState.sync,
          child: Icon(icon, size: 15, color: onSelection ? Colors.white : color, semanticLabel: b.label),
        ),
      );
      // Quiet: only a backup in progress or an old one is spelled out.
      word ??= b == BackupState.sync || b == BackupState.old ? b.label : null;
    }
    final icons = [for (final k in kids) Padding(padding: const EdgeInsets.only(right: 4), child: k)];
    return Tooltip(
      message: [if (cl != null) cl.label, if (l != null) lockLook(l).$2, if (b != null) b.label].join(' · '),
      child: words && word != null
          ? Row(
              children: [
                ...icons,
                Flexible(
                  child: Text(
                    word,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: onSelection ? Colors.white.withValues(alpha: .82) : c.mut),
                  ),
                ),
              ],
            )
          // A narrow column: the icons shrink rather than overflow.
          : Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(mainAxisSize: MainAxisSize.min, children: icons),
              ),
            ),
    );
  }
}

/// Small round badges on big icons (icons view, gallery, Details pane): never on Details rows.
class StatusBadges extends StatelessWidget {
  final FsItem item;
  final double size; // of the icon they sit on
  const StatusBadges({super.key, required this.item, required this.size});

  @override
  Widget build(BuildContext context) {
    final st = FmStatus.of(context);
    if (st == null) return const SizedBox.shrink();
    final c = context.fm;
    final b = st.backupOf(item);
    final l = st.lockOf(item), cl = st.cloudOf(item);
    final d = size >= 96 ? 22.0 : 18.0;
    Widget badge(IconData icon, Color color, String label, {bool spin = false}) => Container(
      width: d,
      height: d,
      margin: const EdgeInsets.only(left: 3),
      decoration: BoxDecoration(
        color: c.bg,
        shape: BoxShape.circle,
        boxShadow: const [BoxShadow(color: Color(0x59000000), blurRadius: 3, offset: Offset(0, 1))],
      ),
      child: _Spin(
        on: spin,
        child: Icon(icon, size: d * .7, color: color, semanticLabel: label),
      ),
    );
    final kids = [
      if (cl != null) badge(cloudLook(cl, c).$1, cloudLook(cl, c).$2, cl.label, spin: cl == CloudState.busy),
      if (l != null) badge(lockLook(l).$1, l == Lock.locked ? c.ink : c.faint, lockLook(l).$2),
      // Only what needs attention: an old backup, or one running now.
      if (b == BackupState.old || b == BackupState.sync) badge(backupLook(b!, c).$1, backupLook(b, c).$2, b.label, spin: b == BackupState.sync),
    ];
    if (kids.isEmpty) return const SizedBox.shrink();
    return Row(mainAxisSize: MainAxisSize.min, children: kids);
  }
}

/// The Details pane's Status rows.
List<(String, Widget)> statusRows(BuildContext context, FsItem it, {DateTime? lastBackup}) {
  final st = FmStatus.of(context);
  if (st == null) return const [];
  final c = context.fm;
  final b = st.backupOf(it);
  final l = st.lockOf(it);
  Widget line(IconData icon, Color color, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 13, color: color),
      const SizedBox(width: 4),
      Flexible(
        child: Text(
          text,
          textAlign: TextAlign.right,
          style: TextStyle(fontSize: 12, color: c.ink),
        ),
      ),
    ],
  );
  final cl = st.cloudOf(it);
  return [
    if (cl != null) ('Cloud', line(cloudLook(cl, c).$1, cloudLook(cl, c).$2, cl.label)),
    if (b != null)
      ('Backup', line(backupLook(b, c).$1, backupLook(b, c).$2, b == BackupState.ok || b == BackupState.old ? '${b.label}${lastBackup != null ? ' · ${agoText(lastBackup)}' : ''}' : b.label)),
    if (l != null) ('Encrypted', line(lockLook(l).$1, c.ink, lockLook(l).$2)),
  ];
}

class _Spin extends StatefulWidget {
  final bool on;
  final Widget child;
  const _Spin({required this.on, required this.child});
  @override
  State<_Spin> createState() => _SpinState();
}

class _SpinState extends State<_Spin> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(_Spin old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final reduce = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations;
    if (widget.on && !reduce) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.on ? RotationTransition(turns: _c, child: widget.child) : widget.child;
}
