import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Progress and "done" notifications. On Android the progress notification also keeps
/// FluidTransfer running while you use other apps (a foreground service).
class Notifier {
  final _n = FlutterLocalNotificationsPlugin();
  bool _ok = false;
  bool _fg = false;
  void Function()? onTap;

  static const _progressId = 7;
  static const _doneId = 8;

  Future<void> init() async {
    try {
      _ok = await _n.initialize(
            settings: const InitializationSettings(
              android: AndroidInitializationSettings('@drawable/ic_stat_ft'),
              macOS: DarwinInitializationSettings(requestAlertPermission: false, requestBadgePermission: false, requestSoundPermission: false),
              linux: LinuxInitializationSettings(defaultActionName: 'Open'),
              windows: WindowsInitializationSettings(appName: 'FluidTransfer', appUserModelId: 'Lin8x.FluidTransfer', guid: '5b1d1c8e-8f3a-4f0e-9a51-3f6c2a7e1d47'),
            ),
            onDidReceiveNotificationResponse: (_) => onTap?.call(),
          ) ??
          false;
    } catch (e) {
      debugPrint('notifications unavailable: $e');
    }
  }

  Future<bool> requestPermission() async {
    try {
      if (Platform.isAndroid) {
        return await _n.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.requestNotificationsPermission() ?? false;
      }
      if (Platform.isMacOS) {
        return await _n.resolvePlatformSpecificImplementation<MacOSFlutterLocalNotificationsPlugin>()?.requestPermissions(alert: true, sound: true) ?? false;
      }
    } catch (_) {}
    return true;
  }

  AndroidNotificationDetails _android(int pct, bool ongoing, {bool done = false}) => AndroidNotificationDetails(
        done ? 'done' : 'progress',
        done ? 'Finished transfers' : 'Transfer progress',
        channelDescription: done ? 'When a transfer or backup is done, or needs you' : 'A live notification while sending or receiving',
        importance: done ? Importance.high : Importance.low,
        priority: done ? Priority.high : Priority.low,
        showProgress: !done,
        maxProgress: 100,
        progress: pct,
        onlyAlertOnce: true,
        ongoing: ongoing,
        autoCancel: done,
        color: const Color(0xFF0A84FF),
      );

  /// Shows or updates the live progress notification (Android only: desktops show it in the window).
  Future<void> progress(String title, String body, int pct) async {
    if (!_ok || !Platform.isAndroid) return;
    try {
      final details = _android(pct, true);
      if (!_fg) {
        _fg = true;
        await _n.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.startForegroundService(
              id: _progressId,
              title: title,
              body: body,
              notificationDetails: details,
              foregroundServiceTypes: {AndroidServiceForegroundType.foregroundServiceTypeDataSync},
            );
      } else {
        await _n.show(id: _progressId, title: title, body: body, notificationDetails: NotificationDetails(android: details));
      }
    } catch (e) {
      debugPrint('progress notification: $e');
    }
  }

  Future<void> endProgress() async {
    if (!_ok) return;
    try {
      if (_fg) await _n.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()?.stopForegroundService();
      _fg = false;
      await _n.cancel(id: _progressId);
    } catch (_) {}
  }

  Future<void> done(String title, String body) async {
    if (!_ok) return;
    try {
      await _n.show(
        id: _doneId,
        title: title,
        body: body,
        notificationDetails: NotificationDetails(android: _android(100, false, done: true), macOS: const DarwinNotificationDetails(), linux: const LinuxNotificationDetails()),
      );
    } catch (_) {}
  }
}
