import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../../files/archives.dart';
import '../../files/drives.dart';
import '../../files/hidden.dart';
import '../../files/item.dart';
import '../../files/ops.dart';
import '../../files/places.dart';
import '../../files/trash.dart';

/// Where a pane is: a folder, a folder inside an archive, Recent, the Trash, or one of the
/// app's own pages.
@immutable
class Loc {
  final String kind; // dir | arc | recent | trash | app
  final String? path; // the folder, or the archive
  final String? app; // nearby | activity | settings | network | pc | space | device:<id>
  final String inner; // the folder inside the archive, '' for its top
  const Loc.dir(String this.path) : kind = 'dir', app = null, inner = '';
  const Loc.archive(String this.path, [this.inner = '']) : kind = 'arc', app = null;
  const Loc.recent() : kind = 'recent', path = null, app = null, inner = '';
  const Loc.trash() : kind = 'trash', path = null, app = null, inner = '';
  const Loc.app(String this.app) : kind = 'app', path = null, inner = '';

  bool get isDir => kind == 'dir';
  bool get isArc => kind == 'arc';
  bool get isApp => kind == 'app';

  /// Shows files (and so the command bar, views and the Details pane apply).
  bool get hasFiles => !isApp;

  @override
  bool operator ==(Object other) => other is Loc && other.kind == kind && other.path == path && other.app == app && other.inner == inner;
  @override
  int get hashCode => Object.hash(kind, path, app, inner);
  @override
  String toString() => 'Loc($kind ${path ?? app ?? ''})';
}

enum ViewMode { details, list, icons, columns, gallery }

/// One pane: a location, its history, what's in it and what's selected.
class PaneState {
  Loc loc;
  final List<Loc> back = [];
  final List<Loc> fwd = [];
  List<FsItem> all = const [];
  List<FsItem> visible = const [];
  Map<String, TrashRecord> trash = const {};
  bool loading = false;
  String? error;

  /// Set with [error] when this is an Android folder that needs Shizuku first.
  HiddenState? needs;
  final Set<String> sel = {};
  String? focus;
  String? anchor;
  String query = '';
  bool deep = false; // search inside subfolders too
  List<FsItem>? found;
  bool searching = false;
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _reloadSoon;
  int _gen = 0;
  final scroll = ScrollController();

  PaneState(this.loc);

  List<FsItem> get selected => [
    for (final i in visible)
      if (sel.contains(i.path)) i,
  ];
  FsItem? get focused => focus == null ? null : visible.where((i) => i.path == focus).firstOrNull;

  void dispose() {
    _watch?.cancel();
    _reloadSoon?.cancel();
    scroll.dispose();
  }
}

class TabState {
  final List<PaneState> panes;
  int active = 0;
  TabState(this.panes);
  PaneState get pane => panes[active];
}

/// A short message at the bottom of the window, sometimes with Undo.
class Toast {
  final String text;
  final bool undo;
  final bool error;

  /// A button that does something about it ("Show").
  final String? action;
  final VoidCallback? onAction;
  Toast(this.text, {this.undo = false, this.error = false, this.action, this.onAction});
}

class FmClip {
  final List<String> paths;
  final bool cut;
  const FmClip(this.paths, {required this.cut});
}

/// Everything the file manager window shows, and every command it runs.
class FmController extends ChangeNotifier {
  final FileOps ops;
  final Map<String, dynamic> prefs;
  final VoidCallback? onPrefs;
  final Map<String, String> dirs;
  final String home;

  final List<TabState> tabs = [];
  final List<Loc> _closed = [];
  int tab = 0;

  ViewMode view;
  SortKey sortKey;
  bool sortAsc;
  bool showHidden;
  bool detailsPane;
  double iconSize;

  /// The Status column, off by default (very wide windows always have room for it).
  bool statusCol;

  /// Details opened over the files, in windows too narrow to keep it beside them.
  bool detailsOver = false;

  /// Picking with taps after a touch-and-hold: rows show tick boxes.
  bool picking = false;

  FmClip? clip;
  String? renaming;
  bool editingPath = false;
  Toast? toast;
  Timer? _toastT;
  final Map<String, int?> counts = {};
  final Map<String, List<FsItem>> _colCache = {};
  List<Drive> drives = const [];
  int trashCount = 0;

  /// Set by the window: asks the person about a name clash.
  ConflictAsker? asker;

  /// Set by the window: asks for an archive's password. Null when the person gives up.
  Future<String?> Function(String archive, bool wrong)? passwordAsker;

  /// Set by the window: opens a file with the app chosen for it, else the system's.
  Future<void> Function(String path) opener = openWithSystem;

  /// Set by the window: the files of a cloud folder that aren't on this device.
  List<FsItem> Function(String dir)? onlineIn;

  /// Set by the window: fetches such files before something is done with them. False when
  /// that didn't work (the person has been told).
  Future<bool> Function(List<String> paths)? fetchFirst;

  /// Set by the window: deletes in the cloud what isn't here. Returns what's left to put in
  /// the Trash, or null when the person changed their mind.
  Future<List<String>?> Function(List<String> paths)? deleteOnline;

  /// Set by the window: renames in the cloud, after ([local]) or instead of doing it here.
  Future<void> Function(String from, String to, {required bool local})? renameOnline;

  /// Whether this file opens like a folder.
  bool Function(FsItem it) opensAsFolder = (it) => isArchiveName(it.name);

  final Map<String, (DateTime, ArcListing)> _arcs = {};
  final Map<String, String> _passwords = {};

  /// Grid columns in the icons view, so arrow keys move by rows.
  int gridColumns = 1;

  FmController({required this.ops, Map<String, dynamic>? prefs, this.onPrefs, Map<String, String>? dirs, String? home, Loc? start})
    : prefs = prefs ?? {},
      dirs = dirs ?? userDirs(),
      home = home ?? homePath,
      view = ViewMode.values.asNameMap()[prefs?['view']] ?? ViewMode.details,
      sortKey = SortKey.values.asNameMap()[prefs?['sort']] ?? SortKey.name,
      sortAsc = prefs?['asc'] ?? true,
      showHidden = prefs?['hidden'] ?? false,
      detailsPane = prefs?['details'] ?? true,
      iconSize = (prefs?['iconSize'] as num?)?.toDouble() ?? 96,
      statusCol = prefs?['statusCol'] ?? false {
    tabs.add(TabState([PaneState(start ?? Loc.dir(this.home))]));
  }

  Future<void> init() async {
    await load(pane);
    unawaited(refreshDrives());
    unawaited(_countTrash());
  }

  /// Set by the window: looks for drives again.
  Future<void> Function()? drivesRefresher;
  Future<void> refreshDrives() async => drivesRefresher?.call();

  Future<void> _countTrash() async {
    try {
      trashCount = (await ops.trash.list()).length;
      notifyListeners();
    } catch (_) {}
  }

  void _savePrefs() {
    prefs
      ..['view'] = view.name
      ..['sort'] = sortKey.name
      ..['asc'] = sortAsc
      ..['hidden'] = showHidden
      ..['details'] = detailsPane
      ..['iconSize'] = iconSize
      ..['statusCol'] = statusCol;
    onPrefs?.call();
  }

  TabState get current => tabs[tab];
  PaneState get pane => current.pane;
  bool get split => current.panes.length > 1;

  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  /// Redraws the window.
  void poke() => notifyListeners();

  @override
  void dispose() {
    _disposed = true;
    _notifyT?.cancel();
    for (final t in tabs) {
      for (final pn in t.panes) {
        pn.dispose();
      }
    }
    _toastT?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------ names

  String locName(Loc l) {
    switch (l.kind) {
      case 'recent':
        return 'Recent';
      case 'trash':
        return 'Trash';
      case 'app':
        return {'nearby': 'Nearby', 'activity': 'Transfers', 'settings': 'Settings', 'network': 'Network', 'pc': 'This ${Platform.isAndroid ? 'phone' : 'computer'}', 'space': 'Space', 'cloud': 'Cloud and backup'}[l.app] ??
            (l.app!.startsWith('device:') ? 'Device' : l.app!);
    }
    final path = l.path!;
    if (l.isArc) return p.basename(l.inner.isEmpty ? path : l.inner);
    if (p.equals(path, home)) return Platform.isAndroid ? 'Internal storage' : 'Home';
    final d = drives.where((d) => p.equals(d.path, path)).firstOrNull;
    if (d != null) return d.name;
    if (nameOf?.call(path) case final n?) return n;
    final b = p.basename(path);
    return b.isEmpty ? path : b;
  }

  /// The folders from the top of the drive (or Home) down to [l], for the path bar.
  List<(String name, Loc loc)> crumbs(Loc l) {
    if (l.isArc) {
      final parts = l.inner.isEmpty ? const <String>[] : l.inner.split('/');
      return [
        ...crumbs(Loc.dir(p.dirname(l.path!))),
        (p.basename(l.path!), Loc.archive(l.path!)),
        for (var i = 0; i < parts.length; i++) (parts[i], Loc.archive(l.path!, parts.sublist(0, i + 1).join('/'))),
      ];
    }
    if (!l.isDir) return [(locName(l), l)];
    final out = <(String, Loc)>[];
    var cur = p.normalize(l.path!);
    while (true) {
      out.insert(0, (locName(Loc.dir(cur)), Loc.dir(cur)));
      if (p.equals(cur, home) || drives.any((d) => d.path != '/' && p.equals(d.path, cur)) || nameOf?.call(cur) != null) break;
      final up = p.dirname(cur);
      if (up == cur) break;
      cur = up;
    }
    return out;
  }

  // ------------------------------------------------------------ loading

  Future<void> load(PaneState pn, {bool keepSel = false}) async {
    final gen = ++pn._gen;
    final l = pn.loc;
    pn.error = null;
    pn.needs = null;
    if (!keepSel) {
      pn.sel.clear();
      pn.focus = null;
      pn.anchor = null;
    }
    pn._watch?.cancel();
    pn._watch = null;
    if (l.isApp) {
      pn.all = const [];
      _recompute(pn);
      notifyListeners();
      return;
    }
    pn.loading = true;
    notifyListeners();
    try {
      List<FsItem> items;
      var trash = <String, TrashRecord>{};
      if (l.kind == 'trash') {
        final recs = await ops.trash.list();
        trash = {for (final r in recs) r.trashedPath: r};
        items = [for (final r in recs) ?await FsItem.stat(r.trashedPath)];
        trashCount = recs.length;
      } else if (l.kind == 'recent') {
        items = [for (final x in await recentFiles(dirs: dirs.values)) ?await FsItem.stat(x)];
      } else if (l.isArc) {
        items = await _arcItems(l);
        _watchDir(pn, p.dirname(l.path!));
      } else {
        if (HiddenFolders.covers(l.path!)) {
          final s = await HiddenFolders.state();
          if (s != HiddenState.ready && s != HiddenState.open) throw _Needs(s);
        }
        items = await listFolder(l.path!);
        if (onlineIn?.call(l.path!) case final more? when more.isNotEmpty) {
          final here = {for (final i in items) i.name};
          items.addAll(more.where((i) => !here.contains(i.name)));
        }
        _watchDir(pn, l.path!);
      }
      if (gen != pn._gen) return;
      pn.all = items;
      pn.trash = trash;
      pn.loading = false;
      _recompute(pn);
      if (keepSel) pn.sel.removeWhere((s) => !items.any((i) => i.path == s));
      _countFolders(pn);
    } catch (e) {
      if (gen != pn._gen) return;
      pn.loading = false;
      pn.all = const [];
      pn.visible = const [];
      pn.needs = e is _Needs ? e.state : null;
      pn.error = e is _Needs
          ? 'Android hides this folder from apps'
          : e is FileSystemException && (e.osError?.errorCode == 13 || e.osError?.errorCode == 1)
          ? 'You don’t have permission to open this folder.'
          : e is ArchiveError
          ? e.message
          : e is FileSystemException && e.osError?.errorCode == 2
          ? 'This folder isn’t there any more.'
          : 'This folder can’t be opened. ${e is FileSystemException ? e.osError?.message ?? '' : ''}';
    }
    notifyListeners();
  }

  /// What's in a folder inside an archive. Asks for a password when it needs one.
  Future<List<FsItem>> _arcItems(Loc l) async {
    final list = await listing(l.path!);
    if (!list.hasDir(l.inner)) throw const ArchiveError('This folder isn’t in the archive any more.');
    return [
      for (final e in list.children(l.inner))
        FsItem(path: '${l.path!}/${e.path}', name: e.name, isDir: e.isDir, size: e.size, modified: e.modified ?? DateTime.fromMillisecondsSinceEpoch(0), archive: l.path, inner: e.path),
    ];
  }

  Future<ArcListing> listing(String archive) async {
    final when = (await FileStat.stat(archive)).modified;
    if (_arcs[archive] case (final t, final l) when t == when) return l;
    final l = await withPassword(archive, (pw) => listArchive(archive, password: pw));
    if (l == null) throw const ArchiveError('This archive needs a password.', needsPassword: true);
    _arcs[archive] = (when, l);
    return l;
  }

  /// Runs [f], asking for the archive's password as long as it needs one. The right one is
  /// remembered until the app closes. Null when the person gives up.
  Future<T?> withPassword<T>(String archive, Future<T> Function(String? password) f) async {
    var pw = _passwords[archive];
    while (true) {
      try {
        final r = await f(pw);
        if (pw != null) _passwords[archive] = pw;
        return r;
      } on ArchiveError catch (e) {
        if (!e.needsPassword) rethrow;
        _passwords.remove(archive);
        final next = await passwordAsker?.call(archive, pw != null);
        if (next == null) return null;
        pw = next;
      }
    }
  }

  /// Names for folders that have one of their own, like a cloud account's.
  String? Function(String path)? nameOf;

  void _watchDir(PaneState pn, String dir) {
    try {
      pn._watch = Directory(dir).watch().listen((_) {
        pn._reloadSoon?.cancel();
        pn._reloadSoon = Timer(const Duration(milliseconds: 250), () => load(pn, keepSel: true));
      }, onError: (_) {});
    } catch (_) {}
  }

  void _countFolders(PaneState pn) {
    for (final i in pn.visible.where((i) => i.isDir).take(400)) {
      if (i.archive != null) {
        counts[i.path] = _arcs[i.archive]?.$2.children(i.inner!).length;
        continue;
      }
      if (counts.containsKey(i.path)) continue;
      counts[i.path] = null;
      countItems(i.path).then((n) {
        counts[i.path] = n == null ? null : n + (onlineIn?.call(i.path).length ?? 0);
        _notifySoon();
      });
    }
  }

  Timer? _notifyT;
  void _notifySoon() {
    _notifyT ??= Timer(const Duration(milliseconds: 60), () {
      _notifyT = null;
      notifyListeners();
    });
  }

  void _recompute(PaneState pn) {
    Iterable<FsItem> it = pn.found ?? pn.all;
    if (pn.sel.isEmpty) picking = false;
    if (!showHidden && pn.loc.kind != 'trash') it = it.where((i) => !i.hidden);
    final q = pn.query.trim().toLowerCase();
    if (q.isNotEmpty && pn.found == null) it = it.where((i) => i.name.toLowerCase().contains(q));
    final l = it.toList();
    if (pn.loc.kind == 'recent' && sortKey == SortKey.name && pn.query.isEmpty) {
      // Recent keeps the order things were used in.
    } else {
      sortItems(l, sortKey, sortAsc);
    }
    pn.visible = l;
  }

  /// Every folder (or file) reload after a change on disk.
  void reloadAll({Set<String>? dirs}) {
    for (final t in tabs) {
      for (final pn in t.panes) {
        final l = pn.loc;
        if (l.isApp) continue;
        if (dirs == null || dirs.isEmpty || (l.kind != 'dir' && l.kind != 'arc') || dirs.any((d) => p.equals(d, l.isArc ? p.dirname(l.path!) : l.path!))) load(pn, keepSel: true);
      }
    }
    for (final d in dirs ?? const <String>{}) {
      counts.remove(d);
      _colCache.remove(d);
    }
    if (dirs == null || dirs.isEmpty) _colCache.clear();
    _countTrash();
  }

  /// A folder's items for the Columns view (cached).
  Future<List<FsItem>> columnItems(String dir) async {
    final c = _colCache[dir];
    if (c != null) return c;
    try {
      final l = (await listFolder(dir)).where((i) => showHidden || !i.hidden).toList();
      sortItems(l, SortKey.name, true);
      return _colCache[dir] = l;
    } catch (_) {
      return const [];
    }
  }

  // ------------------------------------------------------------ going places

  void go(Loc l, {PaneState? on, bool history = true}) {
    final pn = on ?? pane;
    if (pn.loc == l) {
      if (pn.query.isNotEmpty) clearSearch(pn);
      return;
    }
    if (history) {
      pn.back.add(pn.loc);
      pn.fwd.clear();
    }
    final from = pn.loc;
    pn.loc = l;
    pn.query = '';
    pn.found = null;
    pn.deep = false;
    renaming = null;
    editingPath = false;
    detailsOver = false;
    picking = false;
    load(pn).then((_) {
      // Coming out of an archive's folder selects it too.
      if (l.path != null && (from.isArc || l.isArc) && from.path != null) {
        final at = from.isArc && from.inner.isNotEmpty ? '${from.path}/${from.inner}' : from.path!;
        if (pn.visible.any((i) => i.path == at)) selectPaths([at], on: pn);
        return;
      }
      // Going up selects the folder you came from, like every file manager.
      if (from.isDir && l.isDir && p.isWithin(l.path!, from.path!)) {
        final child = pn.visible.where((i) => p.isWithin(i.path, from.path!) || p.equals(i.path, from.path!)).firstOrNull;
        if (child != null) {
          pn.sel
            ..clear()
            ..add(child.path);
          pn.focus = pn.anchor = child.path;
          notifyListeners();
        }
      }
    });
    if (pn.scroll.hasClients) pn.scroll.jumpTo(0);
  }

  bool get canBack => pane.back.isNotEmpty;
  bool get canForward => pane.fwd.isNotEmpty;
  bool get canUp => pane.loc.isArc || pane.loc.isDir && p.dirname(pane.loc.path!) != pane.loc.path && !(Platform.isAndroid && p.equals(pane.loc.path!, home));

  void back() {
    final pn = pane;
    if (pn.back.isEmpty) return;
    pn.fwd.add(pn.loc);
    go(pn.back.removeLast(), history: false);
  }

  void forward() {
    final pn = pane;
    if (pn.fwd.isEmpty) return;
    pn.back.add(pn.loc);
    go(pn.fwd.removeLast(), history: false);
  }

  void up() {
    if (!canUp) return;
    final l = pane.loc;
    if (l.isArc && l.inner.isNotEmpty) {
      final up = p.posix.dirname(l.inner);
      go(Loc.archive(l.path!, up == '.' ? '' : up));
    } else {
      go(Loc.dir(p.dirname(l.path!)));
    }
  }

  /// Opens a typed path. Returns false when there's no such folder.
  Future<bool> goToTyped(String text) async {
    var t = text.trim();
    if (t.isEmpty) return false;
    if (t == '~' || t.startsWith('~/')) t = p.join(home, t.length > 1 ? t.substring(2) : '');
    if (!p.isAbsolute(t)) t = p.join(pane.loc.path ?? home, t);
    t = p.normalize(t);
    if (await FileSystemEntity.isDirectory(t)) {
      go(Loc.dir(t));
      return true;
    }
    if (await FileSystemEntity.isFile(t)) {
      go(Loc.dir(p.dirname(t)));
      return true;
    }
    return false;
  }

  void refresh() {
    counts.clear();
    _colCache.clear();
    _arcs.clear();
    load(pane, keepSel: true);
    refreshDrives();
  }

  // ------------------------------------------------------------ tabs and panes

  void newTab([Loc? l]) {
    tabs.add(TabState([PaneState(l ?? Loc.dir(home))]));
    tab = tabs.length - 1;
    load(pane);
    notifyListeners();
  }

  void closeTab(int i) {
    if (tabs.length == 1) return;
    final t = tabs.removeAt(i);
    _closed.add(t.pane.loc);
    for (final pn in t.panes) {
      pn.dispose();
    }
    if (tab >= tabs.length) tab = tabs.length - 1;
    if (i < tab) tab--;
    notifyListeners();
  }

  void closeOtherTabs(int keep) {
    for (var i = tabs.length - 1; i >= 0; i--) {
      if (i != keep) closeTab(i);
    }
  }

  bool get canReopenTab => _closed.isNotEmpty;
  void reopenTab() {
    if (_closed.isNotEmpty) newTab(_closed.removeLast());
  }

  void selectTab(int i) {
    if (i < 0 || i >= tabs.length || i == tab) return;
    tab = i;
    renaming = null;
    editingPath = false;
    notifyListeners();
  }

  void toggleSplit() {
    final t = current;
    if (t.panes.length > 1) {
      final keep = t.pane;
      for (final pn in t.panes) {
        if (pn != keep) pn.dispose();
      }
      t.panes
        ..clear()
        ..add(keep);
      t.active = 0;
    } else {
      final pn = PaneState(t.pane.loc.isApp ? Loc.dir(home) : t.pane.loc);
      t.panes.add(pn);
      load(pn);
    }
    notifyListeners();
  }

  void activate(PaneState pn) {
    final i = current.panes.indexOf(pn);
    if (i < 0 || i == current.active) return;
    current.active = i;
    renaming = null;
    notifyListeners();
  }

  /// The pane that isn't active, in split view.
  PaneState? get otherPane => split ? current.panes[1 - current.active] : null;

  // ------------------------------------------------------------ view

  void setView(ViewMode v) {
    view = v;
    _savePrefs();
    notifyListeners();
  }

  void sortBy(SortKey k, {bool? ascending}) {
    if (ascending != null) {
      sortAsc = ascending;
    } else if (sortKey == k) {
      sortAsc = !sortAsc;
    } else {
      sortAsc = k == SortKey.name || k == SortKey.kind;
    }
    sortKey = k;
    _savePrefs();
    _recomputeAll();
  }

  void toggleHidden() {
    showHidden = !showHidden;
    _colCache.clear();
    _savePrefs();
    _recomputeAll();
  }

  void toggleDetails() {
    detailsPane = !detailsPane;
    _savePrefs();
    notifyListeners();
  }

  void toggleStatus() {
    statusCol = !statusCol;
    _savePrefs();
    notifyListeners();
  }

  /// Opens or closes Details over the files.
  void toggleOver([bool? on]) {
    detailsOver = on ?? !detailsOver;
    notifyListeners();
  }

  void setIconSize(double v) {
    iconSize = v.clamp(64, 192);
    _savePrefs();
    notifyListeners();
  }

  void _recomputeAll() {
    for (final t in tabs) {
      for (final pn in t.panes) {
        _recompute(pn);
      }
    }
    notifyListeners();
  }

  // ------------------------------------------------------------ search

  void setQuery(String q, {PaneState? on}) {
    final pn = on ?? pane;
    pn.query = q;
    if (pn.deep) {
      _deepSearch(pn);
    } else {
      pn.found = null;
      _recompute(pn);
      notifyListeners();
    }
  }

  void setDeep(bool deep) {
    pane.deep = deep;
    if (!deep) pane.found = null;
    setQuery(pane.query);
  }

  void clearSearch([PaneState? on]) {
    final pn = on ?? pane;
    pn.query = '';
    pn.found = null;
    pn.deep = false;
    _recompute(pn);
    notifyListeners();
  }

  Future<void> _deepSearch(PaneState pn) async {
    final q = pn.query.trim().toLowerCase();
    final root = pn.loc.path;
    if (q.isEmpty || root == null) {
      pn.found = null;
      pn.searching = false;
      _recompute(pn);
      notifyListeners();
      return;
    }
    final gen = ++pn._gen;
    pn.searching = true;
    notifyListeners();
    final hidden = showHidden;
    final List<FsItem> found;
    if (HiddenFolders.covers(root)) {
      found = await HiddenFolders.find(root, q, hidden).catchError((_) => <FsItem>[]);
    } else {
      final paths = await Isolate.run(() => _searchSync(root, q, hidden));
      found = [for (final x in paths) ?await FsItem.stat(x)];
    }
    if (gen != pn._gen) return;
    pn.found = found;
    pn.searching = false;
    _recompute(pn);
    notifyListeners();
  }

  // ------------------------------------------------------------ selection

  void click(FsItem it, {bool ctrl = false, bool shift = false, PaneState? on}) {
    final pn = on ?? pane;
    activate(pn);
    if (renaming != null && renaming != it.path) renaming = null;
    if (shift && pn.anchor != null) {
      final a = pn.visible.indexWhere((i) => i.path == pn.anchor);
      final b = pn.visible.indexWhere((i) => i.path == it.path);
      if (a >= 0 && b >= 0) {
        if (!ctrl) pn.sel.clear();
        for (var i = a < b ? a : b; i <= (a < b ? b : a); i++) {
          pn.sel.add(pn.visible[i].path);
        }
      }
    } else if (ctrl) {
      if (!pn.sel.remove(it.path)) pn.sel.add(it.path);
      pn.anchor = it.path;
    } else {
      pn.sel
        ..clear()
        ..add(it.path);
      pn.anchor = it.path;
    }
    pn.focus = it.path;
    notifyListeners();
  }

  /// Touch-and-hold: starts picking with taps.
  void pick(FsItem it, {PaneState? on}) {
    final pn = on ?? pane;
    activate(pn);
    picking = true;
    pn.sel.add(it.path);
    pn.focus = pn.anchor = it.path;
    notifyListeners();
  }

  /// A tap while picking.
  void togglePick(FsItem it, {PaneState? on}) {
    click(it, ctrl: true, on: on);
    if ((on ?? pane).sel.isEmpty) {
      picking = false;
      notifyListeners();
    }
  }

  /// A right-click selects the item unless it's already part of the selection.
  void ensureSelected(FsItem it, {PaneState? on}) {
    final pn = on ?? pane;
    activate(pn);
    if (!pn.sel.contains(it.path)) click(it, on: pn);
  }

  void clearSelection([PaneState? on]) {
    final pn = on ?? pane;
    activate(pn);
    if (pn.sel.isEmpty && renaming == null) return;
    pn.sel.clear();
    picking = false;
    renaming = null;
    notifyListeners();
  }

  void selectAll() {
    pane.sel
      ..clear()
      ..addAll(pane.visible.map((i) => i.path));
    notifyListeners();
  }

  void selectPaths(Iterable<String> paths, {PaneState? on}) {
    final pn = on ?? pane;
    pn.sel
      ..clear()
      ..addAll(paths);
    if (paths.isNotEmpty) pn.focus = pn.anchor = paths.first;
    notifyListeners();
  }

  /// Arrow keys: [delta] items (rows in the icons view move by [gridColumns]).
  void moveFocus(int delta, {bool shift = false}) {
    final pn = pane;
    if (pn.visible.isEmpty) return;
    var i = pn.visible.indexWhere((x) => x.path == pn.focus);
    i = i < 0 ? (delta > 0 ? 0 : pn.visible.length - 1) : (i + delta).clamp(0, pn.visible.length - 1);
    click(pn.visible[i], shift: shift);
  }

  void focusEdge(bool end, {bool shift = false}) {
    if (pane.visible.isEmpty) return;
    click(end ? pane.visible.last : pane.visible.first, shift: shift);
  }

  String _typed = '';
  DateTime _typedAt = DateTime(0);

  /// Typing a name jumps to it.
  void typeAhead(String ch) {
    final now = DateTime.now();
    _typed = now.difference(_typedAt).inMilliseconds > 900 ? ch : _typed + ch;
    _typedAt = now;
    final t = _typed.toLowerCase();
    final hit = pane.visible.where((i) => i.name.toLowerCase().startsWith(t)).firstOrNull;
    if (hit != null) click(hit);
  }

  // ------------------------------------------------------------ toasts

  void say(String text, {bool undo = false, bool error = false, String? action, VoidCallback? onAction}) {
    toast = Toast(text, undo: undo, error: error, action: action, onAction: onAction);
    _toastT?.cancel();
    _toastT = Timer(Duration(milliseconds: error || action != null ? 6000 : 4200), () {
      toast = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void hideToast() {
    toast = null;
    notifyListeners();
  }

  Future<T?> guard<T>(Future<T> Function() f) => _guard(f);

  Future<T?> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on FileOpError catch (e) {
      say(e.message, error: true);
    } on ArchiveError catch (e) {
      say(e.message, error: true);
    } on FileSystemException catch (e) {
      say(_fsMessage(e), error: true);
    }
    return null;
  }

  static String _fsMessage(FileSystemException e) {
    final code = e.osError?.errorCode;
    final name = e.path == null ? '' : ' “${p.basename(e.path!)}”';
    if (code == 13 || code == 1) return 'You don’t have permission to change$name.';
    if (code == 28) return 'There isn’t enough room on the drive.';
    if (code == 2) return '$name isn’t there any more.'.trim();
    return '${e.message}$name${e.osError != null ? ' (${e.osError!.message})' : ''}';
  }

  // ------------------------------------------------------------ commands

  /// Where new things and pastes go: the open folder.
  String? get here => pane.loc.isDir ? pane.loc.path : null;

  /// Nothing can be changed here: the Trash and archives.
  bool get fixed => pane.loc.kind == 'trash' || pane.loc.isArc;

  List<String> get selection => pane.selected.map((i) => i.path).toList();

  void copySel({bool cut = false}) {
    final s = selection;
    if (s.isEmpty || pane.loc.kind == 'trash') return;
    if (cut && pane.loc.isArc) return say('Files inside an archive can be copied out, not moved.');
    clip = FmClip(s, cut: cut);
    say(s.length == 1 ? '${cut ? 'Cut' : 'Copied'} “${p.basename(s.first)}”' : '${cut ? 'Cut' : 'Copied'} ${s.length} items');
  }

  Future<void> paste({String? into}) async {
    final c = clip;
    final dest = into ?? here;
    if (c == null || dest == null) return;
    final r = await transfer(c.paths, dest, move: c.cut);
    if (c.cut && r != null && !r.canceled) clip = null;
    notifyListeners();
  }

  /// The archive a path from [_arcItems] is in, and its place inside.
  (String, String)? inArchive(String path) {
    for (final a in _arcs.keys) {
      if (path.length > a.length + 1 && path.startsWith('$a/')) return (a, path.substring(a.length + 1));
    }
    return null;
  }

  /// Copies files out of an archive.
  Future<OpResult?> _takeOut(String archive, Set<String> inner, String dest) => _guard(() async {
    final ask = asker ?? (c, _) async => const ConflictAnswer(ConflictChoice.keepBoth);
    final bytes = _arcs[archive]?.$2.bytesOf(inner) ?? 0;
    return await withPassword(archive, (pw) => ops.extractSome(archive, inner, dest, password: pw, bytes: bytes, ask: ask)) ?? const OpResult([], canceled: true);
  });

  /// Extract all, next to the archive or in [into]. [after] says what happens next.
  Future<String?> extractAll(String archive, {String? into, String after = 'open'}) async {
    final dir = await _guard(() async {
      final bytes = (await listing(archive)).bytesOf(null);
      return withPassword(archive, (pw) => ops.extractAll(archive, password: pw, into: into, bytes: bytes));
    });
    if (dir == null) return null;
    say('Extracted to “${p.basename(dir)}”', undo: true);
    if (after == 'trash') await _guard(() => ops.moveToTrash([archive]));
    if (after == 'open') {
      go(Loc.dir(dir));
    } else if (here != null && p.equals(here!, p.dirname(dir))) {
      await load(pane, keepSel: true);
      selectPaths([dir]);
    }
    return dir;
  }

  /// Copies or moves, then selects what arrived. Says what happened, with Undo.
  Future<OpResult?> transfer(List<String> paths, String dest, {required bool move}) async {
    final ask = asker ?? (c, _) async => const ConflictAnswer(ConflictChoice.keepBoth);
    final from = paths.isEmpty ? null : inArchive(paths.first);
    if (from != null) move = false;
    if (from == null && !await (fetchFirst?.call(paths) ?? Future.value(true))) return null;
    final r = from != null
        ? await _takeOut(from.$1, {for (final x in paths) ?inArchive(x)?.$2}, dest)
        : await _guard(() => ops.transfer(paths, dest, move: move, ask: ask));
    if (r == null) return null;
    if (r.canceled) {
      say(r.created.isEmpty ? 'Nothing was ${move ? 'moved' : 'copied'}.' : 'Stopped. ${r.created.length} done.');
      return r;
    }
    if (r.created.isEmpty) {
      if (r.skipped > 0) say('Skipped ${r.skipped == 1 ? '1 item' : '${r.skipped} items'}.');
      return r;
    }
    final what = r.created.length == 1 ? '“${p.basename(r.created.first)}”' : '${r.created.length} items';
    say('${move ? 'Moved' : 'Copied'} $what to ${locName(Loc.dir(dest))}', undo: true);
    if (here != null && p.equals(here!, dest)) {
      await load(pane, keepSel: true);
      selectPaths(r.created);
    }
    return r;
  }

  Future<void> trashSel() async {
    final pn = pane;
    var s = selection;
    if (s.isEmpty) return;
    if (fixed) {
      if (pn.loc.isArc) say('Files inside an archive can’t be deleted here. Extract it first.');
      return;
    }
    if (deleteOnline case final f?) {
      final left = await f(s);
      if (left == null) return;
      s = left;
      if (s.isEmpty) {
        await load(pn);
        return;
      }
    }
    final recs = await _guard(() => ops.moveToTrash(s));
    if (recs == null || recs.isEmpty) return;
    pn.sel.clear();
    say(recs.length == 1 ? 'Moved “${recs.first.name}” to the Trash' : 'Moved ${recs.length} items to the Trash', undo: true);
  }

  Future<void> restoreSel() async {
    final recs = [for (final x in selection) ?pane.trash[x]];
    if (recs.isEmpty) return;
    await _guard(() => ops.restore(recs));
    say(recs.length == 1 ? 'Put back “${recs.first.name}”' : 'Put back ${recs.length} items');
    await load(pane);
  }

  Future<void> deleteForeverSel() async {
    final recs = [for (final x in selection) ?pane.trash[x]];
    if (recs.isEmpty) return;
    await _guard(() => ops.deleteForever(recs));
    say(recs.length == 1 ? 'Deleted “${recs.first.name}”' : 'Deleted ${recs.length} items');
    await load(pane);
  }

  Future<void> emptyTrash() async {
    final n = await _guard(() => ops.emptyTrash());
    if (n == null) return;
    say(n == 0 ? 'The Trash was already empty.' : 'Emptied the Trash');
    trashCount = 0;
    for (final t in tabs) {
      for (final pn in t.panes) {
        if (pn.loc.kind == 'trash') await load(pn);
      }
    }
  }

  void startRename([String? path]) {
    final target = path ?? pane.focused?.path ?? (selection.isEmpty ? null : selection.first);
    if (target == null || fixed) return;
    renaming = target;
    notifyListeners();
  }

  void cancelRename() {
    renaming = null;
    notifyListeners();
  }

  Future<void> commitRename(String path, String name) async {
    renaming = null;
    if (name.trim() == p.basename(path)) {
      notifyListeners();
      return;
    }
    final online = pane.all.where((i) => i.path == path).firstOrNull?.online ?? false;
    final to = await _guard(() async {
      if (!online) return ops.rename(path, name);
      final bad = FileOps.checkName(name), at = p.join(p.dirname(path), name.trim());
      if (bad != null) throw FileOpError(bad);
      if (pane.all.any((i) => i.path == at)) throw FileOpError('“${name.trim()}” is already here.');
      return at;
    });
    if (to != null) await _guard(() async => renameOnline?.call(path, to, local: !online));
    if (to == null) {
      notifyListeners();
      return;
    }
    await load(pane, keepSel: true);
    selectPaths([to]);
    say('Renamed to “${p.basename(to)}”', undo: !online);
  }

  Future<void> newFolder() async {
    final dir = here;
    if (dir == null) return;
    final path = await _guard(() => ops.newFolder(dir));
    if (path == null) return;
    await load(pane, keepSel: true);
    selectPaths([path]);
    renaming = path;
    notifyListeners();
  }

  Future<void> newFile() async {
    final dir = here;
    if (dir == null) return;
    final path = await _guard(() => ops.newFile(dir));
    if (path == null) return;
    await load(pane, keepSel: true);
    selectPaths([path]);
    renaming = path;
    notifyListeners();
  }

  Future<void> undo() async {
    final label = await _guard(() => ops.undo());
    if (label == null) {
      say('Nothing to undo.');
      return;
    }
    say('Undid ${label[0].toLowerCase()}${label.substring(1)}');
    reloadAll();
  }

  /// Opens a folder here, an archive like a folder, or a file in its app.
  void open(FsItem it, {PaneState? on}) {
    if (pane.loc.kind == 'trash') {
      say('Put it back to open it.');
      return;
    }
    if (it.online) {
      unawaited(_openOnline(it, on));
    } else if (it.archive != null) {
      it.isDir ? go(Loc.archive(it.archive!, it.inner!), on: on) : _openInside(it, on);
    } else if (it.isDir) {
      go(Loc.dir(it.path), on: on);
    } else if (opensAsFolder(it)) {
      HiddenFolders.covers(it.path) ? _guard(() async => go(Loc.archive(await HiddenFolders.readable(it.path)), on: on)) : go(Loc.archive(it.path), on: on);
    } else {
      opener(it.path);
    }
  }

  Future<void> _openOnline(FsItem it, PaneState? on) async {
    if (!await (fetchFirst?.call([it.path]) ?? Future.value(false))) return;
    final now = await FsItem.stat(it.path);
    if (now != null) open(now, on: on);
  }

  /// A file inside an archive is unpacked to a temporary place first.
  Future<void> _openInside(FsItem it, PaneState? on) async {
    final f = await _guard(() => withPassword(it.archive!, (pw) => ops.extractTemp(it.archive!, it.inner!, password: pw, bytes: it.size)));
    if (f == null) return;
    if (opensAsFolder(it)) {
      go(Loc.archive(f), on: on);
    } else {
      await opener(f);
    }
  }

  void openSelected() {
    final s = pane.selected;
    if (s.length == 1) return open(s.first);
    // A folder or archive among several would leave this place, so only files open.
    for (final it in s.where((i) => !i.isDir)) {
      it.online ? _openOnline(it, null) : it.archive != null ? _openInside(it, null) : opener(it.path);
    }
  }
}

class _Needs implements Exception {
  final HiddenState state;
  const _Needs(this.state);
}

List<String> _searchSync(String root, String q, bool hidden) {
  final out = <String>[];
  final stack = [Directory(root)];
  while (stack.isNotEmpty && out.length < 2000) {
    final d = stack.removeLast();
    List<FileSystemEntity> kids;
    try {
      kids = d.listSync(followLinks: false);
    } catch (_) {
      continue;
    }
    for (final e in kids) {
      final n = p.basename(e.path);
      if (!hidden && n.startsWith('.')) continue;
      if (n.toLowerCase().contains(q)) out.add(e.path);
      if (e is Directory && n != 'node_modules') stack.add(e);
    }
  }
  return out;
}
