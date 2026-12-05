// textDocument/codeAction.
import '../protocol.dart';
import 'utils.dart';

/// Kinds advertised in `codeActionProvider.codeActionKinds`. As in the
/// Angular server only fixes and refactorings are offered, so editors do not
/// run the (whole-file) service for `source.*` actions on save.
const codeActionKinds = ['quickfix', 'refactor'];

Object? onCodeAction(HandlerContext ctx, Object? params) {
  final p = asMap(params, 'params');
  final doc = getDocumentContext(ctx, textDocumentUri(params));
  if (doc == null) return null;
  final range = rangeFromJson(p['range']);
  final context = asMapOrNull(p['context']) ?? const <String, Object?>{};
  final diagnostics = context['diagnostics'] is List<Object?> ? context['diagnostics']! as List<Object?> : const [];
  final codes = <String>[
    for (final d in diagnostics)
      if (d is Map<String, Object?> && d['code'] != null) '${d['code']}',
  ];
  final only = context['only'] is List<Object?> ? [for (final k in context['only']! as List<Object?>) '$k'] : null;

  final actions = doc.service.getCodeActions(doc.path, range, codes);
  final result = <Map<String, Object?>>[];
  for (final action in actions) {
    if (only != null && !only.any((k) => action.kind == k || action.kind.startsWith('$k.'))) continue;
    result.add({
      'title': action.title,
      'kind': action.kind,
      if (action.kind == 'quickfix' || action.kind.startsWith('quickfix.')) 'diagnostics': diagnostics,
      'edit': ctx.workspaceEditToJson(action.edits),
    });
  }
  return result;
}
