// Port of angular/packages/language-service/src/linked_editing_range.ts:
// the opening and closing tag names of an element are edited together.
library;

import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'template_analysis.dart';
import 'template_target.dart';

/// Length of the tag name as written in the source (`svg:path` for
/// `:svg:path`).
int sourceTagNameLength(ComponentAnalysis a, t.Element element, int nameStart) {
  final text = a.templateText;
  var i = nameStart;
  while (i < text.length) {
    final c = text.codeUnitAt(i);
    if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D || c == 0x3E || c == 0x2F) break;
    i++;
  }
  return i - nameStart;
}

List<LsRange> getLinkedEditingRanges(ComponentAnalysis a, int position) {
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return const [];
  t.Element? element;
  final node = target.context.node;
  if (target.context.kind == TargetNodeKind.elementInTagContext && node is t.Element) {
    element = node;
  } else if (target.context.kind == TargetNodeKind.elementInBodyContext && node is t.Element) {
    if (_isOnClosingTagName(a, node, position)) element = node;
  }
  final el = element;
  if (el == null || el.isSelfClosing) return const [];
  if (!_isOnOpeningTagName(a, el, position) && !_isOnClosingTagName(a, el, position)) return const [];
  final endSpan = el.endSourceSpan;
  if (endSpan == null) return const [];
  final openStart = el.startSourceSpan.start.offset + 1;
  final openLen = sourceTagNameLength(a, el, openStart);
  final closeStart = endSpan.start.offset + 2;
  final closeLen = sourceTagNameLength(a, el, closeStart);
  if (openLen != closeLen) return const [];
  return [a.range(openStart, openStart + openLen), a.range(closeStart, closeStart + closeLen)];
}

bool _isOnOpeningTagName(ComponentAnalysis a, t.Element element, int position) {
  final start = element.startSourceSpan.start.offset + 1;
  final end = start + sourceTagNameLength(a, element, start);
  return position >= start && position <= end;
}

bool _isOnClosingTagName(ComponentAnalysis a, t.Element element, int position) {
  final endSpan = element.endSourceSpan;
  if (endSpan == null || identical(endSpan, element.startSourceSpan)) return false;
  final start = endSpan.start.offset + 2;
  final end = start + sourceTagNameLength(a, element, start);
  return position >= start && position <= end;
}
