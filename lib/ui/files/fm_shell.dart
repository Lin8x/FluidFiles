import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart' show GestureBinding, PointerScrollEvent, kBackMouseButton, kForwardMouseButton;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart' show launchUrl;

import '../../app.dart';
import '../../cloud/service.dart';
import '../../core/platform.dart';
import '../../core/store.dart';
import '../../core/transfer.dart';
import '../../files/apps.dart';
import '../../files/archives.dart';
import '../../files/drives.dart';
import '../../files/icon_theme.dart';
import '../../files/git.dart';
import '../../files/hidden.dart';
import '../../files/item.dart';
import '../../files/mounting.dart' show inFstab;
import '../../files/kinds.dart';
import '../../files/netplaces.dart';
import '../../files/network.dart';
import '../../files/notes.dart';
import '../../files/ops.dart';
import '../../files/organize.dart';
import '../../files/places.dart';
import '../../files/programs.dart';
import '../../files/space.dart';
import '../../files/status.dart';
import '../../files/system.dart';
import '../../files/trash.dart';
import '../backup.dart';
import '../layout.dart';
import '../onboarding.dart';
import '../send.dart';
import '../settings.dart';
import '../window.dart';
import '../widgets.dart' show Toggle;
import 'controller.dart';
import 'fm_apps.dart';
import 'fm_bars.dart';
import 'fm_details.dart';
import 'fm_convert.dart';
import 'fm_cloud.dart';
import 'fm_dialogs.dart';
import 'fm_drag.dart';
import 'fm_drives.dart';
import 'fm_git.dart';
import 'fm_icons.dart';
import 'fm_in_use.dart';
import 'fm_keys.dart';
import 'fm_palette.dart';
import 'fm_places.dart';
import 'fm_props.dart';
import 'fm_quicklook.dart';
import 'fm_rename.dart';
import 'fm_shelf.dart';
import 'fm_sidebar.dart';
import 'fm_space.dart';
import 'fm_status.dart';
import 'fm_theme.dart';
import 'fm_tools.dart';
import 'fm_views.dart';
import 'fm_widgets.dart';

part 'fm_menus.dart';
part 'fm_shell_cloud.dart';

/// The app's window: one file manager on every system, phones included, built from the
/// approved mockup (`mockups/files/`, draft 16). Sending, transfers, backups, devices,
/// drives, the network and Settings all open inside it. Its layout follows the window's
/// size ([Fit]), never the kind of device.
///
/// Everything that must survive a change of shape lives here or in [FmController]: tabs,
/// selection, each page's navigator, the open settings section. Views sit under global keys,
/// so they are moved between arrangements and never rebuilt.
class FileManager extends StatefulWidget {
  /// Where the first tab opens (Home by default). Tests pass a temporary folder.
  final String? start;

  /// The trash to use (the system's by default). Tests pass their own.
  final Trash? trash;

  /// Folders for the sidebar's Favourites (the user's own by default).
  final Map<String, String>? dirs;
  final String? home;

  /// System icons and real thumbnails (screen tests turn them off so they look the same everywhere).
  final bool systemLook;

  /// Encryption for the Status column and badges. Not built yet: nothing is encrypted.
  final EncryptionService encryption;

  /// Which folders backups cover (from the backup settings by default). Tests pass their own.
  final BackupScope Function()? backupScope;

  /// Drives and network discovery. Tests pass made-up ones.
  final DriveWatcher? drives;
  final NetworkFinder? finder;

  const FileManager({
    super.key,
    this.start,
    this.trash,
    this.dirs,
    this.home,
    this.systemLook = true,
    this.encryption = const NoEncryption(),
    this.backupScope,
    this.drives,
    this.finder,
  });
  @override
  State<FileManager> createState() => FileManagerState();
}

class FileManagerState extends State<FileManager> implements FmHost, SidebarHost {
  @override
  late final FmController ctl;
  late final FileOps ops;
  late final FileNotes notes;
  @override
  late final DriveWatcher drives = widget.drives ?? DriveWatcher();
  late final NetworkFinder finder = widget.finder ?? NetworkFinder();
  late final OrganizeWatcher _organizer;
  @override
  final List<NetPlace> places = [];
  final keychain = Keychain();
  final connector = NetConnector();
  SpaceScan? scan;

  /// What the Cloud and backup page shows: null is all of it.
  final cloudView = ValueNotifier<String?>(null);
  final _cloudKey = GlobalKey(), _visited = <String, DateTime>{}, _cloudSeen = Expando<int>();
  int _cloudTick = 0;

  /// The open section of Settings.
  final settingsSection = ValueNotifier<String?>(null);

  final _focus = FocusNode(debugLabel: 'files');
  final _searchFocus = FocusNode(debugLabel: 'search');
  final _newKey = GlobalKey(), _sortKey = GlobalKey(), _viewKey = GlobalKey(), _moreKey = GlobalKey(), _xferKey = GlobalKey();
  final _bodyKey = GlobalKey(debugLabel: 'fm-body'), _searchKey = GlobalKey(), _pathKey = GlobalKey();
  final _navKeys = <String, GlobalKey<NavigatorState>>{};
  final _pageKeys = <String, GlobalKey>{};
  List<String> sendList = [];
  final Map<String, int> _free = {};

  /// The Places drawer of the phone layout.
  bool placesOpen = false;

  /// Where the last menu was opened, for "Show more options".
  Offset _menuAt = Offset.zero;

  GlobalKey<NavigatorState> _nav(String id) => _navKeys.putIfAbsent(id, () => GlobalKey<NavigatorState>(debugLabel: 'fm-$id'));

  ThemeSettings get look => engine.settings.theme;

  @override
  void initState() {
    super.initState();
    final appData = p.dirname(engine.store.dir.path);
    notes = FileNotes(engine.store.dir.path);
    late FmController c;
    ops = FileOps(widget.trash ?? Trash.forThisDevice(appData: appData), onChanged: (dirs) {
      c.reloadAll(dirs: dirs);
      cloud.touched(dirs.isEmpty ? [for (final a in cloud.accounts) a.root] : dirs);
    }, notes: notes);
    c = ctl = FmController(ops: ops, prefs: engine.settings.fm, onPrefs: () => unawaited(engine.store.saveSettings()), dirs: widget.dirs, home: widget.home, start: widget.start == null ? null : Loc.dir(widget.start!));
    ops
      ..onTrouble = _askTrouble
      ..rules = (() => CopyRules.of(engine.settings.fm))
      ..notesDir = p.join(engine.store.dir.path, 'copies');
    ctl.onBusy = (path) async => mounted && await showInUse(context, path);
    ctl
      ..asker = _askConflict
      ..homeInstead = Platform.isAndroid ? _homeInstead : null
      ..onHomeInstead = _saidHome
      ..passwordAsker = ((a, wrong) => mounted ? askArchivePassword(context, a, wrong) : Future.value())
      ..opener = _openFile
      ..opensAsFolder = opensLikeFolder
      ..drivesRefresher = drives.refresh
      ..deleteAsker = deleteNow
      ..arcAsker = _askArc
      ..trashAsker = ((l) => _confirm('Move to the $trashName?', l.length == 1 ? '“${p.basename(l.first)}” goes to the $trashName. You can put it back from there.' : '${l.length} items go to the $trashName. You can put them back from there.', 'Move to $trashName', danger: false))
      ..init();
    unawaited(Ffmpeg.find());
    HiddenFolders.changed.addListener(_hiddenChanged);
    _resumed = AppLifecycleListener(onResume: _hiddenChanged);
    drives
      ..onNew = _newDrive
      ..addListener(_onDrives);
    drives.pins.addAll([for (final j in engine.settings.drives) ?DrivePin.fromJson(j)]);
    unawaited(drives.start(auto: engine.settings.driveAuto).catchError((_) {}).whenComplete(_goOn));
    finder.watchNetwork(engine.settings.netAuto);
    places.addAll([for (final j in engine.settings.places) ?NetPlace.fromJson(j)]);
    if (engine.settings.netReconnect) {
      for (final pl in places.where((x) => x.atStart)) {
        unawaited(_connectQuietly(pl));
      }
    }
    _organizer = OrganizeWatcher((dir, plan) async {
      final n = await ops.organize(dir, plan);
      if (n > 0 && mounted) ctl.say('Sorted “${p.basename(plan.values.first.first)}” into ${plan.keys.first}', undo: true);
      return n;
    }, notes: notes);
    _syncRules();
    engine.onReceived = (paths, from) {
      for (final x in paths) {
        unawaited(notes.setFrom(x, from).catchError((_) {}));
      }
    };
    FmLook.system = widget.systemLook;
    final special = <String, String>{ctl.home: 'user-home'};
    for (final v in ctl.dirs.values) {
      final name = SystemIcons.specialFolder(v, ctl.dirs, ctl.home);
      if (name != null) special[v] = name;
    }
    SystemIcons.special = special;
    if (widget.systemLook && SystemIcons.instance == null) {
      SystemIcons.load().then((_) => _redraw());
    }
    _initCloud();
    SystemDrag.instance.moves = _dragMoves;
    unawaited(SystemDrag.instance.init());
    ctl.addListener(_redraw);
    ctl.addListener(_onPlace);
    git.trusted = {for (final x in ctl.prefs['gitTrust'] as List? ?? const []) '$x'};
    git.addListener(_redraw);
    AppWindow.instance.addListener(_redraw);
    engine.addListener(_onEngine);
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  final git = GitWatch();
  List<FsItem>? _gitSaw;

  /// Keeps Git in step with the open folder and what's in it.
  void _onPlace() {
    git.show(ctl.pane.loc.isDir ? ctl.here : null);
    if (identical(_gitSaw, ctl.pane.all)) return;
    _gitSaw = ctl.pane.all;
    git.again();
  }

  @override
  GitMark? gitOf(FsItem it) => git.of(it.path);

  Future<void> openGit() async {
    if (git.asks) return askGitTrust(context, ctl, git);
    await showGit(context, ctl, git);
  }

  void _onDrives() {
    ctl.drives = drives.drives;
    _redraw();
  }

  String _rules = '';
  void _syncRules() {
    final s = engine.settings, on = s.feature('auto');
    final now = '$on${s.organize}';
    if (now == _rules) return;
    _rules = now;
    _organizer.update([if (on) for (final r in s.organize) ?OrganizeRule.fromJson(r)]);
  }

  Transfer? _seen;
  Transfer? _said;
  void _onEngine() {
    _syncRules();
    // What's arriving shows in the transfers button; say so once, and again when it's there.
    final t = engine.current;
    if (t != null && t != _seen && t.active && !t.outgoing && t.link != 'folder') {
      _seen = t;
      ctl.say('Receiving ${t.title} from ${t.peerName}');
    }
    final done = engine.last;
    if (done != null && done != _said && done == _seen) {
      _said = done;
      final at = done.savedTo;
      ctl.say('Got ${done.title} from ${done.peerName}', action: at == null ? null : 'Show', onAction: at == null ? null : () => ctl.go(Loc.dir(FileSystemEntity.isDirectorySync(at) ? at : p.dirname(at))));
    }
    _redraw();
  }

  /// Android refuses the storage itself although all files are allowed: show the folders that do open.
  Future<List<FsItem>> _homeInstead() async =>
      await Sys.hasAllFilesAccess() ? homeParts(ctl.home, added: _homeAdded, own: Sys.ownFolder) : const [];

  List<String> get _homeAdded => (engine.settings.fm['homeFolders'] as List? ?? const []).cast<String>();

  void _saidHome() => ctl.say('Android doesn’t show all of this storage. These are the folders FluidFiles can open.', action: 'Add a folder', onAction: _addHome);

  Future<void> _addHome() async {
    // ignore: deprecated_member_use
    final dir = await FilePicker.getDirectoryPath(dialogTitle: 'Pick a folder for Home');
    if (dir == null || _homeAdded.contains(dir)) return;
    engine.settings.fm['homeFolders'] = [..._homeAdded, dir];
    await engine.save();
    ctl.go(Loc.dir(ctl.home));
    ctl.refresh();
  }

  late final AppLifecycleListener _resumed;

  /// Shizuku started, stopped or gave its answer: folders that waited for it may open now.
  void _hiddenChanged() {
    for (final t in ctl.tabs) {
      for (final pn in t.panes) {
        if (pn.needs != null) unawaited(ctl.load(pn));
      }
    }
  }

  @override
  void dispose() {
    HiddenFolders.changed.removeListener(_hiddenChanged);
    _resumed.dispose();
    SystemDrag.instance.moves = null;
    ctl.removeListener(_redraw);
    ctl.removeListener(_onPlace);
    git.dispose();
    AppWindow.instance.removeListener(_redraw);
    engine.removeListener(_onEngine);
    cloud.removeListener(_onCloud);
    cloudView.dispose();
    engine.onReceived = null;
    drives.removeListener(_onDrives);
    if (widget.drives == null) drives.dispose();
    if (widget.finder == null) finder.dispose();
    _organizer.dispose();
    scan?.dispose();
    ctl.dispose();
    settingsSection.dispose();
    _focus.dispose();
    _searchFocus.dispose();
    ArcTemp.clear();
    super.dispose();
  }

  // ------------------------------------------------------------ host

  /// What backups cover right now, from Settings › Backup.
  BackupScope _backupScope() {
    final f = widget.backupScope;
    if (f != null) return f();
    final s = engine.settings;
    return BackupScope(roots: engine.backupRoots, last: s.lastBackup, running: engine.backingUp, hasPlaces: s.backupPlaces.isNotEmpty);
  }

  bool get _showBackup => engine.settings.feature('backup');
  bool get _showLock => widget.encryption.available;

  @override
  bool get statusColumn => (_showBackup || _showLock || cloud.accounts.isNotEmpty) && !look.columnsOff.contains('status') && (ctl.statusCol || context.fit.large);

  @override
  Set<String> get columnsOff => look.columnsOff;

  @override
  Widget statusCell(FsItem it, {required bool onSel, bool words = true}) => StatusCell(item: it, onSelection: onSel, words: words);

  List<(String, Widget)> _statusRows(BuildContext ctx, FsItem it) => statusRows(ctx, it, lastBackup: engine.settings.lastBackup);

  @override
  int? folderCount(FsItem it) {
    // Nobody asked the cloud yet: better no number than "0 items".
    if (cloud.accounts.isNotEmpty && ctl.counts[it.path] == 0) {
      if (cloud.find(it.path) case (final s, final rel)? when !s.knows(rel)) return null;
    }
    return ctl.counts[it.path];
  }

  final _tags = <String, (DateTime, Color?)>{};
  @override
  Color? tagOf(FsItem it) {
    if (it.archive != null) return null;
    // Read once a second at most, not for every row of every frame.
    final hit = _tags[it.path], now = DateTime.now();
    if (hit != null && now.difference(hit.$1).inMilliseconds < 1000) return hit.$2;
    final t = tagColors[notes.of(it.path).tag];
    if (_tags.length > 4000) _tags.clear();
    _tags[it.path] = (now, t == null ? null : Color(t));
    return _tags[it.path]!.$2;
  }

  void _setTag(List<String> paths, String? tag) {
    final was = {for (final x in paths) x: notes.of(x).tag};
    Future<void> put(Map<String, String?> m) async {
      for (final e in m.entries) {
        await notes.setTag(e.key, e.value);
      }
      _tags.clear();
      _redraw();
    }

    unawaited(put({for (final x in paths) x: tag}).then((_) => ops.didChange('Tag', paths, () => put(was))));
  }

  @override
  VoidCallback? get askAccess => Platform.isAndroid
      ? () async {
          await Navigator.of(context).push(fade(const PermsScreen(fromSettings: true)));
          ctl.refresh();
        }
      : null;

  /// Same drive: drags move. Another drive: drags copy (like Explorer and Finder). Ctrl copies,
  /// Shift moves.
  bool _dragMoves(List<String> paths, String dir) {
    // Files from other apps are always copied.
    final keys = SystemDrag.instance.keys;
    if (keys?.external ?? false) return false;
    if (keys?.ctrl ?? ctrlDown) return false;
    if (keys?.shift ?? shiftDown) return true;
    String driveOf(String x) {
      var best = '';
      for (final d in ctl.drives.where((d) => d.mounted)) {
        if ((p.isWithin(d.path, x) || p.equals(d.path, x)) && d.path.length > best.length) best = d.path;
      }
      for (final n in places.where((n) => n.path != null)) {
        if (p.isWithin(n.path!, x) || p.equals(n.path!, x)) best = n.path!;
      }
      return best;
    }

    final to = driveOf(dir);
    return paths.every((x) => driveOf(x) == to);
  }

  @override
  bool canDragOut(List<String> paths) => paths.every((x) => ctl.inArchive(x) == null) && (cloud.accounts.isEmpty || !_hasOnline(paths));

  @override
  Future<void> dropPaths(List<String> paths, String dir) async {
    if (paths.isEmpty) return;
    await ctl.transfer(paths, dir, move: _dragMoves(paths, dir));
  }

  @override
  Future<void> dropOnTrash(List<String> paths) async {
    if (ctl.fixed) return;
    final left = await _deleteOnline(paths);
    if (left == null || left.isEmpty) return;
    paths = left;
    final recs = await ops.moveToTrash(paths).catchError((_) => <TrashRecord>[]);
    if (recs.isNotEmpty) ctl.say(recs.length == 1 ? 'Moved “${recs.first.name}” to the $trashName' : 'Moved ${recs.length} items to the $trashName', undo: true);
  }

  @override
  Future<void> dropOnDevice(List<String> paths, Peer peer) => _sendTo(peer, paths);

  /// Sends without leaving what's open: progress shows in the transfers button.
  Future<void> _sendTo(Peer peer, List<String> paths) async {
    if (!engine.settings.feature('send')) return;
    if (!engine.isOnline(peer.id)) {
      ctl.say('${peer.name} is offline. Open FluidFiles on it, then try again.', error: true);
      return;
    }
    final real = await _realFiles(paths);
    if (real.isEmpty || !mounted) return;
    final t = await startSendPaths(context, peer, real, stay: true);
    if (t != null) ctl.say('Sending ${t.title} to ${peer.name}');
  }

  /// Files inside an archive are unpacked first, so they can be sent or shared.
  /// Files in a hidden Android folder are copied out first.
  Future<List<String>> _realFiles(List<String> paths) async {
    final out = <String>[];
    if (!await _fetchFirst([for (final x in paths) if (ctl.inArchive(x) == null) x])) return out;
    for (final x in paths) {
      final a = ctl.inArchive(x);
      if (a == null) {
        final f = await ctl.guard(() => HiddenFolders.readable(x));
        if (f != null) out.add(f);
      } else {
        final f = await ctl.guard(() => ctl.withPassword(a.$1, (pw) => ops.extractTemp(a.$1, a.$2, password: pw)));
        if (f != null) out.add(f);
      }
    }
    return out;
  }

  @override
  void dropOnNearby(List<String> paths) => openNearby(paths);

  Future<void> openNearby(List<String> paths) async {
    final real = await _realFiles(paths);
    if (!mounted) return;
    setState(() => sendList = {...sendList, ...real}.toList());
    ctl.go(const Loc.app('nearby'));
  }

  Future<ConflictAnswer?> _askConflict(Conflict c, int remaining) {
    if (!mounted) return Future.value(null);
    return showFmDialog<ConflictAnswer>(context, (_) => ConflictDialog(conflict: c, remaining: remaining, icon: (it, s) => BigIcon(it, size: s)));
  }

  Future<TroubleChoice> _askTrouble(String path, String message) async {
    if (!mounted) return TroubleChoice.stop;
    return await showFmDialog<TroubleChoice>(context, width: 420, dismissible: false, (_) => TroubleDialog(name: p.basename(path), message: message, users: Platform.isWindows ? InUseList(path) : null)) ?? TroubleChoice.stop;
  }

  /// Opens folders other apps asked for, each in a tab, and shows files in theirs.
  Future<void> openPaths(List<String> paths) async {
    for (final x in paths) {
      final l = await FileSystemEntity.isDirectory(x) ? Loc.dir(p.normalize(x)) : null;
      if (!mounted) return;
      if (l != null && ctl.tabs.length == 1 && ctl.pane.loc == Loc.dir(ctl.home) && ctl.pane.back.isEmpty) {
        ctl.go(l); // just started: no need for a second tab
      } else if (l != null) {
        ctl.newTab(l);
      } else if (await FileSystemEntity.isFile(x)) {
        ctl.newTab(Loc.dir(p.dirname(x)));
        await ctl.reveal(x);
      }
    }
  }

  /// Opens a file with what was remembered for it, else with the system's choice.
  Future<void> _openFile(String path) async {
    final a = openChoices.of(path);
    if (a != null && a != AppRef.self) {
      if (await openIn(path, a)) return;
      ctl.say('${a.name} couldn’t open it. Using the system’s choice.', error: true);
    }
    final program = await Program.of(path);
    if (program != null) return _runProgram(path, program);
    if (await openWithSystem(path) || !mounted) return;
    if (await FileSystemEntity.type(path) == FileSystemEntityType.notFound) return ctl.say('“${p.basename(path)}” isn’t there any more.', error: true);
    if (mounted) await chooseApp(context, path);
  }

  /// Programs only run after a yes: a double-click on a download is easily made.
  Future<void> _runProgram(String path, Program program) async {
    if (!mounted) return;
    final name = program.name ?? p.basename(path), script = program.kind == ProgramKind.script;
    final how = await showFmDialog<String>(
      context,
      width: 460,
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FmTitle('Run “$name”?'),
          Text(
            '${script ? 'This is a script: text that runs as a program.' : 'This is a program.'} Only run it if you trust where it came from.${program.ready ? '' : ' It also gets the permission to run.'}',
            style: TextStyle(fontSize: FmText.body, color: c.fm.mut),
          ),
          FmButtons(
            lead: script ? FmBtn('Open as text', onTap: () => Navigator.of(c).pop('text')) : null,
            [
              FmBtn('Cancel', onTap: () => Navigator.of(c).pop()),
              if (program.maybeTerminal) FmBtn('Run in terminal', onTap: () => Navigator.of(c).pop('terminal')),
              FmBtn('Run', primary: true, onTap: () => Navigator.of(c).pop('run')),
            ],
          ),
        ],
      ),
    );
    if (how == null || !mounted) return;
    if (how == 'text') {
      if (!await openWithSystem(path) && mounted) await chooseApp(context, path);
      return;
    }
    final problem = await program.run(path, terminal: how == 'terminal');
    if (problem != null) ctl.say('“$name” couldn’t be started. $problem', error: true);
  }

  // ------------------------------------------------------------ drives and network

  void _newDrive(Drive d) {
    if (!mounted) return;
    if (d.mounted) unawaited(_goOn());
    if (engine.settings.driveOpen && d.mounted) {
      ctl.newTab(Loc.dir(d.path));
    } else {
      ctl.say('Found “${d.name}”', action: 'Open', onAction: () => openDrive(d));
    }
  }

  @override
  Future<void> openDrive(Drive d) async {
    String? password, problem;
    while (true) {
      if (d.locked && !Platform.isWindows) {
        if (!mounted) return;
        password = await askDrivePassword(context, d.name, problem);
        if (password == null || !mounted) return;
      }
      try {
        ctl.go(Loc.dir(await drives.mount(d, password: password)));
        return;
      } on DriveError catch (e) {
        if (!mounted) return;
        // A wrong password can be typed again.
        if (password != null && e.message.contains('password isn’t right')) {
          problem = '${e.message} Try again.';
          continue;
        }
        return ctl.say(e.message, error: true);
      }
    }
  }

  @override
  Future<void> unmountDrive(Drive d) async {
    _leave(d.path);
    try {
      await drives.unmount(d);
      ctl.say('Unmounted “${d.name}”');
    } on DriveError catch (e) {
      if (e.busy && mounted && await showInUse(context, d.path, title: '“${d.name}” is in use', why: 'It can’t be unplugged safely while a program has something open on it.')) return unmountDrive(d);
      ctl.say(e.message, error: true);
    }
  }

  @override
  void addDrive() => showAddDrive(context, drives, save: _saveDrives, onOpen: (x) => ctl.go(Loc.dir(x)), say: ctl.say);

  void _saveDrives() {
    engine.settings.drives = [for (final x in drives.pins) x.toJson()];
    unawaited(engine.save());
  }

  @override
  Future<void> driveMenuAt(Drive d, Offset at) async {
    final startup = Platform.isLinux && await inFstab(d.uuid), it = d.mounted ? await FsItem.stat(d.path) : null;
    if (!mounted) return;
    final own = driveMenu(context, d, drives, onOpen: () => openDrive(d), onEject: () => ejectDrive(d), onUnmount: () => unmountDrive(d), save: _saveDrives, say: ctl.say, startup: startup);
    return showFmMenu(context, at, [
      ...own,
      if (it != null) ...[
        const MenuSpec.divider(),
        MenuSpec('Open in new tab', icon: Icons.tab_rounded, onTap: () => ctl.newTab(Loc.dir(d.path))),
        MenuSpec('See what takes space', icon: Icons.donut_large_rounded, onTap: () => openSpace(d.path)),
        if (!Platform.isAndroid) MenuSpec('Open terminal here', icon: Icons.terminal_rounded, onTap: () => terminal(d.path)),
        ..._tail(at, items: [it]),
      ],
    ]);
  }

  @override
  Future<void> ejectDrive(Drive d) async {
    // Nothing of ours may keep it busy.
    _leave(d.path);
    try {
      await drives.eject(d);
      ctl.say('“${d.name}” can be unplugged now');
    } on DriveError catch (e) {
      if (e.busy && mounted && await showInUse(context, d.path, title: '“${d.name}” is in use', why: 'It can’t be unplugged safely while a program has something open on it.')) return ejectDrive(d);
      ctl.say(e.message, error: true);
    }
  }

  /// Sends every pane that's on [root] home.
  void _leave(String root) {
    for (final t in ctl.tabs) {
      for (final pn in t.panes) {
        final at = pn.loc.path;
        if (at != null && (p.equals(at, root) || p.isWithin(root, at))) ctl.go(Loc.dir(ctl.home), on: pn, history: false);
      }
    }
  }

  void _savePlaces() {
    engine.settings.places = [for (final x in places) x.toJson()];
    unawaited(engine.save());
  }

  Future<void> _connectQuietly(NetPlace pl) async {
    try {
      final pw = pl.user == null ? null : await keychain.find(pl.url, pl.user!);
      pl.path = await connector.connect(pl.url, user: pl.user, password: pw, letter: pl.letter);
      _redraw();
    } catch (_) {
      // Not reachable now: it stays in the sidebar, dimmed, and connects when it's clicked.
    }
  }

  /// Connects as asked in the dialog, then opens the place.
  Future<void> _connect(ConnectAnswer a) async {
    final at = await connector.connect(a.url, user: a.user, password: a.password, letter: a.letter);
    if (a.remember && a.user != null && a.password != null && !await keychain.save(a.url, a.user!, a.password!)) {
      ctl.say('Connected, but this ${engine.kind} has no keychain to remember the password in.');
    }
    if (!mounted) return;
    var pl = places.where((x) => x.url == a.url).firstOrNull;
    if (pl == null && a.keep) places.add(pl = NetPlace(a.url, netName(a.url)));
    pl
      ?..user = a.user
      ..path = at
      ..atStart = a.atStart || pl.atStart
      ..letter = a.letter ?? pl.letter;
    _savePlaces();
    ctl.go(Loc.dir(at));
  }

  void connectToServer() => showConnect(context, connect: _connect);

  /// Opens a shared folder from the Network page: at once when it lets anyone in.
  Future<void> openShare(String url) async {
    final known = places.where((x) => x.url == url).firstOrNull;
    if (known != null) return openPlace(known);
    try {
      await _connect(ConnectAnswer(url));
    } on NetError catch (e) {
      if (!mounted) return;
      e.signIn ? await showConnect(context, url: url, signIn: true, connect: _connect) : ctl.say(e.message, error: true);
    }
  }

  @override
  Future<void> openPlace(NetPlace pl) async {
    final at = pl.path;
    if (at != null && await Directory(at).exists().timeout(const Duration(seconds: 5), onTimeout: () => false)) return ctl.go(Loc.dir(at));
    ctl.say('Connecting to ${pl.name}…');
    try {
      final pw = pl.user == null ? null : await keychain.find(pl.url, pl.user!);
      pl.path = await connector.connect(pl.url, user: pl.user, password: pw, letter: pl.letter);
      ctl
        ..hideToast()
        ..go(Loc.dir(pl.path!));
    } on NetError catch (e) {
      if (!mounted) return;
      ctl.hideToast();
      e.signIn ? await showConnect(context, url: pl.url, user: pl.user, signIn: true, connect: _connect) : ctl.say(e.message, error: true);
    }
  }

  // ------------------------------------------------------------ space

  /// "See what takes space" for a folder or drive.
  void openSpace(String root) {
    if (scan?.root != root) {
      scan?.dispose();
      scan = SpaceScan(root)..start();
    }
    ctl.go(const Loc.app('space'));
    _redraw();
  }

  // ------------------------------------------------------------ commands

  List<FsItem> get _sel => ctl.pane.selected;
  bool get _inTrash => ctl.pane.loc.kind == 'trash';
  bool get _inArc => ctl.pane.loc.isArc;

  void share() {
    if (!engine.settings.feature('send')) return;
    final s = ctl.selection;
    if (s.isNotEmpty && !_inTrash) openNearby(s);
  }

  /// Details beside the files, or over them when there's no room beside.
  bool get _sideOff => engine.settings.fm['sideOff'] == true;

  @override
  void toggleSidebar() {
    engine.settings.fm['sideOff'] = !_sideOff;
    unawaited(engine.store.saveSettings());
    _redraw();
  }

  void toggleDetails() => context.fit.detailsBeside ? ctl.toggleDetails() : ctl.toggleOver();

  Future<void> deleteForever() async {
    final n = ctl.selection.length;
    if (n == 0 || !_inTrash) return;
    if (await _confirm(n == 1 ? 'Delete “${ctl.pane.trash[ctl.selection.first]?.name ?? p.basename(ctl.selection.first)}” for good?' : 'Delete $n items for good?', 'This can’t be undone.', 'Delete')) await ctl.deleteForeverSel();
  }

  /// Shift+Delete: asks, then deletes without the Trash.
  Future<void> deleteNow() async {
    if (_inTrash) return deleteForever();
    final s = ctl.selection, n = s.length;
    if (n == 0 || ctl.fixed) return;
    if (await _confirm(n == 1 ? 'Delete “${p.basename(s.first)}” for good?' : 'Delete $n items for good?', 'It won’t go to the $trashName. This can’t be undone.', 'Delete')) await ctl.deleteNowSel();
  }

  /// One item is renamed in place, several in the Rename window.
  void rename() {
    final s = _sel;
    if (s.length < 2) return ctl.startRename();
    if (ctl.fixed) return;
    if (s.any((i) => i.online)) return ctl.say('Files that are only in the cloud are renamed one at a time.');
    unawaited(showRenameAll(context, ctl, s));
  }

  void quickLook() {
    if (!canQuickLook(ctl.pane) || _inTrash && _sel.isEmpty) return;
    unawaited(showQuickLook(context, ctl, onShare: engine.settings.feature('send') && !_inTrash ? share : null));
  }

  /// Selects what fits a pattern.
  Future<void> selectMatching() async {
    final t = TextEditingController(text: '*');
    final q = await showFmDialog<String>(
      context,
      width: 380,
      (c) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const FmTitle('Select by pattern'),
          Text('* stands for any text and ? for one letter, like *.jpg', style: TextStyle(fontSize: 14, color: c.fm.mut)),
          const SizedBox(height: 10),
          FmField(t, label: 'Pattern', autofocus: true, onSubmitted: (v) => Navigator.of(c).pop(v)),
          FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(c).pop()), FmBtn('Select', primary: true, onTap: () => Navigator.of(c).pop(t.text))]),
        ],
      ),
    );
    if (q == null || q.trim().isEmpty) return;
    final n = ctl.selectMatching(q);
    ctl.say(n == 0 ? 'Nothing here fits “$q”.' : 'Selected $n item${n == 1 ? '' : 's'}');
  }

  /// Every command and place, to find by typing.
  bool _finding = false;

  /// The command palette. [quick] is the same opened from another program, where the commands
  /// for what's selected here only show once they're typed.
  void palette({bool quick = false}) {
    if (_finding || !mounted) return;
    _finding = true;
    final files = ctl.pane.loc.hasFiles;
    void to(Loc l) => ctl.go(l);
    unawaited(
      showPalette(context, ctl, [
        for (final c in fmCommands)
          if ((files || !c.files) && c.id != 'palette') PaletteEntry(c.label, Icons.bolt_rounded, () => run(c.id), keys: _k(c.id)),
        PaletteEntry('Go to ${ctl.locName(Loc.dir(ctl.home))}', Icons.home_rounded, () => to(Loc.dir(ctl.home))),
        for (final e in ctl.dirs.entries)
          if (Directory(e.value).existsSync()) PaletteEntry('Go to ${ctl.locName(Loc.dir(e.value))}', Icons.folder_rounded, () => to(Loc.dir(e.value))),
        for (final x in ctl.pins) PaletteEntry('Go to ${ctl.locName(Loc.dir(x))}', Icons.folder_rounded, () => to(Loc.dir(x))),
        for (final x in ctl.visited) PaletteEntry(p.basename(x), Icons.history_rounded, () => to(Loc.dir(x)), keys: shortPlace(p.dirname(x), ctl.home), late: true),
        for (final d in ctl.drives.where((d) => d.mounted)) PaletteEntry('Go to ${d.name}', driveIcon(d.kind), () => to(Loc.dir(d.path))),
        for (final l in const [Loc.recent(), Loc.trash(), Loc.app('pc'), Loc.app('network'), Loc.app('activity')]) PaletteEntry('Go to ${ctl.locName(l)}', locIcon(l), () => to(l)),
        if (engine.settings.feature('send')) PaletteEntry('Go to Nearby', Icons.cell_tower_rounded, () => to(const Loc.app('nearby'))),
        if (_cloudPage) PaletteEntry('Go to Cloud and backup', Icons.cloud_rounded, openCloud),
      ], quick: quick).whenComplete(() => _finding = false),
    );
  }

  Future<void> emptyTrash() async {
    if (await _confirm('Empty the $trashName?', 'Everything in the $trashName is deleted for good. This can’t be undone.', 'Empty $trashName')) await ctl.emptyTrash();
  }

  /// Goes on with copies that were cut off when FluidFiles or the device stopped.
  Future<void> _goOn() async {
    if (!mounted || !CopyRules.of(engine.settings.fm).goOn) return;
    for (final c in ops.cutOff()) {
      final n = c.items.length, what = n == 1 ? '“${p.basename(c.items.first.$1)}”' : '$n items';
      unawaited(ctl.guard(() async {
        final r = await ops.goOn(c);
        if (r == null || r.canceled || r.failed > 0) return;
        ctl.say('${c.move ? 'Moved' : 'Copied'} $what to ${ctl.locName(Loc.dir(c.destDir))}, which was cut off before');
      }));
    }
  }

  Future<bool> _confirm(String title, String text, String action, {bool danger = true}) async =>
      await showFmDialog<bool>(
        context,
        width: 400,
        (c) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FmTitle(title),
            Text(text, style: TextStyle(fontSize: 14, color: c.fm.mut)),
            FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(c).pop(false)), FmBtn(action, primary: true, danger: danger, onTap: () => Navigator.of(c).pop(true))]),
          ],
        ),
      ) ==
      true;

  void copyPath() {
    final s = ctl.selection;
    final text = s.isEmpty ? (ctl.pane.loc.path ?? '') : s.join('\n');
    if (text.isEmpty) return;
    Clipboard.setData(ClipboardData(text: text));
    ctl.say(s.length > 1 ? 'Copied ${s.length} paths' : 'Copied the path');
  }

  bool get _twoFiles => _sel.length == 2 && !_inArc && _sel.every((i) => !i.isDir && !i.online);

  void compare() => _twoFiles ? unawaited(showCompare(context, _sel.first, _sel.last)) : ctl.say('Select two files to compare.');

  Future<void> flatten(String dir) async {
    if (await _confirm('Take all files out of the folders in “${ctl.locName(Loc.dir(dir))}”?', 'Files in every folder inside, however deep, come here. The empty folders go to the $trashName.', 'Take out')) await ctl.flatten(dir);
  }

  void copyText(String Function(String path) of) {
    Clipboard.setData(ClipboardData(text: ctl.selection.map(of).join('\n')));
    ctl.say('Copied');
  }

  Future<void> terminal([String? dir]) async {
    dir ??= (_sel.length == 1 && _sel.first.isDir && !_inArc) ? _sel.first.path : ctl.here;
    if (dir == null || Platform.isAndroid) return;
    if (!await openTerminal(dir)) ctl.say('No terminal app was found.', error: true);
  }

  /// Copies or moves the selection to a folder that's picked.
  Future<void> _toFolder({required bool move}) async {
    final s = ctl.selection;
    if (s.isEmpty) return;
    // ignore: deprecated_member_use
    final to = await FilePicker.getDirectoryPath(dialogTitle: move ? 'Move to' : 'Copy to', initialDirectory: ctl.here);
    if (to != null) await ctl.transfer(s, to, move: move);
  }

  Future<void> _extractTo(String archive) async {
    // ignore: deprecated_member_use
    final to = await FilePicker.getDirectoryPath(dialogTitle: 'Extract to', initialDirectory: p.dirname(archive));
    if (to != null) await ctl.extractAll(archive, into: to, after: engine.settings.arcAfter);
  }

  Future<void> extractAll(String archive) => ctl.extractAll(archive, after: engine.settings.arcAfter);

  Future<void> compress() async {
    final s = ctl.selection;
    final dir = ctl.here ?? (s.isEmpty ? null : p.dirname(s.first));
    if (s.isNotEmpty && dir != null && !ctl.fixed && await _fetchFirst(s) && mounted) await showCompress(context, ctl, s, dir);
  }

  bool get _canConvert => !ctl.fixed && ctl.here != null && _sel.every((i) => !i.isDir) && convertChoices(ctl.selection).isNotEmpty;

  Future<void> convert() async {
    final s = ctl.selection, dir = ctl.here;
    if (_canConvert && dir != null && await _fetchFirst(s) && mounted) await showConvert(context, ctl, s, dir);
  }

  /// "Change “Trip.zip”?", with what goes in and out.
  Future<bool> _askArc(String archive, List<String> add, List<String> remove) async {
    if (!mounted) return false;
    final c = context.fm, n = add.length, m = remove.length;
    String count(int n) => n == 1 ? '1 item' : '$n items';
    final what = [if (n > 0) 'Adds ${count(n)}', if (m > 0) 'removes ${count(m)}'].join(' and ');
    final l = [for (final x in add) (Icons.add_rounded, p.basename(x)), for (final x in remove) (Icons.remove_rounded, p.posix.basename(x))];
    return await showFmDialog<bool>(
          context,
          width: 440,
          (context) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FmTitle('Change “${p.basename(archive)}”?', icon: Icons.folder_zip_rounded),
              Text('${what[0].toUpperCase()}${what.substring(1)}. The archive is written again and the old one goes to the $trashName.', style: TextStyle(fontSize: 14, color: c.mut)),
              const SizedBox(height: 8),
              for (final (icon, name) in l.take(6))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(icon, size: 20, color: c.mut),
                      const SizedBox(width: 10),
                      Expanded(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, color: c.ink))),
                    ],
                  ),
                ),
              if (l.length > 6) Text('and ${l.length - 6} more', style: TextStyle(fontSize: 14, color: c.mut)),
              FmButtons([FmBtn('Cancel', onTap: () => Navigator.of(context).pop(false)), FmBtn('Save archive', primary: true, onTap: () => Navigator.of(context).pop(true))]),
            ],
          ),
        ) ??
        false;
  }

  Future<void> organize([String? dir]) async {
    if (dir != null) {
      final all = await ctl.guard(() => listFolder(dir));
      if (all != null && mounted) await showOrganize(context, ctl, notes, dir, all: all, sel: const []);
      return;
    }
    final here = ctl.here;
    if (here != null) await showOrganize(context, ctl, notes, here, all: ctl.pane.all, sel: _sel);
  }

  /// Properties of the selection, or of the open folder when nothing is selected.
  Future<void> properties([List<FsItem>? items]) async {
    if (ctl.fixed) return;
    var l = items ?? _sel;
    if (l.isEmpty && ctl.here != null) l = [?await FsItem.stat(ctl.here!)];
    if (l.isEmpty || !mounted) return;
    if (l.first.online) {
      final at = cloud.find(l.first.path);
      if (at != null) await _onlineProps(l.first, at.$1, at.$2);
      return;
    }
    l = [for (final x in l) if (!x.online) x];
    if (engine.settings.propsOpens == 'system' && Desk.here.properties.isNotEmpty) return systemProperties(l);
    await showProperties(context, ctl, notes, l);
    _tags.clear();
    _redraw();
  }

  Future<void> systemProperties([List<FsItem>? items]) async {
    final l = [for (final x in items ?? _sel) x.path];
    if (l.isEmpty && ctl.here != null) l.add(ctl.here!);
    if (!await openSystemProperties(l)) ctl.say('${Desk.here.properties} couldn’t be opened.', error: true);
  }

  void editPath() {
    if (ctl.pane.loc.isApp) return;
    ctl.editingPath = true;
    _redraw();
  }

  /// Runs a command by its id (from a shortcut).
  void run(String id) {
    switch (id) {
      case 'cut':
        ctl.copySel(cut: true);
      case 'copy':
        ctl.copySel();
      case 'paste':
        ctl.paste();
      case 'rename':
        rename();
      case 'delete':
        _inTrash ? deleteForever() : ctl.trashSel();
      case 'deleteNow':
        deleteNow();
      case 'duplicate':
        if (!ctl.fixed) ctl.duplicate();
      case 'link':
        if (!ctl.fixed && !Platform.isAndroid) ctl.linkSel();
      case 'undo':
        ctl.undo();
      case 'redo':
        ctl.redo();
      case 'invert':
        ctl.invertSelection();
      case 'match':
        selectMatching();
      case 'look':
        quickLook();
      case 'palette':
        palette();
      case 'newFolder':
        ctl.newFolder();
      case 'selectAll':
        ctl.selectAll();
      case 'share':
        share();
      case 'props':
        properties();
      case 'more':
        final box = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
        _systemMenu(box?.localToGlobal(Offset(math.min(260, box.size.width / 3), 60)) ?? Offset.zero);
      case 'organize':
        organize();
      case 'compress':
        compress();
      case 'convert':
        convert();
      case 'space':
        openSpace(_sel.length == 1 && _sel.first.isDir && !ctl.fixed ? _sel.first.path : ctl.here ?? ctl.home);
      case 'up':
        ctl.up();
      case 'back':
        ctl.back();
      case 'forward':
        ctl.forward();
      case 'path':
        editPath();
      case 'search':
        if (ctl.pane.loc.hasFiles) _searchFocus.requestFocus();
      case 'refresh':
        ctl.refresh();
      case 'newTab':
        ctl.newTab();
      case 'closeTab':
        ctl.closeTab(ctl.tab);
      case 'reopenTab':
        ctl.reopenTab();
      case 'nextTab':
        ctl.selectTab((ctl.tab + 1) % ctl.tabs.length);
      case 'split':
        ctl.toggleSplit();
      case 'switchPane':
        ctl.switchPane();
      case 'copyOver':
        ctl.toOtherPane(move: false);
      case 'moveOver':
        if (!ctl.fixed) ctl.toOtherPane(move: true);
      case 'comparePanes':
        ctl.comparePanes();
      case 'withSelection':
        if (!ctl.fixed) ctl.folderWithSelection();
      case 'dups':
        if (ctl.here != null) unawaited(showDuplicates(context, ctl, _sel.length == 1 && _sel.first.isDir ? _sel.first.path : ctl.here!));
      case 'compare':
        compare();
      case 'flatten':
        if (ctl.here != null) flatten(ctl.here!);
      case 'commit':
        if (git.repo != null) unawaited(openGit());
      case 'shelf':
        ctl.toggleShelf();
      case 'toShelf':
        if (_sel.isNotEmpty) ctl.toShelf([for (final x in _sel) x.path]);
      case 'folderList':
        if (ctl.here != null) unawaited(showFolderList(context, ctl));
      case 'spaces':
        unawaited(showSpaces(context, ctl));
      case 'sideTabs':
        ctl.toggleSideTabs();
      case 'checks':
        ctl.toggleChecks();
      case 'tree':
        ctl.setTree(!ctl.tree);
      case 'copyPath':
        copyPath();
      case 'terminal':
        terminal();
      case 'hidden':
        ctl.toggleHidden();
      case 'details':
        toggleDetails();
      case 'settings':
        ctl.go(const Loc.app('settings'));
      default:
        final v = ViewMode.values.asNameMap()[id.replaceFirst('view.', '')];
        if (v != null) ctl.setView(v);
    }
  }

  @override
  void itemMenu(FsItem it, Offset at, PaneState pane) => _itemMenu(it, at, pane);
  @override
  void backgroundMenu(Offset at, PaneState pane) => _backgroundMenu(at, pane);
  @override
  void placeMenu(Loc l, Offset at) => _placeMenu(l, at);

  /// The system's own menu for [items], or the selection.
  Future<void> systemMenu(Offset at, {List<FsItem>? items}) => _systemMenu(at, items: items);

  @override
  void networkMenu(NetPlace pl, Offset at) => _netMenu(pl, at);
  @override
  void openCloud([String? view]) {
    cloudView.value = view;
    ctl.go(const Loc.app('cloud'));
  }

  @override
  void cloudMenu(CloudAccount a, Offset at) => _accountMenu(a, at);

  // ------------------------------------------------------------ keys

  bool get _editing {
    final ctx = FocusManager.instance.primaryFocus?.context;
    return ctx != null && (ctx.widget is EditableText || ctx.findAncestorWidgetOfExactType<EditableText>() != null);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    if (_editing) return KeyEventResult.ignored;
    final k = e.logicalKey, shift = shiftDown;
    final files = ctl.pane.loc.hasFiles;
    final combo = comboOf(k);
    final cmd = combo == null ? null : commandFor(combo, look.keys);
    if (cmd != null && (files || !cmd.files)) {
      run(cmd.id);
      return KeyEventResult.handled;
    }
    bool go(VoidCallback f) {
      f();
      return true;
    }

    var handled = false;
    if (ctrlDown) {
      handled = switch (k) {
        LogicalKeyboardKey.tab => go(() => ctl.selectTab((ctl.tab + ctl.tabs.length - 1) % ctl.tabs.length)),
        LogicalKeyboardKey.equal || LogicalKeyboardKey.add || LogicalKeyboardKey.numpadAdd => go(() => ctl.setIconSize(ctl.iconSize + 16)),
        LogicalKeyboardKey.minus || LogicalKeyboardKey.numpadSubtract => go(() => ctl.setIconSize(ctl.iconSize - 16)),
        LogicalKeyboardKey.arrowUp => go(ctl.up),
        LogicalKeyboardKey.arrowDown when files => go(ctl.openSelected),
        LogicalKeyboardKey.keyY => go(ctl.redo),
        LogicalKeyboardKey.enter when files => go(_openInTabs),
        _ => false,
      };
      // Ctrl+1 to 5 are the views; Alt+1 to 9 the tabs.
    } else if (altDown) {
      final n = k.keyId - LogicalKeyboardKey.digit1.keyId;
      handled = k == LogicalKeyboardKey.arrowUp ? go(ctl.up) : n >= 0 && n < 9 && go(() => ctl.selectTab(n == 8 ? ctl.tabs.length - 1 : n));
    } else if (files) {
      final pn = ctl.pane, x = pn.stepX, y = pn.stepY;
      handled = switch (k) {
        LogicalKeyboardKey.arrowDown => go(() => ctl.moveFocus(y, shift: shift)),
        LogicalKeyboardKey.arrowUp => go(() => ctl.moveFocus(-y, shift: shift)),
        LogicalKeyboardKey.arrowRight when x > 0 => go(() => ctl.moveFocus(x, shift: shift)),
        // In columns, like Finder: into the folder, and back out of it.
        LogicalKeyboardKey.arrowRight when ctl.view == ViewMode.columns => go(() {
          if (_sel.length == 1 && _sel.first.isDir) ctl.openSelected();
        }),
        LogicalKeyboardKey.arrowLeft when ctl.view == ViewMode.columns => go(ctl.up),
        LogicalKeyboardKey.pageDown => go(() => ctl.moveFocus(pn.page, shift: shift)),
        LogicalKeyboardKey.pageUp => go(() => ctl.moveFocus(-pn.page, shift: shift)),
        LogicalKeyboardKey.arrowLeft when x > 0 => go(() => ctl.moveFocus(-x, shift: shift)),
        LogicalKeyboardKey.home => go(() => ctl.focusEdge(false, shift: shift)),
        LogicalKeyboardKey.end => go(() => ctl.focusEdge(true, shift: shift)),
        LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter => go(ctl.openSelected),
        LogicalKeyboardKey.contextMenu => go(_menuFromKeys),
        LogicalKeyboardKey.tab when ctl.split => go(() => ctl.activate(ctl.otherPane!)),
        LogicalKeyboardKey.escape => go(() {
          if (ctl.detailsOver) return ctl.toggleOver(false);
          ctl.pane.query.isNotEmpty ? ctl.clearSearch() : ctl.clearSelection();
        }),
        _ => false,
      };
      if (!handled && e.character != null && e.character!.length == 1 && e.character!.trim().isNotEmpty) {
        ctl.typeAhead(e.character!);
        handled = true;
      }
    }
    return handled ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  /// Ctrl+Enter opens folders in new tabs.
  void _openInTabs() {
    for (final it in _sel.where((i) => i.isDir && i.archive == null)) {
      ctl.newTab(Loc.dir(it.path), true);
    }
  }

  void _menuFromKeys() {
    final box = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
    final at = box?.localToGlobal(Offset(math.min(260, box.size.width / 3), 60)) ?? Offset.zero;
    final f = ctl.pane.focused ?? _sel.firstOrNull;
    f == null ? backgroundMenu(at, ctl.pane) : itemMenu(f, at, ctl.pane);
  }

  /// The system's Back (Android): closes what's open on top first, then goes back a folder.
  void _onBack() {
    if (placesOpen) return setState(() => placesOpen = false);
    if (ctl.detailsOver) return ctl.toggleOver(false);
    final l = ctl.pane.loc;
    final nav = l.isApp ? _navKeys[l.app]?.currentState : null;
    if (nav != null && nav.canPop()) {
      nav.pop();
    } else if (l == const Loc.app('settings') && settingsSection.value != null && !context.fit.detailsBeside) {
      settingsSection.value = null;
    } else if (l == const Loc.app('cloud') && cloudView.value != null) {
      cloudView.value = null;
    } else if (ctl.pane.query.isNotEmpty) {
      ctl.clearSearch();
    } else if (ctl.pane.sel.isNotEmpty) {
      ctl.clearSelection();
    } else if (ctl.canBack) {
      ctl.back();
    } else if (Platform.isAndroid) {
      SystemNavigator.pop();
    }
  }

  // ------------------------------------------------------------ building

  @override
  Widget build(BuildContext context) {
    final c = FmColors.of(look, MediaQuery.platformBrightnessOf(context));
    return FmTheme(
      c: c,
      child: Theme(
        data: c.theme(Theme.of(context)),
        child: PopScope(
          canPop: false,
          onPopInvokedWithResult: (did, _) {
            if (!did) _onBack();
          },
          child: FmFocus(
            node: _focus,
            child: Listener(
              onPointerDown: (e) {
                if (e.buttons & kBackMouseButton != 0) _onBack();
                if (e.buttons & kForwardMouseButton != 0) ctl.forward();
              },
              child: Focus(
              focusNode: _focus,
              autofocus: true,
              onKeyEvent: _onKey,
              child: Builder(
                builder: (context) => Material(
                  color: c.bg,
                  // The bars make room for the window's buttons themselves, except in the phone layout.
                  child: _UnderButtons(
                    on: AppWindow.instance.over && !context.fit.compact,
                    child: ColoredBox(
                      color: c.bg,
                      child: FmStatus(backup: _showBackup ? _backupScope() : null, encryption: widget.encryption, showBackup: _showBackup, showLock: _showLock, cloud: cloud.accounts.isEmpty ? null : cloud.stateOf, cloudTick: _cloudTick, child: _frame(context, c)),
                    ),
                  ),
                ),
              ),
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _frame(BuildContext context, FmColors c) {
    final fit = context.fit;
    final l = ctl.pane.loc;
    final over = ctl.detailsOver && !fit.detailsBeside && l.hasFiles;
    final nav = BottomNav.room(context);
    final body = KeyedSubtree(
      key: _bodyKey,
      child: ShapeFade(
        shape: fit.shape,
        // Lists scroll on behind the floating bar; the app's own pages end above it.
        child: l.isApp ? Padding(padding: EdgeInsets.only(bottom: math.max(0, nav - 8)), child: _app(l)) : _panes(c, fit),
      ),
    );
    final middle = Stack(
      children: [
        Positioned.fill(
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(border: fit.compact ? null : Border(top: BorderSide(color: c.line))),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: body),
                if (ctl.detailsPane && fit.detailsBeside && l.hasFiles) _details(),
              ],
            ),
          ),
        ),
        if (over && !fit.compact) ...[
          Positioned.fill(child: _Scrim(onTap: () => ctl.toggleOver(false))),
          Positioned(right: 9, top: 9, bottom: 9, child: _SlideIn(from: 30, child: _details(over: true))),
        ],
        if (ops.jobs.isNotEmpty && l != const Loc.app('activity')) Positioned(right: fit.compact ? 14 : 18, left: fit.compact ? 14 : null, bottom: nav + 10, child: SizedBox(width: fit.compact ? null : math.min(350, fit.w - 120), child: JobsView(jobs: ops.jobs))),
        if (ctl.toast != null)
          Positioned(
            left: 14,
            right: 14,
            bottom: nav + 14,
            child: Center(
              child: ToastView(toast: ctl.toast!, onUndo: ctl.undo, onClose: ctl.hideToast),
            ),
          ),
      ],
    );
    final sidebar = !fit.compact && (fit.rail || !_sideOff);
    final sideTabs = ctl.sideTabs && fit.detailsBeside ? TabStrip(ctl: ctl, onDrop: dropPaths, side: true) : null;
    final main = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _toolbar(c, fit),
        if (ctl.tabs.length > 1 && sideTabs == null) TabStrip(ctl: ctl, onDrop: dropPaths),
        if (l.hasFiles && (ctl.pane.query.isNotEmpty || !ctl.pane.filter.isEmpty)) SearchScope(ctl: ctl),
        if (l.isArc) _archiveBar(c, l),
        // Without the sidebar the window's buttons are in the corner, and the tabs start below them.
        Expanded(child: sideTabs != null && !sidebar ? Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [sideTabs, const SizedBox(width: 8), Expanded(child: middle)]) : middle),
        if (ctl.shelfOpen && l.hasFiles && !fit.tiny) Padding(padding: EdgeInsets.only(top: 8, bottom: nav), child: ShelfBar(ctl: ctl)),
        if (fit.statusBar) _status(c, fit),
      ],
    );
    return Stack(
      children: [
        Positioned.fill(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sidebar) FmSidebar(host: this, rail: fit.rail),
              if (sidebar) ?sideTabs,
              Expanded(key: const ValueKey('fm-main'), child: main),
            ],
          ),
        ),
        if (fit.compact) ...[
          if (placesOpen) ...[
            Positioned.fill(child: _Scrim(onTap: () => setState(() => placesOpen = false))),
            Positioned(
              left: 9,
              top: 9,
              bottom: nav,
              width: math.min(320, fit.w * .86),
              child: _SlideIn(
                from: -60,
                child: Material(
                  elevation: 8,
                  borderRadius: BorderRadius.circular(20),
                  clipBehavior: Clip.antiAlias,
                  child: Listener(
                    // Going somewhere closes the drawer.
                    onPointerUp: (_) => WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && placesOpen && ctl.pane.loc != l) setState(() => placesOpen = false);
                    }),
                    child: FmSidebar(host: this, drawer: true),
                  ),
                ),
              ),
            ),
          ],
          Positioned(
            left: 14,
            right: 14,
            bottom: fit.tiny ? 6 : 14,
            child: BottomNav(
              ctl: ctl,
              nearby: engine.settings.feature('send'),
              cloudBusy: _cloudPage ? UploadSum.now().live > 0 : null,
              placesOpen: placesOpen,
              onPlaces: () {
                // On another page, Files goes back to the files; then it opens the places.
                if (ctl.pane.loc.isDir || placesOpen) return setState(() => placesOpen = !placesOpen);
                final last = ctl.pane.back.where((x) => x.isDir).lastOrNull;
                ctl.go(last ?? Loc.dir(ctl.home));
              },
            ),
          ),
          if (over) ...[
            Positioned.fill(child: _Scrim(onTap: () => ctl.toggleOver(false))),
            Positioned.fill(
              child: Align(
                alignment: Alignment.bottomCenter,
                child: FmSheet(maxFraction: .7, child: _details(over: true)),
              ),
            ),
          ],
        ],
      ],
    );
  }

  Widget _details({bool over = false}) => DetailsPane(host: this, actions: _quickActions, statusRows: _statusRows, notes: notes, backupRow: _backupRow, over: over);

  /// "Back up this folder", as a switch.
  Widget? _backupRow(FsItem dir) {
    if (!_showBackup || p.equals(dir.path, '/')) return null;
    final c = context.fm;
    final root = engine.backupRootOf(dir.path), whole = root != null && p.equals(root, dir.path);
    final s = engine.settings;
    final where = s.backupPlaces.isEmpty ? null : s.backupPlaces.first.name;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Icon(Icons.backup_outlined, size: 20, color: c.mut),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Back up this folder', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.ink)),
                Text(
                  root == null
                      ? 'Keeps copies on a drive or another device'
                      : !whole
                      ? 'Included with “${p.basename(root)}”'
                      : where == null
                      ? 'Choose where backups go'
                      : 'To $where${s.autoBackup ? ' · every day' : ''}',
                  style: TextStyle(fontSize: 12.5, color: c.mut),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IgnorePointer(
            ignoring: root != null && !whole,
            child: Opacity(
              opacity: root != null && !whole ? .5 : 1,
              child: Toggle(root != null, (on) async {
                await engine.setFolderBackup(dir.path, on);
                // Without a place for backups the switch would do nothing.
                if (on && s.backupPlaces.isEmpty && mounted) await showPlaces(context);
              }),
            ),
          ),
        ],
      ),
    );
  }

  Widget _archiveBar(FmColors c, Loc l) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
    padding: const EdgeInsets.fromLTRB(14, 7, 7, 7),
    decoration: BoxDecoration(color: c.s1, borderRadius: BorderRadius.circular(14)),
    child: Row(
      children: [
        Icon(Icons.folder_zip_rounded, size: 20, color: c.mut),
        const SizedBox(width: 8),
        Expanded(
          child: Text('Inside ${p.basename(l.path!)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c.mut)),
        ),
        const SizedBox(width: 8),
        FmBtn('Extract all', icon: Icons.unarchive_rounded, onTap: () => extractAll(l.path!)),
      ],
    ),
  );

  /// What the toolbar has no room for right now; the More menu has it instead.
  Set<String> _folded = {};

  /// One bar: back and forward, the name of what's open, then round groups of buttons and the
  /// search box. What doesn't fit folds away step by step; More always stays. In the phone
  /// layout the name and the search box get rows of their own.
  Widget _toolbar(FmColors c, Fit fit) => WindowHandle(
    child: LayoutBuilder(
      builder: (context, box) {
        final l = ctl.pane.loc, files = l.hasFiles;
        final rows = fit.compact && !fit.short; // name and search below the buttons
        final on = look.toolbar, sel = ctl.selection.isNotEmpty, dir = ctl.here != null, fixed = ctl.fixed;
        final picking = ctl.picking && fit.compact;
        final room = AppWindow.instance.room(look.uiScale / 100);
        final hidden = _sideOff && !fit.compact && !fit.rail;
        final left = hidden && room.$1 > 0 ? room.$1 + 14 : 16.0, right = fit.compact ? 16.0 : 14 + room.$2;
        final bw = context.tall(fit.compact ? 44 : fit.short ? 34 : 40);
        double group(int n) => n == 0 ? 0 : n * bw + 16; // with its padding, edge and the gap after it

        // ---- what there could be
        final doing = <String>[
          if (_inTrash) ...['restore', 'forever', 'empty'] else if (files) ...[
            if (on.contains('new') && !picking) 'new',
            if (on.contains('share') && engine.settings.feature('send') && (!fit.compact || picking)) 'share',
            for (final x in const ['cut', 'copy', 'paste', 'rename', 'delete', 'organize'])
              if (on.contains(x) || x == 'delete' && picking) x,
          ],
        ];
        final side = <String>[
          if (on.contains('transfers') && _transfersShown) 'transfers',
          if (on.contains('cloud') && _cloudPage && !picking) 'cloud',
          if (files && on.contains('split') && !fit.compact) 'split',
          if (files && on.contains('details') && !fit.compact) 'details',
        ];
        final look_ = <String>[if (files && !picking && on.contains('view')) 'view', if (files && !picking && on.contains('sort') && !rows) 'sort'];
        final gone = <String>{if (fit.compact) ...{'sort', 'details', 'share'}};
        var modes = look_.contains('view') && fit.w >= Breakpoints.viewButtons;
        final searching = _searchFocus.hasFocus || ctl.pane.query.isNotEmpty;
        var search = !files || rows ? 0.0 : fit.searchFolds && !searching ? group(1) : searching ? 230.0 : fit.w >= 1240 ? 220.0 : fit.w >= Breakpoints.details ? 170.0 : 140.0;

        // ---- folding, least needed first
        final nav = [if (hidden) bw + 10, group((fit.compact ? 1 : 2) + (on.contains('up') ? 1 : 0))].fold(0.0, (a, x) => a + x);
        int count(List<String> x) => x.where((i) => !gone.contains(i)).length;
        double need() =>
            left + right + nav + (rows ? 0 : context.tall(fit.compact ? 70 : 100)) + search +
            (modes ? 5 * bw + 42 : group(count(look_.where((x) => x == 'view').toList()))) + group(count(look_.where((x) => x == 'sort').toList())) +
            (files ? group(count(doing) + 1) : 0) + group(count(side));
        final steps = <VoidCallback>[
          () => modes = false,
          for (final x in const ['organize', 'paste', 'copy', 'cut', 'rename', 'delete', 'split', 'sort']) if (!(x == 'delete' && picking)) () => gone.add(x),
          if (search > 0 && !searching) () => search = math.min(search, 140),
          if (search > 0 && !searching) () => search = group(1),
          for (final x in const ['cloud', 'details', 'share', 'empty', 'view', 'transfers', 'forever', 'new']) () => gone.add(x),
        ];
        for (final step in steps) {
          if (need() <= box.maxWidth) break;
          step();
        }
        // On a narrow window the open search box takes the place of everything else.
        final only = searching && !rows && need() > box.maxWidth;
        _folded = {for (final x in const ['new', 'share', 'view', 'sort', 'transfers']) if (gone.contains(x) || !on.contains(x)) x};

        bool has(String x) => (doing.contains(x) || side.contains(x) || look_.contains(x)) && !gone.contains(x);
        final labels = !fit.compact && box.maxWidth > 860;
        final menuSort = TbButton(buttonKey: _sortKey, icon: Icons.sort_rounded, tooltip: 'Sort', onTap: () => showMenuUnder(context, _sortKey, _sortItems()));
        final navs = [
          if (hidden) ...[TbButton(icon: Icons.view_sidebar_outlined, mirror: true, tooltip: 'Show the sidebar', onTap: toggleSidebar), const SizedBox(width: 10)],
          TbGroup([
            TbButton(icon: Icons.chevron_left_rounded, tooltip: 'Back (${_k('back')})', onTap: ctl.canBack ? ctl.back : null),
            if (!fit.compact) TbButton(icon: Icons.chevron_right_rounded, tooltip: 'Forward (${_k('forward')})', onTap: ctl.canForward ? ctl.forward : null),
            if (on.contains('up')) TbButton(icon: Icons.arrow_upward_rounded, tooltip: 'Up (${_k('up')})', onTap: ctl.canUp ? ctl.up : null),
          ]),
          const SizedBox(width: 10),
        ];
        final groups = <Widget>[
          if (has('view'))
            TbGroup([
              if (modes)
                for (final v in const [ViewMode.icons, ViewMode.details, ViewMode.list, ViewMode.columns, ViewMode.gallery]) TbButton(icon: _viewIcon(v), tooltip: '${_viewName(v)} (${_k('view.${v.name}')})', pressed: ctl.view == v, onTap: () => ctl.setView(v)),
              TbButton(buttonKey: _viewKey, icon: modes ? Icons.expand_more_rounded : _viewIcon(ctl.view), tooltip: 'View', slim: modes, onTap: () => showMenuUnder(context, _viewKey, _viewItems())),
            ]),
          if (has('sort')) TbGroup([menuSort]),
          if (files)
            TbGroup([
              if (has('restore')) TbButton(icon: Icons.restore_from_trash_rounded, label: labels ? 'Put back' : null, tooltip: 'Put back where it was', onTap: sel ? ctl.restoreSel : null),
              if (has('forever')) TbButton(icon: Icons.delete_forever_rounded, tooltip: 'Delete for good (${_k('delete')})', onTap: sel ? deleteForever : null),
              if (has('empty')) TbButton(icon: Icons.delete_sweep_rounded, tooltip: 'Empty the $trashName', onTap: ctl.pane.visible.isNotEmpty ? emptyTrash : null),
              if (has('new')) TbButton(buttonKey: _newKey, icon: Icons.add_rounded, tooltip: 'New folder or file', onTap: dir ? () => showMenuUnder(context, _newKey, _newItems()) : null),
              if (has('share') || picking && engine.settings.feature('send')) TbButton(icon: Icons.ios_share_rounded, tooltip: 'Share (${_k('share')})', onTap: sel ? share : null),
              if (has('cut')) TbButton(icon: Icons.content_cut_rounded, tooltip: 'Cut (${_k('cut')})', onTap: sel && !fixed ? () => ctl.copySel(cut: true) : null),
              if (has('copy')) TbButton(icon: Icons.content_copy_rounded, tooltip: 'Copy (${_k('copy')})', onTap: sel ? () => ctl.copySel() : null),
              if (has('paste')) TbButton(icon: Icons.content_paste_rounded, tooltip: 'Paste (${_k('paste')})', onTap: ctl.canPaste && (dir || ctl.canChangeArc) ? () => ctl.paste() : null),
              if (has('rename')) TbButton(icon: Icons.edit_rounded, tooltip: 'Rename (${_k('rename')})', onTap: sel && !fixed ? rename : null),
              if (has('delete')) TbButton(icon: Icons.delete_outline_rounded, tooltip: fixed ? 'Take out of the archive (${_k('delete')})' : 'Move to $trashName (${_k('delete')})', onTap: sel && (!fixed || ctl.canChangeArc) ? ctl.trashSel : null),
              if (has('organize')) TbButton(icon: Icons.auto_awesome_mosaic_rounded, tooltip: 'Organize (${_k('organize')})', onTap: dir ? organize : null),
              TbButton(buttonKey: _moreKey, icon: Icons.more_horiz_rounded, tooltip: 'More', onTap: () => showMenuUnder(context, _moreKey, _moreItems())),
            ]),
          if (side.any(has))
            TbGroup([
              if (has('transfers')) _transfersButton(c),
              if (has('cloud')) KeyedSubtree(key: _cloudKey, child: CloudButton(onTap: _cloudFlyout)),
              if (has('split')) TbButton(icon: Icons.vertical_split_rounded, pressed: ctl.split, tooltip: 'Split view (${_k('split')})', onTap: ctl.toggleSplit),
              if (has('details')) TbButton(icon: Icons.info_outline_rounded, pressed: fit.detailsBeside ? ctl.detailsPane : ctl.detailsOver, tooltip: 'Details pane (${_k('details')})', onTap: toggleDetails),
            ]),
        ];
        final title = PathBar(key: _pathKey, ctl: ctl);
        final picked = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TbGroup([TbButton(icon: Icons.close_rounded, tooltip: 'Stop picking', onTap: ctl.clearSelection)]),
            const SizedBox(width: 10),
            Flexible(child: Text('${ctl.selection.length} picked', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600, color: c.ink))),
          ],
        );
        final bar = SizedBox(
          height: groupHeight(context) + (fit.compact ? 0 : fit.short ? 14 : 24),
          child: Row(
            children: [
              if (only)
                Expanded(child: _search(double.infinity, true))
              else ...[
                if (!picking) ...navs,
                Expanded(
                  child: Align(alignment: Alignment.centerLeft, child: picking ? picked : rows ? null : title),
                ),
                // With very large text on a small window they shrink a little instead of being cut off.
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: math.max(bw, box.maxWidth - left - right - (picking ? 120 : nav) - (rows ? 0 : 40) - (search > 0 ? search : 0))),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(mainAxisSize: MainAxisSize.min, children: [for (final g in groups) Padding(padding: const EdgeInsets.only(left: 10), child: g)]),
                  ),
                ),
                if (search > 0) ...[const SizedBox(width: 10), _search(search - 10, search > group(1))],
              ],
            ],
          ),
        );
        if (!rows) return Padding(padding: EdgeInsets.fromLTRB(left, fit.compact ? 6 : 0, right, fit.compact ? 6 : 0), child: bar);
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              bar,
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: title),
              if (files) ...[const SizedBox(height: 8), _search(double.infinity, true)],
            ],
          ),
        );
      },
    ),
  );

  Widget _search(double w, bool open) => SearchBox(key: _searchKey, ctl: ctl, focus: _searchFocus, width: w, open: open);

  String _k(String id) => shownKeys(keysFor(id, look.keys));

  /// The transfers button shows while something moves, and for a day after.
  bool get _transfersShown => ops.jobs.isNotEmpty || (engine.current?.active ?? false) || engine.store.history.any((h) => DateTime.now().difference(h.when) < const Duration(days: 1));

  Widget _transfersButton(FmColors c) => ListenableBuilder(
    listenable: Listenable.merge([ops, engine.current, ...ops.jobs]),
    builder: (context, _) {
      final t = engine.current, live = t != null && t.active;
      final n = ops.jobs.length + (live ? 1 : 0);
      final part = n == 0 ? 0.0 : (ops.jobs.fold<double>(0, (a, j) => a + j.fraction) + (live ? t.percent / 100 : 0)) / n;
      return Stack(
        key: _xferKey,
        alignment: Alignment.center,
        children: [
          TbButton(icon: n > 0 ? Icons.downloading_rounded : Icons.swap_vert_rounded, tooltip: n > 0 ? 'Transfers: $n running, ${(part * 100).round()}%' : 'Transfers', onTap: _transfers),
          if (n > 0) ...[
            Positioned(
              left: 9,
              right: 9,
              bottom: 3,
              child: IgnorePointer(child: LinearProgressIndicator(value: part, minHeight: 2, color: c.acc, backgroundColor: c.line)),
            ),
            Positioned(
              right: 1,
              top: 1,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: c.acc, borderRadius: BorderRadius.circular(7)),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 14, minHeight: 14, maxHeight: 14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Center(
                        widthFactor: 1,
                        child: MediaQuery.withNoTextScaling(
                          child: Text('$n', style: TextStyle(fontSize: 9.5, height: 1, fontWeight: FontWeight.w600, color: c.onAcc)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      );
    },
  );

  void _transfers() {
    final box = _xferKey.currentContext?.findRenderObject() as RenderBox?;
    final at = box?.localToGlobal(Offset(box.size.width, box.size.height + 4)) ?? Offset.zero;
    showFmPopover(
      context,
      at,
      width: 384,
      (c) => TransfersPopover(
        ops: ops,
        onAll: () {
          Navigator.of(c).pop();
          ctl.go(const Loc.app('activity'));
        },
      ),
    );
  }

  static IconData _viewIcon(ViewMode v) => switch (v) {
    ViewMode.details => Icons.view_list_rounded,
    ViewMode.list => Icons.view_column_outlined,
    ViewMode.icons => Icons.grid_view_rounded,
    ViewMode.columns => Icons.view_week_rounded,
    ViewMode.gallery => Icons.view_carousel_rounded,
    ViewMode.cards => Icons.view_agenda_rounded,
    ViewMode.photos => Icons.photo_library_rounded,
  };
  static String _viewName(ViewMode v) => v.label;

  List<QuickAction> _quickActions(List<FsItem> sel) {
    if (sel.isEmpty || _inTrash) return const [];
    final one = sel.length == 1;
    return [
      if (engine.settings.feature('send')) QuickAction(Icons.ios_share_rounded, 'Share', share),
      if (one) QuickAction(Icons.open_in_new_rounded, 'Open', ctl.openSelected),
      if (one && !_inArc && !sel.first.isDir && isArchiveName(sel.first.name)) QuickAction(Icons.unarchive_rounded, 'Extract', () => extractAll(sel.first.path)) else if (!_inArc) QuickAction(Icons.folder_zip_rounded, 'Compress', compress),
      if (!_inArc) QuickAction(Icons.info_outline_rounded, 'Properties', properties),
    ];
  }

  Widget _panes(FmColors c, Fit fit) {
    final t = ctl.current;
    final split = ctl.split && !fit.compact;
    Widget pane(PaneState pn) {
      final active = pn == t.pane;
      // Ctrl and the wheel make icons bigger or smaller, and don't scroll.
      Widget v = Listener(
        onPointerSignal: (e) {
          if (e is! PointerScrollEvent || !ctrlDown || e.scrollDelta.dy == 0) return;
          GestureBinding.instance.pointerSignalResolver.register(e, (_) {
            ctl.activate(pn);
            if (ctl.view != ViewMode.icons) return ctl.setView(ViewMode.icons);
            ctl.setIconSize(ctl.iconSize + (e.scrollDelta.dy < 0 ? 16 : -16));
          });
        },
        child: ScrollConfiguration(
          behavior: const _WheelBehavior(),
          child: FilesView(key: GlobalObjectKey(pn), host: this, pane: pn, active: active || !split),
        ),
      );
      if (split) {
        v = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            GestureDetector(
              onTap: () => ctl.activate(pn),
              child: Container(
                height: context.tall(34),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: active ? c.bg : c.s1,
                  border: Border(bottom: BorderSide(color: active ? c.acc : c.line, width: active ? 2 : 1)),
                ),
                child: Row(
                  children: [
                    Icon(locIcon(pn.loc), size: 16, color: c.mut),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(ctl.locName(pn.loc), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: active ? FontWeight.w600 : FontWeight.w400, color: active ? c.ink : c.mut)),
                    ),
                  ],
                ),
              ),
            ),
            Expanded(child: pn.loc.isApp ? _app(pn.loc) : v),
          ],
        );
      }
      return Listener(onPointerDown: (_) => ctl.activate(pn), child: v);
    }

    return split
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, pn) in t.panes.indexed) ...[if (i > 0) VerticalDivider(width: 1, thickness: 1, color: c.line), Expanded(child: pane(pn))],
            ],
          )
        : Stack(
            fit: StackFit.expand,
            children: [
              // In the phone layout the other pane waits, with its place kept.
              for (final pn in t.panes) Offstage(offstage: pn != t.pane, child: pane(pn)),
            ],
          );
  }

  Widget _app(Loc l) {
    final id = l.app!;
    if (id == 'space' && scan == null) scan = SpaceScan(ctl.home)..start();
    final Widget v = switch (id) {
      'nearby' => NearbyView(sendList: sendList, onChange: (x) => setState(() => sendList = x), navKey: _nav('nearby')),
      'activity' => ActivityView(ops: ops, navKey: _nav('activity')),
      'settings' => HostedScreen(navKey: _nav('settings'), root: SettingsScreen(section: settingsSection)),
      'cloud' => CloudPage(view: cloudView, navKey: _nav('cloud'), onOpen: (dir) => ctl.go(Loc.dir(dir)), onShow: _showJob, say: ctl.say),
      'pc' => ComputerPage(host: this, onSpace: openSpace),
      'network' => NetworkPage(finder: finder, places: places, onOpen: openShare, onConnect: connectToServer),
      'space' => SpacePage(
        scan: scan!,
        drives: drives.drives,
        onRoot: openSpace,
        onOpen: (x) => FileSystemEntity.isDirectorySync(x) ? ctl.go(Loc.dir(x)) : _openFile(x),
        onReveal: _reveal,
        onTrash: (x) async {
          final r = await ctl.guard(() => ops.moveToTrash([x]));
          if (r == null || r.isEmpty) return false;
          ctl.say('Moved “${r.first.name}” to the $trashName', undo: true);
          return true;
        },
      ),
      _ when id.startsWith('device:') => DeviceView(id: id.substring(7), selection: const [], openNearby: openNearby),
      _ => const SizedBox.shrink(),
    };
    return KeyedSubtree(key: _pageKeys.putIfAbsent(id, () => GlobalKey(debugLabel: 'page-$id')), child: v);
  }

  /// Opens the folder a file is in, with the file selected.
  Future<void> _reveal(String path) async {
    await ctl.reveal(path);
  }

  Widget _status(FmColors c, Fit fit) {
    final pn = ctl.pane;
    final l = pn.loc;
    final right = <Widget>[];
    Text text(String t, [Color? color]) => Text(t, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: color));
    if (!l.isApp) {
      final n = pn.visible.length, sel = pn.selected, here = ctl.here;
      if (!fit.rail) {
        if (ctl.view == ViewMode.icons) {
          right.add(
            SizedBox(
              width: 120,
              height: 24,
              child: SliderTheme(
                data: SliderThemeData(trackHeight: 3, thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7), overlayShape: SliderComponentShape.noOverlay, activeTrackColor: c.acc, thumbColor: Colors.white, inactiveTrackColor: c.s2),
                child: Slider(value: ctl.iconSize, min: 64, max: 192, onChanged: ctl.setIconSize, semanticFormatterCallback: (v) => 'Icon size ${v.round()}'),
              ),
            ),
          );
        }
        if (ctl.showHidden) right.add(text('Hidden files shown'));
        if (ctl.clip != null) right.add(text('${ctl.clip!.paths.length} on the clipboard (${ctl.clip!.cut ? 'cut' : 'copy'})'));
        if (here != null && _showBackup) {
          final st = _backupScope().stateOf(FsItem(path: here, name: p.basename(here), isDir: true, size: 0, modified: DateTime(0)));
          if (st != null) {
            final (icon, color) = backupLook(st, c);
            right.add(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 17, color: color),
                  const SizedBox(width: 5),
                  Flexible(child: text(st.label, st == BackupState.old ? c.warn : null)),
                ],
              ),
            );
          }
        }
      }
      if (here != null && !fit.compact && git.repo != null) {
        final s = git.state;
        Widget link(IconData? icon, String label, String tip, VoidCallback onTap) => Tooltip(
          message: tip,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[Icon(icon, size: 16, color: c.mut), const SizedBox(width: 4)],
                Flexible(child: text(label, c.ink)),
              ],
            ),
          ),
        );
        if (git.asks) right.add(link(Icons.account_tree_outlined, 'Git…', 'Show what Git says about this folder', openGit));
        if (s != null) {
          final n = s.changes.length;
          right.add(link(Icons.fork_right_rounded, s.branch.isEmpty ? 'no branch' : s.branch, 'Switch branch', () => showBranches(context, ctl, git)));
          right.add(link(null, n == 0 ? 'No changes' : '$n change${n == 1 ? '' : 's'}', 'See and commit changes', openGit));
        }
      }
      right.add(text('$n item${n == 1 ? '' : 's'}'));
      if (sel.isNotEmpty) {
        final bytes = sel.fold<int>(0, (a, i) => a + (i.isDir ? ctl.sizeOf(i) ?? 0 : i.size));
        right.add(text('${sel.length} selected${bytes > 0 ? ' · ${fileSize(bytes)}' : ''}'));
      }
      if (here != null && !fit.rail) {
        final free = _free[here];
        if (free == null) {
          _free[here] = -1;
          Sys.freeSpace(here).then((v) {
            _free[here] = v;
            _redraw();
          });
        } else if (free >= 0) {
          right.add(text('${fileSize(free)} free'));
        }
      }
    }
    return StatusBar(path: Crumbs(ctl: ctl, onDrop: dropPaths), right: right);
  }
}

/// Keeps the app clear of the system's bars; [on] lets it go up behind the window's own buttons.
class _UnderButtons extends StatelessWidget {
  final bool on;
  final Widget child;
  const _UnderButtons({required this.on, required this.child});
  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context), up = on ? WindowFrame.strip : 0;
    return MediaQuery(
      data: mq.copyWith(padding: mq.padding.copyWith(top: math.max(0, mq.padding.top - up)), viewPadding: mq.viewPadding.copyWith(top: math.max(0, mq.viewPadding.top - up))),
      child: SafeArea(child: child),
    );
  }
}

class _WheelBehavior extends MaterialScrollBehavior {
  const _WheelBehavior();
  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => _WheelPhysics(parent: super.getScrollPhysics(context));
}

class _WheelPhysics extends ScrollPhysics {
  const _WheelPhysics({super.parent});
  @override
  _WheelPhysics applyTo(ScrollPhysics? ancestor) => _WheelPhysics(parent: buildParent(ancestor));
  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) => !ctrlDown && super.shouldAcceptUserOffset(position);
}

class _Scrim extends StatelessWidget {
  final VoidCallback onTap;
  const _Scrim({required this.onTap});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: 1),
    duration: context.layoutAnim,
    builder: (_, v, _) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: ColoredBox(color: Colors.black.withValues(alpha: .32 * v), child: Semantics(label: 'Close', button: true, child: const SizedBox.expand())),
    ),
  );
}

class _SlideIn extends StatelessWidget {
  final double from;
  final Widget child;
  const _SlideIn({required this.from, required this.child});
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 1, end: 0),
    duration: context.layoutAnim,
    curve: Curves.easeOutCubic,
    builder: (_, v, w) => Transform.translate(offset: Offset(from * v, 0), child: w),
    child: child,
  );
}
