// textDocument/hover.
import '../protocol.dart';
import 'utils.dart';

Object? onHover(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final hover = doc.service.getQuickInfo(doc.path, position);
  if (hover == null) return null;
  final formats = capability(ctx.clientCapabilities, ['textDocument', 'hover', 'contentFormat']);
  final markdown = formats is! List<Object?> || formats.isEmpty || formats.contains('markdown');
  return {
    'contents': {'kind': markdown ? 'markdown' : 'plaintext', 'value': hover.markdown},
    'range': rangeToJson(hover.range),
  };
}
