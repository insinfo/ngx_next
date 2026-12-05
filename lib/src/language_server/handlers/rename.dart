// textDocument/prepareRename and textDocument/rename.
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

Object? onRename(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final newName = asString(asMap(params, 'params')['newName'], 'newName');
  if (newName.isEmpty) throw ResponseError(ErrorCodes.invalidParams, 'The new name must not be empty');
  final edits = doc.service.rename(doc.path, position, newName);
  if (edits.isEmpty) return null;
  return ctx.workspaceEditToJson(edits);
}
