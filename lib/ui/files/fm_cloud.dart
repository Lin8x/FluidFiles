import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../app.dart';
import '../../cloud/oauth.dart';
import '../../cloud/power.dart';
import '../../cloud/rclone.dart';
import '../../cloud/s3.dart';
import '../../cloud/service.dart';
import '../../cloud/sftp.dart';
import '../../cloud/webdav.dart';
import '../../core/transfer.dart';
import '../../core/util.dart';
import '../../files/kinds.dart';
import '../backup.dart';
import '../layout.dart';
import '../settings.dart' show SetPage;
import '../widgets.dart' show Group, Row1, SelectBtn, SettingRow, Sub;
import '../../files/trash.dart';
import 'fm_apps.dart';
import 'fm_theme.dart';
import 'fm_widgets.dart';

/// The service's mark: its letter on its colour.
class CloudTile extends StatelessWidget {
  final CloudKind kind;
  final double size;
  const CloudTile(this.kind, {super.key, this.size = 18});
  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: BoxDecoration(color: Color(kind.color), borderRadius: BorderRadius.circular(size * .27)),
      child: Center(
        child: MediaQuery.withNoTextScaling(
          child: Text(kind.letter, style: TextStyle(fontSize: size * (kind.letter.length > 1 ? .42 : .55), height: 1, fontWeight: FontWeight.w700, color: Colors.white)),
        ),
      ),
    ),
  );
}

class _IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const _IconTile(this.icon, this.color, {this.size = 34});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(size * .27)),
    child: Icon(icon, size: size * .58, color: Colors.white),
  );
}

(IconData, Color) cloudLook(CloudState s, FmColors c) => switch (s) {
  CloudState.online => (Icons.cloud_outlined, c.mut),
  CloudState.local => (Icons.check_circle_outline_rounded, c.mut),
  CloudState.pinned => (Icons.check_circle_rounded, c.ok),
  CloudState.busy => (Icons.sync_rounded, c.acc),
  CloudState.waiting => (Icons.cloud_upload_outlined, c.acc),
};

/// "about 4 min": how long [bytes] take at [speed].
String etaText(int bytes, int speed) {
  if (speed <= 0) return '';
  final s = bytes / speed;
  return s < 60 ? 'less than a minute' : s < 3600 ? 'about ${(s / 60).round()} min' : 'about ${(s / 3600).toStringAsFixed(1)} h';
}

/// What goes up or down right now, backups included.
class UploadSum {
  final int live, stuck, left, speed;
  final double fraction;
  final bool paused;
  const UploadSum._(this.live, this.stuck, this.left, this.speed, this.fraction, this.paused);

  static Transfer? get backup => switch (engine.current) {
    final t? when t.active && t.outgoing && t.kind == 'backup' => t,
    _ => null,
  };

  static UploadSum now() {
    final b = backup, live = cloud.live.toList();
    final n = live.length + (b == null ? 0 : 1);
    final part = n == 0 ? 1.0 : (live.fold(0.0, (a, j) => a + j.fraction) + (b?.fraction ?? 0)) / n;
    return UploadSum._(n, cloud.stuck.length, cloud.left + (b == null ? 0 : b.total - b.done), cloud.speed + (b == null || b.link == 'folder' && b.peerId.startsWith('cloud:') ? 0 : b.rate.round()), part, cloud.started && cloud.settings.paused);
  }

  String get title => live == 0
      ? stuck > 0
            ? '$stuck ${stuck == 1 ? 'needs' : 'need'} you'
            : 'Everything is up to date'
      : paused && backup == null
      ? 'Paused · $live waiting'
      : 'Syncing $live · ${fileSize(left)} left';
}

/// The cloud button: turns blue with a bar while something uploads.
class CloudButton extends StatelessWidget {
  final VoidCallback onTap;
  const CloudButton({super.key, required this.onTap});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([cloud, engine, engine.current]),
    builder: (context, _) {
      final c = context.fm, u = UploadSum.now(), live = u.live > 0 && !u.paused;
      return Stack(
        alignment: Alignment.center,
        children: [
          TbButton(
            icon: u.live > 0
                ? (u.paused ? Icons.pause_circle_outline_rounded : Icons.cloud_sync_rounded)
                : u.stuck > 0 || cloud.accounts.any((a) => cloud.syncOf(a.id)?.problem?.signIn ?? false)
                ? Icons.sync_problem_rounded
                : Icons.cloud_done_outlined,
            tooltip: 'Cloud and backup: ${u.title}',
            onTap: onTap,
          ),
          if (live)
            Positioned(
              left: 7,
              right: 7,
              bottom: 2,
              child: IgnorePointer(child: LinearProgressIndicator(value: u.fraction, minHeight: 2, color: c.acc, backgroundColor: c.line)),
            ),
          if (u.stuck > 0) Positioned(right: 6, top: 6, child: IgnorePointer(child: Container(width: 7, height: 7, decoration: BoxDecoration(color: c.warn, shape: BoxShape.circle)))),
        ],
      );
    },
  );
}

class _Bar extends StatelessWidget {
  final double value;
  final double height;
  final bool full; // storage: red when it's nearly full
  const _Bar(this.value, {this.height = 3, this.full = false});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return ClipRRect(
      borderRadius: BorderRadius.circular(height / 2),
      child: LinearProgressIndicator(value: value.clamp(0, 1), minHeight: height, backgroundColor: c.line, color: full && value > .9 ? c.err : c.acc),
    );
  }
}

/// One line of the queue.
class _Line extends StatelessWidget {
  final Widget lead;
  final String title, sub;
  final bool bad;
  final double? bar;
  final List<Widget> actions;
  final List<MenuSpec> menu;
  const _Line({required this.lead, required this.title, required this.sub, this.bad = false, this.bar, this.actions = const [], this.menu = const []});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          lead,
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.ink)),
                Text(sub, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: bad ? c.warn : c.mut)),
                if (bar != null) Padding(padding: const EdgeInsets.only(top: 5), child: _Bar(bar!)),
              ],
            ),
          ),
          const SizedBox(width: 4),
          ...actions,
          if (menu.isNotEmpty)
            Builder(
              builder: (context) => TbButton(
                icon: Icons.more_vert_rounded,
                tooltip: 'More for “$title”',
                onTap: () {
                  final box = context.findRenderObject() as RenderBox;
                  showFmMenu(context, box.localToGlobal(Offset(0, box.size.height)), menu);
                },
              ),
            ),
        ],
      ),
    );
  }
}

class JobRow extends StatelessWidget {
  final CloudJob job;

  /// In the flyout there's only the one button that matters.
  final bool small;
  final void Function(CloudJob j) onShow;
  const JobRow(this.job, {super.key, this.small = false, required this.onShow});
  @override
  Widget build(BuildContext context) {
    final j = job, a = cloud.account(j.account);
    if (a == null) return const SizedBox.shrink();
    final compact = context.fit.compact;
    final folder = j.rel.contains('/') ? j.rel.substring(0, j.rel.lastIndexOf('/')) : null;
    final where = j.up ? '${folder == null ? '' : '$folder to '}${a.name} · ${a.email}' : 'From ${a.name} · ${a.email}';
    final state = switch (j.state) {
      JobState.running => '${(j.fraction * 100).floor()}% of ${fileSize(j.size)}',
      JobState.waiting => '${cloud.holdOf(j) ?? j.why ?? 'Waiting'} · ${fileSize(j.size)}',
      JobState.paused => 'Paused · ${fileSize(j.size)}',
      JobState.failed || JobState.asking => j.why ?? 'It didn’t work',
      JobState.done => '${j.up ? 'Uploaded' : 'Downloaded'} ${agoText(j.when ?? DateTime.now())}',
    };
    TbButton b(IconData i, String tip, VoidCallback f) => TbButton(icon: i, tooltip: tip, onTap: f);
    final menu = [
      if (j.state == JobState.asking) ...[
        MenuSpec('Keep both', icon: Icons.file_copy_outlined, onTap: () => cloud.retry(j, ConflictRule.both)),
        MenuSpec('Keep this device’s', icon: Icons.computer_rounded, onTap: () => cloud.retry(j, ConflictRule.local)),
        MenuSpec('Keep the cloud’s', icon: Icons.cloud_outlined, onTap: () => cloud.retry(j, ConflictRule.cloud)),
      ],
      if (j.live && j.state != JobState.running) MenuSpec(j.up ? 'Upload next' : 'Download next', icon: Icons.vertical_align_top_rounded, onTap: () => cloud.next(j)),
      MenuSpec('Show in its folder', icon: Icons.folder_open_rounded, onTap: () => onShow(j)),
      if (j.state != JobState.done) MenuSpec('Cancel', icon: Icons.close_rounded, onTap: () => cloud.cancel(j)),
    ];
    return _Line(
      lead: CloudTile(a.kind, size: small ? 20 : 26),
      title: j.name,
      sub: '$where · $state',
      bad: j.state == JobState.failed || j.state == JobState.asking,
      bar: j.state == JobState.running || j.state == JobState.paused && j.bytes > 0 ? j.fraction : null,
      actions: [
        if (j.state == JobState.running || j.state == JobState.waiting) b(Icons.pause_rounded, 'Pause', () => cloud.pause(j)),
        if (j.state == JobState.paused) b(Icons.play_arrow_rounded, 'Resume', () => cloud.resume(j)),
        if (j.state == JobState.failed) b(Icons.refresh_rounded, 'Try again', () => cloud.retry(j)),
        if (!small && !compact) ...[
          if (j.state == JobState.waiting || j.state == JobState.paused) b(Icons.vertical_align_top_rounded, 'This one next', () => cloud.next(j)),
          if (j.live) b(Icons.close_rounded, 'Cancel', () => cloud.cancel(j)),
          if (j.state == JobState.done) b(Icons.folder_open_rounded, 'Show in its folder', () => onShow(j)),
        ],
      ],
      menu: small ? (j.state == JobState.asking ? menu : const []) : compact || j.state == JobState.asking || j.state == JobState.failed ? menu : const [],
    );
  }
}

/// The backup that's running, as a line of the queue.
class _BackupLine extends StatelessWidget {
  final Transfer t;
  const _BackupLine(this.t);
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: t,
    builder: (context, _) => _Line(
      lead: _IconTile(Icons.backup_rounded, const Color(0xFF2FA36B), size: 26),
      title: 'Backup',
      sub: 'To ${t.peerName} · ${t.status == TxStatus.preparing ? 'Looking for changes' : t.paused ? 'Paused at ${t.percent}%' : '${t.percent}% of ${fileSize(t.total)}'}',
      bar: t.fraction,
      actions: [
        if (t.status == TxStatus.sending || t.paused) TbButton(icon: t.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: t.paused ? 'Resume' : 'Pause', onTap: t.paused ? t.resume : t.pause),
        TbButton(icon: Icons.close_rounded, tooltip: 'Cancel', onTap: () => engine.cancel(t)),
      ],
    ),
  );
}

const _order = {JobState.running: 0, JobState.asking: 1, JobState.failed: 2, JobState.paused: 3, JobState.waiting: 4, JobState.done: 5};
List<CloudJob> _sorted(Iterable<CloudJob> l) => [
  for (final s in JobState.values.toList()..sort((a, b) => _order[a]! - _order[b]!))
    ...(s == JobState.done ? l.where((j) => j.state == s).toList().reversed : l.where((j) => j.state == s)),
];

/// What the cloud button opens: how it's going, how full the accounts are, the first uploads.
class CloudFlyout extends StatelessWidget {
  final VoidCallback onAll, onSettings;
  final void Function(CloudAccount a) onAccount;
  final void Function(CloudJob j) onShow;
  const CloudFlyout({super.key, required this.onAll, required this.onSettings, required this.onAccount, required this.onShow});
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([cloud, engine, engine.current]),
    builder: (context, _) {
      final c = context.fm, u = UploadSum.now(), b = UploadSum.backup;
      final eta = u.paused ? '' : etaText(u.left, u.speed);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(u.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                    if (u.live > 0 && eta.isNotEmpty) Text('Done in $eta', style: TextStyle(fontSize: 13, color: c.mut)),
                  ],
                ),
              ),
              if (cloud.accounts.isNotEmpty)
                TbButton(icon: u.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, tooltip: u.paused ? 'Resume all' : 'Pause all', onTap: () => cloud.pauseAll(!u.paused)),
              TbButton(icon: Icons.tune_rounded, tooltip: 'Upload settings', onTap: onSettings),
            ],
          ),
          for (final a in cloud.accounts)
            InkWell(
              borderRadius: BorderRadius.circular(7),
              onTap: () => onAccount(a),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                child: Row(
                  children: [
                    CloudTile(a.kind, size: 20),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${a.name} · ${a.email}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.ink)),
                          if (a.used != null && a.total != null && a.total! > 0) ...[const SizedBox(height: 3), _Bar(a.used! / a.total!, full: true)],
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(_room(a, short: true), style: TextStyle(fontSize: 12.5, color: c.mut)),
                  ],
                ),
              ),
            ),
          Divider(height: 9, color: c.line),
          if (b != null) _BackupLine(b),
          for (final j in _sorted(cloud.jobs).take(6)) JobRow(j, small: true, onShow: onShow),
          if (b == null && cloud.jobs.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: Text(cloud.accounts.isEmpty ? 'Add a cloud account or set up a backup, and it shows here.' : 'New and changed files upload on their own.', style: TextStyle(fontSize: 14, color: c.mut)),
            ),
          Align(
            alignment: Alignment.center,
            child: TextButton(
              onPressed: onAll,
              child: Text(cloud.accounts.isEmpty ? 'Open Cloud and backup' : 'See all uploads', style: TextStyle(fontSize: 14, color: c.acc)),
            ),
          ),
        ],
      );
    },
  );
}

String _room(CloudAccount a, {bool short = false}) => a.used == null
    ? ''
    : a.total == null || a.total! <= 0
    ? '${fileSize(a.used!)} used'
    : short
    ? '${(a.used! / a.total! * 100).round()}%'
    : '${fileSize(a.used!)} of ${fileSize(a.total!)}';

/// A row of a list that opens something.
class _Open extends StatelessWidget {
  final Widget lead;
  final String title;
  final String? sub, end;
  final bool warn;
  final double? bar;
  final VoidCallback onTap;
  const _Open({required this.lead, required this.title, this.sub, this.end, this.warn = false, this.bar, required this.onTap});
  @override
  Widget build(BuildContext context) {
    final c = context.fm;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: LayoutBuilder(
          builder: (context, box) {
            final beside = box.maxWidth > context.tall(420);
            final room = [
              if (bar != null) _Bar(bar!, height: 4, full: true),
              if (end != null && end!.isNotEmpty) Text(end!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: c.mut)),
            ];
            return Row(
              children: [
                lead,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.ink)),
                      if (sub != null) Text(sub!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 13, color: warn ? c.warn : c.mut)),
                      if (!beside && room.isNotEmpty) ...[const SizedBox(height: 5), ...room],
                    ],
                  ),
                ),
                if (beside && room.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: SizedBox(width: context.tall(130), child: Column(crossAxisAlignment: CrossAxisAlignment.end, spacing: 4, children: room)),
                  ),
                const SizedBox(width: 6),
                Icon(Icons.chevron_right_rounded, size: 20, color: c.faint),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// Cloud and backup: how it's going, the accounts, the queue, the backups. An account, the
/// backup and the settings open on a page of their own; [view] says which.
class CloudPage extends StatefulWidget {
  /// null, `set`, `plan`, or `acct:` and its id.
  final ValueNotifier<String?> view;
  final GlobalKey<NavigatorState> navKey;
  final void Function(String dir) onOpen;
  final void Function(CloudJob j) onShow;
  final void Function(String text, {bool error}) say;
  const CloudPage({super.key, required this.view, required this.navKey, required this.onOpen, required this.onShow, required this.say});
  @override
  State<CloudPage> createState() => _CloudPageState();
}

class _CloudPageState extends State<CloudPage> {
  bool showDone = false;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([cloud, engine, widget.view, engine.current]),
    builder: (context, _) {
      final v = widget.view.value;
      if (v == 'plan') return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_back(), Expanded(child: HostedScreen(navKey: widget.navKey, root: const BackupScreen()))]);
      if (v == 'set') return _sub('Upload settings', [_settings()]);
      final a = v != null && v.startsWith('acct:') ? cloud.account(v.substring(5)) : null;
      if (a != null) return _sub(a.nick.isEmpty ? a.kind.label : '${a.nick} · ${a.kind.short}', [_Account(a, key: ValueKey(a.id), onOpen: () => widget.onOpen(a.root), say: widget.say, onGone: () => widget.view.value = null)]);
      return FmPage(title: 'Cloud and backup', maxWidth: 820, children: _hub(context));
    },
  );

  Widget _back() => Padding(
    padding: EdgeInsets.fromLTRB(context.fit.compact ? 6 : 12, 8, 12, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        onPressed: () => widget.view.value = null,
        icon: Icon(Icons.arrow_back_rounded, size: 20, color: context.fm.acc),
        label: Text('Cloud and backup', style: TextStyle(fontSize: 15, color: context.fm.acc)),
      ),
    ),
  );

  Widget _sub(String title, List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _back(),
      Expanded(child: FmPage(title: title, maxWidth: 720, children: children)),
    ],
  );

  List<Widget> _hub(BuildContext context) {
    final c = context.fm, u = UploadSum.now(), b = UploadSum.backup, s = engine.settings;
    final eta = etaText(u.left, u.speed);
    final done = cloud.jobs.where((j) => j.state == JobState.done).length;
    final rows = _sorted(cloud.jobs.where((j) => showDone || j.state != JobState.done));
    final backup = s.feature('backup'), accounts = s.feature('cloud');
    final trouble = [for (final a in cloud.accounts) if (cloud.syncOf(a.id) case final x? when x.held.isNotEmpty) (a, x)];
    Widget link(String t, VoidCallback f) => TextButton(onPressed: f, child: Text(t, style: TextStyle(fontSize: 14, color: c.acc)));
    return [
      FmCard(
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth > context.tall(420);
            final btn = u.live > 0 || u.paused
                ? FmBtn(u.paused ? 'Resume' : 'Pause', icon: u.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, onTap: () => cloud.pauseAll(!u.paused))
                : cloud.accounts.isNotEmpty
                ? FmBtn('Sync now', icon: Icons.sync_rounded, onTap: () => unawaited(cloud.syncNow()))
                : null;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(width: 42, height: 42, child: CircularProgressIndicator(value: u.fraction, strokeWidth: 3, backgroundColor: c.line, color: u.live > 0 ? c.acc : c.ok)),
                          Icon(u.live > 0 ? Icons.cloud_upload_rounded : Icons.cloud_done_rounded, size: 22, color: u.live > 0 ? c.acc : c.ok),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(u.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600, color: c.ink)),
                          Text(
                            cloud.waitingFor ??
                                (u.live > 0 && !u.paused
                                    ? u.speed > 0
                                          ? '${fileSize(u.speed)}/s · done in $eta'
                                          : 'Starting…'
                                    : cloud.accounts.isEmpty && s.backupPlaces.isEmpty
                                    ? 'Add a cloud account or set up a backup below.'
                                    : 'New and changed files upload on their own.'),
                            style: TextStyle(fontSize: 14, color: c.mut),
                          ),
                        ],
                      ),
                    ),
                    if (wide && btn != null) ...[const SizedBox(width: 10), btn],
                  ],
                ),
                if (!wide && btn != null) Padding(padding: const EdgeInsets.only(top: 10), child: Align(alignment: Alignment.centerLeft, child: btn)),
              ],
            );
          },
        ),
      ),
      for (final (a, x) in trouble) ...[const SizedBox(height: 10), _Held(a, x)],
      if (accounts) ...[
        const PageHead('Accounts'),
        FmCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (final a in cloud.accounts)
                _Open(
                  lead: CloudTile(a.kind, size: 34),
                  title: a.nick.isEmpty ? a.kind.short : '${a.nick} · ${a.kind.short}',
                  sub: [a.email, ?cloud.syncOf(a.id)?.problem?.message ?? (a.paused ? 'Paused' : null)].join(' · '),
                  warn: cloud.syncOf(a.id)?.problem != null,
                  bar: a.used != null && a.total != null && a.total! > 0 ? a.used! / a.total! : null,
                  end: _room(a),
                  onTap: () => widget.view.value = 'acct:${a.id}',
                ),
              _Open(lead: _IconTile(Icons.add_rounded, c.mut), title: 'Add account', sub: 'Nextcloud, WebDAV, S3, SFTP and more', onTap: () => showAddAccount(context, say: widget.say)),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const PageHead('Uploads'),
              Wrap(
                children: [
                  if (cloud.jobs.any((j) => j.state == JobState.failed)) link('Retry failed', cloud.retryAll),
                  if (done > 0) link(showDone ? 'Hide finished' : 'Show finished ($done)', () => setState(() => showDone = !showDone)),
                  if (done > 0 && showDone) link('Clear', cloud.clearDone),
                ],
              ),
            ],
          ),
        ),
      ] else
        const PageHead('Uploads'),
      FmCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            if (b != null) _BackupLine(b),
            // Thousands may wait after adding a big folder; the first ones say enough.
            for (final j in rows.take(200)) JobRow(j, key: ValueKey(j.id), onShow: widget.onShow),
            if (rows.length > 200) Padding(padding: const EdgeInsets.all(10), child: PageText('and ${rows.length - 200} more')),
            if (b == null && rows.isEmpty)
              Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(Icons.cloud_done_outlined, size: 20, color: c.mut),
                    const SizedBox(width: 10),
                    const Expanded(child: PageText('Nothing is uploading.')),
                  ],
                ),
              ),
          ],
        ),
      ),
      if (backup) ...[
        const PageHead('Backup'),
        FmCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              if (s.backupPlaces.isNotEmpty)
                _Open(
                  lead: _IconTile(Icons.backup_rounded, s.lastBackupError != null ? c.warn : const Color(0xFF2FA36B)),
                  title: 'This ${engine.kind}',
                  sub: b != null
                      ? 'Backing up… ${b.percent}%'
                      : s.lastBackupError != null
                      ? 'The last backup didn’t finish. ${s.lastBackupError}'
                      : '${s.lastBackup == null ? 'Not backed up yet' : 'Backed up ${agoText(s.lastBackup!)}'} · to ${s.backupPlaces.map((x) => x.name).join(', ')}',
                  warn: b == null && s.lastBackupError != null,
                  onTap: () => widget.view.value = 'plan',
                )
              else
                _Open(lead: _IconTile(Icons.add_rounded, c.mut), title: 'Set up a backup', sub: 'Pick what to back up, and where: a drive, another device or a cloud account', onTap: () => widget.view.value = 'plan'),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      FmCard(
        padding: EdgeInsets.zero,
        child: _Open(lead: Icon(Icons.tune_rounded, size: 22, color: c.mut), title: 'Upload settings', sub: 'Speed limit, files at once, battery, free up space', onTap: () => widget.view.value = 'set'),
      ),
    ];
  }

  Widget _settings() {
    if (!cloud.started) return const SizedBox.shrink();
    final s = cloud.settings;
    void set(VoidCallback f) {
      f();
      unawaited(cloud.save());
    }

    final look = engine.settings.theme;
    return FmCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          SettingRow.toggle(
            title: 'Show cloud accounts in the sidebar',
            value: !look.hidden.contains('cloud'),
            onChanged: (v) {
              v ? look.hidden.remove('cloud') : look.hidden.add('cloud');
              engine.save();
            },
          ),
          SettingRow(
            title: 'Files at the same time',
            control: SelectBtn(value: s.parallel, options: const [(1, '1'), (3, '3'), (6, '6'), (12, '12')], onChanged: (v) => set(() => s.parallel = v)),
          ),
          SettingRow(
            title: 'Upload speed limit',
            sub: 'For all accounts together, and backups to them',
            control: SelectBtn(value: s.limit, options: _speeds, onChanged: (v) => set(() => s.limit = v)),
          ),
          SettingRow.toggle(title: 'Pause on battery', sub: 'Goes on when it’s plugged in. Files you open still come at once.', value: s.battery, onChanged: (v) => set(() => s.battery = v)),
          SettingRow.toggle(title: 'Free up space by itself', sub: 'Files you haven’t opened for 30 days become online-only', value: s.freeOld, onChanged: (v) => set(() => s.freeOld = v)),
        ],
      ),
    );
  }
}

const _speeds = [(0, 'No limit'), (10 << 20, '10 MB/s'), (5 << 20, '5 MB/s'), (2 << 20, '2 MB/s'), (1 << 20, '1 MB/s'), (256 << 10, '256 KB/s')];

/// Many files disappeared here at once: nothing is deleted in the cloud before the answer.
class _Held extends StatelessWidget {
  final CloudAccount a;
  final AccountSync sync;
  const _Held(this.a, this.sync);
  @override
  Widget build(BuildContext context) => FmCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.warning_amber_rounded, size: 22, color: context.fm.warn),
            const SizedBox(width: 10),
            Expanded(
              child: Text('${sync.held.length} files of ${a.email} were deleted on this ${engine.kind}', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: context.fm.ink)),
            ),
          ],
        ),
        const SizedBox(height: 4),
        PageText('That’s most of them, so nothing was deleted in ${a.kind.short} yet. Delete them there too?'),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FmBtn('Keep them in the cloud', primary: true, onTap: () => sync.answerHeld(delete: false)),
            FmBtn('Delete them there too', danger: true, onTap: () => sync.answerHeld(delete: true)),
          ],
        ),
      ],
    ),
  );
}

class _Account extends StatefulWidget {
  final CloudAccount a;
  final VoidCallback onOpen, onGone;
  final void Function(String text, {bool error}) say;
  const _Account(this.a, {super.key, required this.onOpen, required this.onGone, required this.say});
  @override
  State<_Account> createState() => _AccountState();
}

class _AccountState extends State<_Account> {
  late final nick = TextEditingController(text: widget.a.nick), skip = TextEditingController(text: widget.a.skip.join('\n'));
  bool more = false, checking = false;
  CloudAccount get a => widget.a;

  @override
  void dispose() {
    // What was typed counts, also without Enter.
    final n = nick.text.trim(), s = [for (final l in skip.text.split('\n')) if (l.trim().isNotEmpty) l.trim()];
    if (n != a.nick || s.join('\n') != a.skip.join('\n')) {
      a
        ..nick = n
        ..skip = s;
      scheduleMicrotask(() => unawaited(cloud.save()));
    }
    nick.dispose();
    skip.dispose();
    super.dispose();
  }

  void _set(VoidCallback f) {
    setState(f);
    unawaited(cloud.save());
  }

  Future<void> _check() async {
    setState(() => checking = true);
    try {
      final r = await cloud.check(a);
      widget.say(r);
    } on CloudError catch (e) {
      widget.say(e.message, error: true);
    } finally {
      if (mounted) setState(() => checking = false);
    }
  }

  Future<void> _encrypt(bool on) async {
    if (!on) return cloud.setEncryption(a, null);
    final pw = await showFmDialog<String>(context, width: 420, (_) => const _EncryptDialog());
    if (pw != null) await cloud.setEncryption(a, pw);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.fm, sync = cloud.syncOf(a.id), bad = sync?.problem;
    Widget gap() => const SizedBox(height: 12);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CloudTile(a.kind, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(a.email, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: c.ink)),
                        Text(a.used == null ? 'It doesn’t say how full it is' : '${_room(a)}${a.total == null ? '' : ' used'}', style: TextStyle(fontSize: 13, color: c.mut)),
                      ],
                    ),
                  ),
                ],
              ),
              if (a.used != null && a.total != null && a.total! > 0) ...[const SizedBox(height: 10), _Bar(a.used! / a.total!, height: 6, full: true)],
              if (bad != null) ...[const SizedBox(height: 10), Text(bad.message, style: TextStyle(fontSize: 14, color: c.warn))],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FmBtn('Open', icon: Icons.folder_open_rounded, onTap: widget.onOpen),
                  if (bad?.signIn ?? false) FmBtn('Sign in again', icon: Icons.login_rounded, primary: true, onTap: () => showAddAccount(context, say: widget.say, again: a)),
                  FmBtn(a.paused ? 'Resume' : 'Pause', icon: a.paused ? Icons.play_arrow_rounded : Icons.pause_rounded, onTap: () => _set(() => a.paused = !a.paused)),
                ],
              ),
            ],
          ),
        ),
        gap(),
        FmCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              SettingRow(title: 'Nickname', sub: 'Shown in the sidebar', control: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: FmField(nick, label: 'Nickname', hint: a.kind.short, onSubmitted: (v) => _set(() => a.nick = v.trim())))),
              SettingRow(
                title: 'Keep files',
                sub: switch (a.mode) {
                  KeepMode.opened => 'Files download when you open them',
                  KeepMode.mirror => 'Every file is also on this ${engine.kind}',
                  KeepMode.upload => 'Files only go up. Deleting one here keeps it in the cloud.',
                },
                control: SelectBtn(value: a.mode, options: [(KeepMode.opened, 'When opened'), (KeepMode.mirror, 'Always on this ${engine.kind}'), (KeepMode.upload, 'Upload only')], onChanged: (v) => unawaited(cloud.setMode(a, v))),
              ),
              SettingRow(
                title: 'Folders to sync',
                sub: a.skipFolders.isEmpty ? 'All of them' : 'All but ${a.skipFolders.join(', ')}',
                control: FmBtn('Choose…', onTap: () => showFmDialog<void>(context, width: 420, (_) => _FoldersDialog(a))),
              ),
              SettingRow(title: 'Folder on this ${engine.kind}', sub: a.root, control: const SizedBox.shrink(), wide: false),
            ],
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => more = !more),
            icon: Icon(more ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: c.acc),
            label: Text('Advanced', style: TextStyle(fontSize: 15, color: c.acc)),
          ),
        ),
        if (more)
          FmCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SettingRow(title: 'Upload limit', control: SelectBtn(value: a.upLimit, options: _speeds, onChanged: (v) => _set(() => a.upLimit = v))),
                SettingRow(title: 'Download limit', control: SelectBtn(value: a.downLimit, options: _speeds, onChanged: (v) => _set(() => a.downLimit = v))),
                SettingRow.toggle(title: 'Upload only at night', sub: 'From 10 PM to 6 AM', value: a.nightOnly, onChanged: (v) => _set(() => a.nightOnly = v)),
                SettingRow(
                  title: 'Skip files matching',
                  sub: 'One pattern per line, like *.tmp or node_modules/',
                  control: FmField(skip, label: 'Patterns to skip', maxLines: 6),
                ),
                SettingRow(
                  title: 'When both sides changed',
                  control: SelectBtn(
                    value: a.conflict,
                    options: [(ConflictRule.both, 'Keep both copies'), (ConflictRule.newest, 'Newest wins'), (ConflictRule.local, 'This ${engine.kind} wins'), (ConflictRule.cloud, 'Cloud wins'), (ConflictRule.ask, 'Ask me')],
                    onChanged: (v) => _set(() => a.conflict = v),
                  ),
                ),
                SettingRow.toggle(title: 'Encrypt before upload', sub: 'Only FluidFiles can read the files in the cloud. Their names stay readable. Files that are there already change when you next edit them.', value: a.encrypt, onChanged: _encrypt),
                if (knowsMetered)
                  SettingRow(
                    title: 'On metered networks',
                    control: SelectBtn(value: a.metered, options: const [('pause', 'Pause'), ('small', 'Small files only'), ('go', 'Keep going')], onChanged: (v) => _set(() => a.metered = v)),
                  ),
                SettingRow(
                  title: 'Keep old versions',
                  sub: a.versions == 'service' ? null : 'In a hidden folder of the account, .fluidfiles-versions',
                  control: SelectBtn(value: a.versions, options: const [('service', 'As the service does'), ('30', '30 days'), ('forever', 'Forever')], onChanged: (v) => _set(() => a.versions = v)),
                ),
                if (Platform.isLinux)
                  SettingRow(
                    title: 'Command line',
                    sub: 'For scripts and timers',
                    control: SelectableText('fluidfiles cloud sync ${a.id}', style: TextStyle(fontSize: 13, fontFamily: 'monospace', color: c.ink)),
                  ),
              ],
            ),
          ),
        gap(),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FmBtn(checking ? 'Checking…' : 'Check all files', icon: Icons.fact_check_outlined, onTap: checking ? null : _check),
            FmBtn(
              'Sign out',
              icon: Icons.logout_rounded,
              onTap: () async {
                final yes = await _ask(context, 'Sign out of ${a.email}?', 'Everything stays in the cloud. Files that are on this ${engine.kind} stay in ${a.root}, but aren’t synced any more. Online-only files are no longer shown.', 'Sign out');
                if (!yes) return;
                engine.settings.backupPlaces.removeWhere((b) => b.id == a.id);
                await cloud.signOut(a);
                widget.onGone();
                widget.say('Signed out of ${a.email}');
              },
            ),
          ],
        ),
      ],
    );
  }
}

Future<bool> _ask(BuildContext context, String title, String text, String action) async =>
    await showFmDialog<bool>(
      context,
      width: 420,
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FmTitle(title),
          Text(text, style: TextStyle(fontSize: 14, height: 1.4, color: c.fm.mut)),
          FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(c).pop(false)), FmBtn(action, primary: true, danger: true, onTap: () => Navigator.of(c).pop(true))]),
        ],
      ),
    ) ==
    true;

/// Deleting something that's only in the cloud: there's no Trash here to get it back from.
Future<bool> askDeleteOnline(BuildContext context, int n, CloudAccount a) => _ask(
  context,
  n == 1 ? 'Delete it from ${a.kind.short}?' : 'Delete $n items from ${a.kind.short}?',
  'It isn’t on this ${engine.kind}, or holds things that aren’t, so it can’t be put back from the $trashName here.${a.versions != 'service' ? ' A copy is kept with the old versions.' : const {CloudKind.gdrive, CloudKind.onedrive, CloudKind.dropbox}.contains(a.kind) ? ' You can get it back from the trash on ${a.kind.short}’s website.' : ''}',
  'Delete',
);

class _FoldersDialog extends StatefulWidget {
  final CloudAccount a;
  const _FoldersDialog(this.a);
  @override
  State<_FoldersDialog> createState() => _FoldersDialogState();
}

class _FoldersDialogState extends State<_FoldersDialog> {
  List<String>? names;
  String? problem;
  late final off = {...widget.a.skipFolders};

  @override
  void initState() {
    super.initState();
    () async {
      try {
        final l = await (await cloud.syncOf(widget.a.id)!.provider()).list('');
        if (mounted) setState(() => names = [for (final i in l) if (i.isDir && !i.name.startsWith('.')) i.name]..sort());
      } catch (e) {
        if (mounted) setState(() => problem = '$e');
      }
    }();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const FmTitle('Folders to sync'),
      PageText('The others stay in the cloud and don’t show here. Copies of them on this device go to the $trashName.'),
      const SizedBox(height: 8),
      if (problem != null) PageText(problem!) else if (names == null) const PageText('Asking for the folders…') else if (names!.isEmpty) const PageText('There are no folders yet.'),
      for (final n in names ?? const <String>[]) FmCheck(n, !off.contains(n), (v) => setState(() => v ? off.remove(n) : off.add(n))),
      FmButtons([
        FmBtn('Cancel', onTap: () => Navigator.of(context).pop()),
        FmBtn(
          'OK',
          primary: true,
          onTap: names == null
              ? null
              : () {
                  unawaited(cloud.setSkipped(widget.a, off).catchError((_) {}));
                  Navigator.of(context).pop();
                },
        ),
      ]),
    ],
  );
}

class _EncryptDialog extends StatefulWidget {
  const _EncryptDialog();
  @override
  State<_EncryptDialog> createState() => _EncryptDialogState();
}

class _EncryptDialogState extends State<_EncryptDialog> {
  final a = TextEditingController(), b = TextEditingController();
  bool noted = false;
  @override
  void dispose() {
    a.dispose();
    b.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final why = a.text.length < 10 ? 'Use at least 10 characters.' : a.text != b.text ? 'The two aren’t the same.' : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const FmTitle('Encrypt before upload', icon: Icons.lock_outline_rounded),
        const PageText('Files are encrypted on this device with a password only you know. Without it nobody can open them, you included: there’s no way to reset it. On another device, turn this on with the same password.'),
        const SizedBox(height: 10),
        FmField(a, label: 'Password', hint: 'Password', obscure: true, autofocus: true, onChanged: (_) => setState(() {})),
        const SizedBox(height: 8),
        FmField(b, label: 'Password again', hint: 'Password again', obscure: true, onChanged: (_) => setState(() {})),
        FmCheck('I wrote the password down', noted, (v) => setState(() => noted = v)),
        if (a.text.isNotEmpty && why != null) Text(why, style: TextStyle(fontSize: 14, color: context.fm.warn)),
        FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop()), FmBtn('Encrypt', primary: true, onTap: why == null && noted ? () => Navigator.of(context).pop(a.text) : null)]),
      ],
    );
  }
}

/// Add an account, or sign in [again] to one.
Future<void> showAddAccount(BuildContext context, {required void Function(String text, {bool error}) say, CloudAccount? again}) => showFmDialog<void>(context, width: again == null ? 560 : 440, (_) => _AddDialog(say: say, again: again));

class _AddDialog extends StatefulWidget {
  final void Function(String text, {bool error}) say;
  final CloudAccount? again;
  const _AddDialog({required this.say, this.again});
  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  late CloudKind? kind = widget.again?.kind;
  final f = <String, TextEditingController>{for (final k in ['url', 'user', 'secret', 'bucket', 'region', 'prefix', 'nick']) k: TextEditingController()};
  bool busy = false;
  String? problem;
  Completer<void>? _giveUp;
  List<RcloneRemote>? remotes;
  final pick = <String>{};

  @override
  void initState() {
    super.initState();
    final a = widget.again;
    if (a == null) return;
    a.at.forEach((k, v) => f[k == 'key' ? 'user' : k]?.text = v);
  }

  @override
  void dispose() {
    if (_giveUp?.isCompleted == false) _giveUp!.complete();
    for (final x in f.values) {
      x.dispose();
    }
    super.dispose();
  }

  String _t(String k) => f[k]!.text.trim();

  static bool _has(CloudKind k) => (k.signIn?.ready ?? true) && !(k == CloudKind.sftp && Platform.isAndroid);

  Future<void> _go() async {
    final k = kind!;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final String secret;
      var at = <String, String>{};
      switch (k) {
        case CloudKind.webdav:
          if (_t('user').isEmpty || f['secret']!.text.isEmpty) throw const CloudError('Type your name and password.');
          final d = await WebDav.connect(_t('url'), _t('user'), f['secret']!.text);
          at = {'url': '${d.base}', 'user': d.user};
          d.close();
          secret = f['secret']!.text;
        case CloudKind.s3:
          S3(_t('url'), bucket: _t('bucket'), accessKey: _t('user'), secret: '').close();
          at = {'url': _t('url'), 'bucket': _t('bucket'), 'key': _t('user'), 'region': _t('region'), 'prefix': _t('prefix')};
          secret = f['secret']!.text.trim();
          if (secret.isEmpty) throw const CloudError('Type the secret key.');
        case CloudKind.sftp:
          final r = Sftp.read(_t('url'));
          at = {'url': _t('url'), 'user': _t('user').isEmpty ? r.user ?? '' : _t('user')};
          secret = f['secret']!.text;
        case CloudKind.gdrive || CloudKind.onedrive || CloudKind.dropbox:
          _giveUp = Completer();
          secret = await signIn(k.signIn!, giveUp: _giveUp!.future);
      }
      final again = widget.again;
      var kept = true;
      if (again != null) {
        if (at.isNotEmpty) again.at.addAll(at);
        await cloud.signInAgain(again, secret);
      } else {
        kept = await cloud.add(CloudAccount(id: 'c${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}', kind: k, at: at, email: '', nick: _t('nick'), root: ''), secret);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
      widget.say(!kept ? 'Added. This ${engine.kind} has no keychain to keep the password in, so you’ll sign in again next time.' : again != null ? 'Signed in again' : '${k.short} · ${cloud.accounts.last.email} added');
    } on CloudCanceled {
      if (mounted) setState(() => busy = false);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        problem = e is CloudError ? e.message : 'It didn’t work: $e';
      });
    }
  }

  Future<void> _rclone() async {
    try {
      var path = rcloneConfigPath();
      if (path == null) {
        final r = await FilePicker.pickFiles(dialogTitle: 'Pick your rclone.conf');
        path = r.firstOrNull?.path;
      }
      if (path == null) return;
      final l = readRclone(await File(path).readAsString());
      if (!mounted) return;
      setState(() {
        problem = l.isEmpty ? 'There’s nothing in that rclone.conf.' : null;
        remotes = l.isEmpty ? null : l;
        pick
          ..clear()
          ..addAll([for (final r in l) if (r.why == null) r.name]);
      });
    } on CloudError catch (e) {
      setState(() => problem = e.message);
    } catch (_) {
      setState(() => problem = 'That file couldn’t be read.');
    }
  }

  Future<void> _import() async {
    setState(() {
      busy = true;
      problem = null;
    });
    final bad = <String>[];
    var n = 0;
    for (final r in remotes!.where((r) => pick.contains(r.name))) {
      try {
        final (k, at, secret) = switch (r.type) {
          'webdav' => (CloudKind.webdav, {'url': r.v['url']!, 'user': r.v['user'] ?? ''}, reveal(r.v['pass'] ?? '')),
          's3' => (CloudKind.s3, {
            'url': r.v['endpoint'] ?? 's3.${r.v['region'] ?? 'us-east-1'}.amazonaws.com', 'key': r.v['access_key_id']!, 'region': r.v['region'] ?? '', 'bucket': '', 'prefix': '', //
          }, r.v['secret_access_key'] ?? ''),
          _ => (CloudKind.sftp, {'url': 'sftp://${r.v['host']}:${r.v['port'] ?? 22}', 'user': r.v['user'] ?? ''}, reveal(r.v['pass'] ?? '')),
        };
        // rclone's S3 remotes hold every bucket; an account here is one.
        if (k == CloudKind.s3) at['bucket'] = _buckets[r.name]?.text.trim() ?? '';
        await cloud.add(CloudAccount(id: 'c${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}', kind: k, at: at, email: '', nick: r.name, root: ''), secret);
        n++;
      } catch (e) {
        bad.add('${r.name}: ${e is CloudError ? e.message : e}');
      }
    }
    if (!mounted) return;
    if (bad.isEmpty) {
      Navigator.of(context).pop();
    } else {
      setState(() {
        busy = false;
        problem = bad.join('\n');
      });
    }
    if (n > 0) widget.say('Added $n ${n == 1 ? 'account' : 'accounts'} from rclone');
  }

  final _buckets = <String, TextEditingController>{};

  @override
  Widget build(BuildContext context) {
    final c = context.fm, k = kind;
    final trouble = problem == null ? null : Padding(padding: const EdgeInsets.only(top: 8), child: Text(problem!, style: TextStyle(fontSize: 14, height: 1.4, color: c.err)));
    if (remotes case final l?) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FmTitle('Import from rclone'),
          for (final r in l) ...[
            FmCheck('${r.name}  (${r.type})${r.why == null ? '' : ': ${r.why}'}', pick.contains(r.name), r.why != null ? null : (v) => setState(() => v ? pick.add(r.name) : pick.remove(r.name))),
            if (r.type == 's3' && pick.contains(r.name)) Padding(padding: const EdgeInsets.only(left: 31, bottom: 6), child: FmField(_buckets.putIfAbsent(r.name, TextEditingController.new), label: 'Bucket of ${r.name}', hint: 'Which bucket?')),
          ],
          ?trouble,
          FmButtons([FmBtn('Back', onTap: busy ? null : () => setState(() => remotes = null)), FmBtn(busy ? 'Adding…' : 'Add ${pick.length}', primary: true, onTap: busy || pick.isEmpty ? null : _import)]),
        ],
      );
    }
    if (k == null) {
      Widget card(Widget lead, String name, String? note, VoidCallback? onTap) => Opacity(
        opacity: onTap == null ? .55 : 1,
        child: Material(
          color: c.s1,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: BorderSide(color: c.line)),
          child: InkWell(
            customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  lead,
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500, color: c.ink)),
                        if (note != null) Text(note, style: TextStyle(fontSize: 13, color: c.mut)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FmTitle('Add an account'),
          const PageText('Each account gets its own place in the sidebar. You can add the same service more than once.'),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final w = box.maxWidth > context.tall(400) ? (box.maxWidth - 10) / 2 : box.maxWidth;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final x in [...CloudKind.values.where(_has), ...CloudKind.values.where((x) => !_has(x) && x.signIn != null)])
                    SizedBox(
                      width: w,
                      child: card(CloudTile(x, size: 34), x.label, _has(x) ? null : 'Coming soon', _has(x) ? () => setState(() => kind = x) : null),
                    ),
                  if (!Platform.isAndroid) SizedBox(width: w, child: card(const _IconTile(Icons.input_rounded, Color(0xFF3F79AD)), 'Import from rclone', null, _rclone)),
                ],
              );
            },
          ),
          ?trouble,
          FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop())]),
        ],
      );
    }
    Widget field(String id, String label, String hint, {bool secret = false, bool first = false}) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(label, style: TextStyle(fontSize: 13, color: c.mut))),
          FmField(f[id]!, label: label, hint: hint, obscure: secret, autofocus: first, onSubmitted: (_) => busy ? null : _go()),
        ],
      ),
    );
    final again = widget.again;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              CloudTile(k, size: 26),
              const SizedBox(width: 10),
              Expanded(child: Text(again == null ? k.label : 'Sign in to ${again.email}', maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: c.ink))),
            ],
          ),
        ),
        ...switch (k) {
          CloudKind.webdav => [
            field('url', 'Address', 'https://cloud.example.com', first: true),
            field('user', 'Name', 'Name or email'),
            field('secret', 'Password', 'Password, or an app password', secret: true),
            const SizedBox(height: 8),
            const PageText('With two-factor sign-in on, make an app password in your cloud’s security settings.'),
          ],
          CloudKind.s3 => [
            field('url', 'Endpoint', 's3.eu-central-1.amazonaws.com', first: true),
            field('bucket', 'Bucket', 'my-files'),
            field('user', 'Access key ID', 'Access key ID'),
            field('secret', 'Secret key', 'Secret key', secret: true),
            field('region', 'Region (optional)', 'Found from the endpoint when it can be'),
            field('prefix', 'Folder in the bucket (optional)', 'photos/laptop'),
          ],
          CloudKind.sftp => [
            field('url', 'Address', 'sftp://me@server/folder', first: true),
            field('user', 'Name (optional)', 'Name'),
            field('secret', 'Password (optional)', 'Empty: use your SSH keys', secret: true),
          ],
          _ => [const PageText('Your browser opens. Pick the account to use there, or sign in with another. FluidFiles never sees your password.')],
        },
        if (again == null) field('nick', 'Nickname (optional)', 'Shown in the sidebar, like School'),
        if (busy && k.signIn != null) const Padding(padding: EdgeInsets.only(top: 10), child: PageText('Waiting for your browser…')),
        ?trouble,
        FmButtons([
          FmBtn(again == null ? 'Back' : 'Cancel', onTap: () {
            if (_giveUp?.isCompleted == false) _giveUp!.complete();
            again == null
                ? setState(() {
                    kind = null;
                    busy = false;
                    problem = null;
                  })
                : Navigator.of(context).pop();
          }),
          FmBtn(k.signIn != null ? (busy ? 'Signing in…' : 'Sign in') : (busy ? 'Connecting…' : 'Connect'), primary: true, onTap: busy ? null : _go),
        ]),
      ],
    );
  }
}

/// What's known about a file that's only in the cloud.
Future<void> showOnlineInfo(BuildContext context, {required String name, required int size, required DateTime modified, required CloudAccount account, required String where, required CloudState state}) => showFmDialog<void>(
  context,
  width: 420,
  (ctx) {
    final c = ctx.fm;
    Widget row(String a, String b) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: math.min(110, ctx.tall(90)), child: Text(a, style: TextStyle(fontSize: 14, color: c.mut))),
          Expanded(child: Text(b, style: TextStyle(fontSize: 14, color: c.ink))),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FmTitle('$name properties'),
        row('State', state.label),
        row('Size', '${fileSize(size)} ($size bytes)'),
        row('Modified', '${dayText(modified)}, ${timeText(modified)}'),
        row('Account', '${account.kind.label} · ${account.email}'),
        row('Where', where),
        const SizedBox(height: 6),
        const PageText('Permissions, checksums and the rest show once it’s on this device.'),
        FmButtons([FmBtn('Close', primary: true, onTap: () => Navigator.of(ctx).pop())]),
      ],
    );
  },
);

/// Settings › Backup: it moved; this shows the way.
class BackupMoved extends StatelessWidget {
  static VoidCallback? go;
  const BackupMoved({super.key});
  @override
  Widget build(BuildContext context) => SetPage('Backup', (context, s) => [
    const Sub('Backups, cloud accounts and uploads are together now. They’re in the sidebar, and behind the cloud button in the toolbar.'),
    Group(children: [Row1(icon: Icons.backup_rounded, title: 'Open Cloud and backup', chevron: true, onTap: () => go?.call())]),
  ]);
}
