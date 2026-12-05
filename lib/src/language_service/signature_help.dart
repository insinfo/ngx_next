// Port of angular/packages/language-service/src/signature_help.ts: the
// signature of the method/function called at the position, with the active
// argument.
library;

import '../compiler/expression_parser/ast.dart' as e;
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

({String label, List<String> parameters, int activeParameter})? getTemplateSignatureHelp(
    ComponentAnalysis a, int position) {
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return null;
  final ctx = target.context;
  e.AST? call;
  if (ctx.kind == TargetNodeKind.callExpressionInArgContext) {
    call = ctx.node as e.AST;
  } else if (ctx.kind == TargetNodeKind.rawExpression) {
    final chain = [...ctx.parents, ctx.node as e.AST];
    for (var i = chain.length - 1; i >= 0; i--) {
      final p = chain[i];
      if ((p is e.Call && isWithin(position, p.argumentSpan)) || (p is e.SafeCall && isWithin(position, p.argumentSpan))) {
        call = p;
        break;
      }
    }
  } else {
    return null;
  }
  if (call == null) return null;
  final receiver = call is e.Call ? call.receiver : (call as e.SafeCall).receiver;
  final args = call is e.Call ? call.args : (call as e.SafeCall).args;
  final argumentSpan = call is e.Call ? call.argumentSpan : (call as e.SafeCall).argumentSpan;
  final fn = a.types.calleeType(receiver, args);
  if (fn == null) return null;
  final r = unwrapSource(receiver);
  final name = switch (r) {
    e.PropertyRead(:final name) => name,
    e.SafePropertyRead(:final name) => name,
    _ => '',
  };
  final parameters = [for (final p in fn.parameters) _paramLabel(p)];
  final positional = fn.parameters.where((p) => !p.isNamed).length;
  final label = '$name(${_joinParams(fn.parameters, parameters)}): ${fn.returnType.display}';
  var active = _argumentIndex(a.templateText, argumentSpan.start, position);
  if (active >= parameters.length && parameters.isNotEmpty) active = positional > 0 ? positional - 1 : 0;
  return (label: label, parameters: parameters, activeParameter: active);
}

String _paramLabel(ParameterInfo p) => p.isNamed ? '${p.isRequired ? 'required ' : ''}${p.type.display} ${p.name}' : '${p.type.display} ${p.name}';

String _joinParams(List<ParameterInfo> params, List<String> labels) {
  final b = StringBuffer();
  var inOptional = false;
  var inNamed = false;
  for (var i = 0; i < params.length; i++) {
    final p = params[i];
    if (i > 0) b.write(', ');
    if (p.isNamed && !inNamed) {
      b.write('{');
      inNamed = true;
    } else if (!p.isNamed && p.isOptional && !inOptional) {
      b.write('[');
      inOptional = true;
    }
    b.write(labels[i]);
  }
  if (inNamed) b.write('}');
  if (inOptional) b.write(']');
  return b.toString();
}

/// Index of the argument containing [position]: top-level commas between
/// the start of the argument list and the position.
int _argumentIndex(String text, int start, int position) {
  var depth = 0;
  var index = 0;
  String? quote;
  for (var i = start; i < position && i < text.length; i++) {
    final c = text[i];
    if (quote != null) {
      if (c == '\\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    switch (c) {
      case "'":
      case '"':
      case '`':
        quote = c;
      case '(':
      case '[':
      case '{':
        depth++;
      case ')':
      case ']':
      case '}':
        depth--;
      case ',':
        if (depth == 0) index++;
    }
  }
  return index;
}
