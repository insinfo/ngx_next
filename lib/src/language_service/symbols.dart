// Template symbols and the template expression type evaluator.
//
// Port of the parts of Angular's `TemplateTypeChecker.getSymbolOfNode`
// (compiler-cli/src/ngtsc/typecheck/src/template_symbol_builder.ts) that
// the language service relies on. Angular answers these questions from the
// TypeScript type of the generated type-check block; ngx has no Dart
// analyzer, so the static types of template expressions are evaluated here
// directly against the scanner's declaration model ([TypeSystem]), following
// the typing rules of the code ngx generates for templates (view_generator):
//
//  * implicit receivers are the component instance (or template locals);
//  * `@for` items have the element type of the iterable, `$index`/`$count`
//    are `int`, `$first`/`$last`/`$even`/`$odd` are `bool`;
//  * `@if (x; as y)` aliases have the non-nullable type of the condition;
//  * `#ref` is the component (on component hosts), the directive (with an
//    exportAs value), `TemplateRef<Object?>` (on `<ng-template>`),
//    `ElementHandle` (on DOM elements) or `Object` (on `<ng-container>`);
//  * `let-x` variables of `<ng-template>` are `dynamic` (as generated);
//  * `$event` is the output's event type, or `DomEvent` for DOM events.
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/parse_util.dart';
import '../compiler/render3/r3_ast.dart' as t;
import '../compiler/render3/t2_api.dart' as t2;
import 'ls_utils.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

const String rendererLibrary = 'package:ngx_next/src/core/render/renderer.dart';
const String controlFlowLibrary = 'package:ngx_next/src/core/view/control_flow.dart';
const String compatLinkerLibrary = 'package:ngx_next/src/compat/core/linker.dart';

// ---------------------------------------------------------------------------
// Symbols
// ---------------------------------------------------------------------------

/// A symbol targeted in a template (Angular's `Symbol` union).
sealed class TemplateSymbol {
  const TemplateSymbol();
}

/// A class member read, written or called from an expression (or a member
/// that a binding targets).
class MemberSymbol extends TemplateSymbol {
  const MemberSymbol(this.member, this.type, this.node);
  final MemberElement member;

  /// The type of the expression (the member's value type, or the call
  /// result for calls).
  final DType type;
  final Object node;
}

/// An input or output of a directive that a binding targets.
class BindingTarget {
  BindingTarget(this.directive, this.classPropertyName, this.member, this.type);
  final ScopeDirective directive;
  final String classPropertyName;
  final MemberElement? member;

  /// The value type of the input / the event type of the output.
  final DType type;
}

/// `[input]`, `[(model)]` or a static attribute matching inputs (Angular's
/// `InputBindingSymbol`).
class InputBindingSymbol extends TemplateSymbol {
  InputBindingSymbol(this.binding, this.host, this.targets);
  final t.Node binding;
  final t.Node host;
  final List<BindingTarget> targets;
}

/// `(output)` targeting directive outputs (Angular's `OutputBindingSymbol`).
class OutputBindingSymbol extends TemplateSymbol {
  OutputBindingSymbol(this.binding, this.host, this.targets);
  final t.BoundEvent binding;
  final t.Node host;
  final List<BindingTarget> targets;
}

/// A binding to a DOM property, attribute, class, style or event (Angular's
/// `DomBindingSymbol`).
class DomBindingSymbol extends TemplateSymbol {
  DomBindingSymbol(this.binding, this.host);
  final t.Node binding;
  final t.Node host;
}

/// An element and the directives matched on it (Angular's `ElementSymbol`).
class ElementSymbol extends TemplateSymbol {
  ElementSymbol(this.element, this.directives);
  final t.Element element;
  final List<ScopeDirective> directives;
  ScopeDirective? get component {
    for (final d in directives) {
      if (d.isComponent) return d;
    }
    return null;
  }
}

/// An `<ng-template>` (or structural directive host) and its directives.
class TemplateNodeSymbol extends TemplateSymbol {
  TemplateNodeSymbol(this.template, this.directives);
  final t.Template template;
  final List<ScopeDirective> directives;
}

/// A directive selected by an attribute (Angular's `DirectiveSymbol`).
class DirectiveSymbol extends TemplateSymbol {
  DirectiveSymbol(this.directive, this.node);
  final ScopeDirective directive;
  final t.Node node;
}

/// A pipe application (Angular's `PipeSymbol`).
class PipeSymbol extends TemplateSymbol {
  PipeSymbol(this.pipe, this.transform, this.type, this.node);
  final ScopePipe? pipe;
  final MemberElement? transform;
  final DType type;
  final e.BindingPipe node;
}

/// A template variable: `let-x`, `@for` item/context variables, `@if`
/// alias (Angular's `VariableSymbol`).
class VariableSymbol extends TemplateSymbol {
  VariableSymbol(this.variable, this.type, {this.usage});
  final t.Variable variable;
  final DType type;

  /// The expression reading the variable (null at the declaration).
  final e.AST? usage;
}

/// A template reference `#ref` (Angular's `ReferenceSymbol`).
class ReferenceSymbol extends TemplateSymbol {
  ReferenceSymbol(this.reference, this.type, this.target, {this.usage});
  final t.Reference reference;
  final DType type;

  /// A [t2.DirectiveReferenceTarget], `t.Element` or `t.Template`.
  final Object? target;
  final e.AST? usage;
}

/// `@let name = value;` (Angular's `LetDeclarationSymbol`).
class LetSymbol extends TemplateSymbol {
  LetSymbol(this.declaration, this.type, {this.usage});
  final t.LetDeclaration declaration;
  final DType type;
  final e.AST? usage;
}

/// Any other expression (literals, operators, calls of non-members).
class ExpressionSymbol extends TemplateSymbol {
  ExpressionSymbol(this.ast, this.type);
  final e.AST ast;
  final DType type;
}

// ---------------------------------------------------------------------------
// Evaluator
// ---------------------------------------------------------------------------

/// Evaluates static types of template expressions and resolves template
/// symbols for one component template.
class TemplateTypes {
  TemplateTypes(this.analysis);

  final ComponentAnalysis analysis;
  TypeSystem get ts => analysis.project.types;
  t2.BoundTarget<ScopeDirective> get bound => analysis.bound;

  late final InterfaceType componentType = classType(analysis.meta);

  final Map<e.AST, DType> _types = Map.identity();
  final Map<Object, DType> _entityTypes = Map.identity();
  final Set<Object> _evaluating = Set.identity();

  /// The type of instances of [meta]'s class (type arguments `dynamic`).
  InterfaceType classType(ClassMeta meta) {
    final c = ts.classElement(meta.library, meta.classInfo);
    return InterfaceType(c, [for (final _ in c.typeParameters) dynamicType]);
  }

  DType _runtime(String uri, String name, [List<DType> args = const []]) =>
      ts.typeFromLibrary(uri, name, args) ?? UnknownType(name);

  DType get domEventType => _runtime(rendererLibrary, 'DomEvent');
  DType get elementHandleType => _runtime(rendererLibrary, 'ElementHandle');
  DType get templateRefType => _runtime(controlFlowLibrary, 'TemplateRef', [ts.coreType('Object', const [], true)]);

  // ----- entities -------------------------------------------------------------

  /// The static type of a template entity (reference, variable, @let,
  /// arrow-function parameter).
  DType entityType(Object entity) {
    final cached = _entityTypes[entity];
    if (cached != null) return cached;
    if (!_evaluating.add(entity)) return dynamicType;
    try {
      return _entityTypes[entity] = _computeEntityType(entity);
    } finally {
      _evaluating.remove(entity);
    }
  }

  DType _computeEntityType(Object entity) {
    switch (entity) {
      case t.Reference():
        return referenceType(entity);
      case t.LetDeclaration():
        return typeOf(entity.value);
      case t.Variable():
        return _variableType(entity);
      default:
        // Arrow function parameters are untyped in templates.
        return dynamicType;
    }
  }

  DType referenceType(t.Reference ref) {
    final target = bound.getReferenceTarget(ref);
    if (target is t2.DirectiveReferenceTarget) {
      final d = target.directive;
      if (d is ScopeDirective) return directiveInstanceType(d.meta, target.node);
      return dynamicType;
    }
    if (target is t.Template) return templateRefType;
    if (target is t.Content) return _runtime(compatLinkerLibrary, 'NgContentRef');
    if (target is t.Element) {
      if (target.name == 'ng-container') return ts.coreType('Object');
      return elementHandleType;
    }
    return dynamicType;
  }

  DType _variableType(t.Variable v) {
    final owner = bound.getDefinitionNodeOfSymbol(v);
    if (owner is t.ForLoopBlock) {
      if (identical(owner.item, v)) return ts.iterableElementType(typeOf(owner.expression));
      switch (v.value) {
        case r'$index':
        case r'$count':
          return ts.coreType('int');
        case r'$first':
        case r'$last':
        case r'$even':
        case r'$odd':
          return ts.coreType('bool');
      }
      return dynamicType;
    }
    if (owner is t.IfBlockBranch) {
      final expr = owner.expression;
      if (identical(owner.expressionAlias, v) && expr != null) return typeOf(expr).nonNullable;
      return dynamicType;
    }
    if (owner is t.BoundaryErrorBlock) {
      // The generated `@error` views read them from `BoundaryErrorContext`:
      // `$error` is the caught `Object` (Angular types it `Error`; Dart can
      // throw any non-null value), `$reset` a `void Function()`.
      return v.value == r'$reset' ? const FunctionType(voidType, []) : ts.coreType('Object');
    }
    if (owner is t.Template) return _templateVariableType(owner, v);
    return dynamicType;
  }

  /// The type of a `let-x` variable of [template], as generated views type
  /// it: the member of the context type declared by the first directive with
  /// a `ngTemplateContextGuard` (Angular's template context guard), the
  /// directive instantiated with the type arguments inferred from its bound
  /// inputs (Angular's type constructor). `dynamic` without a guard
  /// (Angular types such contexts `any`).
  DType _templateVariableType(t.Template template, t.Variable v) {
    final found = _contextMember(template, v);
    if (found == null) return dynamicType;
    final (guard, member) = found;
    final type = member.valueType;
    return guard.nonNullMembers.contains(member.name) ? type.nonNullable : type;
  }

  /// The member of the template context that the `let-x` variable [v] reads
  /// (see [_templateVariableType]), or null.
  MemberElement? templateVariableMember(t.Variable v) {
    final owner = bound.getDefinitionNodeOfSymbol(v);
    return owner is t.Template ? _contextMember(owner, v)?.$2 : null;
  }

  (ContextGuardMeta, MemberElement)? _contextMember(t.Template template, t.Variable v) {
    // TODO(typed-templates): Angular intersects the context types of several
    // guarding directives; the first one types the context (as in the view
    // generator).
    ScopeDirective? guarded;
    for (final d in bound.getDirectivesOfNode(template) ?? const <ScopeDirective>[]) {
      if (d.meta.contextGuard != null) {
        guarded = d;
        break;
      }
    }
    if (guarded == null) return null;
    final meta = guarded.meta;
    final name = v.value.isEmpty ? r'$implicit' : v.value;
    final c = ts.classElement(meta.library, meta.classInfo);
    final guard = ts.lookupStatic(c, 'ngTemplateContextGuard')?.type;
    if (guard is! FunctionType) return null;
    final directive = directiveInstanceType(meta, template);
    final context = ts.instantiateCall(guard, const [], [directive, dynamicType], const {}).returnType;
    final member = ts.lookupMember(context.nonNullable, name);
    return member == null ? null : (meta.contextGuard!, member);
  }

  /// The type of the instance of [meta] on [node]: a generic directive is
  /// instantiated with the type arguments inferred from the expressions
  /// bound to its inputs (see [DirectiveMeta.typeCtorInputs]).
  InterfaceType directiveInstanceType(DirectiveMeta meta, t.Node node) {
    final c = ts.classElement(meta.library, meta.classInfo);
    if (!meta.hasTypeCtor) return classType(meta);
    final references = switch (node) {
      t.Element(:final references) || t.Template(:final references) => references,
      _ => const <t.Reference>[],
    };
    final explicit = analysis.meta.explicitTypeArguments(meta, references.map((r) => r.name));
    if (explicit != null && explicit.isNotEmpty) {
      final ctx = TypeContext(analysis.meta.library, {
        for (final p in componentType.element.typeParameters) p: dynamicType,
      });
      final arguments = splitTypeArguments(explicit.substring(1, explicit.length - 1));
      if (arguments.length == c.typeParameters.length) {
        return InterfaceType(c, [for (final a in arguments) ts.resolveTypeString(a, ctx)]);
      }
    }
    final bindings = <String, e.AST>{
      if (node is t.Template)
        for (final a in node.templateAttrs)
          if (a is t.BoundAttribute) a.name: a.value,
      if (node is t.Template)
        for (final a in node.inputs) a.name: a.value,
      if (node is t.Element)
        for (final a in node.inputs) a.name: a.value,
    };
    final constraints = <(String, DType)>[];
    for (final i in meta.typeCtorInputs) {
      final value = bindings[i.input.bindingPropertyName];
      if (value == null) continue;
      final type = typeOf(value);
      constraints.add((i.scope?.expand(i.type) ?? i.type, type));
      final boundType = i.boundType;
      if (boundType != null) constraints.add((boundType, type));
    }
    return ts.inferInstance(c, constraints);
  }

  // ----- members ---------------------------------------------------------------

  /// The component member [name] (inherited members included).
  MemberElement? componentMember(String name) => ts.lookupMember(componentType, name);

  /// The member read by a property read [ast] (null for template locals and
  /// unresolved receivers).
  MemberElement? memberOfRead(e.AST ast) {
    final a = unwrapSource(ast);
    if (a is e.PropertyRead) {
      if (_isImplicit(a.receiver)) {
        if (bound.getExpressionTarget(a) != null) return null;
        return componentMember(a.name);
      }
      return ts.lookupMember(typeOf(a.receiver).nonNullable, a.name);
    }
    if (a is e.SafePropertyRead) return ts.lookupMember(typeOf(a.receiver).nonNullable, a.name);
    return null;
  }

  static bool _isImplicit(e.AST receiver) => receiver is e.ImplicitReceiver;

  // ----- expressions ------------------------------------------------------------

  /// The static type of [ast].
  DType typeOf(e.AST ast) {
    final cached = _types[ast];
    if (cached != null) return cached;
    if (!_evaluating.add(ast)) return dynamicType;
    try {
      return _types[ast] = _compute(ast);
    } finally {
      _evaluating.remove(ast);
    }
  }

  DType _bool() => ts.coreType('bool');
  DType _string() => ts.coreType('String');

  DType _compute(e.AST ast) {
    switch (ast) {
      case e.ASTWithSource():
        return typeOf(ast.ast);
      case e.ParenthesizedExpression():
        return typeOf(ast.expression);
      case e.EmptyExpr():
        return dynamicType;
      case e.ImplicitReceiver():
        return componentType;
      case e.PropertyRead():
        if (_isImplicit(ast.receiver)) {
          if (ast.name == r'$event') {
            final ev = eventAt(ast.sourceSpan.start);
            if (ev != null && bound.getExpressionTarget(ast) == null) return eventType(ev);
          }
          final entity = bound.getExpressionTarget(ast);
          if (entity != null) return entityType(entity);
          return componentMember(ast.name)?.valueType ?? dynamicType;
        }
        final recv = typeOf(ast.receiver);
        return _memberType(recv, ast.name);
      case e.SafePropertyRead():
        return _memberType(typeOf(ast.receiver).nonNullable, ast.name).withNullability(true);
      case e.KeyedRead():
        return _indexType(typeOf(ast.receiver));
      case e.SafeKeyedRead():
        return _indexType(typeOf(ast.receiver).nonNullable).withNullability(true);
      case e.Call():
        return _callType(ast.receiver, ast.args);
      case e.SafeCall():
        return _callType(ast.receiver, ast.args).withNullability(true);
      case e.BindingPipe():
        return pipeResultType(ast);
      case e.LiteralPrimitive():
        final v = ast.value;
        if (v == null || v is e.Undefined) return const NeverType(true);
        if (v is bool) return _bool();
        if (v is String) return _string();
        if (v is int) return ts.coreType('int');
        if (v is double) return v == v.truncateToDouble() && v.isFinite ? ts.coreType('int') : ts.coreType('double');
        if (v is num) return ts.coreType('num');
        return dynamicType;
      case e.LiteralArray():
        final elements = <DType>[];
        for (final x in ast.expressions) {
          if (x is e.SpreadElement) {
            elements.add(ts.iterableElementType(typeOf(x.expression)));
          } else {
            elements.add(typeOf(x));
          }
        }
        return ts.coreType('List', [_lub(elements)]);
      case e.LiteralMap():
        final values = [for (final v in ast.values) typeOf(v)];
        return ts.coreType('Map', [_string(), _lub(values)]);
      case e.Interpolation():
      case e.TemplateLiteral():
      case e.TaggedTemplateLiteral():
      case e.TypeofExpression():
        return _string();
      case e.VoidExpression():
        return const NeverType(true);
      case e.PrefixNot():
        return _bool();
      case e.NonNullAssert():
        return typeOf(ast.expression).nonNullable;
      case e.Unary():
        return typeOf(ast.expr);
      case e.Binary():
        return _binaryType(ast);
      case e.Conditional():
        return _lub([typeOf(ast.trueExp), typeOf(ast.falseExp)]);
      case e.Chain():
        return ast.expressions.isEmpty ? dynamicType : typeOf(ast.expressions.last);
      case e.ArrowFunction():
        return FunctionType(typeOf(ast.body), [for (final p in ast.parameters) ParameterInfo(p.name, dynamicType)]);
      case e.ThisReceiver():
        return componentType;
      default:
        return dynamicType;
    }
  }

  DType _memberType(DType receiver, String name) {
    if (receiver.isDynamic) return dynamicType;
    final m = ts.lookupMember(receiver.nonNullable, name);
    if (m != null) return m.valueType;
    // Members of Object are available on every type.
    final o = ts.lookupMember(ts.coreType('Object'), name);
    return o?.valueType ?? dynamicType;
  }

  DType _indexType(DType receiver) {
    final op = ts.lookupMember(receiver.nonNullable, '[]');
    final ft = op?.valueType;
    if (ft is FunctionType) return ft.returnType;
    return dynamicType;
  }

  DType _callType(e.AST receiver, List<e.AST> args) {
    final argTypes = [for (final a in args) typeOf(a)];
    final r = unwrapSource(receiver);
    // `$any(x)` casts to dynamic (Angular built-in).
    if (r is e.PropertyRead && _isImplicit(r.receiver) && r.name == r'$any' && bound.getExpressionTarget(r) == null) {
      if (componentMember(r'$any') == null) return dynamicType;
    }
    final callee = typeOf(receiver);
    return ts.invokeType(callee, const [], argTypes, const {});
  }

  /// The function type a call expression invokes (instantiated for its
  /// arguments), for signature help.
  FunctionType? calleeType(e.AST receiver, List<e.AST> args) {
    final callee = typeOf(receiver);
    final argTypes = [for (final a in args) typeOf(a)];
    if (callee is FunctionType) return ts.instantiateCall(callee, const [], argTypes, const {});
    final call = ts.lookupMember(callee, 'call')?.valueType;
    if (call is FunctionType) return ts.instantiateCall(call, const [], argTypes, const {});
    return null;
  }

  DType _binaryType(e.Binary b) {
    final op = b.operation;
    if (e.Binary.isAssignmentOperation(op)) return typeOf(b.right);
    switch (op) {
      case '&&':
      case '||':
      case '==':
      case '!=':
      case '===':
      case '!==':
      case '<':
      case '>':
      case '<=':
      case '>=':
      case 'in':
      case 'instanceof':
        return _bool();
      case '??':
        return _lub([typeOf(b.left).nonNullable, typeOf(b.right)]);
    }
    final l = typeOf(b.left);
    final r = typeOf(b.right);
    if (l is InterfaceType && l.element.library.uri.scheme == 'dart') {
      final name = l.name;
      final rn = r is InterfaceType ? r.name : null;
      if (name == 'String' && op == '+') return _string();
      if (name == 'int' || name == 'double' || name == 'num') {
        if (op == '/') return ts.coreType('double');
        if (op == '~/') return ts.coreType('int');
        if (name == 'int' && rn == 'int') return ts.coreType('int');
        if (name == 'double' || rn == 'double') return ts.coreType('double');
        return ts.coreType('num');
      }
    }
    final m = ts.lookupMember(l.nonNullable, op);
    final ft = m?.valueType;
    if (ft is FunctionType) return ft.returnType;
    return dynamicType;
  }

  DType _lub(List<DType> types) {
    if (types.isEmpty) return dynamicType;
    var nullable = false;
    DType? result;
    for (final t in types) {
      if (t is NeverType) {
        nullable = nullable || t.isNullable;
        continue;
      }
      nullable = nullable || t.isNullable;
      final nn = t.nonNullable;
      if (result == null) {
        result = nn;
      } else if (result.display != nn.display) {
        if (result is InterfaceType && nn is InterfaceType) {
          if (ts.asInstanceOf(nn, result.name) != null) continue;
          if (ts.asInstanceOf(result, nn.name) != null) {
            result = nn;
            continue;
          }
          final isNum = {'int', 'double', 'num'};
          if (isNum.contains(result.name) && isNum.contains(nn.name)) {
            result = ts.coreType('num');
            continue;
          }
          result = ts.coreType('Object');
        } else {
          return dynamicType;
        }
      }
    }
    if (result == null) return NeverType(nullable);
    return result.withNullability(nullable);
  }

  // ----- pipes -----------------------------------------------------------------

  ScopePipe? pipeNamed(String name) => analysis.scope.pipes[name];

  MemberElement? pipeTransform(ScopePipe pipe) => ts.lookupMember(classType(pipe.meta), 'transform');

  DType pipeResultType(e.BindingPipe ast) {
    final pipe = pipeNamed(ast.name);
    if (pipe == null) return dynamicType;
    final transform = pipeTransform(pipe)?.valueType;
    if (transform is! FunctionType) return dynamicType;
    final args = [typeOf(ast.exp), for (final a in ast.args) typeOf(a)];
    return ts.instantiateCall(transform, const [], args, const {}).returnType;
  }

  // ----- events ----------------------------------------------------------------

  late final List<t.BoundEvent> _events = () {
    final out = <t.BoundEvent>[];
    walkTemplate(analysis.nodes, (n) {
      if (n is t.Element) out.addAll(n.outputs);
      if (n is t.Template) out.addAll(n.outputs);
    });
    return out;
  }();

  /// The event binding whose handler contains template offset [offset].
  t.BoundEvent? eventAt(int offset) {
    for (final ev in _events) {
      if (ev.handlerSpan.start.offset <= offset && offset <= ev.handlerSpan.end.offset) return ev;
    }
    return null;
  }

  /// The host node (element or template) of [binding].
  t.Node? hostOf(t.Node binding) {
    t.Node? found;
    walkTemplate(analysis.nodes, (n) {
      if (found != null) return;
      if (n is t.Element &&
          (n.inputs.contains(binding) ||
              n.outputs.contains(binding) ||
              n.attributes.contains(binding) ||
              n.references.contains(binding))) {
        found = n;
      } else if (n is t.Template &&
          (n.inputs.contains(binding) ||
              n.outputs.contains(binding) ||
              n.attributes.contains(binding) ||
              n.templateAttrs.contains(binding) ||
              n.references.contains(binding) ||
              n.variables.contains(binding))) {
        found = n;
      }
    });
    return found;
  }

  /// The type of `$event` in [ev]'s handler.
  DType eventType(t.BoundEvent ev) {
    final host = hostOf(ev);
    if (host != null) {
      for (final target in outputTargets(ev, host)) {
        return target.type;
      }
    }
    if (ev.type == e.ParsedEventType.TwoWay) {
      // The event side of a two-way binding to a DOM property.
      return dynamicType;
    }
    return domEventType;
  }

  // ----- bindings --------------------------------------------------------------

  List<ScopeDirective> directivesOfHost(t.Node host) =>
      host is t.Element || host is t.Template ? analysis.directivesOf(host) : const [];

  /// Directive inputs bound by an attribute or property binding named
  /// [name] on [host].
  List<BindingTarget> inputTargets(String name, t.Node host) {
    final out = <BindingTarget>[];
    for (final d in directivesOfHost(host)) {
      for (final input in d.meta.inputs) {
        if (input.bindingPropertyName != name) continue;
        out.add(BindingTarget(d, input.classPropertyName, ts.lookupMember(classType(d.meta), input.classPropertyName),
            inputType(d, input)));
      }
    }
    return out;
  }

  /// Directive outputs bound by [ev] on [host].
  List<BindingTarget> outputTargets(t.BoundEvent ev, t.Node host) {
    final out = <BindingTarget>[];
    for (final d in directivesOfHost(host)) {
      for (final output in d.meta.outputs) {
        if (output.bindingPropertyName != ev.name) continue;
        out.add(BindingTarget(d, output.classPropertyName,
            ts.lookupMember(classType(d.meta), output.classPropertyName), outputType(d, output)));
      }
    }
    return out;
  }

  /// The value type an input accepts.
  DType inputType(ScopeDirective d, InputMeta input) {
    final ctx = TypeContext(d.meta.library);
    final transformType = input.transformInputType;
    if (transformType != null) return ts.resolveTypeString(transformType, ctx);
    if (input.type != null) return ts.resolveTypeString(input.type, ctx);
    final member = ts.lookupMember(classType(d.meta), input.classPropertyName);
    if (member == null) return dynamicType;
    final type = member.valueType;
    if (input.isSignal) {
      final sig = ts.asInstanceOf(type, 'InputSignalWithTransform') ?? ts.asInstanceOf(type, 'ModelSignal');
      if (sig != null && sig.typeArguments.isNotEmpty) {
        return sig.element.name == 'InputSignalWithTransform' && sig.typeArguments.length > 1
            ? sig.typeArguments[1]
            : sig.typeArguments.first;
      }
    }
    return type;
  }

  /// The event type an output emits.
  DType outputType(ScopeDirective d, OutputMeta output) {
    if (output.eventType != null) return ts.resolveTypeString(output.eventType, TypeContext(d.meta.library));
    final member = ts.lookupMember(classType(d.meta), output.classPropertyName);
    if (member == null) return dynamicType;
    final type = member.valueType;
    for (final name in const ['OutputEmitterRef', 'ModelSignal', 'OutputRef', 'Stream']) {
      final inst = ts.asInstanceOf(type, name);
      if (inst != null && inst.typeArguments.isNotEmpty) return inst.typeArguments.first;
    }
    return dynamicType;
  }

  // ----- symbols ---------------------------------------------------------------

  /// The symbol of a template or expression node (Angular's
  /// `getSymbolOfNode`). [host] is the element/template owning a binding
  /// when known.
  TemplateSymbol? symbolOf(Object node, {t.Node? host}) {
    switch (node) {
      case t.BoundAttribute():
        final h = host ?? hostOf(node);
        if (h == null) return null;
        if (node.type == e.BindingType.Property || node.type == e.BindingType.TwoWay) {
          final targets = inputTargets(node.name, h);
          if (targets.isNotEmpty) return InputBindingSymbol(node, h, targets);
        }
        return DomBindingSymbol(node, h);
      case t.TextAttribute():
        final h = host ?? hostOf(node);
        if (h == null) return null;
        final targets = inputTargets(node.name, h);
        if (targets.isNotEmpty) return InputBindingSymbol(node, h, targets);
        final selected = directiveSelectedBy(node, h);
        if (selected != null) return DirectiveSymbol(selected, h);
        return DomBindingSymbol(node, h);
      case t.BoundEvent():
        final h = host ?? hostOf(node);
        if (h == null) return null;
        final targets = outputTargets(node, h);
        if (targets.isNotEmpty) return OutputBindingSymbol(node, h, targets);
        return DomBindingSymbol(node, h);
      case t.Element():
        return ElementSymbol(node, analysis.directivesOf(node));
      case t.Template():
        return TemplateNodeSymbol(node, analysis.directivesOf(node));
      case t.Variable():
        return VariableSymbol(node, entityType(node));
      case t.Reference():
        return ReferenceSymbol(node, entityType(node), bound.getReferenceTarget(node));
      case t.LetDeclaration():
        return LetSymbol(node, entityType(node));
      case e.BindingPipe():
        final pipe = pipeNamed(node.name);
        return PipeSymbol(pipe, pipe == null ? null : pipeTransform(pipe), pipeResultType(node), node);
      case e.AST():
        return _expressionSymbol(node);
    }
    return null;
  }

  TemplateSymbol? _expressionSymbol(e.AST node) {
    final ast = unwrapSource(node);
    if (ast is e.PropertyRead && _isImplicit(ast.receiver)) {
      final entity = bound.getExpressionTarget(ast);
      if (entity is t.Variable) return VariableSymbol(entity, entityType(entity), usage: ast);
      if (entity is t.Reference) {
        return ReferenceSymbol(entity, entityType(entity), bound.getReferenceTarget(entity), usage: ast);
      }
      if (entity is t.LetDeclaration) return LetSymbol(entity, entityType(entity), usage: ast);
    }
    if (ast is e.PropertyRead || ast is e.SafePropertyRead) {
      final member = memberOfRead(ast);
      if (member != null) return MemberSymbol(member, typeOf(ast), ast);
    }
    if (ast is e.Binary && !e.Binary.isAssignmentOperation(ast.operation)) {
      return ExpressionSymbol(ast, typeOf(ast));
    }
    if (ast is e.Binary) {
      // Assignments resolve to their target (Angular's handling of
      // `isAssignmentOperation`).
      final target = unwrapSource(ast.left);
      if (target is e.PropertyRead) return _expressionSymbol(target);
    }
    if (ast is e.Call || ast is e.SafeCall) {
      final receiver = ast is e.Call ? ast.receiver : (ast as e.SafeCall).receiver;
      final member = memberOfRead(receiver);
      if (member != null) return MemberSymbol(member, typeOf(ast), ast);
    }
    return ExpressionSymbol(ast, typeOf(ast));
  }

  /// A directive matched on [host] because of attribute [attr] (no input
  /// of that name).
  ScopeDirective? directiveSelectedBy(t.TextAttribute attr, t.Node host) {
    final matches = directiveMatchesForAttribute(attr.name, host, directivesOfHost(host), (d) => d.selector);
    return matches.isEmpty ? null : matches.first;
  }
}

/// Inclusive span containment for [ParseSourceSpan]s.
bool spanContains(ParseSourceSpan span, int offset) => span.start.offset <= offset && offset <= span.end.offset;

/// Source location of a class declared in [lib] (parts resolved).
({LibraryNode library, int offset, int end}) classLocation(TypeSystem ts, ClassElement c) {
  final src = ts.declarationSource(c.library, c.info);
  return (library: src, offset: c.info.nameOffset, end: c.info.nameOffset + c.info.name.length);
}

/// Source location of a class member (parts resolved).
({LibraryNode library, int offset, int end}) memberLocation(TypeSystem ts, MemberElement m) {
  final src = ts.declarationSource(m.owner.library, m.owner.info);
  return (library: src, offset: m.nameOffset, end: m.nameOffset + m.name.length);
}
