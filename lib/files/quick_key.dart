import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dbus/dbus.dart';
import 'package:flutter/services.dart';

/// Quick search from any program: Alt+Space, for as long as FluidFiles is open.
///
/// Windows, macOS and X11 give the keys to the app. On Wayland only the desktop can, and it
/// asks the person which keys they want.
class QuickKey {
  QuickKey._();
  static const _window = MethodChannel('fluidtransfer/window');

  static bool get possible => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// The keys that open it now. Null while none do.
  static String? keys;

  /// Called when they're pressed. On Wayland with a pass to come to the front.
  static void Function(String? pass)? pressed;
  static _Portal? _portal;

  /// Takes the keys, or gives them back. Whether that worked.
  static Future<bool> set(bool on) async {
    if (!possible) return false;
    await _portal?.close();
    _portal = null;
    keys = null;
    try {
      final own = await _window.invokeMethod<bool>('hotkey', {'on': on}) ?? false;
      if (!on) return true;
      if (own) {
        keys = Platform.isMacOS ? '⌥Space' : 'Alt+Space';
        return true;
      }
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
    if (!Platform.isLinux) return false;
    final portal = _Portal();
    keys = await portal.open((pass) => pressed?.call(pass));
    if (keys == null) {
      await portal.close();
      return false;
    }
    _portal = portal;
    return true;
  }
}

/// The desktop's own way to give a program keys that work everywhere.
class _Portal {
  static const _shortcuts = 'org.freedesktop.portal.GlobalShortcuts';
  final _bus = DBusClient.session();
  late final _desk = DBusRemoteObject(_bus, name: 'org.freedesktop.portal.Desktop', path: DBusObjectPath('/org/freedesktop/portal/desktop'));
  StreamSubscription<DBusSignal>? _sub;
  final _rnd = Random.secure();

  String _token() => 'fluidfiles${_rnd.nextInt(1 << 32)}';

  /// Makes a request and waits for its answer. Null when it was turned down.
  Future<Map<String, DBusValue>?> _ask(String method, List<DBusValue> Function(DBusDict options) args, Map<String, DBusValue> options) async {
    final token = _token(), me = _bus.uniqueName.substring(1).replaceAll('.', '_');
    final at = DBusObjectPath('/org/freedesktop/portal/desktop/request/$me/$token');
    final answer = Completer<Map<String, DBusValue>?>();
    final sub = DBusSignalStream(_bus, interface: 'org.freedesktop.portal.Request', name: 'Response', path: at).listen((s) {
      if (!answer.isCompleted) answer.complete(s.values[0].asUint32() == 0 ? s.values[1].asStringVariantDict() : null);
    });
    try {
      await _desk.callMethod(_shortcuts, method, args(DBusDict.stringVariant({...options, 'handle_token': DBusString(token)})), replySignature: DBusSignature('o'));
      // The person may be choosing the keys.
      return await answer.future.timeout(const Duration(minutes: 2), onTimeout: () => null);
    } finally {
      unawaited(sub.cancel());
    }
  }

  /// The keys the desktop gave, or null.
  Future<String?> open(void Function(String? pass) onPress) async {
    try {
      await _bus.ping();
      try {
        // Says who's asking, where the desktop wants to know that.
        await _desk.callMethod('org.freedesktop.host.portal.Registry', 'Register', [const DBusString('io.github.lin8x.fluidtransfer'), DBusDict.stringVariant({})]);
      } on DBusMethodResponseException {
        // An older one.
      }
      final made = await _ask('CreateSession', (o) => [o], {'session_handle_token': DBusString(_token())});
      final id = made?['session_handle'];
      if (id == null) return null;
      final session = DBusObjectPath(id is DBusObjectPath ? id.value : id.asString());
      _sub = DBusSignalStream(_bus, interface: _shortcuts, name: 'Activated').listen((s) {
        if (s.values.length < 4 || s.values[1].asString() != 'quick-search') return;
        onPress(s.values[3].asStringVariantDict()['activation_token']?.asString());
      });
      final got = await _ask(
        'BindShortcuts',
        (o) => [
          session,
          DBusArray(DBusSignature('(sa{sv})'), [
            DBusStruct([
              const DBusString('quick-search'),
              DBusDict.stringVariant({'description': const DBusString('Quick search'), 'preferred_trigger': const DBusString('ALT+space')}),
            ]),
          ]),
          const DBusString(''),
          o,
        ],
        const {},
      );
      final l = got?['shortcuts']?.asArray() ?? const [];
      if (l.isEmpty) return null;
      final keys = l.first.asStruct()[1].asStringVariantDict()['trigger_description']?.asString() ?? '';
      return keys.isEmpty ? 'the keys set in your desktop’s settings' : keys;
    } catch (_) {
      return null; // no such thing on this desktop
    }
  }

  Future<void> close() async {
    await _sub?.cancel();
    await _bus.close(); // ends its session too
  }
}
