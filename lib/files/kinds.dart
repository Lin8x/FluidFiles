import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show Icons;

/// What a file is, for its icon, its colour and the Kind column. Colours are Apple's system
/// colours, as in the approved file manager mockup (draft 12).
enum Kind {
  folder('Folder', Icons.folder_rounded, Color(0xFF5AA9FF)),
  image('Image', Icons.image_rounded, Color(0xFF30B0C7)),
  video('Video', Icons.movie_rounded, Color(0xFFBF5AF2)),
  audio('Audio', Icons.music_note_rounded, Color(0xFFFF375F)),
  pdf('PDF document', Icons.picture_as_pdf_rounded, Color(0xFFFF453A)),
  doc('Document', Icons.description_rounded, Color(0xFF0A84FF)),
  sheet('Spreadsheet', Icons.table_chart_rounded, Color(0xFF30D158)),
  slides('Presentation', Icons.slideshow_rounded, Color(0xFFFF9F0A)),
  data('Data', Icons.data_object_rounded, Color(0xFF64D2FF)),
  ebook('Ebook', Icons.menu_book_rounded, Color(0xFFE3B341)),
  archive('Archive', Icons.folder_zip_rounded, Color(0xFFAC8E68)),
  app('App', Icons.apps_rounded, Color(0xFF8E8E93)),
  code('Code', Icons.code_rounded, Color(0xFF5E5CE6)),
  text('Text', Icons.article_rounded, Color(0xFF8E8E93)),
  other('File', Icons.insert_drive_file_rounded, Color(0xFFA0A3AD));

  final String label;
  final IconData icon;
  final Color color;
  const Kind(this.label, this.icon, this.color);

  /// Pictures and videos get a thumbnail rather than an icon.
  bool get visual => this == image || this == video;
}

const _byExt = <Kind, String>{
  Kind.image: 'jpg jpeg png heic heif webp gif bmp tif tiff svg avif ico dng raw cr2 nef arw',
  Kind.video: 'mp4 mov m4v mkv webm avi 3gp wmv mts m2ts flv',
  Kind.audio: 'mp3 m4a aac flac wav ogg opus wma aiff alac amr mid midi',
  Kind.pdf: 'pdf',
  Kind.doc: 'docx doc odt rtf md pages',
  Kind.text: 'txt log nfo',
  Kind.sheet: 'xlsx xls ods csv tsv numbers',
  Kind.slides: 'pptx ppt odp key',
  Kind.data: 'json yaml yml xml toml ini conf cfg sqlite db',
  Kind.ebook: 'epub mobi azw3 fb2 cbz cbr',
  Kind.archive: 'zip zipx 7z rar tar gz tgz bz2 tbz tbz2 xz txz zst tzst lz lz4 lzma tlz z cab iso dmg img arj lzh lha cpio ar xar pkg wim esd squashfs sfs jar war vhd vhdx vmdk vdi qcow2 001',
  Kind.app: 'exe msi deb rpm apk appimage flatpak snap app',
  Kind.code: 'html htm css js ts dart py rs go c h cpp hpp java kt swift sh bash zsh fish rb php lua sql',
};

final Map<String, Kind> _lookup = {
  for (final MapEntry(key: k, value: exts) in _byExt.entries)
    for (final e in exts.split(' ')) e: k,
};

/// Lower-case extension without the dot, or '' (".bashrc" has none).
String extOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return '';
  return name.substring(dot + 1).toLowerCase();
}

Kind kindOfName(String name, {bool dir = false}) => dir ? Kind.folder : (_lookup[extOf(name)] ?? Kind.other);

/// "PDF document (PDF)", "Folder", "File".
String kindText(String name, {bool dir = false}) {
  if (dir) return 'Folder';
  final k = kindOfName(name);
  final e = extOf(name);
  return k == Kind.other ? (e.isEmpty ? 'File' : '${e.toUpperCase()} file') : k.label;
}

/// Formats each kind can be converted to (the Convert menu). Conversion itself is not built yet.
const convertFormats = <Kind, List<String>>{
  Kind.image: ['JPG', 'PNG', 'WebP', 'AVIF', 'HEIC', 'GIF', 'TIFF', 'PDF'],
  Kind.video: ['MP4', 'WebM', 'MKV', 'MOV', 'GIF', 'MP3 (sound only)'],
  Kind.audio: ['MP3', 'M4A', 'Opus', 'FLAC', 'WAV'],
  Kind.pdf: ['JPG pages', 'PNG pages', 'Text', 'DOCX'],
  Kind.doc: ['PDF', 'DOCX', 'ODT', 'Markdown', 'Text', 'HTML'],
  Kind.sheet: ['CSV', 'XLSX', 'ODS', 'JSON', 'PDF'],
  Kind.slides: ['PDF', 'PPTX', 'PNG slides'],
  Kind.data: ['JSON', 'YAML', 'XML', 'CSV'],
  Kind.ebook: ['EPUB', 'PDF', 'Text'],
};

/// File sizes in the file manager: "12 KB", "4.1 MB", "1.2 GB" (finer than the transfer screens).
String fileSize(int bytes) {
  if (bytes < 1024) return bytes <= 0 ? 'Zero KB' : '1 KB';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var v = bytes / 1024.0;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  if (i == 0) return '${v.round()} KB';
  return '${v >= 100 ? v.round() : v.toStringAsFixed(1)} ${units[i]}';
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today 9:41 AM", "Yesterday 6:02 PM", "Dec 3", "Mar 4, 2023" (like the mockup).
String fileDate(DateTime t, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final hm = '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'AM' : 'PM'}';
  final d0 = DateTime(n.year, n.month, n.day), d1 = DateTime(t.year, t.month, t.day);
  final days = d0.difference(d1).inDays;
  if (days == 0) return 'Today $hm';
  if (days == 1) return 'Yesterday $hm';
  final md = '${_months[t.month - 1]} ${t.day}';
  return days > 300 || t.year != n.year ? '$md, ${t.year}' : md;
}
