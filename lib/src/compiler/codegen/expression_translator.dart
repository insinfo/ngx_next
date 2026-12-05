// Translates Angular template expressions (expression_parser AST) into Dart
// source. Plays the role of the template pipeline's expression reification
// (template/pipeline/src/phases/reify.ts + output/output_ast.ts) for a Dart
// target.
//
// Semantics:
// * JS truthiness is preserved where templates rely on it (`@if (list.length)`,
//   `!name`, `a || 'default'`). When an operand is provably `bool` (comparison,
//   `!`, bool literal, member declared `bool`) plain Dart operators are
//   emitted; otherwise `ngx.truthy()` / guard-based `switch` expressions keep
//   JS semantics without allocating closures.
// * `==`/`===` map to Dart `==`; `$any(x)` to `(x as dynamic)`.
// * Interpolation uses Angular's `renderStringify` (null → '').
import '../expression_parser/expression_parser.dart' as e;

/// Name resolution and pipe allocation provided by the view generator.
abstract class ExpressionScope {
  /// Dart code reading a template-local name (variable, reference, @let,
  /// arrow-function parameter), or null if [name] is not local.
  String? resolveLocal(String name);

  /// Dart code of the component instance.
  String get contextExpr;

  /// The listener's `$event` parameter name (null outside listeners).
  String? get eventVar;

  /// Declared Dart type of a component member (field/getter/method return),
  /// or null when unknown.
  String? memberType(String name);

  /// Emits a pipe transform call and returns the code of its result.
  String pipe(String name, String valueCode, List<String> argCodes, e.BindingPipe ast);

  /// Allocates a pure function (Angular's `ɵɵpureFunctionN`) evaluating
  /// [build] over [argCodes] and returns the code calling it. Used for
  /// non-constant literals in bindings so their identity is stable.
  String pureFunction(List<String> argCodes, String Function(List<String> params) build);

  /// Reports a diagnostic for an unsupported construct.
  void error(String message, e.AST ast);
}

/// Prefix of the runtime library import in generated code.
const String rt = 'ngx';

/// Escapes [s] as a single-quoted Dart string literal.
String dartString(String s) {
  final b = StringBuffer("'");
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x5C: // backslash
        b.write(r'\\');
      case 0x27: // '
        b.write(r"\'");
      case 0x24: // $
        b.write(r'\$');
      case 0x0A:
        b.write(r'\n');
      case 0x0D:
        b.write(r'\r');
      case 0x09:
        b.write(r'\t');
      default:
        if (c < 0x20 || c == 0x7F) {
          b
            ..write(r'\x')
            ..write(c.toRadixString(16).padLeft(2, '0'));
        } else {
          b.writeCharCode(c);
        }
    }
  }
  b.write("'");
  return b.toString();
}

class _Code {
  const _Code(this.code, {this.isBool = false});
  final String code;
  final bool isBool;
}

class ExpressionTranslator extends e.AstVisitor {
  ExpressionTranslator(this.scope);

  final ExpressionScope scope;
  int _temp = 0;

  /// Locals introduced by arrow functions, innermost last.
  final List<Set<String>> _arrowScopes = [];

  /// Whether an action (event handler) is being translated: literals are
  /// then created fresh on each call, as in Angular.
  bool _inAction = false;

  /// Whether a constant literal is being emitted (nested literals omit
  /// their own `const`).
  bool _inConst = false;

  /// Translates a value expression.
  String value(e.AST ast) => _v(ast).code;

  /// Translates an expression used as a condition (always yields `bool`).
  String condition(e.AST ast) => _cond(ast);

  /// Translates an action (event handler) into Dart statements.
  List<String> statements(e.AST ast) {
    final prev = _inAction;
    _inAction = true;
    try {
      final inner = ast is e.ASTWithSource ? ast.ast : ast;
      if (inner is e.Chain) {
        return [for (final x in inner.expressions) '${_v(x).code};'];
      }
      if (inner is e.EmptyExpr) return const [];
      return ['${_v(inner).code};'];
    } finally {
      _inAction = prev;
    }
  }

  /// Translates an action expression (no trailing `;`), for handlers whose
  /// value matters (`return false` → preventDefault).
  String actionExpression(e.AST ast) {
    final prev = _inAction;
    _inAction = true;
    try {
      return _v(ast).code;
    } finally {
      _inAction = prev;
    }
  }

  /// Interpolation → Dart string expression.
  String interpolation(e.Interpolation ast) => _interpolation(ast);

  _Code _v(e.AST ast) => ast.visit(this) as _Code;

  String _cond(e.AST ast) {
    final inner = _unwrap(ast);
    if (inner is e.Binary && inner is! e.Unary && (inner.operation == '&&' || inner.operation == '||')) {
      return '(${_cond(inner.left)} ${inner.operation} ${_cond(inner.right)})';
    }
    if (inner is e.PrefixNot) return '!${_cond(inner.expression)}';
    final c = _v(inner);
    return c.isBool ? c.code : '$rt.truthy(${c.code})';
  }

  e.AST _unwrap(e.AST ast) {
    var a = ast;
    while (true) {
      if (a is e.ASTWithSource) {
        a = a.ast;
      } else if (a is e.ParenthesizedExpression) {
        a = a.expression;
      } else {
        return a;
      }
    }
  }

  bool _isLocal(String name) {
    for (final s in _arrowScopes) {
      if (s.contains(name)) return true;
    }
    return false;
  }

  String? _localCode(String name) {
    if (_isLocal(name)) return name;
    if (name == r'$event' && scope.eventVar != null) return scope.eventVar;
    return scope.resolveLocal(name);
  }

  String _tmp() => '\$\$t${_temp++}';

  // ---------------------------------------------------------------------------

  @override
  dynamic visitASTWithSource(e.ASTWithSource ast, dynamic context) => ast.ast.visit(this, context);

  @override
  dynamic visitEmptyExpr(e.EmptyExpr ast, dynamic context) => const _Code('null');

  @override
  dynamic visitImplicitReceiver(e.ImplicitReceiver ast, dynamic context) => _Code(scope.contextExpr);

  @override
  dynamic visitThisReceiver(e.ThisReceiver ast, dynamic context) => _Code(scope.contextExpr);

  @override
  dynamic visitChain(e.Chain ast, dynamic context) {
    scope.error('Chained expressions (;) are only allowed in event bindings', ast);
    return const _Code('null');
  }

  @override
  dynamic visitConditional(e.Conditional ast, dynamic context) {
    return _Code('(${_cond(ast.condition)} ? ${_v(ast.trueExp).code} : ${_v(ast.falseExp).code})');
  }

  @override
  dynamic visitInterpolation(e.Interpolation ast, dynamic context) => _Code(_interpolation(ast));

  String _interpolation(e.Interpolation ast) {
    // Single expression without surrounding text: plain stringify.
    if (ast.expressions.length == 1 && ast.strings.every((s) => s.isEmpty)) {
      return '$rt.str(${_v(ast.expressions.first).code})';
    }
    final b = StringBuffer("'");
    for (var i = 0; i < ast.strings.length; i++) {
      final lit = dartString(ast.strings[i]);
      b.write(lit.substring(1, lit.length - 1));
      if (i < ast.expressions.length) {
        b
          ..write(r'${')
          ..write('$rt.str(${_v(ast.expressions[i]).code})')
          ..write('}');
      }
    }
    b.write("'");
    return b.toString();
  }

  bool _isImplicit(e.AST receiver) => receiver is e.ImplicitReceiver && receiver is! e.ThisReceiver;

  @override
  dynamic visitPropertyRead(e.PropertyRead ast, dynamic context) {
    if (_isImplicit(ast.receiver)) {
      final local = _localCode(ast.name);
      if (local != null) return _Code(local);
      final type = scope.memberType(ast.name);
      return _Code('${scope.contextExpr}.${ast.name}', isBool: type == 'bool');
    }
    final recv = _v(ast.receiver).code;
    return _Code('$recv.${ast.name}', isBool: _knownBoolProperty(ast.name));
  }

  bool _knownBoolProperty(String name) =>
      name == 'isEmpty' || name == 'isNotEmpty' || name == 'isEven' || name == 'isOdd' || name == 'isNaN';

  @override
  dynamic visitSafePropertyRead(e.SafePropertyRead ast, dynamic context) {
    return _Code('${_v(ast.receiver).code}?.${ast.name}');
  }

  @override
  dynamic visitKeyedRead(e.KeyedRead ast, dynamic context) =>
      _Code('${_v(ast.receiver).code}[${_v(ast.key).code}]');

  @override
  dynamic visitSafeKeyedRead(e.SafeKeyedRead ast, dynamic context) =>
      _Code('${_v(ast.receiver).code}?[${_v(ast.key).code}]');

  @override
  dynamic visitPipe(e.BindingPipe ast, dynamic context) {
    final value = _v(ast.exp).code;
    final args = [for (final a in ast.args) _v(a).code];
    return _Code(scope.pipe(ast.name, value, args, ast));
  }

  @override
  dynamic visitLiteralPrimitive(e.LiteralPrimitive ast, dynamic context) {
    final v = ast.value;
    if (v == null || v is e.Undefined) return const _Code('null');
    if (v is bool) return _Code('$v', isBool: true);
    if (v is String) return _Code(dartString(v));
    if (v is double) {
      if (v.isNaN) return const _Code('double.nan');
      if (v.isInfinite) return _Code(v > 0 ? 'double.infinity' : 'double.negativeInfinity');
    }
    return _Code('$v');
  }

  /// Whether [ast] is a compile-time constant literal.
  bool _isConstant(e.AST ast) {
    final a = _unwrap(ast);
    if (a is e.LiteralPrimitive) return true;
    if (a is e.LiteralArray) return a.expressions.every(_isConstant);
    if (a is e.LiteralMap) {
      return a.keys.every((k) => k is e.LiteralMapPropertyKey) && a.values.every(_isConstant);
    }
    return false;
  }

  /// Literals in bindings: constants are hoisted (`const`), others are
  /// wrapped in a pure function of their non-constant parts (Angular's
  /// `pureLiteralArray`/`pureLiteralMap` optimizations).
  _Code _literal(e.AST ast, String Function(List<String> parts) build, List<e.AST> parts) {
    if (_isConstant(ast)) {
      final prev = _inConst;
      _inConst = true;
      try {
        final code = build([for (final p in parts) _v(p).code]);
        return _Code(prev ? code : 'const $code');
      } finally {
        _inConst = prev;
      }
    }
    final codes = [for (final p in parts) _v(p).code];
    if (_inAction || _arrowScopes.isNotEmpty) return _Code(build(codes));
    final dynamicIdx = <int>[for (var i = 0; i < parts.length; i++) if (!_isConstant(parts[i])) i];
    final call = scope.pureFunction([for (final i in dynamicIdx) codes[i]], (params) {
      final substituted = List<String>.of(codes);
      for (var k = 0; k < dynamicIdx.length; k++) {
        substituted[dynamicIdx[k]] = params[k];
      }
      return build(substituted);
    });
    return _Code(call);
  }

  @override
  dynamic visitLiteralArray(e.LiteralArray ast, dynamic context) {
    // Element types are inferred by Dart from the elements, as TypeScript
    // infers the type of an array literal.
    if (ast.expressions.any((x) => x is e.SpreadElement)) {
      return _Code('[${[for (final x in ast.expressions) _v(x).code].join(', ')}]');
    }
    return _literal(ast, (codes) => '[${codes.join(', ')}]', ast.expressions);
  }

  @override
  dynamic visitSpreadElement(e.SpreadElement ast, dynamic context) => _Code('...${_v(ast.expression).code}');

  @override
  dynamic visitLiteralMap(e.LiteralMap ast, dynamic context) {
    if (ast.keys.every((k) => k is e.LiteralMapPropertyKey)) {
      final keys = [for (final k in ast.keys) dartString((k as e.LiteralMapPropertyKey).key)];
      return _literal(ast, (codes) {
        final b = StringBuffer(codes.isEmpty ? '<String, Object?>{' : '{');
        for (var i = 0; i < codes.length; i++) {
          if (i > 0) b.write(', ');
          b.write('${keys[i]}: ${codes[i]}');
        }
        b.write('}');
        return b.toString();
      }, ast.values);
    }
    final parts = <String>[];
    for (var i = 0; i < ast.keys.length; i++) {
      final k = ast.keys[i];
      final v = _v(ast.values[i]).code;
      if (k is e.LiteralMapPropertyKey) {
        parts.add('${dartString(k.key)}: $v');
      } else {
        parts.add('...$v');
      }
    }
    return _Code('<String, Object?>{${parts.join(', ')}}');
  }

  static const Set<String> _comparison = {'==', '===', '!=', '!==', '<', '>', '<=', '>='};

  @override
  dynamic visitBinary(e.Binary ast, dynamic context) {
    final op = ast.operation;
    if (e.Binary.isAssignmentOperation(op)) return _assignment(ast);
    if (_comparison.contains(op)) {
      final dartOp = op == '===' ? '==' : (op == '!==' ? '!=' : op);
      return _Code('(${_v(ast.left).code} $dartOp ${_v(ast.right).code})', isBool: true);
    }
    switch (op) {
      case '&&':
      case '||':
        final l = _v(ast.left);
        final r = _v(ast.right);
        if (l.isBool && r.isBool) return _Code('(${l.code} $op ${r.code})', isBool: true);
        // JS value semantics: `a || b` → a if truthy else b (b evaluated lazily).
        final t = _tmp();
        final guard = op == '||' ? '$rt.truthy($t)' : '!$rt.truthy($t)';
        return _Code('(switch (${l.code}) { final $t when $guard => $t, _ => ${r.code} })');
      case '??':
        return _Code('(${_v(ast.left).code} ?? ${_v(ast.right).code})');
      case '**':
        return _Code('$rt.pow(${_v(ast.left).code}, ${_v(ast.right).code})');
      case 'in':
        return _Code('$rt.jsIn(${_v(ast.left).code}, ${_v(ast.right).code})', isBool: true);
      case 'instanceof':
        scope.error("'instanceof' is not supported in ngx templates; use a component method", ast);
        return const _Code('false', isBool: true);
      default:
        return _Code('(${_v(ast.left).code} $op ${_v(ast.right).code})');
    }
  }

  _Code _assignment(e.Binary ast) {
    final target = _writeTarget(ast.left);
    if (target == null) return const _Code('null');
    final value = _v(ast.right).code;
    switch (ast.operation) {
      case '**=':
        return _Code('$target = $rt.pow($target, $value)');
      case '&&=':
        final t = _tmp();
        return _Code('$target = (switch ($target) { final $t when !$rt.truthy($t) => $t, _ => $value })');
      case '||=':
        final t = _tmp();
        return _Code('$target = (switch ($target) { final $t when $rt.truthy($t) => $t, _ => $value })');
      default:
        return _Code('$target ${ast.operation} $value');
    }
  }

  String? _writeTarget(e.AST target) {
    final t = _unwrap(target);
    if (t is e.PropertyRead) {
      if (_isImplicit(t.receiver)) {
        if (_localCode(t.name) != null) {
          scope.error('Cannot assign a value to template variable "${t.name}". Template variables are read-only.', t);
          return null;
        }
        return '${scope.contextExpr}.${t.name}';
      }
      return '${_v(t.receiver).code}.${t.name}';
    }
    if (t is e.KeyedRead) return '${_v(t.receiver).code}[${_v(t.key).code}]';
    scope.error('Cannot assign to this expression', target);
    return null;
  }

  @override
  dynamic visitUnary(e.Unary ast, dynamic context) {
    final x = _v(ast.expr).code;
    switch (ast.operator) {
      case '-':
        return _Code('(-$x)');
      case '+':
        return _Code('$rt.toNumber($x)');
      case '++':
      case '--':
        final target = _writeTarget(ast.expr);
        if (target == null) return const _Code('null');
        return _Code(ast.isPrefix ? '${ast.operator}$target' : '$target${ast.operator}');
      default:
        return _Code('(${ast.operator}$x)');
    }
  }

  @override
  dynamic visitPrefixNot(e.PrefixNot ast, dynamic context) => _Code('!${_cond(ast.expression)}', isBool: true);

  @override
  dynamic visitTypeofExpression(e.TypeofExpression ast, dynamic context) =>
      _Code('$rt.jsTypeof(${_v(ast.expression).code})');

  @override
  dynamic visitVoidExpression(e.VoidExpression ast, dynamic context) =>
      _Code('$rt.voidOf(${_v(ast.expression).code})');

  @override
  dynamic visitNonNullAssert(e.NonNullAssert ast, dynamic context) => _Code('${_v(ast.expression).code}!');

  @override
  dynamic visitCall(e.Call ast, dynamic context) {
    final recv = ast.receiver;
    if (recv is e.PropertyRead && _isImplicit(recv.receiver) && recv.name == r'$any' && _localCode(r'$any') == null) {
      if (ast.args.length != 1) {
        scope.error(r'$any() expects exactly one argument', ast);
        return const _Code('null');
      }
      return _Code('(${_v(ast.args.first).code} as dynamic)');
    }
    final args = [for (final a in ast.args) _v(a).code].join(', ');
    final r = _v(recv);
    final type = recv is e.PropertyRead && _isImplicit(recv.receiver) ? scope.memberType(recv.name) : null;
    return _Code('${r.code}($args)', isBool: type == 'bool' || type == 'Signal<bool>' || type == 'WritableSignal<bool>');
  }

  @override
  dynamic visitSafeCall(e.SafeCall ast, dynamic context) {
    final args = [for (final a in ast.args) _v(a).code].join(', ');
    return _Code('${_v(ast.receiver).code}?.call($args)');
  }

  @override
  dynamic visitTemplateLiteral(e.TemplateLiteral ast, dynamic context) {
    final b = StringBuffer("'");
    for (var i = 0; i < ast.elements.length; i++) {
      final lit = dartString(ast.elements[i].text);
      b.write(lit.substring(1, lit.length - 1));
      if (i < ast.expressions.length) {
        b
          ..write(r'${')
          ..write(_v(ast.expressions[i]).code)
          ..write('}');
      }
    }
    b.write("'");
    return _Code(b.toString());
  }

  @override
  dynamic visitTemplateLiteralElement(e.TemplateLiteralElement ast, dynamic context) => _Code(dartString(ast.text));

  @override
  dynamic visitTaggedTemplateLiteral(e.TaggedTemplateLiteral ast, dynamic context) {
    final strings = [for (final el in ast.template.elements) dartString(el.text)].join(', ');
    final values = [for (final x in ast.template.expressions) _v(x).code].join(', ');
    return _Code('${_v(ast.tag).code}(<String>[$strings], <Object?>[$values])');
  }

  @override
  dynamic visitParenthesizedExpression(e.ParenthesizedExpression ast, dynamic context) {
    final inner = _v(ast.expression);
    return _Code('(${inner.code})', isBool: inner.isBool);
  }

  @override
  dynamic visitArrowFunction(e.ArrowFunction ast, dynamic context) {
    final names = {for (final p in ast.parameters) p.name};
    _arrowScopes.add(names);
    try {
      return _Code('(${ast.parameters.map((p) => p.name).join(', ')}) => ${_v(ast.body).code}');
    } finally {
      _arrowScopes.removeLast();
    }
  }

  @override
  dynamic visitRegularExpressionLiteral(e.RegularExpressionLiteral ast, dynamic context) {
    final flags = ast.flags ?? '';
    final args = <String>[dartString(ast.body)];
    if (flags.contains('i')) args.add('caseSensitive: false');
    if (flags.contains('m')) args.add('multiLine: true');
    if (flags.contains('s')) args.add('dotAll: true');
    if (flags.contains('u') || flags.contains('v')) args.add('unicode: true');
    return _Code('RegExp(${args.join(', ')})');
  }
}
