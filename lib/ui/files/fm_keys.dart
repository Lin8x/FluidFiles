import 'dart:io';

import 'package:flutter/services.dart';

import '../../files/trash.dart';

/// Something the file manager can do, with its usual shortcut. Shortcuts can be changed in
/// Settings › Toolbar and sidebar.
class FmCommand {
  final String id, label, keys;

  /// Only works while files are shown.
  final bool files;
  const FmCommand(this.id, this.label, this.keys, {this.files = false});
}

final fmCommands = [
  const FmCommand('cut', 'Cut', 'Ctrl+X', files: true),
  const FmCommand('copy', 'Copy', 'Ctrl+C', files: true),
  const FmCommand('paste', 'Paste', 'Ctrl+V', files: true),
  const FmCommand('rename', 'Rename', 'F2', files: true),
  FmCommand('delete', 'Move to $trashName', 'Delete', files: true),
  const FmCommand('deleteNow', 'Delete for good', 'Shift+Delete', files: true),
  const FmCommand('duplicate', 'Duplicate', 'Ctrl+D', files: true),
  const FmCommand('link', 'Create link', '', files: true),
  const FmCommand('undo', 'Undo', 'Ctrl+Z'),
  const FmCommand('redo', 'Redo', 'Ctrl+Shift+Z'),
  const FmCommand('newFolder', 'New folder', 'Ctrl+Shift+N', files: true),
  const FmCommand('withSelection', 'New folder with the selection', 'Ctrl+Alt+N', files: true),
  const FmCommand('selectAll', 'Select all', 'Ctrl+A', files: true),
  const FmCommand('invert', 'Invert selection', 'Ctrl+Shift+A', files: true),
  const FmCommand('match', 'Select by pattern', 'Ctrl+S', files: true),
  const FmCommand('look', 'Quick Look', 'Space', files: true),
  const FmCommand('share', 'Share', 'Ctrl+Shift+S', files: true),
  const FmCommand('props', 'Properties', 'Alt+Enter', files: true),
  const FmCommand('more', 'Show more options', 'Shift+F10', files: true),
  const FmCommand('organize', 'Organize', 'Ctrl+Shift+O', files: true),
  const FmCommand('compress', 'Compress', 'Ctrl+Shift+K', files: true),
  const FmCommand('convert', 'Convert', '', files: true),
  const FmCommand('dups', 'Find duplicates', '', files: true),
  const FmCommand('compare', 'Compare two files', '', files: true),
  const FmCommand('flatten', 'Take files out of folders', '', files: true),
  const FmCommand('commit', 'Git: see and commit changes', '', files: true),
  const FmCommand('toShelf', 'Add to the shelf', '', files: true),
  const FmCommand('shelf', 'Shelf', '', files: true),
  const FmCommand('folderList', 'New folders from a list', '', files: true),
  const FmCommand('spaces', 'Workspaces', ''),
  const FmCommand('sideTabs', 'Tabs at the side', ''),
  const FmCommand('checks', 'Tick boxes', '', files: true),
  const FmCommand('tree', 'Folder tree in the sidebar', ''),
  const FmCommand('copyPath', 'Copy path', 'Ctrl+Shift+C', files: true),
  const FmCommand('space', 'See what takes space', 'Ctrl+Shift+U'),
  const FmCommand('up', 'Up one folder', 'Backspace', files: true),
  const FmCommand('back', 'Back', 'Alt+Left'),
  const FmCommand('forward', 'Forward', 'Alt+Right'),
  const FmCommand('path', 'Type a path', 'Ctrl+L'),
  const FmCommand('search', 'Search', 'Ctrl+F'),
  const FmCommand('palette', 'Find a command', 'Ctrl+K'),
  const FmCommand('refresh', 'Refresh', 'F5'),
  const FmCommand('newTab', 'New tab', 'Ctrl+T'),
  const FmCommand('closeTab', 'Close tab', 'Ctrl+W'),
  const FmCommand('reopenTab', 'Reopen closed tab', 'Ctrl+Shift+T'),
  const FmCommand('nextTab', 'Next tab', 'Ctrl+Tab'),
  const FmCommand('split', 'Split view', 'F3'),
  const FmCommand('switchPane', 'Go to the other pane', 'F6'),
  const FmCommand('copyOver', 'Copy to the other pane', 'Shift+F5', files: true),
  const FmCommand('moveOver', 'Move to the other pane', 'Shift+F6', files: true),
  const FmCommand('comparePanes', 'Select what’s different in the panes', 'Shift+F2', files: true),
  const FmCommand('terminal', 'Open terminal here', 'F4', files: true),
  const FmCommand('hidden', 'Show hidden files', 'Ctrl+H', files: true),
  const FmCommand('details', 'Details pane', 'Ctrl+I', files: true),
  const FmCommand('view.details', 'Details view', 'Ctrl+1', files: true),
  const FmCommand('view.list', 'List view', 'Ctrl+2', files: true),
  const FmCommand('view.icons', 'Icons view', 'Ctrl+3', files: true),
  const FmCommand('view.columns', 'Columns view', 'Ctrl+4', files: true),
  const FmCommand('view.gallery', 'Gallery view', 'Ctrl+5', files: true),
  const FmCommand('view.cards', 'Cards view', 'Ctrl+6', files: true),
  const FmCommand('view.photos', 'Photos by month', 'Ctrl+7', files: true),
  const FmCommand('settings', 'Settings', 'Ctrl+,'),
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
