import 'dart:io';
import 'dart:math';

/// Human sizes, like the mockup: "under 1 MB", "640 MB", "14.2 GB", "612 GB".
String sizeText(num bytes) {
  final gb = bytes / (1024 * 1024 * 1024);
  if (gb >= 100) return '${gb.round()} GB';
  if (gb >= 1) return '${gb.toStringAsFixed(1)} GB';
  final mb = bytes / (1024 * 1024);
  if (mb >= 1) return '${mb.round()} MB';
  if (bytes == 0) return '0 MB';
  return 'under 1 MB';
}

/// "under a minute", "12 min", "1.4 hours".
String durationText(double seconds) {
  if (seconds.isNaN || seconds.isInfinite) return '';
  if (seconds < 60) return 'under a minute';
  if (seconds < 3600) return '${(seconds / 60).round()} min';
  return '${(seconds / 3600).toStringAsFixed(1)} hours';
}

String countText(int n) {
  final s = n.toString();
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return b.toString();
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "Today", "Yesterday", "Mon 8 Dec".
String dayText(DateTime t) {
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  final d1 = DateTime(t.year, t.month, t.day);
  final diff = d0.difference(d1).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  return '${_days[t.weekday - 1]} ${t.day} ${_months[t.month - 1]}';
}

String timeText(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "2 days ago" style text for the last backup.
String agoText(DateTime t) {
  final d = DateTime.now().difference(t);
  if (d.inMinutes < 2) return 'just now';
  if (d.inHours < 1) return '${d.inMinutes} min ago';
  if (d.inDays < 1) return d.inHours == 1 ? 'an hour ago' : '${d.inHours} hours ago';
  if (d.inDays == 1) return 'yesterday';
  return '${d.inDays} days ago';
}

final _rnd = Random.secure();
String randomId([int bytes = 16]) =>
    List.generate(bytes, (_) => _rnd.nextInt(256).toRadixString(16).padLeft(2, '0')).join();

bool get isDesktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;
bool get isPhone => Platform.isAndroid || Platform.isIOS;

String get osName {
  if (Platform.isAndroid) return 'Android';
  if (Platform.isWindows) return 'Windows';
  if (Platform.isMacOS) return 'macOS';
  if (Platform.isLinux) return 'Linux';
  if (Platform.isIOS) return 'iOS';
  return Platform.operatingSystem;
}

/// Kinds of files, used to sort received files and to split photos from videos.
enum FileKind { image, video, audio, other }

const _img = {'jpg', 'jpeg', 'png', 'gif', 'webp', 'heic', 'heif', 'bmp', 'tif', 'tiff', 'dng', 'raw', 'cr2', 'nef', 'arw', 'avif', 'svg'};
const _vid = {'mp4', 'mov', 'm4v', 'mkv', 'webm', 'avi', '3gp', 'wmv', 'mts', 'm2ts', 'flv'};
const _aud = {'mp3', 'm4a', 'aac', 'flac', 'wav', 'ogg', 'opus', 'wma', 'aiff', 'alac', 'amr'};

FileKind kindOf(String path) {
  final dot = path.lastIndexOf('.');
  if (dot < 0) return FileKind.other;
  final e = path.substring(dot + 1).toLowerCase();
  if (_img.contains(e)) return FileKind.image;
  if (_vid.contains(e)) return FileKind.video;
  if (_aud.contains(e)) return FileKind.audio;
  return FileKind.other;
}

/// Makes a relative path safe to join under a folder: no "..", no absolute parts, no drive letters.
String safeRel(String rel) {
  final parts = rel.replaceAll('\\', '/').split('/').where((p) => p.isNotEmpty && p != '.' && p != '..').map((p) {
    var s = p.replaceAll(RegExp(r'[<>:"|?*\x00-\x1f]'), '_');
    s = s.replaceAll(RegExp(r'[. ]+$'), '');
    return s.isEmpty ? '_' : s;
  }).toList();
  return parts.join('/');
}
