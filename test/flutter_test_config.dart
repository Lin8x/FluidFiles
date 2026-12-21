import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Runs before every test file: loads the app's real fonts (and the Material icons) so screen
/// tests and golden images show real text instead of boxes, and the same on every Linux machine.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  await _loadFonts();
  final base = goldenFileComparator;
  if (base is LocalFileComparator) {
    goldenFileComparator = _TolerantComparator(base.basedir.resolve('golden_test.dart'));
  }
  await testMain();
}

Future<void> _font(String family, List<String> files) async {
  final found = files.where((f) => File(f).existsSync()).toList();
  if (found.isEmpty) return;
  final loader = FontLoader(family);
  for (final f in found) {
    loader.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await loader.load();
}

Future<void> _loadFonts() async {
  const roboto = 'assets/fonts/RobotoFlex.ttf';
  await _font('Roboto Flex', [roboto]);
  await _font('Roboto', [roboto]);
  // flutter_tester lives in <flutter>/bin/cache/artifacts/engine/<platform>/; the icon font is
  // in <flutter>/bin/cache/artifacts/material_fonts/.
  final artifacts = p.dirname(p.dirname(p.dirname(Platform.resolvedExecutable)));
  final root = Platform.environment['FLUTTER_ROOT'];
  await _font('MaterialIcons', [
    p.join(artifacts, 'material_fonts', 'MaterialIcons-Regular.otf'),
    if (root != null) p.join(root, 'bin', 'cache', 'artifacts', 'material_fonts', 'MaterialIcons-Regular.otf'),
  ]);
}

/// Lets golden images differ by a hair (anti-aliasing on another machine), never by a layout.
class _TolerantComparator extends LocalFileComparator {
  static const tolerance = 0.005; // 0.5 % of pixels
  _TolerantComparator(super.testFile);

  @override
  Future<bool> compare(Uint8List imageBytes, Uri golden) async {
    final result = await GoldenFileComparator.compareLists(imageBytes, await getGoldenBytes(golden));
    if (result.passed || result.diffPercent <= tolerance) {
      result.dispose();
      return true;
    }
    final error = await generateFailureOutput(result, golden, basedir);
    result.dispose();
    throw FlutterError(error);
  }
}
