// textDocument/signatureHelp.
import 'utils.dart';

Object? onSignatureHelp(HandlerContext ctx, Object? params) {
  final pc = getPositionContext(ctx, params);
  if (pc == null) return null;
  final (doc, position) = pc;
  final help = doc.service.getSignatureHelp(doc.path, position);
  if (help == null) return null;
  final offsets = ctx.clientSupports(
      ['textDocument', 'signatureHelp', 'signatureInformation', 'parameterInformation', 'labelOffsetSupport']);
  final parameters = <Map<String, Object?>>[];
  var searchFrom = help.label.indexOf('(') + 1;
  for (final parameter in help.parameters) {
    Object label = parameter;
    if (offsets) {
      final start = help.label.indexOf(parameter, searchFrom);
      if (start >= 0) {
        label = [start, start + parameter.length];
        searchFrom = start + parameter.length;
      }
    }
    parameters.add({'label': label});
  }
  var active = help.activeParameter;
  if (active < 0) active = 0;
  if (parameters.isNotEmpty && active >= parameters.length) active = parameters.length - 1;
  return {
    'signatures': [
      {'label': help.label, 'parameters': parameters, 'activeParameter': active},
    ],
    'activeSignature': 0,
    'activeParameter': active,
  };
}
