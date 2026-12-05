// textDocument/inlayHint.
import '../protocol.dart';
import 'utils.dart';

/// LSP `InlayHintKind`.
abstract final class InlayHintKind {
  static const type = 1;
  static const parameter = 2;
}

Object? onInlayHint(HandlerContext ctx, Object? params) {
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  final range = rangeFromJson(asMap(params, 'params')['range']);
  return [
    for (final hint in doc.service.getInlayHints(doc.path, range)) _hint(hint.position.line, hint.position.character, hint.label),
  ];
}

/// Type hints read `: T` and go after the annotated name; parameter hints
/// read `name:` and go before the argument.
Map<String, Object?> _hint(int line, int character, String label) {
  final trimmed = label.trim();
  final isType = trimmed.startsWith(':');
  final isParameter = !isType && trimmed.endsWith(':');
  return {
    'position': {'line': line, 'character': character},
    'label': label,
    if (isType) 'kind': InlayHintKind.type,
    if (isParameter) 'kind': InlayHintKind.parameter,
    if (isType) 'paddingLeft': true,
    if (isParameter) 'paddingRight': true,
  };
}
