// Document structure requests: textDocument/foldingRange,
// textDocument/selectionRange, textDocument/documentSymbol and
// textDocument/linkedEditingRange.
import '../../language_service/api.dart';
import '../protocol.dart';
import 'utils.dart';

Object? onFoldingRanges(HandlerContext ctx, Object? params) {
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  final lineOnly = ctx.clientSupports(['textDocument', 'foldingRange', 'lineFoldingOnly']);
  final limit = capability(ctx.clientCapabilities, ['textDocument', 'foldingRange', 'rangeLimit']);
  final result = <Map<String, Object?>>[];
  for (final r in doc.service.getFoldingRanges(doc.path)) {
    if (r.end.line <= r.start.line) continue;
    result.add({
      'startLine': r.start.line,
      if (!lineOnly) 'startCharacter': r.start.character,
      'endLine': r.end.line,
      if (!lineOnly) 'endCharacter': r.end.character,
    });
    if (limit is int && result.length >= limit) break;
  }
  return result;
}

Object? onSelectionRanges(HandlerContext ctx, Object? params) {
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  final positions = asList(asMap(params, 'params')['positions'], 'positions');
  return [
    for (final p in positions.map(positionFromJson).map(doc.normalize))
      _selectionRange(doc.service.getSelectionRanges(doc.path, p), p),
  ];
}

/// Builds the `SelectionRange` chain for one position: innermost first, each
/// parent containing its child. Ranges that do not nest are dropped; with no
/// ranges the result is the empty range at the position (the response must
/// have one entry per requested position).
Map<String, Object?> _selectionRange(List<LsRange> ranges, LsPosition position) {
  // Containment implies a span that is not larger in (lines, characters), so
  // sorting by span puts every range before the ranges that contain it.
  int span(LsRange r) => (r.end.line - r.start.line) * (1 << 32) + (r.end.character - r.start.character);
  final sorted = [...ranges]..sort((a, b) => span(a).compareTo(span(b)));
  final chain = <LsRange>[];
  for (final r in sorted) {
    if (chain.isEmpty || (rangeContains(r, chain.last) && !rangesEqual(r, chain.last))) chain.add(r);
  }
  if (chain.isEmpty) chain.add(makeRange(position, position));
  Map<String, Object?>? node;
  for (final r in chain.reversed) {
    node = {'range': rangeToJson(r), if (node != null) 'parent': node};
  }
  return node!;
}

typedef _Symbol = ({String name, String kind, LsRange range, List<Object> children});

Object? onDocumentSymbol(HandlerContext ctx, Object? params) {
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  final symbols = doc.service.getDocumentSymbols(doc.path);
  if (ctx.clientSupports(['textDocument', 'documentSymbol', 'hierarchicalDocumentSymbolSupport'])) {
    return [for (final s in symbols) _documentSymbol(s)];
  }
  // Flat SymbolInformation[] for clients without hierarchy support.
  final flat = <Map<String, Object?>>[];
  void visit(_Symbol s, String? container) {
    flat.add({
      'name': s.name,
      'kind': symbolKindToLsp(s.kind),
      'location': {'uri': doc.uri, 'range': rangeToJson(s.range)},
      if (container != null) 'containerName': container,
    });
    for (final child in s.children) {
      if (child is _Symbol) visit(child, s.name);
    }
  }

  for (final s in symbols) {
    visit(s, null);
  }
  return flat;
}

Map<String, Object?> _documentSymbol(_Symbol s) => {
      'name': s.name.isEmpty ? '(anonymous)' : s.name,
      'kind': symbolKindToLsp(s.kind),
      'range': rangeToJson(s.range),
      'selectionRange': rangeToJson(s.range),
      'children': [
        for (final child in s.children)
          if (child is _Symbol) _documentSymbol(child),
      ],
    };

/// HTML tag names (what VS Code's HTML support uses for linked editing).
const _tagNameWordPattern = r'[-_.:\w$]+';

Object? onLinkedEditingRange(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final ranges = doc.service.getLinkedEditingRanges(doc.path, position);
  if (ranges.isEmpty) return null;
  return {
    'ranges': [for (final r in ranges) rangeToJson(r)],
    'wordPattern': _tagNameWordPattern,
  };
}
