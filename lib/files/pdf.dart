import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;

import 'apps.dart' show shellChannel;
import 'programs.dart' show cleanEnvironment;

/// A PDF's pages as pictures, drawn by what the system has: Android's, macOS' and Windows' own
/// PDF reader, and Poppler on Linux, which its desktops come with.
class PdfPages {
  final String path;
  final int count;
  const PdfPages._(this.path, this.count);

  /// Opens one. Null when the system can't read it, for example because it needs a password.
  static Future<PdfPages?> open(String path) async {
    try {
      final int n;
      if (Platform.isLinux) {
        final r = await Process.run('pdfinfo', [path], environment: cleanEnvironment(), includeParentEnvironment: false);
        if (r.exitCode != 0) return null;
        n = pagesIn('${r.stdout}');
      } else {
        n = await shellChannel.invokeMethod<int>('pdfPages', {'path': path}) ?? 0;
      }
      return n > 0 ? PdfPages._(path, n) : null;
    } on ProcessException {
      return null; // no Poppler here
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Page [i] (from 0) as a PNG that's [width] pixels wide.
  Future<Uint8List?> page(int i, int width) async {
    try {
      if (Platform.isLinux) {
        final r = await Process.run(
          'pdftoppm',
          ['-png', '-singlefile', '-f', '${i + 1}', '-l', '${i + 1}', '-scale-to-x', '$width', '-scale-to-y', '-1', path],
          stdoutEncoding: null,
          environment: cleanEnvironment(),
          includeParentEnvironment: false,
        );
        final b = Uint8List.fromList(r.stdout as List<int>);
        return r.exitCode == 0 && b.isNotEmpty ? b : null;
      }
      return await shellChannel.invokeMethod<Uint8List>('pdfPage', {'path': path, 'page': i, 'width': width});
    } on ProcessException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  String toString() => '${p.basename(path)}, $count pages';
}

/// Reads what `pdfinfo` prints.
int pagesIn(String info) => int.tryParse(RegExp(r'^Pages:\s*(\d+)', multiLine: true).firstMatch(info)?.group(1) ?? '') ?? 0;
