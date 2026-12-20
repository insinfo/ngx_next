// textDocument/prepareRename and textDocument/rename.
import '../../language_service/api.dart';
import '../../cli/paths.dart' show relativePathWithin;
import '../json_rpc.dart';
import '../protocol.dart';
import 'utils.dart';

Object? onPrepareRename(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final info = doc.service.prepareRename(doc.path, position);
  if (info == null) return null;
  return {'range': rangeToJson(info.range), 'placeholder': info.placeholder};
}

Future<Object?> onRename(HandlerContext ctx, Object? params) async {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final newName = asString(asMap(params, 'params')['newName'], 'newName');
  if (newName.isEmpty) throw ResponseError(ErrorCodes.invalidParams, 'The new name must not be empty');
  final edits = [...doc.service.rename(doc.path, position, newName)];
  if (edits.isEmpty) return null;
  final possible = doc.service.possibleUsages(doc.path, position);
  // The alias of a binding is not named by Dart code.
  if (possible == null || doc.service.prepareRename(doc.path, position)?.placeholder != possible.name) {
    return ctx.workspaceEditToJson(edits);
  }
  final (:confirmed, unknown: others) =
      await ctx.resolveUsages(doc.project, possible, const Duration(seconds: 60));
  edits.addAll([for (final usage in confirmed) LsTextEdit(usage.path, usage.range, newName)]);
  if (others.isNotEmpty) {
    const shown = 5;
    final places = [for (final l in others.take(shown)) '${relativePathWithin(l.path, doc.project.root) ?? l.path}:${l.range.start.line + 1}'];
    ctx.showWarning('The rename to "$newName" does not cover Dart code that may name the member: '
        '${places.join(', ')}${others.length > shown ? ' and ${others.length - shown} more' : ''}. '
        'Check these places.');
  }
  return ctx.workspaceEditToJson(edits);
}
