import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../../files/item.dart';
import '../../files/ops.dart';
import '../../files/places.dart';
import '../../files/trash.dart';

/// Where a pane is: a folder, Recent, the Trash, or one of the FluidTransfer places.
@immutable
class Loc {
  final String kind; // dir | recent | trash | app
  final String? path;
  final String? app; // nearby | activity | backup | devices | auto | settings | device:<id>
  const Loc.dir(String this.path) : kind = 'dir', app = null;
  const Loc.recent() : kind = 'recent', path = null, app = null;
  const Loc.trash() : kind = 'trash', path = null, app = null;
  const Loc.app(String this.app) : kind = 'app', path = null;

  bool get isDir => kind == 'dir';
  bool get isApp => kind == 'app';

  /// Shows files (and so the command bar, views and the Details pane apply).
  bool get hasFiles => !isApp;

  @override
  bool operator ==(Object other) => other is Loc && other.kind == kind && other.path == path && other.app == app;
  @override
  int get hashCode => Object.hash(kind, path, app);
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
  Toast(this.text, {this.undo = false, this.error = false});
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
      iconSize = (prefs?['iconSize'] as num?)?.toDouble() ?? 96 {
    tabs.add(TabState([PaneState(start ?? Loc.dir(this.home))]));
  }

  Future<void> init() async {
    await load(pane);
    unawaited(refreshDrives());
    unawaited(_countTrash());
  }

  Future<void> refreshDrives() async {
    drives = await listDrives();
    notifyListeners();
  }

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
      ..['iconSize'] = iconSize;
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
        return const {'nearby': 'Nearby', 'activity': 'Activity', 'backup': 'Backup', 'devices': 'Your devices', 'auto': 'Automations', 'settings': 'Settings'}[l.app] ??
            (l.app!.startsWith('device:') ? 'Device' : l.app!);
    }
    final path = l.path!;
    if (p.equals(path, home)) return 'Home';
    final d = drives.where((d) => p.equals(d.path, path)).firstOrNull;
    if (d != null) return d.name;
    final b = p.basename(path);
    return b.isEmpty ? path : b;
  }

  /// The folders from the top of the drive (or Home) down to [path], for the path bar.
  List<(String name, String path)> crumbs(String path) {
    final out = <(String, String)>[];
    var cur = p.normalize(path);
    while (true) {
      out.insert(0, (locName(Loc.dir(cur)), cur));
      if (p.equals(cur, home)) break;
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
        items = [for (final x in await recentFiles()) ?await FsItem.stat(x)];
      } else {
        items = await listFolder(l.path!);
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
      pn.error = e is FileSystemException && (e.osError?.errorCode == 13 || e.osError?.errorCode == 1)
          ? 'You don’t have permission to open this folder.'
          : e is FileSystemException && e.osError?.errorCode == 2
          ? 'This folder isn’t there any more.'
          : 'This folder can’t be opened. ${e is FileSystemException ? e.osError?.message ?? '' : ''}';
    }
    notifyListeners();
  }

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
      if (counts.containsKey(i.path)) continue;
      counts[i.path] = null;
      countItems(i.path).then((n) {
        counts[i.path] = n;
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
        if (dirs == null || dirs.isEmpty || l.kind != 'dir' || dirs.any((d) => p.equals(d, l.path!))) load(pn, keepSel: true);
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
    load(pn).then((_) {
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
  bool get canUp => pane.loc.isDir && p.dirname(pane.loc.path!) != pane.loc.path;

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
    if (canUp) go(Loc.dir(p.dirname(pane.loc.path!)));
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
    final paths = await Isolate.run(() => _searchSync(root, q, hidden));
    if (gen != pn._gen) return;
    pn.found = [for (final x in paths) ?await FsItem.stat(x)];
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

  void say(String text, {bool undo = false, bool error = false}) {
    toast = Toast(text, undo: undo, error: error);
    _toastT?.cancel();
    _toastT = Timer(Duration(milliseconds: error ? 6000 : 4200), () {
      toast = null;
      notifyListeners();
    });
    notifyListeners();
  }

  void hideToast() {
    toast = null;
    notifyListeners();
  }

  Future<T?> _guard<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on FileOpError catch (e) {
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

  List<String> get selection => pane.selected.map((i) => i.path).toList();

  void copySel({bool cut = false}) {
    final s = selection;
    if (s.isEmpty || pane.loc.kind == 'trash') return;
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

  /// Copies or moves, then selects what arrived. Says what happened, with Undo.
  Future<OpResult?> transfer(List<String> paths, String dest, {required bool move}) async {
    final ask = asker ?? (c, _) async => const ConflictAnswer(ConflictChoice.keepBoth);
    final r = await _guard(() => ops.transfer(paths, dest, move: move, ask: ask));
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
    final s = selection;
    if (s.isEmpty) return;
    if (pn.loc.kind == 'trash') return;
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
    if (target == null || pane.loc.kind == 'trash') return;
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
    final to = await _guard(() => ops.rename(path, name));
    if (to == null) {
      notifyListeners();
      return;
    }
    await load(pane, keepSel: true);
    selectPaths([to]);
    say('Renamed to “${p.basename(to)}”', undo: true);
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

  /// Opens a folder here, or a file in its app.
  void open(FsItem it, {PaneState? on}) {
    if (pane.loc.kind == 'trash') {
      say('Put it back to open it.');
      return;
    }
    if (it.isDir) {
      go(Loc.dir(it.path), on: on);
    } else {
      openWithSystem(it.path);
    }
  }

  void openSelected() {
    final s = pane.selected;
    if (s.length == 1) {
      open(s.first);
    } else {
      for (final it in s.where((i) => !i.isDir)) {
        openWithSystem(it.path);
      }
    }
  }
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
