part of 'controller.dart';

/// The shelf, workspaces, tabs at the side and folders from a list.
extension FmMore on FmController {
  // ------------------------------------------------------------ shelf

  /// Files put aside from any folder, to copy or move to one place together.
  List<String> get shelf => [for (final x in prefs['shelf'] as List? ?? const []) '$x'];
  bool get shelfOpen => prefs['shelfOpen'] == true;

  void toggleShelf() {
    prefs['shelfOpen'] = !shelfOpen;
    _savePrefs();
    poke();
  }

  void _setShelf(List<String> l) {
    prefs['shelf'] = l;
    _savePrefs();
    poke();
  }

  void toShelf(Iterable<String> paths) {
    prefs['shelfOpen'] = true;
    _setShelf({...shelf, for (final x in paths) if (inArchive(x) == null) x}.toList());
  }

  void offShelf(String path) => _setShelf([for (final x in shelf) if (x != path) x]);
  void clearShelf() => _setShelf(const []);

  /// Puts everything on the shelf in the open folder. What didn't arrive stays on the shelf.
  Future<void> shelfHere({required bool move}) async {
    final dir = here, all = shelf;
    if (dir == null || all.isEmpty) return;
    final there = [for (final x in all) if (FileSystemEntity.typeSync(x, followLinks: false) != FileSystemEntityType.notFound) x];
    if (there.isEmpty) {
      clearShelf();
      return say('What was on the shelf isn’t there anymore.');
    }
    final r = await transfer(there, dir, move: move);
    if (r == null || r.canceled || r.failed > 0 || r.skipped > 0) return;
    clearShelf();
  }

  // ------------------------------------------------------------ tabs at the side

  bool get sideTabs => prefs['sideTabs'] == true;
  void toggleSideTabs() {
    prefs['sideTabs'] = !sideTabs;
    _savePrefs();
    poke();
  }

  // ------------------------------------------------------------ workspaces

  /// Sets of tabs kept under a name.
  Map<String, List<String>> get spaces => {
    for (final e in (prefs['spaces'] as Map? ?? const {}).entries) '${e.key}': [for (final x in e.value as List) '$x'],
  };

  /// Keeps the open tabs as [name]. False when none of them can be kept.
  bool saveSpace(String name) {
    final l = [for (final t in tabs) ?t.pane.loc.saved];
    if (l.isEmpty) return false;
    prefs['spaces'] = {...spaces, name: l};
    _savePrefs();
    poke();
    return true;
  }

  void removeSpace(String name) {
    prefs['spaces'] = {...spaces}..remove(name);
    _savePrefs();
    poke();
  }

  /// Opens a workspace instead of the open tabs; pinned ones stay.
  Future<void> openSpace(String name) async {
    final l = [for (final x in spaces[name] ?? const <String>[]) ?Loc.fromSaved(x)];
    final there = [
      for (final x in l)
        if (!x.isDir || await Directory(x.path!).exists().timeout(const Duration(seconds: 2), onTimeout: () => false)) x,
    ];
    if (there.isEmpty) return say('The folders of “$name” aren’t there now.');
    final old = [for (final t in tabs) if (!t.pinned) t], first = tabs.length - old.length;
    tabs.removeWhere(old.contains);
    for (final x in there) {
      final t = TabState([_pane(x)]);
      tabs.add(t);
      unawaited(load(t.pane));
    }
    for (final pn in old.expand((t) => t.panes)) {
      pn.dispose();
    }
    tab = first;
    renaming = null;
    editingPath = false;
    _keepTabs();
    final gone = l.length - there.length;
    say('Opened “$name”${gone == 0 ? '' : '. $gone folder${gone == 1 ? ' isn’t' : 's aren’t'} there now'}');
  }

  // ------------------------------------------------------------ folders from a list

  Future<bool> newFolders(List<String> names) async {
    final dir = here;
    if (dir == null) return false;
    final made = await _guard(() => ops.newFolders(dir, names));
    if (made == null) return false;
    await load(pane, keepSel: true);
    selectPaths({for (final x in names) p.join(dir, p.posix.split(x).first)});
    say(made == 0 ? 'Those folders were already here.' : 'Made $made folder${made == 1 ? '' : 's'}', undo: made > 0);
    return true;
  }
}
