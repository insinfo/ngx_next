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
/// What an [ExpressionScope] of a template checks about the accesses to its
/// locals (variables, references and `@let` declarations).
abstract interface class LocalAccessChecks {
  /// Reports [read], an implicit read, when the local it names cannot be
  /// read from the expression.
  void checkLocalRead(e.PropertyRead read);

  /// Reports the write to the local [target] names: locals are read-only.
  void illegalLocalWrite(e.PropertyRead target);
}

/// What an [ExpressionScope] reports with the declared types of the
/// expressions.
abstract interface class TypeChecks {
  /// Reports [ast], the read (or write) of a member, when its receiver has no
  /// such member.
  ///
  /// [isRoot] tells that it is a member of the instance. The receiver of the
  /// others is not checked in an arrow function, whose parameters are not
  /// names of the scope.
  void checkMember(e.ASTWithName ast, String name, {required bool isRoot});
}

abstract class ExpressionScope {
  /// Dart code reading a template-local name (variable, reference, @let,
  /// arrow-function parameter), or null if [name] is not local.
  String? resolveLocal(String name);

  /// Dart code of the component instance.
  String get contextExpr;

  /// The listener's `$event` parameter name (null outside listeners).
  String? get eventVar;

  /// Dart code of `$event` when a member of it is read: [eventVar], unless
  /// that has no static type to read members of.
  String? get eventReceiver => eventVar;

  /// Declared Dart type of a component member (field/getter/method return),
  /// or null when unknown.
  String? memberType(String name);

  /// Emits a pipe transform call and returns the code of its result. [ast]
  /// is the `BindingPipe` (or, in AngularDart templates, the `$pipe.name()`
  /// call).
  String pipe(String name, String valueCode, List<String> argCodes, e.AST ast);

  /// Whether the expression is in an AngularDart template (see
  /// `lib/src/compiler/ngx/compat_dialect.dart`): `$pipe.name(value, args)`
  /// calls a pipe and [resolveExport] names `exports`.
  bool get angularDart => false;

  /// Dart code reading the tear-off of the component method [name], cached
  /// so it is the same function on every change detection (a JavaScript
  /// method read is; a Dart tear-off is a new closure, which a binding would
  /// see as a change), or null when [name] is not a method.
  String? methodTearOff(String name) => null;

  /// Dart code naming the AngularDart export (`@Component(exports: [...])`)
  /// or export prefix [name], or null when [name] is not exported.
  String? resolveExport(String name) => null;

  /// Dart code naming the static member [name] of the component class
  /// (AngularDart templates read them unqualified), or null when it has none.
  String? staticMember(String name) => null;

  /// Reports [ast], which names a private member: the generated code is in
  /// another library than the class.
  void privateMember(e.ASTWithName ast, String name);

  /// Allocates a pure function (Angular's `ɵɵpureFunctionN`) evaluating
  /// [build] over [argCodes] and returns the code calling it. Used for
  /// non-constant literals in bindings so their identity is stable.
  String pureFunction(List<String> argCodes, String Function(List<String> params) build);

  /// Code of the constant literal [code] in a binding.
  String constantLiteral(String code);

  /// Reports a diagnostic for an unsupported construct.
  void error(String message, e.AST ast);

  /// [code] annotated with the template source span [start, end) (template
  /// offsets) it is generated from, so that Dart diagnostics in it map back
  /// to the template (see `ngx/source_spans.dart`); [code] itself when spans
  /// are not recorded.
  String withSourceSpan(String code, int start, int end) => code;

  /// Whether reads may be narrowed in this scope (see [narrow]); false
  /// skips the narrowing lookups.
  bool get narrows => false;

  /// A key identifying the template-local [name] (the same from every view
  /// it is visible in), for narrowing; null if [name] is not local.
  String? localKey(String name) => null;

  /// Code reading the value of the path [key] (see
  /// [ExpressionTranslator.pathKey]) narrowed by the template guards in
  /// effect (Angular's TCB guards: TypeScript narrows `ctx.user` inside
  /// `if (ctx.user) { ... }`), or null when the path is not narrowed.
  /// [code] reads it unnarrowed.
  String? narrow(String key, String code) => null;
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
  ExpressionTranslator(this.scope, {this.mapContext = false});

  final ExpressionScope scope;

  /// Whether the context gives the type of a map literal translated (it is
  /// written to an input declared `Map<...>`).
  final bool mapContext;

  /// The literal typed by the context (see [mapContext]).
  e.AST? _typedByContext;
  int _temp = 0;

  /// Locals introduced by arrow functions, innermost last.
  final List<Set<String>> _arrowScopes = [];

  /// Whether an action (event handler) is being translated: literals are
  /// then created fresh on each call, as in Angular.
  bool _inAction = false;

  /// Whether a constant literal is being emitted (nested literals omit
  /// their own `const`).
  bool _inConst = false;

  /// A read whose value is checked for null where it is used (receiver of
  /// `?.`, operand of `??`, `!` or `==`): not narrowed, so narrowing never
  /// changes what the expression does when the value is null.
  e.AST? _skipNarrow;

  /// Translates a value expression.
  String value(e.AST ast) {
    if (mapContext) _typedByContext = _unwrap(ast);
    return _v(ast).code;
  }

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

  /// Translates [ast], annotated with its template span.
  _Code _v(e.AST ast) {
    final c = ast.visit(this) as _Code;
    final span = ast.sourceSpan;
    if (span.end <= span.start) return c;
    final code = scope.withSourceSpan(c.code, span.start, span.end);
    return identical(code, c.code) ? c : _Code(code, isBool: c.isBool);
  }

  /// The member name of [ast] annotated with its span (Dart reports unknown
  /// members and null-unsafe accesses at the name).
  String _name(String name, e.ASTWithName ast) => scope.withSourceSpan(name, ast.nameSpan.start, ast.nameSpan.end);

  void _checkPublic(e.ASTWithName ast, String name) {
    if (name.startsWith('_')) scope.privateMember(ast, name);
  }

  void _checkMember(e.ASTWithName ast, String name, {bool isRoot = false}) {
    if (scope case final TypeChecks checks when isRoot || _arrowScopes.isEmpty) {
      checks.checkMember(ast, name, isRoot: isRoot);
    }
  }

  /// The paths non-null where the right operand of [ast], a `&&` or `||`, is
  /// evaluated.
  Set<String> _rightOperand(e.Binary ast) => ast.operation == '&&' ? whenTruthy(ast.left) : whenFalsy(ast.left);

  String _cond(e.AST ast) {
    final inner = _unwrap(ast);
    if (inner is e.Binary && inner is! e.Unary && (inner.operation == '&&' || inner.operation == '||')) {
      final right = _where(_rightOperand(inner), () => _Code(_cond(inner.right)));
      return '(${_cond(inner.left)} ${inner.operation} ${right.code})';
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
    if (_isLocal(name)) return _parameter(name);
    if (name == r'$event' && scope.eventVar != null) return scope.eventVar;
    return scope.resolveLocal(name);
  }

  /// Names the generated expressions read unqualified: an arrow function
  /// parameter of the same name would capture them.
  static const Set<String> _generatedNames = {
    'ctx', 'instance', 'declaration', 'injector', 'context', rt, 'ngxc', 'ngxw', //
    'index', 'count', 'first', 'last', 'even', 'odd',
  };

  /// Reserved words of Dart that are identifiers in templates (and the ones
  /// of both, which the expression parser accepts as parameters).
  static const Set<String> _reservedWords = {
    'assert', 'break', 'case', 'catch', 'class', 'const', 'continue', 'default', 'do', 'else', 'enum', //
    'extends', 'false', 'final', 'finally', 'for', 'if', 'in', 'is', 'new', 'null', 'rethrow', 'return', //
    'super', 'switch', 'this', 'throw', 'true', 'try', 'var', 'void', 'while', 'with',
  };

  /// The Dart name of the arrow function parameter [name].
  static String _parameter(String name) =>
      _generatedNames.contains(name) || _reservedWords.contains(name) || name.startsWith('_') ? 'p\$$name' : name;

  String _tmp() => '\$\$t${_temp++}';

  // ----- narrowing -------------------------------------------------------------

  /// Translates [ast] without narrowing the read it is (see [_skipNarrow]).
  /// The receiver [ast] of a member.
  _Code _receiver(e.AST ast, {bool nullChecked = false}) {
    final a = _unwrap(ast);
    if (a is e.PropertyRead && _isImplicit(a.receiver) && a.name == r'$event' && !_isLocal(a.name)) {
      if (scope.eventReceiver case final event?) return _Code(event);
    }
    return nullChecked ? _vNullChecked(ast) : _v(ast);
  }

  _Code _vNullChecked(e.AST ast) {
    final prev = _skipNarrow;
    _skipNarrow = _unwrap(ast);
    try {
      return _v(ast);
    } finally {
      _skipNarrow = prev;
    }
  }

  /// The paths the operators around the expression being translated know to
  /// be non-null: TypeScript narrows `user.name` in `user && user.name` and
  /// in `user ? user.name : ''`.
  Set<String> _nonNull = const {};

  /// Calls [translate] for an operand evaluated only where [paths] are
  /// non-null.
  _Code _where(Set<String> paths, _Code Function() translate) {
    if (paths.isEmpty) return translate();
    final prev = _nonNull;
    _nonNull = {...prev, ...paths};
    try {
      return translate();
    } finally {
      _nonNull = prev;
    }
  }

  /// Applies the narrowing of [ast]'s path, if any, to [code].
  _Code _narrowed(e.AST ast, _Code code) {
    if (!scope.narrows && _nonNull.isEmpty || identical(ast, _skipNarrow)) return code;
    final key = pathKey(ast);
    if (key == null) return code;
    final narrowed =
        (scope.narrows ? scope.narrow(key, code.code) : null) ?? (_nonNull.contains(key) && !code.isBool ? '${code.code}!' : null);
    return narrowed == null ? code : _Code(narrowed, isBool: code.isBool);
  }

  /// The key of a narrowable reference: a chain of property reads (`a.b?.c`)
  /// from a component member or a template local (Angular narrows what
  /// TypeScript narrows: references, not calls). Null otherwise.
  String? pathKey(e.AST ast) {
    final a = _unwrap(ast);
    if (a is e.NonNullAssert) return pathKey(a.expression);
    if (a is e.PropertyRead) {
      if (a.receiver is e.ThisReceiver) return 'ctx.${a.name}';
      if (_isImplicit(a.receiver)) {
        if (_isLocal(a.name) || a.name == r'$event' && scope.eventVar != null) return null;
        final local = scope.localKey(a.name);
        if (local != null) return local;
        if (scope.resolveLocal(a.name) != null) return null;
        return 'ctx.${a.name}';
      }
      final r = pathKey(a.receiver);
      return r == null ? null : '$r.${a.name}';
    }
    if (a is e.SafePropertyRead) {
      final r = pathKey(a.receiver);
      return r == null ? null : '$r.${a.name}';
    }
    return null;
  }

  /// The path of [ast], known non-null, and the receivers of its `?.` reads
  /// (`a?.b` non-null implies `a` non-null; the receiver of a plain `a.b` is
  /// already non-null where `a.b` type-checks).
  void _pathAndReceivers(e.AST ast, Set<String> out) {
    var a = _unwrap(ast);
    var known = true;
    while (true) {
      final key = pathKey(a);
      if (key == null) return;
      if (known) out.add(key);
      if (a is e.NonNullAssert) {
        a = _unwrap(a.expression);
      } else if (a is e.PropertyRead && !_isImplicit(a.receiver)) {
        a = _unwrap(a.receiver);
        known = false;
      } else if (a is e.SafePropertyRead) {
        a = _unwrap(a.receiver);
        known = true;
      } else {
        return;
      }
    }
  }

  static bool _isNullLiteral(e.AST ast) {
    final a = ast is e.ASTWithSource ? ast.ast : ast;
    return a is e.LiteralPrimitive && (a.value == null || a.value is e.Undefined);
  }

  static bool _isNonNullLiteral(e.AST ast) {
    final a = ast is e.ASTWithSource ? ast.ast : ast;
    return a is e.LiteralPrimitive && a.value != null && a.value is! e.Undefined;
  }

  /// Paths known to be non-null where [ast] is truthy (the null narrowing
  /// TypeScript applies to `if (ast)`): a truthy reference, both sides of
  /// `&&`, what both sides of `||` narrow, `x != null`, `x == 'literal'`,
  /// `!falsy`. The receivers of a non-null path are non-null too.
  Set<String> whenTruthy(e.AST ast) {
    final a = _unwrap(ast);
    final out = <String>{};
    if (a is e.PrefixNot) return whenFalsy(a.expression);
    if (a is e.Binary && a is! e.Unary) {
      switch (a.operation) {
        case '&&':
          return {...whenTruthy(a.left), ...whenTruthy(a.right)};
        case '||':
          return whenTruthy(a.left).intersection(whenTruthy(a.right));
        case '!=':
        case '!==':
          return whenDifferent(a.left, a.right);
        case '==':
        case '===':
          return whenEqual(a.left, a.right);
      }
      return out;
    }
    _pathAndReceivers(a, out);
    return out;
  }

  /// Paths known to be non-null where [ast] is falsy (`!x`, `x == null`,
  /// `a || b`...).
  Set<String> whenFalsy(e.AST ast) {
    final a = _unwrap(ast);
    final out = <String>{};
    if (a is e.PrefixNot) return whenTruthy(a.expression);
    if (a is e.Binary && a is! e.Unary) {
      switch (a.operation) {
        case '||':
          return {...whenFalsy(a.left), ...whenFalsy(a.right)};
        case '&&':
          return whenFalsy(a.left).intersection(whenFalsy(a.right));
        case '==':
        case '===':
          return whenDifferent(a.left, a.right);
      }
    }
    return out;
  }

  /// Paths known to be non-null where [left] and [right] are equal: one is a
  /// non-null literal.
  Set<String> whenEqual(e.AST left, e.AST right) {
    final out = <String>{};
    if (_isNonNullLiteral(right)) _pathAndReceivers(left, out);
    if (_isNonNullLiteral(left)) _pathAndReceivers(right, out);
    return out;
  }

  /// Paths known to be non-null where [left] and [right] are different: one
  /// is the null literal.
  Set<String> whenDifferent(e.AST left, e.AST right) {
    final out = <String>{};
    if (_isNullLiteral(right)) _pathAndReceivers(left, out);
    if (_isNullLiteral(left)) _pathAndReceivers(right, out);
    return out;
  }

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
    final condition = _cond(ast.condition);
    final trueExp = _where(whenTruthy(ast.condition), () => _v(ast.trueExp));
    final falseExp = _where(whenFalsy(ast.condition), () => _v(ast.falseExp));
    return _Code('($condition ? ${trueExp.code} : ${falseExp.code})');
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

  String _arguments(List<e.AST> positional, Map<String, e.AST> named) => [
        for (final a in positional) _v(a).code,
        for (final n in named.entries) '${n.key}: ${_v(n.value).code}',
      ].join(', ');

  /// The receiver of the call being translated (a method called, not torn
  /// off).
  e.AST? _callee;

  bool _isImplicit(e.AST receiver) => receiver is e.ImplicitReceiver && receiver is! e.ThisReceiver;

  @override
  dynamic visitPropertyRead(e.PropertyRead ast, dynamic context) {
    if (_isImplicit(ast.receiver)) {
      // ngcompiler: exports are resolved before members and locals.
      final exported = scope.resolveExport(ast.name);
      if (exported != null) return _Code(exported);
      if (scope case final LocalAccessChecks checks when !_isLocal(ast.name)) checks.checkLocalRead(ast);
      final local = _localCode(ast.name);
      if (local != null) return _narrowed(ast, _Code(local));
      _checkPublic(ast, ast.name);
      final static = scope.staticMember(ast.name);
      if (static != null) return _Code(static);
      _checkMember(ast, ast.name, isRoot: true);
      if (!identical(ast, _callee)) {
        final tearOff = scope.methodTearOff(ast.name);
        if (tearOff != null) return _Code(tearOff);
      }
      final type = scope.memberType(ast.name);
      return _narrowed(ast, _Code('${scope.contextExpr}.${_name(ast.name, ast)}', isBool: type == 'bool'));
    }
    _checkPublic(ast, ast.name);
    _checkMember(ast, ast.name);
    final recv = _receiver(ast.receiver).code;
    return _narrowed(ast, _Code('$recv.${_name(ast.name, ast)}', isBool: _knownBoolProperty(ast.name)));
  }

  bool _knownBoolProperty(String name) =>
      name == 'isEmpty' || name == 'isNotEmpty' || name == 'isEven' || name == 'isOdd' || name == 'isNaN';

  @override
  dynamic visitSafePropertyRead(e.SafePropertyRead ast, dynamic context) {
    _checkPublic(ast, ast.name);
    _checkMember(ast, ast.name);
    return _narrowed(ast, _Code('${_receiver(ast.receiver, nullChecked: true).code}?.${_name(ast.name, ast)}'));
  }

  @override
  dynamic visitKeyedRead(e.KeyedRead ast, dynamic context) =>
      _Code('${_v(ast.receiver).code}[${_v(ast.key).code}]');

  @override
  dynamic visitSafeKeyedRead(e.SafeKeyedRead ast, dynamic context) =>
      _Code('${_vNullChecked(ast.receiver).code}?[${_v(ast.key).code}]');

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

  /// Literals in bindings are wrapped in a pure function of their
  /// non-constant parts (Angular's `pureLiteralArray`/`pureLiteralMap`
  /// optimizations): each binding has its own instance.
  _Code _literal(e.AST ast, String Function(List<String> parts) build, List<e.AST> parts) {
    if (_isConstant(ast)) {
      final prev = _inConst;
      _inConst = true;
      try {
        final code = build([for (final p in parts) _v(p).code]);
        if (prev || _inAction || _arrowScopes.isNotEmpty) return _Code(code);
        return _Code(scope.constantLiteral(code));
      } finally {
        _inConst = prev;
      }
    }
    // Constant parts are created with the literal.
    final codes = [for (final p in parts) _isConstant(p) ? _constantPart(p) : _v(p).code];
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

  String _constantPart(e.AST part) {
    final prev = _inConst;
    _inConst = true;
    try {
      return _v(part).code;
    } finally {
      _inConst = prev;
    }
  }

  @override
  dynamic visitLiteralArray(e.LiteralArray ast, dynamic context) {
    // Element types are inferred by Dart from the elements, as TypeScript
    // infers the type of an array literal.
    final spread = [for (final x in ast.expressions) x is e.SpreadElement];
    return _literal(ast, (codes) => '[${[for (var i = 0; i < codes.length; i++) '${spread[i] ? '...' : ''}${codes[i]}'].join(', ')}]',
        [for (final x in ast.expressions) x is e.SpreadElement ? x.expression : x]);
  }

  @override
  dynamic visitSpreadElement(e.SpreadElement ast, dynamic context) => _Code('...${_v(ast.expression).code}');

  @override
  dynamic visitLiteralMap(e.LiteralMap ast, dynamic context) {
    // The type arguments of a literal whose entries do not give them.
    final mapType = identical(ast, _typedByContext) ? '' : '<String, Object?>';
    if (ast.keys.every((k) => k is e.LiteralMapPropertyKey)) {
      final keys = [for (final k in ast.keys) dartString((k as e.LiteralMapPropertyKey).key)];
      return _literal(ast, (codes) {
        final b = StringBuffer(codes.isEmpty ? '$mapType{' : '{');
        for (var i = 0; i < codes.length; i++) {
          if (i > 0) b.write(', ');
          b.write('${keys[i]}: ${codes[i]}');
        }
        b.write('}');
        return b.toString();
      }, ast.values);
    }
    return _literal(
        ast,
        (codes) => '$mapType{${[
              for (var i = 0; i < codes.length; i++)
                switch (ast.keys[i]) {
                  e.LiteralMapPropertyKey(:final key) => '${dartString(key)}: ${codes[i]}',
                  _ => '...${codes[i]}',
                },
            ].join(', ')}}',
        ast.values);
  }

  static const Set<String> _comparison = {'==', '===', '!=', '!==', '<', '>', '<=', '>='};

  @override
  dynamic visitBinary(e.Binary ast, dynamic context) {
    final op = ast.operation;
    if (e.Binary.isAssignmentOperation(op)) return _assignment(ast);
    if (_comparison.contains(op)) {
      final dartOp = op == '===' ? '==' : (op == '!==' ? '!=' : op);
      if (dartOp == '==' || dartOp == '!=') {
        return _Code('(${_vNullChecked(ast.left).code} $dartOp ${_vNullChecked(ast.right).code})', isBool: true);
      }
      return _Code('(${_v(ast.left).code} $dartOp ${_v(ast.right).code})', isBool: true);
    }
    switch (op) {
      case '&&':
      case '||':
        final l = _v(ast.left);
        final r = _where(_rightOperand(ast), () => _v(ast.right));
        if (l.isBool && r.isBool) return _Code('(${l.code} $op ${r.code})', isBool: true);
        // JS value semantics: `a || b` → a if truthy else b (b evaluated lazily).
        final t = _tmp();
        final guard = op == '||' ? '$rt.truthy($t)' : '!$rt.truthy($t)';
        return _Code('(switch (${l.code}) { final $t when $guard => $t, _ => ${r.code} })');
      case '??':
        return _Code('(${_vNullChecked(ast.left).code} ?? ${_v(ast.right).code})');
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
          if (scope case final LocalAccessChecks checks when !_isLocal(t.name)) {
            checks.illegalLocalWrite(t);
          } else {
            scope.error('Cannot assign a value to template variable "${t.name}". Template variables are read-only.', t);
          }
          return null;
        }
        _checkPublic(t, t.name);
        _checkMember(t, t.name, isRoot: true);
        return '${scope.contextExpr}.${t.name}';
      }
      _checkPublic(t, t.name);
      _checkMember(t, t.name);
      return '${_receiver(t.receiver).code}.${t.name}';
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
  dynamic visitNonNullAssert(e.NonNullAssert ast, dynamic context) => _Code('${_vNullChecked(ast.expression).code}!');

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
    if (recv is e.PropertyRead &&
        _isImplicit(recv.receiver) &&
        recv.name == r'$safeNavigationMigration' &&
        _localCode(recv.name) == null) {
      // It chooses between the `null` and the `undefined` of `a?.b` in
      // Angular; there is only null here.
      if (ast.args.length != 1) {
        scope.error(r'The $safeNavigationMigration builtin function expects exactly one argument.', ast);
        return const _Code('null');
      }
      return _v(ast.args.first);
    }
    if (scope.angularDart &&
        recv is e.PropertyRead &&
        recv.receiver is e.PropertyRead &&
        (recv.receiver as e.PropertyRead).name == r'$pipe' &&
        _isImplicit((recv.receiver as e.PropertyRead).receiver)) {
      // AngularDart pipes: `$pipe.name(value, args...)` (ngcompiler
      // `expression_parser/ast.dart` PipeCall).
      if (ast.args.isEmpty) {
        scope.error('\$pipe.${recv.name}() expects the value as its first argument', ast);
        return const _Code('null');
      }
      final codes = [for (final a in ast.args) _v(a).code];
      return _Code(scope.pipe(recv.name, codes.first, codes.sublist(1), ast));
    }
    final args = _arguments(ast.args, ast.namedArgs);
    final previous = _callee;
    _callee = recv;
    final _Code r;
    try {
      r = _v(recv);
    } finally {
      _callee = previous;
    }
    final type = recv is e.PropertyRead && _isImplicit(recv.receiver) ? scope.memberType(recv.name) : null;
    return _Code('${r.code}($args)', isBool: type == 'bool' || type == 'Signal<bool>' || type == 'WritableSignal<bool>');
  }

  @override
  dynamic visitSafeCall(e.SafeCall ast, dynamic context) {
    final args = _arguments(ast.args, ast.namedArgs);
    return _Code('${_vNullChecked(ast.receiver).code}?.call($args)');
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
    // A binding keeps its function (Angular's `ɵɵarrowFunction`), which reads
    // the members and variables when it is called.
    if (!_inAction && _arrowScopes.isEmpty) {
      final function = _arrowFunction(ast, names);
      return _Code(scope.pureFunction(const [], (_) => function));
    }
    return _Code(_arrowFunction(ast, names));
  }

  String _arrowFunction(e.ArrowFunction ast, Set<String> names) {
    _arrowScopes.add(names);
    // It runs later, when the paths may be null.
    final nonNull = _nonNull;
    _nonNull = const {};
    try {
      return '(${ast.parameters.map((p) => _parameter(p.name)).join(', ')}) => ${_v(ast.body).code}';
    } finally {
      _nonNull = nonNull;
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
