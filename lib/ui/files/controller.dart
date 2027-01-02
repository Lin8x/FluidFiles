import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../../core/platform.dart';
import '../../files/archives.dart';
import '../../files/clipboard.dart';
import '../../files/drives.dart';
import '../../files/extras.dart';
import '../../files/hidden.dart';
import '../../files/in_use.dart';
import '../../files/item.dart';
import '../../files/ops.dart';
import '../../files/places.dart';
import '../../files/programs.dart' show isBundle;
import '../../files/props.dart' show folderSize;
import '../../files/search.dart';
import '../../files/trash.dart';

part 'controller_more.dart';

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

  /// Kept to open the same tabs next time. Archives and pages open as the folder they were in.
  String? get saved => isDir ? path : isArc ? p.dirname(path!) : isApp ? null : kind;
  static Loc? fromSaved(Object? s) => switch (s) {
    'recent' => const Loc.recent(),
    'trash' => const Loc.trash(),
    final String x when p.isAbsolute(x) => Loc.dir(x),
    _ => null,
  };
}

enum ViewMode {
  details('Details'),
  list('List'),
  icons('Icons'),
  columns('Columns'),
  gallery('Gallery'),
  cards('Cards'),

  /// Only pictures and videos, newest first, with a heading for each month.
  photos('Photos by month');

  final String label;
  const ViewMode(this.label);
}

/// How a folder shows: its view, order and headings.
class FolderLook {
  final ViewMode view;
  final SortKey sort;
  final bool asc;
  final GroupKey group;
  const FolderLook({this.view = ViewMode.details, this.sort = SortKey.name, this.asc = true, this.group = GroupKey.none});
  FolderLook copyWith({ViewMode? view, SortKey? sort, bool? asc, GroupKey? group}) => FolderLook(view: view ?? this.view, sort: sort ?? this.sort, asc: asc ?? this.asc, group: group ?? this.group);

  Map<String, dynamic> toJson() => {'view': view.name, 'sort': sort.name, 'asc': asc, 'group': group.name};
  static FolderLook fromJson(Map j) => FolderLook(
    view: ViewMode.values.asNameMap()[j['view']] ?? ViewMode.details,
    sort: SortKey.values.asNameMap()[j['sort']] ?? SortKey.name,
    asc: j['asc'] is bool ? j['asc'] : true,
    group: GroupKey.values.asNameMap()[j['group']] ?? GroupKey.none,
  );
}

/// A set that knows when it was changed, so what's worked out from it can be kept.
class SelSet extends SetBase<String> {
  final _s = <String>{};
  int changes = 0;
  @override
  bool add(String value) {
    changes++;
    return _s.add(value);
  }

  @override
  bool remove(Object? value) {
    changes++;
    return _s.remove(value);
  }

  @override
  void clear() {
    changes++;
    _s.clear();
  }

  @override
  bool contains(Object? element) => _s.contains(element);
  @override
  Iterator<String> get iterator => _s.iterator;
  @override
  int get length => _s.length;
  @override
  String? lookup(Object? element) => _s.lookup(element);
  @override
  Set<String> toSet() => _s.toSet();
}

/// One pane: a location, its history, what's in it and what's selected.
class PaneState {
  Loc loc;
  final List<Loc> back = [];
  final List<Loc> fwd = [];
  List<FsItem> all = const [];
  List<FsItem> _visible = const [];
  List<FsItem> get visible => _visible;
  set visible(List<FsItem> l) {
    _visible = l;
    _at = null;
    _selected = null;
    _paths = null;
  }

  Map<String, int>? _at;

  /// Where [path] is among [visible], or -1.
  int indexOf(String? path) => (_at ??= {for (final (i, x) in _visible.indexed) x.path: i})[path] ?? -1;
  Map<String, TrashRecord> trash = const {};
  bool loading = false;
  String? error;

  /// Set with [error] when this is an Android folder that needs Shizuku first.
  HiddenState? needs;
  final Set<String> sel = SelSet();
  String? focus;
  String? anchor;
  String query = '';
  bool deep = false; // search inside subfolders too
  bool everywhere = false; // ... of the whole home folder
  bool inFiles = false; // ... and in the text of files
  FindFilter filter = const FindFilter();
  List<FsItem>? found;
  bool searching = false;
  DeepSearch? _search;
  FolderLook look = const FolderLook();

  /// Headings among [visible]: what they say, and the item they come before.
  List<(String, int)> groups = const [];

  /// Set by the view: where an item is in the list, from the top left of everything in it.
  Rect Function(int i)? rectOf;

  /// How many items one step up or down, and left or right, is.
  int stepY = 1, stepX = 1;
  StreamSubscription<FileSystemEvent>? _watch;
  Timer? _reloadSoon;
  int _gen = 0;
  final scroll = ScrollController();

  PaneState(this.loc);

  List<FsItem>? _selected;
  int _selectedAt = -1;

  List<FsItem> get selected {
    final now = (sel as SelSet).changes;
    if (_selected case final l? when _selectedAt == now) return l;
    _selectedAt = now;
    _paths = null;
    return _selected = sel.isEmpty
        ? const []
        : [
            for (final i in visible)
              if (sel.contains(i.path)) i,
          ];
  }

  /// Scrolls just far enough to show item [i].
  void show(int i) {
    final r = i < 0 || i >= visible.length ? null : rectOf?.call(i);
    if (r == null || !scroll.hasClients) return;
    final at = scroll.position, side = at.axis == Axis.horizontal;
    final from = side ? r.left : r.top, to = side ? r.right : r.bottom, room = at.viewportDimension;
    final want = from < at.pixels
        ? from - 4
        : to > at.pixels + room
        ? to - room + 4
        : at.pixels;
    if (want != at.pixels) scroll.jumpTo(want.clamp(0, math.max(0, at.maxScrollExtent)));
  }

  /// Items a Page Down goes past.
  int get page {
    final r = visible.isEmpty ? null : rectOf?.call(0);
    if (r == null || !scroll.hasClients) return 10;
    final at = scroll.position, side = at.axis == Axis.horizontal, one = side ? r.width : r.height;
    return one <= 0 ? 10 : math.max(1, (at.viewportDimension / one).floor() - 1) * (side ? stepX : stepY);
  }

  List<String>? _paths;

  /// The paths of [selected], shared by every row that could start a drag.
  List<String> get selectedPaths {
    final l = selected;
    return _paths ??= [for (final i in l) i.path];
  }

  FsItem? get focused => switch (focus == null ? -1 : indexOf(focus)) {
    < 0 => null,
    final i => visible[i],
  };

  void dispose() {
    _watch?.cancel();
    _reloadSoon?.cancel();
    _search?.cancel();
    scroll.dispose();
  }
}

class TabState {
  final List<PaneState> panes;
  int active = 0;

  /// Stays at the front, and other tabs' closing leaves it open.
  bool pinned;
  TabState(this.panes, {this.pinned = false});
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

  /// Also on the system's clipboard, so other apps can paste it and copying there replaces it.
  final bool shared;
  const FmClip(this.paths, {required this.cut, this.shared = false});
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

  /// How folders show that have no look of their own.
  FolderLook usual;
  ViewMode get view => pane.look.view;
  SortKey get sortKey => pane.look.sort;
  bool get sortAsc => pane.look.asc;
  GroupKey get groupBy => pane.look.group;
  bool showHidden;

  /// Counts what's in folders, for the Size column.
  bool folderSizes;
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

  /// Set by the window: shows which program has a file open. True to try again.
  Future<bool> Function(String path)? onBusy;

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

  FmController({required this.ops, Map<String, dynamic>? prefs, this.onPrefs, Map<String, String>? dirs, String? home, Loc? start})
    : prefs = prefs ?? {},
      dirs = dirs ?? userDirs(),
      home = home ?? homePath,
      usual = FolderLook.fromJson(prefs ?? const {}),
      folderSizes = prefs?['folderSizes'] ?? false,
      showHidden = prefs?['hidden'] ?? false,
      detailsPane = prefs?['details'] ?? true,
      iconSize = (prefs?['iconSize'] as num?)?.toDouble() ?? 96,
      statusCol = prefs?['statusCol'] ?? false {
    final last = start == null && restoreTabs ? [for (final x in this.prefs['tabs'] as List? ?? const []) ?Loc.fromSaved(x)] : const <Loc>[];
    final pins = (this.prefs['pinnedTabs'] as num?)?.toInt() ?? 0;
    tabs.addAll([for (final (i, l) in last.indexed) TabState([_pane(l)], pinned: i < pins)]);
    if (tabs.isEmpty) tabs.add(TabState([_pane(start ?? Loc.dir(this.home))]));
    tab = ((this.prefs['tab'] as num?)?.toInt() ?? 0).clamp(0, tabs.length - 1);
  }

  /// Open the last tabs again when the app starts.
  bool get restoreTabs => prefs['restoreTabs'] ?? true;

  /// Folders come before files, however they're sorted.
  bool get foldersFirst => prefs['foldersFirst'] ?? true;
  void toggleFoldersFirst() {
    prefs['foldersFirst'] = !foldersFirst;
    onPrefs?.call();
    for (final t in tabs) {
      t.panes.forEach(_recompute);
    }
    notifyListeners();
  }

  /// Tick boxes in front of files, also without a touch screen.
  bool get checks => prefs['checks'] ?? false;
  void toggleChecks() {
    prefs['checks'] = !checks;
    onPrefs?.call();
    notifyListeners();
  }

  /// The sidebar shows a tree of folders instead of the places.
  bool get tree => prefs['tree'] ?? false;
  void setTree(bool on) {
    prefs['tree'] = on;
    onPrefs?.call();
    notifyListeners();
  }

  /// Folders that were open lately, the last one first.
  List<String> get visited => [for (final x in prefs['visited'] as List? ?? const []) '$x'];
  void _visit(Loc l) {
    if (!l.isDir || l.path == home) return;
    prefs['visited'] = [l.path!, ...visited.where((x) => x != l.path).take(39)];
  }

  /// Searches that were saved: a name, where it looks and what for.
  List<Map> get savedSearches => [for (final x in prefs['searches'] as List? ?? const []) if (x is Map) x];

  void saveSearch() {
    final pn = pane, root = pn.everywhere ? home : pn.loc.path;
    if (root == null) return;
    final f = pn.filter, words = [if (pn.query.trim().isNotEmpty) '“${pn.query.trim()}”', if (f.kind != FindKind.any) f.kind.label, if (f.date != FindDate.any) f.date.label, if (f.size != FindSize.any) f.size.label];
    if (words.isEmpty) return;
    final name = '${words.join(', ')} in ${locName(Loc.dir(root))}';
    prefs['searches'] = [
      ...savedSearches.where((x) => x['name'] != name),
      {'name': name, 'root': root, 'query': pn.query, 'deep': pn.deep, 'inFiles': pn.inFiles, 'kind': f.kind.name, 'date': f.date.name, 'size': f.size.name},
    ];
    onPrefs?.call();
    say('Saved. It’s in the sidebar under Smart folders.');
  }

  void forgetSearch(Map s) {
    prefs['searches'] = savedSearches.where((x) => x['name'] != s['name']).toList();
    onPrefs?.call();
    notifyListeners();
  }

  void openSearch(Map s) {
    final root = '${s['root']}';
    if (!Directory(root).existsSync()) return say('“${p.basename(root)}” isn’t there any more.');
    go(Loc.dir(root));
    pane.query = '${s['query'] ?? ''}';
    setSearch(
      deep: s['deep'] == true,
      everywhere: s['deep'] == true && root == home,
      inFiles: s['inFiles'] == true,
      filter: FindFilter(
        kind: FindKind.values.asNameMap()[s['kind']] ?? FindKind.any,
        date: FindDate.values.asNameMap()[s['date']] ?? FindDate.any,
        size: FindSize.values.asNameMap()[s['size']] ?? FindSize.any,
      ),
    );
  }

  /// Folders and files open with one click.
  bool get oneClick => prefs['oneClick'] ?? false;

  PaneState _pane(Loc l) => PaneState(l)..look = lookOf(l);

  Future<void> init() async {
    // A folder from last time may be gone, or on a drive that isn't there now.
    for (final t in tabs) {
      final l = t.pane.loc;
      if (!l.isDir || l.path == home) continue;
      if (await Directory(l.path!).exists().timeout(const Duration(seconds: 2), onTimeout: () => false)) continue;
      t.pane
        ..loc = Loc.dir(home)
        ..look = lookOf(Loc.dir(home));
    }
    for (final t in tabs) {
      if (t != current) unawaited(load(t.pane));
    }
    await load(pane);
    unawaited(refreshDrives());
    unawaited(_countTrash());
  }

  /// Set by the window: looks for drives again.
  Future<void> Function()? drivesRefresher;
  Future<void> refreshDrives() async => drivesRefresher?.call();

  Future<void> _countTrash() async {
    try {
      trashCount = await ops.trash.count();
      notifyListeners();
    } catch (_) {}
  }

  Timer? _tabsT;

  /// Remembers the open tabs, a moment after the last change.
  void _keepTabs() {
    if (!restoreTabs || _disposed) return;
    _tabsT?.cancel();
    _tabsT = Timer(const Duration(milliseconds: 800), () {
      prefs['tabs'] = [for (final t in tabs) ?t.pane.loc.saved];
      prefs['tab'] = tab;
      prefs['pinnedTabs'] = tabs.where((t) => t.pinned && t.pane.loc.saved != null).length;
      onPrefs?.call();
    });
  }

  void _savePrefs() {
    prefs
      ..addAll(usual.toJson())
      ..['folderSizes'] = folderSizes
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
    _tabsT?.cancel();
    _searchT?.cancel();
    _sizeQueue.clear();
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
        return trashName;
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
        items = (await statAll([for (final r in recs) r.trashedPath])).nonNulls.toList();
        trashCount = recs.length;
      } else if (l.kind == 'recent') {
        items = (await statAll(await recentFiles(dirs: dirs.values))).nonNulls.toList();
      } else if (l.isArc) {
        items = await _arcItems(l);
        _watchDir(pn, p.dirname(l.path!));
      } else {
        if (HiddenFolders.covers(l.path!)) {
          final s = await HiddenFolders.state();
          if (s != HiddenState.ready && s != HiddenState.open) throw _Needs(s);
        }
        items = p.equals(l.path!, home) ? await _homeItems() : await listFolder(l.path!);
        if (onlineIn?.call(l.path!) case final more? when more.isNotEmpty) {
          final here = {for (final i in items) i.name};
          items.addAll(more.where((i) => !here.contains(i.name)));
        }
        _watchDir(pn, l.path!);
      }
      final found = pn.found == null ? null : (await statAll([for (final i in pn.found!) i.path])).nonNulls.toList();
      if (gen != pn._gen) return;
      if (found != null && !pn.searching) pn.found = found;
      pn.all = items;
      pn.trash = trash;
      pn.loading = false;
      _recompute(pn);
      if (keepSel) {
        final there = {for (final i in pn.found ?? items) i.path};
        pn.sel.removeWhere((s) => !there.contains(s));
      }
      _countFolders(pn);
    } catch (e) {
      if (gen != pn._gen) return;
      pn.loading = false;
      pn.all = const [];
      pn.visible = const [];
      final gone = e is FileSystemException && e.osError?.errorCode == HiddenFolders.helperGone;
      final denied = e is FileSystemException && (e.osError?.errorCode == 13 || e.osError?.errorCode == 1);
      // Asking for access again wouldn't help when it's already given.
      final blocked = denied && Platform.isAndroid && await Sys.hasAllFilesAccess();
      if (gen != pn._gen) return;
      pn.needs = e is _Needs ? e.state : gone ? HiddenState.failed : blocked ? HiddenState.blocked : null;
      pn.error = gone
          ? 'Shizuku couldn’t open this folder'
          : e is _Needs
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

  /// Set by the window on Android: what to show as Home when the real one is refused.
  Future<List<FsItem>> Function()? homeInstead;

  /// Called the first time Home is made of [homeInstead].
  void Function()? onHomeInstead;
  bool _toldHome = false;

  Future<List<FsItem>> _homeItems() async {
    try {
      return await listFolder(home);
    } on FileSystemException {
      final parts = await homeInstead?.call() ?? const <FsItem>[];
      if (parts.isEmpty) rethrow;
      if (!_toldHome) {
        _toldHome = true;
        onHomeInstead?.call();
      }
      return parts;
    }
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
      final changed = <String>{};
      pn._watch = Directory(dir).watch().listen((e) {
        changed.add(e.path);
        if (e case FileSystemMoveEvent(destination: final to?)) changed.add(to);
        // Not put off again and again while something keeps writing here.
        pn._reloadSoon ??= Timer(const Duration(milliseconds: 250), () {
          pn._reloadSoon = null;
          final now = {...changed};
          changed.clear();
          _patch(pn, dir, now);
        });
      }, onError: (_) {});
    } catch (_) {}
  }

  /// Looks again at what changed in the open folder, or at all of it when that's a lot.
  Future<void> _patch(PaneState pn, String dir, Set<String> changed) async {
    final plain = pn.loc == Loc.dir(dir) && pn.found == null && !pn.loading && pn.error == null && (onlineIn?.call(dir).isEmpty ?? true) && !_toldHome;
    if (!plain || changed.length > 500 || pn.all.length < 200) return load(pn, keepSel: true);
    final gen = pn._gen, paths = [for (final x in changed) if (p.equals(p.dirname(x), dir)) p.join(dir, p.basename(x))];
    final now = await statAll(paths);
    if (gen != pn._gen || _disposed) return;
    final there = {for (final (i, x) in paths.indexed) x: now[i]};
    pn.all = [
      for (final i in pn.all)
        if (!there.containsKey(i.path)) i else ?there.remove(i.path),
      ...there.values.nonNulls,
    ];
    for (final x in paths) {
      counts.remove(x);
    }
    _recompute(pn);
    pn.sel.removeWhere((x) => pn.indexOf(x) < 0);
    _countFolders(pn);
    notifyListeners();
  }

  void _countFolders(PaneState pn) {
    final ask = <String>[];
    for (final i in pn.visible.where((i) => i.isDir).take(400)) {
      if (i.archive != null) {
        counts[i.path] = _arcs[i.archive]?.$2.children(i.inner!).length;
        continue;
      }
      if (counts.containsKey(i.path)) continue;
      counts[i.path] = null;
      ask.add(i.path);
    }
    if (ask.isEmpty) return;
    unawaited(
      countAll(ask, (dir, n) {
        counts[dir] = n == null ? null : n + (onlineIn?.call(dir).length ?? 0);
        _notifySoon();
      }),
    );
  }

  /// Bytes in folders, by path, with the folder's date then.
  final Map<String, (DateTime, int)> _sizes = {};
  final List<FsItem> _sizeQueue = [];
  int _sizing = 0;

  /// What's in a folder, in bytes; null while that isn't known.
  int? sizeOf(FsItem it) => folderSizes ? _sizes[it.path]?.$2 : null;

  void _sizeFolders(PaneState pn) {
    if (!folderSizes || pn.loc.isArc) return;
    _sizeQueue.addAll(pn.visible.where((i) => i.isDir && !i.isLink && !i.online && _sizes[i.path]?.$1 != i.modified && !_sizeQueue.contains(i)));
    while (_sizing < 2 && _sizeQueue.isNotEmpty) {
      _sizing++;
      unawaited(_nextSize());
    }
  }

  Future<void> _nextSize() async {
    while (_sizeQueue.isNotEmpty && !_disposed) {
      final it = _sizeQueue.removeAt(0);
      try {
        _sizes[it.path] = (it.modified, (await folderSize(it.path)).$1);
        _notifySoon();
      } catch (_) {}
    }
    _sizing--;
    if (sortKey == SortKey.size && !_disposed) _recomputeAll();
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
    final photos = pn.look.view == ViewMode.photos;
    final sortKey = photos ? SortKey.date : pn.look.sort, sortAsc = !photos && pn.look.asc;
    final group = photos ? GroupKey.month : pn.loc.kind == 'trash' ? GroupKey.none : pn.look.group;
    if (photos) it = it.where((i) => !i.isDir && i.kind.visual);
    if (pn.sel.isEmpty) picking = false;
    if (!showHidden && pn.loc.kind != 'trash') it = it.where((i) => !i.hidden);
    if (pn.found == null) {
      if (pn.query.trim().isNotEmpty) {
        final fits = nameTest(pn.query);
        it = it.where((i) => fits(pn.trash[i.path]?.name ?? i.name));
      }
      if (!pn.filter.isEmpty) it = it.where(pn.filter.fits);
    }
    final l = it.toList();
    if (pn.loc.kind == 'recent' && sortKey == SortKey.name && pn.query.isEmpty && group == GroupKey.none) {
      // Recent keeps the order things were used in.
    } else {
      sortItems(l, sortKey, sortAsc, group: group, sizeOf: sizeOf, mixed: !foldersFirst);
    }
    pn.visible = l;
    final heads = <(String, int)>[], now = DateTime.now();
    if (group != GroupKey.none) {
      for (final (i, x) in l.indexed) {
        final (_, name) = group.of(x, now);
        if (heads.isEmpty || heads.last.$1 != name) heads.add((name, i));
      }
    }
    pn.groups = heads;
    _sizeFolders(pn);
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
      // Everything above it changed size too.
      _sizes.removeWhere((k, _) => k == d || p.isWithin(k, d));
    }
    if (dirs == null || dirs.isEmpty) _sizes.clear();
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
    pn.look = lookOf(l);
    _endSearch(pn);
    _visit(l);
    _keepTabs();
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
          _showSoon(pn, child.path);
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
    if (!await FileSystemEntity.isDirectory(t)) t = expandVars(t);
    if (t == '~' || t.startsWith('~/')) t = p.join(home, t.length > 1 ? t.substring(2) : '');
    if (!p.isAbsolute(t)) t = p.join(pane.loc.path ?? home, t);
    t = p.normalize(t);
    if (await FileSystemEntity.isDirectory(t)) {
      go(Loc.dir(t));
      return true;
    }
    if (await FileSystemEntity.isFile(t)) {
      await reveal(t);
      return true;
    }
    return false;
  }

  /// Opens the folder [path] is in, with it selected.
  Future<void> reveal(String path) async {
    if (p.basename(path).startsWith('.') && !showHidden) toggleHidden();
    go(Loc.dir(p.dirname(path)));
    await load(pane);
    selectPaths([path]);
  }

  /// Folders that start with what's typed in the path bar.
  Future<List<String>> suggest(String text) async {
    final short = text.startsWith('~');
    final t = short ? text.replaceFirst('~', home) : text;
    if (!p.isAbsolute(t)) return const [];
    final open = t.endsWith('/') || t.endsWith(p.separator), dir = open ? t : p.dirname(t), start = open ? '' : p.basename(t).toLowerCase();
    try {
      final l = [
        for (final i in await listFolder(dir))
          if (i.isDir && i.name.toLowerCase().startsWith(start) && (start.startsWith('.') || !i.hidden)) i,
      ];
      sortItems(l, SortKey.name, true);
      return [for (final i in l.take(8)) short ? '~${p.join(dir, i.name).substring(home.length)}' : p.join(dir, i.name)];
    } catch (_) {
      return const [];
    }
  }

  void refresh() {
    counts.clear();
    _sizes.clear();
    _colCache.clear();
    _arcs.clear();
    load(pane, keepSel: true);
    refreshDrives();
  }

  // ------------------------------------------------------------ tabs and panes

  /// [behind] leaves the open tab in front, like a middle click does.
  void newTab([Loc? l, bool behind = false]) {
    final t = TabState([_pane(l ?? Loc.dir(home))]);
    if (behind) {
      tabs.insert(tab + 1, t);
    } else {
      tabs.add(t);
      tab = tabs.length - 1;
    }
    load(t.pane);
    _keepTabs();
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
    _keepTabs();
    notifyListeners();
  }

  void closeOtherTabs(int keep) {
    closeTabs((i) => i != keep);
  }

  /// Closes those that fit, but no pinned ones.
  void closeTabs(bool Function(int i) which) {
    for (var i = tabs.length - 1; i >= 0; i--) {
      if (which(i) && !tabs[i].pinned) closeTab(i);
    }
  }

  /// Pinned tabs are kept in front of the others.
  void togglePinned(int i) {
    final t = tabs[i], open = current;
    t.pinned = !t.pinned;
    tabs
      ..removeAt(i)
      ..insert(tabs.where((x) => x.pinned && x != t).length, t);
    tab = tabs.indexOf(open);
    _keepTabs();
    notifyListeners();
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
    _keepTabs();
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
      final pn = _pane(t.pane.loc.isApp ? Loc.dir(home) : t.pane.loc);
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

  void switchPane() {
    if (split) activate(otherPane!);
  }

  /// Copies or moves the selection to the folder in the other pane.
  Future<void> toOtherPane({required bool move}) async {
    final to = otherPane?.loc;
    if (to == null || !to.isDir) return say('Open Split view with a folder in the other pane first.');
    if (selection.isNotEmpty && pane.loc.kind != 'trash') await transfer(selection, to.path!, move: move);
  }

  /// Selects what only one of the two panes has, or has newer or in another size.
  void comparePanes() {
    final b = otherPane, a = pane;
    if (b == null) return say('Open Split view first. Then this selects what’s different.');
    Set<String> differs(PaneState x, PaneState y) {
      final there = {for (final i in y.visible) i.name: i};
      return {
        for (final i in x.visible)
          if (there[i.name] case final o? when o.isDir == i.isDir && (i.isDir || o.size == i.size && o.modified.difference(i.modified).inSeconds.abs() < 3)) ...const <String>[] else i.path,
      };
    }

    final x = differs(a, b), y = differs(b, a);
    a.sel
      ..clear()
      ..addAll(x);
    b.sel
      ..clear()
      ..addAll(y);
    say(x.isEmpty && y.isEmpty ? 'Both panes have the same files.' : 'Selected what’s different: ${x.length} here, ${y.length} in the other pane.');
  }

  /// The pane that isn't active, in split view.
  PaneState? get otherPane => split ? current.panes[1 - current.active] : null;

  // ------------------------------------------------------------ view

  Map get _looks => prefs['looks'] is Map ? prefs['looks'] as Map : const {};

  /// How a place shows: its own way, or the usual one.
  FolderLook lookOf(Loc l) => _looks[l.path] is Map && l.isDir ? FolderLook.fromJson(_looks[l.path] as Map) : usual;

  /// Whether the open folder has a look of its own.
  bool get ownLook => here != null && _looks[here] is Map;

  /// Gives the open folder a look of its own, or lets it follow the others again.
  void toggleOwnLook() {
    final dir = here;
    if (dir == null) return;
    final all = Map<String, dynamic>.from(_looks), own = all.remove(dir) != null;
    if (!own) all[dir] = pane.look.toJson();
    prefs['looks'] = all;
    _savePrefs();
    _relook();
  }

  void _setLook(FolderLook l) {
    if (ownLook) {
      prefs['looks'] = {..._looks, here!: {...l.toJson(), if ((_looks[here] as Map)['passing'] == true) 'passing': true}};
    } else {
      usual = l;
    }
    _savePrefs();
    _relook();
  }

  void _relook() {
    for (final t in tabs) {
      for (final pn in t.panes) {
        pn.look = lookOf(pn.loc);
      }
    }
    _recomputeAll();
  }

  void setView(ViewMode v) {
    final dir = here, own = dir == null ? null : _looks[dir];
    if (v == ViewMode.photos) {
      // It leaves out everything but photos, so it's only ever for the folder it was picked in.
      if (dir == null || view == v) return;
      prefs['looks'] = {..._looks, dir: {...pane.look.copyWith(view: v).toJson(), if (own == null) 'passing': true}};
    } else if (own is Map && own['passing'] == true) {
      prefs['looks'] = {..._looks}..remove(dir);
      _relook();
      return _setLook(pane.look.copyWith(view: v));
    } else {
      return _setLook(pane.look.copyWith(view: v));
    }
    _savePrefs();
    _relook();
  }

  void setGroup(GroupKey g) => _setLook(pane.look.copyWith(group: g));

  void sortBy(SortKey k, {bool? ascending}) => _setLook(pane.look.copyWith(sort: k, asc: ascending ?? (sortKey == k ? !sortAsc : k == SortKey.name || k == SortKey.kind)));

  void toggleFolderSizes() {
    folderSizes = !folderSizes;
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
    _searchAgain(pn);
  }

  /// Where and how to look; what isn't given stays.
  void setSearch({bool? deep, bool? everywhere, bool? inFiles, FindFilter? filter}) {
    final pn = pane;
    pn
      ..deep = deep ?? pn.deep
      ..everywhere = everywhere ?? pn.everywhere
      ..inFiles = inFiles ?? pn.inFiles
      ..filter = filter ?? pn.filter;
    _searchAgain(pn);
  }

  void setDeep(bool deep) => setSearch(deep: deep, everywhere: false, inFiles: deep ? null : false);

  void _searchAgain(PaneState pn) {
    if (pn.deep) {
      _deepSearch(pn);
    } else {
      pn._search?.cancel();
      pn.searching = false;
      pn.found = null;
      _recompute(pn);
      notifyListeners();
    }
  }

  void _endSearch(PaneState pn) {
    pn._search?.cancel();
    pn
      .._search = null
      ..searching = false
      ..query = ''
      ..found = null
      ..filter = const FindFilter()
      ..deep = false
      ..everywhere = false
      ..inFiles = false;
  }

  void clearSearch([PaneState? on]) {
    final pn = on ?? pane;
    _endSearch(pn);
    _recompute(pn);
    notifyListeners();
  }

  Timer? _searchT;
  void _deepSearch(PaneState pn) {
    pn._search?.cancel();
    _searchT?.cancel();
    final root = pn.everywhere ? home : pn.loc.path;
    if (pn.query.trim().isEmpty && pn.filter.isEmpty || root == null) {
      pn.found = null;
      pn.searching = false;
      _recompute(pn);
      notifyListeners();
      return;
    }
    pn.searching = true;
    notifyListeners();
    // A moment after the last letter, not for every one.
    _searchT = Timer(const Duration(milliseconds: 180), () {
      if (_disposed) return;
      pn.found = [];
      if (HiddenFolders.covers(root)) {
        // Only the helper can look in there, and only at names.
        final q = pn.query, filter = pn.filter;
        unawaited(
          HiddenFolders.find(root, q.trim().toLowerCase(), showHidden).catchError((_) => <FsItem>[]).then((l) {
            if (pn.query != q || pn.filter != filter || !pn.searching) return;
            pn.found = l.where(filter.fits).toList();
            pn.searching = false;
            _recompute(pn);
            notifyListeners();
          }),
        );
        return;
      }
      pn._search = DeepSearch(
        root,
        pn.query,
        pn.filter,
        hidden: showHidden,
        inside: pn.inFiles,
        onFound: (l) {
          pn.found = [...?pn.found, ...l];
          _recompute(pn);
          _notifySoon();
        },
        onDone: (more) {
          pn.searching = false;
          _recompute(pn);
          notifyListeners();
          if (more) say('Showing the first ${DeepSearch.max}. Type more of the name to find less.');
        },
      );
      _recompute(pn);
      notifyListeners();
    });
  }

  // ------------------------------------------------------------ selection

  void click(FsItem it, {bool ctrl = false, bool shift = false, PaneState? on}) {
    final pn = on ?? pane;
    activate(pn);
    if (renaming != null && renaming != it.path) renaming = null;
    if (shift && pn.anchor != null) {
      final a = pn.indexOf(pn.anchor), b = pn.indexOf(it.path);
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
    if (paths.isNotEmpty) _showSoon(pn, paths.first);
  }

  /// Scrolls to [path] once the list is drawn.
  void _showSoon(PaneState pn, String path) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_disposed) pn.show(pn.indexOf(path));
  });

  void invertSelection() {
    final was = pane.sel.toSet();
    pane.sel
      ..clear()
      ..addAll(pane.visible.map((i) => i.path).where((x) => !was.contains(x)));
    notifyListeners();
  }

  /// Selects what fits a pattern like *.jpg. Returns how many that are.
  int selectMatching(String pattern) {
    final fits = nameTest(pattern), hit = [for (final i in pane.visible) if (fits(i.name)) i.path];
    selectPaths(hit);
    return hit.length;
  }

  /// Selecting with a box drawn around items: [base] was selected before it, and with
  /// [toggle] what's in the box changes sides.
  void selectBox(PaneState pn, Rect box, Set<String> base, {bool toggle = false}) {
    final rect = pn.rectOf;
    if (rect == null) return;
    final now = {...base};
    String? last;
    for (final (i, it) in pn.visible.indexed) {
      if (!rect(i).overlaps(box)) continue;
      last = it.path;
      if (toggle && base.contains(it.path)) {
        now.remove(it.path);
      } else {
        now.add(it.path);
      }
    }
    if (now.length == pn.sel.length && now.containsAll(pn.sel)) return;
    pn.sel
      ..clear()
      ..addAll(now);
    if (last != null) pn.focus = pn.anchor = last;
    notifyListeners();
  }

  /// Arrow keys: [delta] items on. [shift] selects up to there.
  void moveFocus(int delta, {bool shift = false}) {
    final pn = pane;
    if (pn.visible.isEmpty) return;
    final was = pn.indexOf(pn.focus);
    var i = was < 0 ? (delta > 0 ? 0 : pn.visible.length - 1) : (was + delta).clamp(0, pn.visible.length - 1);
    if (was >= 0 && pn.groups.isNotEmpty && delta.abs() > 1 && delta.abs() == pn.stepY) i = _rowAcross(pn, was, delta);
    click(pn.visible[i], shift: shift);
    pn.show(i);
  }

  /// Up or down a row of icons, where rows under a heading may be shorter.
  int _rowAcross(PaneState pn, int from, int delta) {
    final rect = pn.rectOf;
    if (rect == null) return from;
    final at = rect(from).center, down = delta > 0;
    var best = from, far = double.infinity;
    for (var i = from; i >= 0 && i < pn.visible.length; i += down ? 1 : -1) {
      final c = rect(i).center, dy = (c.dy - at.dy).abs();
      if (dy < 1) continue;
      final d = dy * 1000 + (c.dx - at.dx).abs();
      if (d < far) {
        far = d;
        best = i;
      } else if (dy * 1000 > far + 100000) {
        break;
      }
    }
    return best;
  }

  void focusEdge(bool end, {bool shift = false}) {
    if (pane.visible.isEmpty) return;
    click(end ? pane.visible.last : pane.visible.first, shift: shift);
    pane.show(end ? pane.visible.length - 1 : 0);
  }

  String _typed = '';
  DateTime _typedAt = DateTime(0);

  /// Typing a name jumps to it; the same letter again goes to the next one.
  void typeAhead(String ch) {
    final now = DateTime.now(), l = pane.visible;
    _typed = now.difference(_typedAt).inMilliseconds > 900 ? ch : _typed + ch;
    _typedAt = now;
    final t = _typed.toLowerCase(), same = t.split('').toSet().length == 1;
    var from = pane.indexOf(pane.focus);
    int find(String s, int start) {
      for (var n = 0; n < l.length; n++) {
        final i = (start + n) % l.length;
        if (l[i].name.toLowerCase().startsWith(s)) return i;
      }
      return -1;
    }

    if (from < 0) from = 0;
    var hit = l.isEmpty ? -1 : find(t, t.length == 1 && pane.sel.isNotEmpty ? from + 1 : from);
    if (hit < 0 && same && l.isNotEmpty) hit = find(t[0], from + 1);
    if (hit < 0) return;
    click(l[hit]);
    pane.show(hit);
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

  /// [again] says that [f] can simply be done once more, when a program had the file open.
  Future<T?> _guard<T>(Future<T> Function() f, {bool again = false}) async {
    try {
      return await f();
    } on FileOpError catch (e) {
      say(e.message, error: true);
    } on ArchiveError catch (e) {
      say(e.message, error: true);
    } on FileSystemException catch (e) {
      if (again && isInUse(e) && e.path != null && await (onBusy?.call(e.path!) ?? Future.value(false))) return _guard(f, again: true);
      say(_fsMessage(e), error: true);
    }
    return null;
  }

  static String _fsMessage(FileSystemException e) {
    final code = e.osError?.errorCode;
    final name = e.path == null ? '' : ' “${p.basename(e.path!)}”';
    if (code == 13 || code == 1) return 'You don’t have permission to change$name.';
    if (code == HiddenFolders.helperGone) return 'Shizuku stopped. Open the folder again.';
    if (isInUse(e)) return 'A program still has$name open. Close it, then try again.';
    if (code == 28) return 'There isn’t enough room on the drive.';
    if (code == 2) return '$name isn’t there any more.'.trim();
    return '${e.message}$name${e.osError != null ? ' (${e.osError!.message})' : ''}';
  }

  // ------------------------------------------------------------ commands

  /// Where new things and pastes go: the open folder.
  String? get here => pane.loc.isDir ? pane.loc.path : null;

  /// Nothing can be changed here: the Trash and archives.
  bool get fixed => pane.loc.kind == 'trash' || pane.loc.isArc;

  /// An archive is open that can be written again.
  bool get canChangeArc => pane.loc.isArc && changeFormat(pane.loc.path!) != null;

  /// Set by the window: says what will change in an archive, and asks. True to go on.
  Future<bool> Function(String archive, List<String> add, List<String> remove)? arcAsker;

  /// Puts files in the open archive, or takes some out of it.
  Future<void> changeArc({List<String> add = const [], List<String> remove = const []}) async {
    final l = pane.loc, archive = l.path!;
    add = [for (final x in add) if (inArchive(x) == null && !p.equals(x, archive)) x];
    final out = {for (final x in remove) ?inArchive(x)?.$2};
    if (add.isEmpty && out.isEmpty) return;
    if (add.isNotEmpty && !await (fetchFirst?.call(add) ?? Future.value(true))) return;
    if (!await (arcAsker?.call(archive, add, [...out]) ?? Future.value(false))) return;
    final ok = await _guard(() => withPassword(archive, (pw) => ops.changeArchive(archive, add: add, inner: l.inner, remove: out, password: pw)));
    _arcs.remove(archive);
    if (ok != true) return;
    for (final t in tabs) {
      for (final pn in t.panes) {
        if (pn.loc.isArc && pn.loc.path == archive) await load(pn);
      }
    }
    say('Changed “${p.basename(archive)}”. The old one is in the $trashName', undo: true);
  }

  List<String> get selection => [...pane.selectedPaths];

  /// Whether there may be something to paste. What other apps copied is only looked at then.
  bool get canPaste => clip != null || Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  Future<void> copySel({bool cut = false}) async {
    final s = selection;
    if (s.isEmpty || pane.loc.kind == 'trash') return;
    if (cut && pane.loc.isArc) return say('Files inside an archive can be copied out, not moved.');
    clip = FmClip(s, cut: cut);
    say(s.length == 1 ? '${cut ? 'Cut' : 'Copied'} “${p.basename(s.first)}”' : '${cut ? 'Cut' : 'Copied'} ${s.length} items');
    // Other apps can't open what's only in an archive or in the cloud.
    if (pane.loc.isArc || pane.selected.any((i) => i.online)) return;
    final mine = clip;
    if (await FileClipboard.instance.write(s, cut: cut) && clip == mine) clip = FmClip(s, cut: cut, shared: true);
  }

  /// What a paste would paste: the files another app copied last, or the app's own.
  Future<FmClip?> _clipNow() async {
    final mine = clip;
    if (mine != null && !mine.shared) return mine;
    final sys = await FileClipboard.instance.read();
    if (sys == null) return mine;
    if (mine != null && sys.paths.length == mine.paths.length && sys.paths.toSet().containsAll(mine.paths)) return mine;
    // Something else was copied since.
    clip = null;
    return sys.paths.isEmpty ? null : FmClip(sys.paths, cut: sys.cut, shared: true);
  }

  Future<void> paste({String? into}) async {
    final dest = into ?? here;
    if (dest == null) {
      if (!canChangeArc) return;
      final c = await _clipNow();
      if (c == null) return say('There are no files to paste.');
      return changeArc(add: c.paths);
    }
    final c = await _clipNow();
    if (c == null) {
      // Text that was copied becomes a file.
      final text = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
      if (text.trim().isEmpty) return say('There are no files to paste.');
      final made = await _guard(() async {
        final f = await ops.newFile(dest, 'Pasted text.txt');
        await File(f).writeAsString(text);
        return f;
      });
      if (made == null) return;
      await load(pane, keepSel: true);
      selectPaths([made]);
      return say('Pasted the text as “${p.basename(made)}”', undo: true);
    }
    final r = await transfer(c.paths, dest, move: c.cut);
    if (c.cut && r != null && !r.canceled) {
      clip = null;
      if (c.shared) await FileClipboard.instance.clear();
    }
    notifyListeners();
  }

  /// Puts the selection in a new folder right here, to be named next.
  Future<void> folderWithSelection() async {
    final s = selection, dir = here;
    if (s.isEmpty || dir == null) return;
    if (!await (fetchFirst?.call(s) ?? Future.value(true))) return;
    final made = await _guard(
      () => ops.asOne('New folder with ${s.length == 1 ? '“${p.basename(s.first)}”' : '${s.length} items'}', () async {
        final to = await ops.newFolder(dir);
        await ops.transfer(s, to, move: true, ask: (_, _) async => const ConflictAnswer(ConflictChoice.keepBoth));
        return to;
      }),
    );
    if (made == null) return;
    await load(pane);
    selectPaths([made]);
    renaming = made;
    notifyListeners();
  }

  /// Takes everything out of the folders in [dir], and puts the empty folders in the Trash.
  Future<void> flatten(String dir) async {
    final n = await _guard(
      () => ops.asOne('Taking files out of folders', () async {
        final (files, folders) = await insideFolders(dir);
        if (files.isNotEmpty) await ops.transfer(files, dir, move: true, ask: asker ?? (_, _) async => const ConflictAnswer(ConflictChoice.keepBoth, forAll: true));
        final empty = [for (final x in folders) if (onlyFolders(x)) x];
        if (empty.isNotEmpty) await ops.moveToTrash(empty);
        return files.length;
      }),
    );
    if (n == null) return;
    await load(pane, keepSel: true);
    say(n == 0 ? 'The folders here have no files in them.' : 'Took $n file${n == 1 ? '' : 's'} out of folders', undo: n > 0);
  }

  /// A copy of the selection right here, numbered.
  Future<void> duplicate() async {
    final s = selection, dir = here;
    if (s.isEmpty || dir == null) return;
    await transfer(s, dir, move: false);
  }

  /// Links to the selection, right here or in [into].
  Future<void> linkSel({String? into}) async {
    final s = selection, dir = into ?? here;
    if (s.isEmpty || dir == null) return;
    final made = await _guard(() async => [for (final x in s) await ops.link(x, dir)]);
    if (made == null) return;
    say(made.length == 1 ? 'Made “${p.basename(made.first)}”' : 'Made ${made.length} links', undo: made.length == 1);
    await load(pane, keepSel: true);
    selectPaths(made);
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
      if (r.failed > 0) say(r.failed == 1 ? 'The file couldn’t be read.' : '${r.failed} files couldn’t be read.', error: true);
      if (r.skipped > 0) say('Skipped ${r.skipped == 1 ? '1 item' : '${r.skipped} items'}.');
      return r;
    }
    final what = r.created.length == 1 ? '“${p.basename(r.created.first)}”' : '${r.created.length} items';
    say('${move ? 'Moved' : 'Copied'} $what to ${locName(Loc.dir(dest))}${r.failed == 0 ? '' : '. ${r.failed == 1 ? '1 file' : '${r.failed} files'} couldn’t be read'}', undo: true);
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
      if (canChangeArc) return changeArc(remove: s);
      if (pn.loc.isArc) say('This kind of archive can’t be changed. Extract it first.');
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
    if (prefs['askTrash'] == true && !await (trashAsker?.call(s) ?? Future.value(true))) return;
    await _trash(s);
  }

  Future<void> _trash(List<String> s) async {
    final pn = pane;
    List<TrashRecord>? recs;
    try {
      recs = await ops.moveToTrash(s);
    } on FileSystemException catch (e) {
      if (s.length == 1 && isInUse(e)) {
        return await (onBusy?.call(s.first) ?? Future.value(false)) ? _trash(s) : say(_fsMessage(e), error: true);
      }
      // Some drives (network folders, cards) have no trash.
      if (await FileSystemEntity.type(s.first, followLinks: false) == FileSystemEntityType.notFound) return say(_fsMessage(e), error: true);
      say('This can’t go to the $trashName. ${_fsMessage(e)}', error: true, action: 'Delete for good…', onAction: () => deleteAsker?.call());
      return;
    }
    if (recs.isEmpty) return;
    pn.sel.clear();
    say(recs.length == 1 ? 'Moved “${recs.first.name}” to the $trashName' : 'Moved ${recs.length} items to the $trashName', undo: true);
  }

  /// Set by the window: asks before anything goes to the Trash, for who wants that.
  Future<bool> Function(List<String> paths)? trashAsker;

  /// Set by the window: asks, then deletes the selection for good.
  VoidCallback? deleteAsker;

  /// Deletes the selection at once, without the Trash. The window asks first.
  Future<void> deleteNowSel() async {
    final pn = pane;
    var s = selection;
    if (s.isEmpty || fixed) return;
    if (deleteOnline case final f?) {
      final left = await f(s);
      if (left == null) return;
      s = left;
    }
    final n = await _guard(() => ops.deleteNow(s));
    pn.sel.clear();
    if (n != null && n > 0) say(n == 1 ? 'Deleted “${p.basename(s.first)}”' : 'Deleted $n items');
    await load(pn);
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
    say(n == 0 ? 'The $trashName was already empty.' : 'Emptied the $trashName');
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
    }, again: true);
    if (to != null) await _guard(() async => renameOnline?.call(path, to, local: !online));
    if (to == null) {
      notifyListeners();
      return;
    }
    await load(pane, keepSel: true);
    selectPaths([to]);
    say('Renamed to “${p.basename(to)}”', undo: !online);
  }

  /// Renames many at once, from the Rename window.
  Future<bool> renameAll(Map<String, String> names) async {
    final made = await _guard(() => ops.renameAll(names));
    if (made == null) return false;
    await load(pane, keepSel: true);
    selectPaths(made);
    say('Renamed ${made.length == 1 ? '1 item' : '${made.length} items'}', undo: true);
    return true;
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

  Future<void> undo() => _step(ops.undo, 'Nothing to undo.', 'Undid');
  Future<void> redo() => _step(ops.redo, 'Nothing to redo.', 'Did again:');

  Future<void> _step(Future<String?> Function() run, String none, String did) async {
    final label = await _guard(() async => await run() ?? '');
    if (label == null) return; // it said why
    if (label.isEmpty) return say(none);
    say('$did ${label[0].toLowerCase()}${label.substring(1)}');
    reloadAll();
  }

  // ------------------------------------------------------------ favourites

  /// Folders the person added to Favourites.
  List<String> get pins => [for (final x in prefs['pins'] as List? ?? const []) '$x'];
  bool isPinned(String path) => pins.any((x) => p.equals(x, path));

  void pin(Iterable<String> paths) {
    final add = [for (final x in paths) if (!isPinned(x) && FileSystemEntity.isDirectorySync(x)) x];
    if (add.isEmpty) return;
    prefs['pins'] = [...pins, ...add];
    _savePrefs();
    say(add.length == 1 ? 'Added “${p.basename(add.first)}” to Favourites' : 'Added ${add.length} folders to Favourites');
  }

  void unpin(String path) {
    prefs['pins'] = pins.where((x) => !p.equals(x, path)).toList();
    _savePrefs();
    notifyListeners();
  }

  /// Moves a favourite up (-1) or down (1).
  void movePin(String path, int by) {
    final l = pins, i = l.indexWhere((x) => p.equals(x, path)), to = i + by;
    if (i < 0 || to < 0 || to >= l.length) return;
    l.insert(to, l.removeAt(i));
    prefs['pins'] = l;
    _savePrefs();
    notifyListeners();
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
    } else if (it.isDir && isBundle(it.name)) {
      opener(it.path); // an app on a Mac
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
