// textDocument/definition, textDocument/typeDefinition and
// textDocument/references.
import '../../language_service/api.dart';
import '../protocol.dart';
import 'utils.dart';

Object? onDefinition(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  return _locations(ctx, doc.service.getDefinition(doc.path, position));
}

Object? onTypeDefinition(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  return _locations(ctx, doc.service.getTypeDefinition(doc.path, position));
}

Future<Object?> onReferences(HandlerContext ctx, Object? params) async {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  var references = doc.service.getReferences(doc.path, position);
  final context = asMapOrNull(asMap(params, 'params')['context']);
  if (context?['includeDeclaration'] == false && references.isNotEmpty) {
    // The API reports declarations among the references; drop the ones that
    // are definitions of the symbol.
    final definitions = doc.service.getDefinition(doc.path, position);
    references = [
      for (final r in references)
        if (!definitions.any((d) => d.path == r.path && rangesEqual(d.range, r.range))) r,
    ];
  }
  if (doc.service.possibleUsages(doc.path, position) case final possible?) {
    // The first answer waits for the server to start; the ones it does not
    // know in time are left out.
    final (:confirmed, unknown: _) = await ctx.resolveUsages(doc.project, possible, const Duration(seconds: 15));
    references = [...references, ...confirmed];
  }
  return _locations(ctx, references, emptyAsNull: false);
}

Object? _locations(HandlerContext ctx, List<LsLocation> locations, {bool emptyAsNull = true}) {
  if (locations.isEmpty && emptyAsNull) return null;
  final seen = <String>{};
  return [
    for (final l in locations)
      if (seen.add('${l.path}:${l.range.start.line}:${l.range.start.character}:'
          '${l.range.end.line}:${l.range.end.character}'))
        ctx.locationToJson(l),
  ];
}
