import 'dart:io';

import 'package:flutter/services.dart';

/// Something the file manager can do, with its usual shortcut. Shortcuts can be changed in
/// Settings › Toolbar and sidebar.
class FmCommand {
  final String id, label, keys;

  /// Only works while files are shown.
  final bool files;
  const FmCommand(this.id, this.label, this.keys, {this.files = false});
}

const fmCommands = [
  FmCommand('cut', 'Cut', 'Ctrl+X', files: true),
  FmCommand('copy', 'Copy', 'Ctrl+C', files: true),
  FmCommand('paste', 'Paste', 'Ctrl+V', files: true),
  FmCommand('rename', 'Rename', 'F2', files: true),
  FmCommand('delete', 'Move to Trash', 'Delete', files: true),
  FmCommand('deleteNow', 'Delete for good', 'Shift+Delete', files: true),
  FmCommand('duplicate', 'Duplicate', 'Ctrl+D', files: true),
  FmCommand('link', 'Create link', '', files: true),
  FmCommand('undo', 'Undo', 'Ctrl+Z'),
  FmCommand('redo', 'Redo', 'Ctrl+Shift+Z'),
  FmCommand('newFolder', 'New folder', 'Ctrl+Shift+N', files: true),
  FmCommand('withSelection', 'New folder with the selection', 'Ctrl+Alt+N', files: true),
  FmCommand('selectAll', 'Select all', 'Ctrl+A', files: true),
  FmCommand('invert', 'Invert selection', 'Ctrl+Shift+A', files: true),
  FmCommand('match', 'Select by pattern', 'Ctrl+S', files: true),
  FmCommand('look', 'Quick Look', 'Space', files: true),
  FmCommand('share', 'Share', 'Ctrl+Shift+S', files: true),
  FmCommand('props', 'Properties', 'Alt+Enter', files: true),
  FmCommand('more', 'Show more options', 'Shift+F10', files: true),
  FmCommand('organize', 'Organize', 'Ctrl+Shift+O', files: true),
  FmCommand('compress', 'Compress', 'Ctrl+Shift+K', files: true),
  FmCommand('convert', 'Convert', '', files: true),
  FmCommand('dups', 'Find duplicates', '', files: true),
  FmCommand('compare', 'Compare two files', '', files: true),
  FmCommand('flatten', 'Take files out of folders', '', files: true),
  FmCommand('commit', 'Git: see and commit changes', '', files: true),
  FmCommand('toShelf', 'Add to the shelf', '', files: true),
  FmCommand('shelf', 'Shelf', '', files: true),
  FmCommand('folderList', 'New folders from a list', '', files: true),
  FmCommand('spaces', 'Workspaces', ''),
  FmCommand('sideTabs', 'Tabs at the side', ''),
  FmCommand('checks', 'Tick boxes', '', files: true),
  FmCommand('tree', 'Folder tree in the sidebar', ''),
  FmCommand('copyPath', 'Copy path', 'Ctrl+Shift+C', files: true),
  FmCommand('space', 'See what takes space', 'Ctrl+Shift+U'),
  FmCommand('up', 'Up one folder', 'Backspace', files: true),
  FmCommand('back', 'Back', 'Alt+Left'),
  FmCommand('forward', 'Forward', 'Alt+Right'),
  FmCommand('path', 'Type a path', 'Ctrl+L'),
  FmCommand('search', 'Search', 'Ctrl+F'),
  FmCommand('palette', 'Find a command', 'Ctrl+K'),
  FmCommand('refresh', 'Refresh', 'F5'),
  FmCommand('newTab', 'New tab', 'Ctrl+T'),
  FmCommand('closeTab', 'Close tab', 'Ctrl+W'),
  FmCommand('reopenTab', 'Reopen closed tab', 'Ctrl+Shift+T'),
  FmCommand('nextTab', 'Next tab', 'Ctrl+Tab'),
  FmCommand('split', 'Split view', 'F3'),
  FmCommand('switchPane', 'Go to the other pane', 'F6'),
  FmCommand('copyOver', 'Copy to the other pane', 'Shift+F5', files: true),
  FmCommand('moveOver', 'Move to the other pane', 'Shift+F6', files: true),
  FmCommand('comparePanes', 'Select what’s different in the panes', 'Shift+F2', files: true),
  FmCommand('terminal', 'Open terminal here', 'F4', files: true),
  FmCommand('hidden', 'Show hidden files', 'Ctrl+H', files: true),
  FmCommand('details', 'Details pane', 'Ctrl+I', files: true),
  FmCommand('view.details', 'Details view', 'Ctrl+1', files: true),
  FmCommand('view.list', 'List view', 'Ctrl+2', files: true),
  FmCommand('view.icons', 'Icons view', 'Ctrl+3', files: true),
  FmCommand('view.columns', 'Columns view', 'Ctrl+4', files: true),
  FmCommand('view.gallery', 'Gallery view', 'Ctrl+5', files: true),
  FmCommand('view.cards', 'Cards view', 'Ctrl+6', files: true),
  FmCommand('view.photos', 'Photos by month', 'Ctrl+7', files: true),
  FmCommand('settings', 'Settings', 'Ctrl+,'),
];

final _names = {
  LogicalKeyboardKey.delete: 'Delete',
  LogicalKeyboardKey.backspace: 'Backspace',
  LogicalKeyboardKey.enter: 'Enter',
  LogicalKeyboardKey.numpadEnter: 'Enter',
  LogicalKeyboardKey.tab: 'Tab',
  LogicalKeyboardKey.space: 'Space',
  LogicalKeyboardKey.insert: 'Insert',
  LogicalKeyboardKey.arrowLeft: 'Left',
  LogicalKeyboardKey.arrowRight: 'Right',
  LogicalKeyboardKey.arrowUp: 'Up',
  LogicalKeyboardKey.arrowDown: 'Down',
  LogicalKeyboardKey.home: 'Home',
  LogicalKeyboardKey.end: 'End',
  LogicalKeyboardKey.pageUp: 'PageUp',
  LogicalKeyboardKey.pageDown: 'PageDown',
};

/// What's pressed now with [k], written like "Ctrl+Shift+N". Null for Ctrl, Shift and Alt on
/// their own. On a Mac, Cmd counts as Ctrl.
String? comboOf(LogicalKeyboardKey k) {
  final h = HardwareKeyboard.instance;
  final label = k.keyLabel;
  final name = _names[k] ?? (label.length == 1 || RegExp(r'^F\d{1,2}$').hasMatch(label) ? label.toUpperCase() : null);
  if (name == null) return null;
  return [if (h.isControlPressed || h.isMetaPressed) 'Ctrl', if (h.isAltPressed) 'Alt', if (h.isShiftPressed) 'Shift', name].join('+');
}

/// What's different on a Mac, as in Finder: its keyboards have no Delete key of their own.
const _onMac = {'delete': 'Ctrl+Backspace', 'deleteNow': 'Ctrl+Alt+Backspace', 'up': 'Ctrl+Up'};

String _usual(FmCommand c) => Platform.isMacOS ? _onMac[c.id] ?? c.keys : c.keys;

/// The shortcut of a command, with the person's own changes ('' when it was taken away).
String keysFor(String id, Map<String, String> changed) => changed[id] ?? _usual(fmCommands.firstWhere((c) => c.id == id));

/// A combination as this system writes it: "Ctrl+Shift+N", or "⇧⌘N" on a Mac.
String shownKeys(String combo) => Platform.isMacOS ? macKeys(combo) : combo;

String macKeys(String combo) {
  if (combo.isEmpty) return combo;
  final l = combo.split('+'), key = l.removeLast();
  const signs = {'Backspace': '⌫', 'Delete': '⌦', 'Enter': '↩', 'Left': '←', 'Right': '→', 'Up': '↑', 'Down': '↓', 'Tab': '⇥'};
  return [if (l.contains('Alt')) '⌥', if (l.contains('Shift')) '⇧', if (l.contains('Ctrl')) '⌘', signs[key] ?? key].join();
}

/// The command for a combination, or null.
FmCommand? commandFor(String combo, Map<String, String> changed) {
  for (final c in fmCommands) {
    if ((changed[c.id] ?? _usual(c)) == combo) return c;
  }
  if (Platform.isMacOS) {
    // A full keyboard has the keys of the other systems too.
    for (final c in fmCommands) {
      if (!changed.containsKey(c.id) && c.keys == combo) return c;
    }
  }
  return null;
}
