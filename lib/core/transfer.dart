import 'dart:async';

import 'package:flutter/foundation.dart';

enum TxStatus { preparing, waiting, asking, sending, paused, reconnecting, done, canceled, failed }

/// One file in a transfer.
class SendFile {
  final String source; // path on the sending device
  final String rel; // name on the other side
  final int size;
  final int mtime;
  String? sha;
  final String? orig; // for backups and restores: where the file lives on its own device
  SendFile(this.source, this.rel, this.size, this.mtime, {this.sha, this.orig});

  Map<String, dynamic> toOffer() => {'rel': rel, 'size': size, 'mtime': mtime, if (sha != null) 'sha': sha, if (orig != null) 'orig': orig};
}

/// A send, receive, backup or restore, as both screens show it.
class Transfer extends ChangeNotifier {
  final String id;
  final bool outgoing;
  final String kind; // send | backup | restore
  final String peerId;
  final String peerName;
  final String title;
  String link; // wifi | usb | tether | manual | folder
  final DateTime started = DateTime.now();

  List<SendFile> files = [];
  int total = 0;
  int done = 0;
  int skipped = 0;
  int sentFiles = 0;
  TxStatus status = TxStatus.preparing;
  String? error;
  int conflicts = 0;
  bool verify = true;
  String? savedTo;
  final Map<String, int> groups = {}; // top folder -> bytes, for the report

  // Speed, smoothed over the last few seconds.
  final List<(DateTime, int)> _samples = [];
  double rate = 0;

  Completer<String>? dupChoice;
  void Function(String action)? onControl; // tells the worker: pause | resume | cancel
  Completer<void>? _gate;
  bool cancelRequested = false;

  Transfer({required this.id, required this.outgoing, required this.kind, required this.peerId, required this.peerName, required this.title, this.link = 'wifi'});

  double get fraction => total <= 0 ? (status == TxStatus.done ? 1 : 0) : (done / total).clamp(0, 1);
  int get percent => (fraction * 100).floor();
  bool get active => status.index < TxStatus.done.index;
  bool get paused => status == TxStatus.paused;

  double? get secondsLeft => rate <= 1 ? null : (total - done) / rate;

  void setFiles(List<SendFile> f) {
    files = f;
    total = f.fold(0, (a, x) => a + x.size);
    groups.clear();
    for (final x in f) {
      final top = x.rel.contains('/') ? x.rel.substring(0, x.rel.indexOf('/')) : x.rel;
      groups[top] = (groups[top] ?? 0) + x.size;
    }
  }

  DateTime _lastNotify = DateTime(0);
  void progress(int bytes) {
    done += bytes;
    final now = DateTime.now();
    _samples.add((now, done));
    while (_samples.length > 2 && now.difference(_samples.first.$1) > const Duration(seconds: 4)) {
      _samples.removeAt(0);
    }
    if (_samples.length >= 2) {
      final dt = now.difference(_samples.first.$1).inMilliseconds / 1000;
      if (dt > 0.3) rate = (done - _samples.first.$2) / dt;
    }
    if (now.difference(_lastNotify) > const Duration(milliseconds: 120)) {
      _lastNotify = now;
      notifyListeners();
    }
  }

  void set(TxStatus s, [String? err]) {
    status = s;
    if (err != null) error = err;
    if (s != TxStatus.paused && _gate != null && !_gate!.isCompleted) _gate!.complete();
    notifyListeners();
  }

  void pause() {
    if (status != TxStatus.sending) return;
    _gate = Completer();
    onControl?.call('pause');
    set(TxStatus.paused);
  }

  void resume() {
    if (status != TxStatus.paused) return;
    onControl?.call('resume');
    set(TxStatus.sending);
  }

  /// Waits here while paused.
  Future<void> gate() async {
    final g = _gate;
    if (status == TxStatus.paused && g != null) await g.future;
  }

  void cancel() {
    cancelRequested = true;
    onControl?.call('cancel');
    if (_gate != null && !_gate!.isCompleted) _gate!.complete();
    if (dupChoice != null && !dupChoice!.isCompleted) dupChoice!.complete('cancel');
    notifyListeners();
  }

  void ping() => notifyListeners();
}

class CanceledError implements Exception {}
