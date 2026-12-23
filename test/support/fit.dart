import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Fails when anything on screen is cut off: a layout overflow, text that is taller or wider
/// than its box without an ellipsis, a word broken off by the edge of its container, or a
/// text field too low for its text.
///
/// Text that may scroll into view is fine, and so is text that ends in "…".
///
/// Problems are collected so one run lists them all; [failIfCutOff] reports them.
void expectNothingCutOff(WidgetTester t, String where) {
  final e = t.takeException();
  if (e != null) _problems.add('$where: ${'$e'.split('\n').take(2).join(' ')}');
  final bad = <String>[];
  final root = t.binding.rootPipelineOwner;
  final window = Offset.zero & t.view.physicalSize / t.view.devicePixelRatio;

  void check(RenderParagraph r, List<RenderObject> up) {
    final text = r.text.toPlainText(includeSemanticsLabels: false);
    if (text.trim().isEmpty || !r.hasSize) return;
    // Icons are drawn as text in a font of their own.
    if (text.runes.every((c) => c >= 0xE000 && c <= 0xF8FF || c >= 0xF0000)) return;
    final short = text.length > 40 ? '${text.substring(0, 40)}…' : text;
    final ellipsis = r.overflow == TextOverflow.ellipsis;
    if (r.textSize.height > r.size.height + 1) {
      bad.add('“$short” is ${r.textSize.height.round()} high in a box of ${r.size.height.round()}');
      return;
    }
    if (!ellipsis && (r.didExceedMaxLines || r.textSize.width > r.size.width + 1)) {
      bad.add('“$short” is cut off without an ellipsis');
      return;
    }
    if (ellipsis && text.length > 1 && r.size.width < 9) {
      bad.add('“$short” has no room at all (${r.size.width.toStringAsFixed(1)} wide)');
      return;
    }
    final box = MatrixUtils.transformRect(r.getTransformTo(null), Offset.zero & r.size);
    if (box.isEmpty) return;
    // What cuts it off: every clip above it, up to the first thing that scrolls.
    var room = window;
    for (final a in up.reversed) {
      if (a is RenderAbstractViewport) return;
      if (a is RenderClipRect || a is RenderClipRRect || a is RenderPhysicalModel || a is RenderPhysicalShape && a.clipBehavior != Clip.none) {
        final b = a as RenderBox;
        room = room.intersect(MatrixUtils.transformRect(b.getTransformTo(null), Offset.zero & b.size));
      }
    }
    // The part with letters in it counts, not the empty rest of the box.
    final ink = Rect.fromLTWH(box.left, box.top, box.width * (r.textSize.width / r.size.width).clamp(0, 1), box.height);
    final seen = r.textAlign == TextAlign.start || r.textAlign == TextAlign.left ? ink : box;
    if (seen.left < room.left - 1 || seen.top < room.top - 1 || seen.right > room.right + 1 || seen.bottom > room.bottom + 1) {
      bad.add('“$short” at ${_r(seen)} sticks out of ${_r(room)}');
    }
  }

  void editable(RenderEditable r) {
    if (!r.hasSize || r.maxLines != 1) return;
    if (r.size.height + 1 < r.preferredLineHeight) bad.add('a text field is ${r.size.height.round()} high for text of ${r.preferredLineHeight.round()}');
  }

  void walk(RenderObject o, List<RenderObject> up) {
    if (o is RenderOffstage && o.offstage) return;
    if (o is RenderOpacity && o.opacity == 0) return;
    if (o is RenderParagraph) check(o, up);
    if (o is RenderEditable) editable(o);
    up.add(o);
    o.visitChildrenForSemantics((c) => walk(c, up));
    up.removeLast();
  }

  void owners(PipelineOwner owner) {
    if (owner.rootNode case final n?) walk(n, []);
    owner.visitChildren(owners);
  }

  owners(root);
  for (final b in bad) {
    _problems.add('$where: $b');
  }
}

final _problems = <String>[];

List<String> takeCutOff() {
  final all = [..._problems];
  _problems.clear();
  return all;
}

/// Fails with everything [expectNothingCutOff] found since the last call.
void failIfCutOff() {
  final all = takeCutOff();
  if (all.isNotEmpty) fail('${all.length} things are cut off:\n  ${all.take(60).join('\n  ')}');
}

String _r(Rect r) => '(${r.left.round()},${r.top.round()} ${r.width.round()}×${r.height.round()})';
