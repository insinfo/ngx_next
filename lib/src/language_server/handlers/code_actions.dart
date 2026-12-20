// textDocument/codeAction and codeAction/resolve.
import '../../cli/paths.dart' show relativePathWithin;
import '../../language_service/api.dart';
import '../dart_analysis.dart' show realPath;
import '../json_rpc.dart';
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
  // The edits that need the Dart analysis server are made once the action is
  // chosen.
  final resolves = asList(
          asMapOrNull(asMapOrNull(asMapOrNull(ctx.clientCapabilities['textDocument'])?['codeAction'])?['resolveSupport'])?[
                  'properties'] ??
              const <Object?>[],
          'properties')
      .contains('edit');
  final result = <Map<String, Object?>>[];
  for (final action in actions) {
    if (only != null && !only.any((k) => action.kind == k || action.kind.startsWith('$k.'))) continue;
    result.add({
      'title': action.title,
      'kind': action.kind,
      if (action.kind == 'quickfix' || action.kind.startsWith('quickfix.')) 'diagnostics': diagnostics,
      if (resolves && action.otherUsages != null)
        'data': {'uri': textDocumentUri(params), 'range': p['range']}
      else
        'edit': ctx.workspaceEditToJson(action.edits),
    });
  }
  return result;
}

Future<Object?> onCodeActionResolve(HandlerContext ctx, Object? params) async {
  final p = asMap(params, 'code action');
  final data = asMapOrNull(p['data']);
  if (data == null) return p;
  final doc = getDocumentContext(ctx, asString(data['uri'], 'uri'));
  final action = doc?.service
      .getCodeActions(doc.path, rangeFromJson(data['range']), const [])
      .where((a) => a.title == p['title'])
      .firstOrNull;
  if (doc == null || action == null) {
    throw ResponseError(ErrorCodes.contentModified, 'The code changed: "${p['title']}" does not apply to it');
  }
  final edits = [...action.edits];
  if (action.otherUsages case final others?) {
    if (others.possible case final possible?) {
      final (:confirmed, :unknown) = await ctx.resolveUsages(doc.project, possible, const Duration(seconds: 60));
      final more = others.edits(confirmed);
      if (more == null) {
        throw ResponseError(ErrorCodes.requestFailed,
            'Cannot apply "${action.title}": "${possible.name}" is written outside of its class');
      }
      edits.addAll(more);
      warnOfUsages(ctx, doc.project.root, unknown, 'The change');
    }
  }
  return {...p, 'edit': ctx.workspaceEditToJson(edits)};
}

/// Tells the user of the Dart code [change] does not cover, if any.
void warnOfUsages(HandlerContext ctx, String root, List<LsLocation> usages, String change) {
  if (usages.isEmpty) return;
  const shown = 5;
  // The same directory may be spelled in several ways (symbolic links, the
  // short names of Windows).
  final realRoot = realPath(root);
  final places = [
    for (final l in usages.take(shown)) '${relativePathWithin(realPath(l.path), realRoot) ?? l.path}:${l.range.start.line + 1}',
  ];
  ctx.showWarning('$change does not cover Dart code that may name the member: '
      '${places.join(', ')}${usages.length > shown ? ' and ${usages.length - shown} more' : ''}. '
      'Check these places.');
}
