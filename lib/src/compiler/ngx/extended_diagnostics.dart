// Port of the extended template diagnostics of angular/packages/compiler-cli/
// src/ngtsc/typecheck/extended: template code that compiles but likely does
// not do what its author meant. Each check has a category (`warning` by
// default), configured by `extendedDiagnostics` in ngx.json.
//
// `nullishCoalescingNotNullable` and `optionalChainNotNullable` need the static types of
// the expressions: their names are accepted, as Angular 22 does, but nothing reports them.
//
// The AngularDart dialect is not checked: its templates have other rules
// (`(click)="onClick"` calls the method, for example).
import '../directive_matching.dart' show CssSelector, SelectorMatcher;
import '../expression_parser/ast.dart' as e;
import '../parse_util.dart' show ParseSourceSpan;
import '../render3/r3_ast.dart' as t;
import '../render3/util.dart' show createCssSelectorFromNode;
import '../render3/walk.dart';
import 'metadata.dart' show DirectiveMeta;

/// Angular's `ExtendedTemplateDiagnosticName` and the codes of its checks.
enum ExtendedDiagnostic {
  controlFlowPreventingContentProjection('NG8011'),
  deferTriggerMisconfiguration('NG8021'),
  invalidBananaInBox('NG8101'),
  nullishCoalescingNotNullable('NG8102'),
  missingControlFlowDirective('NG8103'),
  textAttributeNotBinding('NG8104'),
  missingNgForOfLet('NG8105'),
  suffixNotSupported('NG8106'),
  optionalChainNotNullable('NG8107'),
  skipHydrationNotStatic('NG8108'),
  interpolatedSignalNotInvoked('NG8109'),
  uninvokedFunctionInEventBinding('NG8111'),
  unusedLetDeclaration('NG8112'),
  unusedStandaloneImports('NG8113'),
  unparenthesizedNullishCoalescing('NG8114'),
  uninvokedTrackFunction('NG8115'),
  missingStructuralDirective('NG8116'),
  uninvokedFunctionInTextInterpolation('NG8117'),
  numericCssPropertyRequiresUnit('NG8119');

  const ExtendedDiagnostic(this.code);
  final String code;
}

/// Angular's `DiagnosticCategoryLabel`.
enum DiagnosticCategory { warning, error, suppress }

/// Angular's `extendedDiagnostics`, `strictUnclaimedEventNames`,
/// `enableTemplateSourceLocations` and `i18nNormalizeLineEndingsInICUs`
/// compiler options.
class ExtendedDiagnosticsOptions {
  const ExtendedDiagnosticsOptions(
      {this.defaultCategory = DiagnosticCategory.warning,
      this.checks = const {},
      this.strictUnclaimedEventNames = false,
      this.enableTemplateSourceLocations = false,
      this.i18nNormalizeLineEndingsInICUs = false,
      this.eagerByDefault = false});

  /// Whether a component without `changeDetection` is checked eagerly, as
  /// before Angular 22, instead of being OnPush (the `defaultChangeDetection`
  /// option of ngx.json, which Angular does not have).
  final bool eagerByDefault;

  /// Whether the events that look like misspelled outputs are errors
  /// (NG8030).
  final bool strictUnclaimedEventNames;

  /// Whether the elements get a `data-ng-source-location` attribute with the
  /// location of their template tag.
  final bool enableTemplateSourceLocations;

  /// Whether the line endings (CRLF) of the ICU expressions of external
  /// templates are normalized, which changes the legacy ids of their messages. Those
  /// of inline templates always are.
  final bool i18nNormalizeLineEndingsInICUs;

  final DiagnosticCategory defaultCategory;
  final Map<ExtendedDiagnostic, DiagnosticCategory> checks;

  DiagnosticCategory categoryOf(ExtendedDiagnostic check) => checks[check] ?? defaultCategory;

  /// Part of the build cache key.
  String get cacheKey => [
        defaultCategory.name,
        for (final check in ExtendedDiagnostic.values)
          if (checks[check] case final category?) '${check.name}=${category.name}',
        if (strictUnclaimedEventNames) 'strictUnclaimedEventNames',
        if (enableTemplateSourceLocations) 'enableTemplateSourceLocations',
        if (i18nNormalizeLineEndingsInICUs) 'i18nNormalizeLineEndingsInICUs',
        if (eagerByDefault) 'defaultChangeDetection=eager',
      ].join(' ');
}

/// Port of `formatExtendedError`.
String formatExtendedError(ExtendedDiagnostic check, String message) {
  final separator = RegExp(r'[.,;!?\n]$').hasMatch(message) ? '' : '.';
  return '$message$separator Find more at https://angular.dev/extended-diagnostics/${check.code}';
}

/// Offsets of the tag name of an element or template (Angular's
/// `getTagNameSpan`).
({int start, int end}) tagNameSpan(t.Node node) {
  final (name, span) = switch (node) {
    t.Element(:final name, :final startSourceSpan) => (name, startSourceSpan),
    t.Template(:final tagName, :final startSourceSpan) => (tagName, startSourceSpan),
    _ => (null, node.sourceSpan),
  };
  if (name == null) return (start: span.start.offset, end: span.end.offset);
  final start = span.start.offset + 1;
  // The source has no namespace (`:svg:path` is written `<path>`).
  final colon = name.startsWith(':') ? name.indexOf(':', 1) : -1;
  return (start: start, end: start + name.length - (colon + 1));
}

/// Names bound on [node] (static attributes, property and two-way bindings,
/// template attributes).
Set<String> boundInputNames(t.Node node) => {
      for (final n in attributeNodesOf(node))
        if (n is t.TextAttribute)
          n.name
        else if (n is t.BoundAttribute && (n.type == e.BindingType.Property || n.type == e.BindingType.TwoWay))
          n.name,
    };

/// Offset of the `imports` label of the list at [listOffset] in [source].
int? importsLabelOffset(String source, int listOffset) {
  final before = source.substring(0, listOffset);
  final match = RegExp(r'imports\s*:\s*$').firstMatch(before);
  return match?.start;
}

/// What the checks need to know about the component being compiled.
abstract interface class ExtendedCheckContext {
  DirectiveMeta get component;
  bool get preserveWhitespaces;

  /// The directives matching [node], host directives included (with the
  /// inputs they expose).
  List<DirectiveMeta> directivesOf(t.Node node);

  /// The `<ng-content>` selectors of [component].
  List<String> contentSelectorsOf(DirectiveMeta component);

  /// Reports a problem of the template range [start, end).
  void report(ExtendedDiagnostic check, int start, int end, String message);
}

/// Runs the checks enabled by [options] on a template.
void runExtendedChecks(List<t.Node> nodes, ExtendedDiagnosticsOptions options, ExtendedCheckContext context) {
  if (context.component.isCompat) return;
  if (ExtendedDiagnostic.values.every((c) => options.categoryOf(c) == DiagnosticCategory.suppress)) return;
  _Checker(options, context).run(nodes);
}

/// A name declared in the template.
class _Symbol {
  _Symbol({this.let, this.isSignal = false});
  final t.LetDeclaration? let;

  /// Whether reading it gives a signal (`@let x = mySignal`).
  bool isSignal;
  bool used = false;
}

class _Scope {
  _Scope(this.parent);
  final _Scope? parent;
  final Map<String, _Symbol> symbols = {};

  _Symbol? lookup(String name) {
    for (_Scope? s = this; s != null; s = s.parent) {
      if (s.symbols[name] case final symbol?) return symbol;
    }
    return null;
  }

  void declare(String name) => symbols[name] = _Symbol();
}

/// The directives of `CommonModule` with a built-in replacement.
const _controlFlowDirectives = {
  'ngIf': ('NgIf', '@if'),
  'ngFor': ('NgFor', '@for'),
  'ngSwitchCase': ('NgSwitchCase', '@switch with @case'),
  'ngSwitchDefault': ('NgSwitchDefault', '@switch with @default'),
};

/// The members of a signal that a template may read by mistake for those of
/// its value.
const _signalMembers = {'set', 'update', 'asReadonly'};

/// The CSS properties that need a unit.
const _cssLengthProperties = {
  'width', 'height', 'min-width', 'min-height', 'max-width', 'max-height', 'margin', 'margin-top',
  'margin-right', 'margin-bottom', 'margin-left', 'padding', 'padding-top', 'padding-right', 'padding-bottom',
  'padding-left', 'block-size', 'inline-size', 'min-block-size', 'min-inline-size', 'max-block-size',
  'max-inline-size', 'margin-block', 'margin-block-start', 'margin-block-end', 'margin-inline',
  'margin-inline-start', 'margin-inline-end', 'padding-block', 'padding-block-start', 'padding-block-end',
  'padding-inline', 'padding-inline-start', 'padding-inline-end', 'border-width', 'border-top-width',
  'border-right-width', 'border-bottom-width', 'border-left-width', 'border-radius', 'border-top-left-radius',
  'border-top-right-radius', 'border-bottom-right-radius', 'border-bottom-left-radius',
  'border-start-start-radius', 'border-start-end-radius', 'border-end-start-radius', 'border-end-end-radius',
  'border-block-start-width', 'border-block-end-width', 'border-block-width', 'border-inline-start-width',
  'border-inline-end-width', 'border-inline-width', 'border-spacing', 'outline-width', 'outline-offset',
  'top', 'right', 'bottom', 'left', 'inset', 'inset-block-start', 'inset-block-end', 'inset-inline-start',
  'inset-inline-end', 'font-size', 'letter-spacing', 'word-spacing', 'text-indent',
  'text-decoration-thickness', 'text-underline-offset', 'vertical-align', 'gap', 'row-gap', 'column-gap',
  'column-width', 'column-rule-width', 'flex-basis', 'grid-template-columns', 'grid-template-rows',
  'grid-auto-columns', 'grid-auto-rows', 'grid-gap', 'background-size', 'background-position',
  'background-position-x', 'background-position-y', 'object-position', 'transform-origin', 'perspective',
  'perspective-origin', 'translate', 'scroll-margin', 'scroll-margin-top', 'scroll-margin-right',
  'scroll-margin-bottom', 'scroll-margin-left', 'scroll-margin-block', 'scroll-margin-block-start',
  'scroll-margin-block-end', 'scroll-margin-inline', 'scroll-margin-inline-start', 'scroll-margin-inline-end',
  'scroll-padding', 'scroll-padding-top', 'scroll-padding-right', 'scroll-padding-bottom',
  'scroll-padding-left', 'scroll-padding-block', 'scroll-padding-block-start', 'scroll-padding-block-end',
  'scroll-padding-inline', 'scroll-padding-inline-start', 'scroll-padding-inline-end', 'offset-anchor',
  'offset-distance', 'offset-position', 'view-timeline-inset', 'shape-margin',
};

class _Checker {
  _Checker(this.options, this.context);

  final ExtendedDiagnosticsOptions options;
  final ExtendedCheckContext context;
  final List<_Symbol> _lets = [];

  bool _enabled(ExtendedDiagnostic check) => options.categoryOf(check) != DiagnosticCategory.suppress;

  void _report(ExtendedDiagnostic check, ParseSourceSpan span, String message) =>
      _reportAt(check, span.start.offset, span.end.offset, message);

  void _reportAt(ExtendedDiagnostic check, int start, int end, String message) {
    if (_enabled(check)) context.report(check, start, end, formatExtendedError(check, message));
  }

  void run(List<t.Node> nodes) {
    _nodes(nodes, _Scope(null));
    for (final symbol in _lets) {
      final let = symbol.let!;
      if (!symbol.used) {
        _report(ExtendedDiagnostic.unusedLetDeclaration, let.sourceSpan,
            '@let ${let.name} is declared but its value is never read.');
      }
    }
  }

  // ----- scopes --------------------------------------------------------------

  /// Visits the [nodes] of a view. References and `@let`s are visible in the
  /// whole view.
  void _nodes(List<t.Node> nodes, _Scope scope) {
    _hoist(nodes, scope);
    _visitAll(nodes, scope);
  }

  void _hoist(List<t.Node> nodes, _Scope scope) {
    for (final n in nodes) {
      switch (n) {
        case t.Element(:final references, :final children):
          for (final r in references) {
            scope.declare(r.name);
          }
          _hoist(children, scope);
        case t.Template(:final references):
          for (final r in references) {
            scope.declare(r.name);
          }
        case t.LetDeclaration():
          _lets.add(scope.symbols[n.name] = _Symbol(let: n));
        default:
          break;
      }
    }
  }

  void _visitAll(List<t.Node> nodes, _Scope scope) {
    for (final n in nodes) {
      _node(n, scope);
    }
  }

  void _node(t.Node n, _Scope scope) {
    _check(n, scope);
    switch (n) {
      case t.LetDeclaration():
        _expressions(expressionsOf(n), scope);
        final value = _unwrap(n.value);
        if (value is e.PropertyRead && _isSignal(value, scope)) scope.symbols[n.name]?.isSignal = true;
      case t.Element():
        _expressions(expressionsOf(n), scope);
        _visitAll(n.children, scope);
      case t.Template():
        _expressions(expressionsOf(n), scope);
        final inner = _Scope(scope);
        for (final v in n.variables) {
          inner.declare(v.name);
        }
        _nodes(n.children, inner);
      case t.ForLoopBlock():
        _expressions([n.expression], scope);
        final inner = _Scope(scope)..declare(n.item.name);
        for (final v in n.contextVariables) {
          inner.declare(v.name);
        }
        if (n.trackBy case final trackBy?) _expressions([trackBy], inner);
        _nodes(n.children, inner);
        if (n.empty case final empty?) _nodes(empty.children, _Scope(scope));
      case t.IfBlockBranch():
        _expressions(expressionsOf(n), scope);
        final inner = _Scope(scope);
        if (n.expressionAlias case final alias?) {
          final value = n.expression == null ? null : _unwrap(n.expression!);
          inner.symbols[alias.name] = _Symbol(isSignal: value is e.PropertyRead && _isSignal(value, scope));
        }
        _nodes(n.children, inner);
      case t.BoundaryErrorBlock():
        final inner = _Scope(scope);
        for (final v in n.contextVariables) {
          inner.declare(v.name);
        }
        _expressions(expressionsOf(n), inner);
        _nodes(n.children, inner);
      case t.IfBlock() || t.SwitchBlock():
        _expressions(expressionsOf(n), scope);
        _visitAll(childNodesOf(n), scope);
      case t.BoundaryBlock():
        _nodes(n.children, _Scope(scope));
        _visitAll(n.errorBlocks, scope);
      case t.DeferredBlock():
        _expressions(expressionsOf(n), scope);
        _nodes(n.children, _Scope(scope));
        _visitAll([
          if (n.placeholder case final x?) x,
          if (n.loading case final x?) x,
          if (n.error case final x?) x,
        ], scope);
      case t.Icu():
        _expressions([for (final v in n.vars.values) v.value], scope);
        for (final p in n.placeholders.values) {
          _node(p, scope);
        }
      default:
        _expressions(expressionsOf(n), scope);
        final children = childNodesOf(n);
        if (children.isNotEmpty) _nodes(children, _Scope(scope));
    }
  }

  void _expressions(List<e.AST> roots, _Scope scope) {
    for (final root in roots) {
      walkExpression(root, (ast) {
        if (ast is e.PropertyRead && ast.receiver is e.ImplicitReceiver && ast.receiver is! e.ThisReceiver) {
          scope.lookup(ast.name)?.used = true;
        }
        _checkExpression(ast, scope);
      });
    }
  }

  static e.AST _unwrap(e.AST ast) => ast is e.ASTWithSource ? ast.ast : ast;

  // ----- checks of nodes -----------------------------------------------------

  void _check(t.Node n, _Scope scope) {
    for (final a in attributeNodesOf(n)) {
      switch (a) {
        case t.BoundEvent():
          _invalidBananaInBox(a);
          _uninvokedFunction(a, scope);
        case t.BoundAttribute():
          _suffixNotSupported(a);
          _numericCssProperty(a);
          if (a.name == 'ngSkipHydration') {
            _report(ExtendedDiagnostic.skipHydrationNotStatic, a.sourceSpan,
                'ngSkipHydration should not be used as a binding');
          }
        case t.TextAttribute():
          _textAttribute(a);
        default:
          break;
      }
    }
    switch (n) {
      case t.Element():
        _uninvokedSignals(n, n.inputs, scope);
        _contentProjection(n);
      case t.Template():
        if (n.templateAttrs.isNotEmpty) _structuralDirective(n);
        // The bindings of the element of an inline template are its own.
        final inline = n.templateAttrs.isNotEmpty;
        _uninvokedSignals(n, [...(inline ? const [] : n.inputs), ...n.templateAttrs.whereType<t.BoundAttribute>()], scope);
      case t.IfBlockBranch(:final expression?):
        _uninvokedSignalCondition(expression, scope);
      case t.SwitchBlock(:final expression):
        _uninvokedSignalCondition(expression, scope);
      case t.ForLoopBlock(:final trackBy?):
        final track = _unwrap(trackBy);
        if (track is e.PropertyRead && _isMethod(track, scope)) {
          _report(ExtendedDiagnostic.uninvokedTrackFunction, n.startSourceSpan,
              "The track function in the @for block should be invoked: ${track.name}(/* arguments */)");
        }
      case t.DeferredBlock():
        _deferTriggers(n);
      default:
        break;
    }
  }

  void _invalidBananaInBox(t.BoundEvent event) {
    final name = event.name;
    if (!name.startsWith('[') || !name.endsWith(']')) return;
    final bound = event.sourceSpan.toString();
    final expected = bound.replaceFirst('($name)', '[(${name.substring(1, name.length - 1)})]');
    _report(ExtendedDiagnostic.invalidBananaInBox, event.sourceSpan,
        "In the two-way binding syntax the parentheses should be inside the brackets, ex. '$expected'");
  }

  void _uninvokedFunction(t.BoundEvent event, _Scope scope) {
    if (event.type != e.ParsedEventType.Regular && event.type != e.ParsedEventType.LegacyAnimation) return;
    final handler = _unwrap(event.handler);
    final results = switch (handler) {
      e.Chain(:final expressions) => expressions,
      e.Conditional(:final trueExp, :final falseExp) => [trueExp, falseExp],
      _ => [handler],
    };
    for (final result in results) {
      if (result is e.ArrowFunction) {
        _report(ExtendedDiagnostic.uninvokedFunctionInEventBinding, event.sourceSpan,
            'Arrow function will not be invoked in this event listener. Did you intend to call a method?');
      } else if (result is e.PropertyRead && _isMethod(result, scope)) {
        _report(ExtendedDiagnostic.uninvokedFunctionInEventBinding, event.sourceSpan,
            'Function in event binding should be invoked: ${result.name}()');
      }
    }
  }

  void _suffixNotSupported(t.BoundAttribute a) {
    const suffixes = ['px', '%', 'em'];
    if (a.type != e.BindingType.Attribute || !suffixes.any((s) => a.name.endsWith('.$s'))) return;
    _report(ExtendedDiagnostic.suffixNotSupported, a.keySpan,
        "The ${suffixes.map((s) => "'.$s'").join(', ')} suffixes are only supported on style bindings");
  }

  void _numericCssProperty(t.BoundAttribute a) {
    if (a.type != e.BindingType.Style || (a.unit ?? '').isNotEmpty) return;
    final property =
        a.name.replaceAllMapped(RegExp('[a-z][A-Z]'), (m) => '${m[0]![0]}-${m[0]![1]}').toLowerCase();
    if (!_cssLengthProperties.contains(property)) return;
    final value = _numericValue(_unwrap(a.value));
    if (value == null || value == 0) return;
    _report(
        ExtendedDiagnostic.numericCssPropertyRequiresUnit,
        a.keySpan,
        "Binding a number to the CSS property '${a.name}' will have no effect. CSS requires units for length values. "
        'For example, use [style.${a.name}.px]="$value" or [style.${a.name}]="\'${value}px\'" instead.');
  }

  static num? _numericValue(e.AST ast) {
    if (ast is e.Unary && (ast.operator == '-' || ast.operator == '+')) {
      final value = _numericValue(ast.expr);
      return value != null && ast.operator == '-' ? -value : value;
    }
    if (ast is! e.LiteralPrimitive) return null;
    return switch (ast.value) {
      final num value => value,
      final String value => num.tryParse(value.trim()),
      _ => null,
    };
  }

  void _textAttribute(t.TextAttribute a) {
    final name = a.name;
    if (name == 'ngSkipHydration' && a.value.isNotEmpty && a.value != 'true') {
      _report(
          ExtendedDiagnostic.skipHydrationNotStatic,
          a.sourceSpan,
          'ngSkipHydration only accepts "true" or "" as value or no value at all. '
          'For example \'ngSkipHydration="true"\' or \'ngSkipHydration\'');
    }
    if (name.startsWith('attr.')) {
      final example = a.value.isEmpty ? '' : ' For example, ${name.substring(5)}="${a.value}".';
      _report(ExtendedDiagnostic.textAttributeNotBinding, a.sourceSpan,
          "Static attributes should be written without the 'attr.' prefix.$example");
    } else if (name.startsWith('style.') || name.startsWith('class.')) {
      final value = a.value == 'true' || a.value == 'false' ? a.value : "'${a.value}'";
      final example = a.value.isEmpty ? '' : " For example, '[$name]=\"$value\"'.";
      _report(ExtendedDiagnostic.textAttributeNotBinding, a.sourceSpan,
          'Attribute, style, and class bindings should be enclosed with square braces.$example');
    }
  }

  void _structuralDirective(t.Template n) {
    // The first attribute names the directive. The others bind its inputs:
    // Angular, which looks at all of them, takes the `ngForTemplate` of
    // `*ngFor="let x of xs; template: t"` for a missing directive.
    final first = n.templateAttrs.first;
    final (name, span) = switch (first) {
      t.TextAttribute(:final name, :final keySpan, :final sourceSpan) => (name, keySpan ?? sourceSpan),
      t.BoundAttribute(:final name, :final keySpan) => (name, keySpan),
      _ => (null, null),
    };
    if (name == null || span == null) return;

    if (name == 'ngFor' && n.variables.isEmpty) {
      _report(ExtendedDiagnostic.missingNgForOfLet, first.sourceSpan,
          'Your ngFor is missing a value. Did you forget to add the `let` keyword?');
    }

    final directives = context.directivesOf(n);
    final controlFlow = _controlFlowDirectives[name];
    if (controlFlow != null && directives.isEmpty) {
      final (directive, builtIn) = controlFlow;
      _report(
          ExtendedDiagnostic.missingControlFlowDirective,
          span,
          'The `*$name` directive was used in the template, but the `$directive` directive was not imported. '
          "Use Angular's built-in control flow $builtIn or make sure that the `$directive` directive is included in "
          'the `@Component.imports` of this component.');
    }
    if (controlFlow == null && !directives.any((d) => d.selector?.contains('[$name]') ?? false)) {
      _report(
          ExtendedDiagnostic.missingStructuralDirective,
          span,
          'A structural directive `$name` was used in the template without a corresponding import in the '
          'component. Make sure that the directive is included in the `@Component.imports` of this component.');
    }
  }

  // ----- signals and functions read without being called -----------------------

  /// Whether [read] gives a signal, as far as the declarations tell: the
  /// build has no types of expressions.
  bool _isSignal(e.PropertyRead read, _Scope scope) {
    if (read.receiver is! e.ImplicitReceiver) return false;
    if (read.receiver is! e.ThisReceiver) {
      if (scope.lookup(read.name) case final symbol?) return symbol.isSignal;
    }
    return context.component.signalMembers.contains(read.name);
  }

  bool _isMethod(e.PropertyRead read, _Scope scope) =>
      read.receiver is e.ImplicitReceiver &&
      (read.receiver is e.ThisReceiver || scope.lookup(read.name) == null) &&
      context.component.instanceMethods.containsKey(read.name);

  /// Reports [read] if it is a signal, or a member of a signal that is not a
  /// member of its value.
  void _uninvokedSignal(e.PropertyRead read, _Scope scope) {
    var signal = read;
    if (!_isSignal(read, scope)) {
      final receiver = read.receiver;
      if (!_signalMembers.contains(read.name) || receiver is! e.PropertyRead || !_isSignal(receiver, scope)) return;
      signal = receiver;
    }
    _reportAt(ExtendedDiagnostic.interpolatedSignalNotInvoked, signal.nameSpan.start, signal.nameSpan.end,
        '${signal.name} is a function and should be invoked: ${signal.name}()');
  }

  void _uninvokedSignalCondition(e.AST expression, _Scope scope) {
    var ast = _unwrap(expression);
    if (ast is e.PrefixNot) ast = ast.expression;
    if (ast is e.PropertyRead) _uninvokedSignal(ast, scope);
  }

  void _uninvokedSignals(t.Node node, List<t.BoundAttribute> inputs, _Scope scope) {
    List<DirectiveMeta>? directives;
    for (final input in inputs) {
      if (input.type == e.BindingType.TwoWay) continue;
      final reads = _propertyReads(_unwrap(input.value)).toList();
      if (reads.isEmpty) continue;
      // A directive may take the signal itself.
      directives ??= context.directivesOf(node);
      if (directives.any((d) => d.inputByBinding(input.name) != null)) continue;
      for (final read in reads) {
        _uninvokedSignal(read, scope);
      }
    }
  }

  static Iterable<e.PropertyRead> _propertyReads(e.AST ast) sync* {
    switch (ast) {
      case e.PrefixNot(expression: final e.PropertyRead read):
        yield read;
      case e.PropertyRead():
        yield ast;
      case e.Conditional():
        yield* _propertyReads(ast.condition);
        yield* _propertyReads(ast.trueExp);
        yield* _propertyReads(ast.falseExp);
      case e.ParenthesizedExpression():
        yield* _propertyReads(ast.expression);
      case e.NonNullAssert():
        yield* _propertyReads(ast.expression);
      default:
        break;
    }
  }

  // ----- checks of expressions -------------------------------------------------

  void _checkExpression(e.AST ast, _Scope scope) {
    if (ast is e.Interpolation) {
      for (final item in ast.expressions) {
        final read = item is e.PrefixNot ? item.expression : item;
        if (read is! e.PropertyRead) continue;
        if (_isMethod(read, scope)) {
          _reportAt(ExtendedDiagnostic.uninvokedFunctionInTextInterpolation, read.nameSpan.start, read.nameSpan.end,
              'Function in text interpolation should be invoked: ${read.name}()');
        } else {
          _uninvokedSignal(read, scope);
        }
      }
      // `Unary` is a `Binary` without an operation.
    } else if (ast is e.Binary && ast is! e.Unary && (ast.operation == '&&' || ast.operation == '||')) {
      bool nullish(e.AST side) => side is e.Binary && side is! e.Unary && side.operation == '??';
      if (nullish(ast.left) || nullish(ast.right)) {
        _reportAt(ExtendedDiagnostic.unparenthesizedNullishCoalescing, ast.sourceSpan.start, ast.sourceSpan.end,
            "Parentheses are required to disambiguate precedence when mixing '??' with '&&' and '||'");
      }
    }
  }

  // ----- content projection (compiler/src/typecheck/ops/content_projection.ts) -----

  void _contentProjection(t.Element element) {
    if (!_enabled(ExtendedDiagnostic.controlFlowPreventingContentProjection)) return;
    final roots = <(t.BlockNode, List<t.Node>)>[];
    void add(t.BlockNode block, List<t.Node> children) {
      if (_hasSeveralRoots(children)) roots.add((block, children));
    }

    for (final child in element.children) {
      switch (child) {
        case t.ForLoopBlock(:final children, :final empty):
          add(child, children);
          if (empty != null) add(empty, empty.children);
        case t.IfBlock(:final branches):
          for (final b in branches) {
            add(b, b.children);
          }
        case t.SwitchBlock(:final groups):
          for (final g in groups) {
            add(g, g.children);
          }
        // `@error` blocks do not copy the tag name and attributes of their root.
        case t.BoundaryBlock(:final children):
          add(child, children);
        default:
          break;
      }
    }
    if (roots.isEmpty) return;
    final component = context.directivesOf(element).where((d) => d.isComponent).firstOrNull;
    if (component == null) return;
    final matcher = SelectorMatcher<String>();
    for (final selector in context.contentSelectorsOf(component)) {
      if (selector != '*') matcher.addSelectables(CssSelector.parse(selector, angularDart: component.isCompat), selector);
    }
    for (final (block, children) in roots) {
      final name = block.nameSpan.toString().trim();
      for (final child in children) {
        final span = switch (child) {
          t.Element(:final startSourceSpan) || t.Template(:final startSourceSpan) => startSourceSpan,
          _ => null,
        };
        if (span == null) continue;
        matcher.match(createCssSelectorFromNode(child), (_, slot) {
          context.report(
              ExtendedDiagnostic.controlFlowPreventingContentProjection,
              span.start.offset,
              span.end.offset,
              [
                'Node matches the "$slot" slot of the "${component.name}" component, but will not be projected into '
                    'the specific slot because the surrounding $name has more than one node at its root. To project '
                    'the node in the right slot, you can:\n',
                '1. Wrap the content of the $name block in an <ng-container ngProjectAs="$slot"> to explicitly target '
                    'the "$slot" slot. Use this when all nodes in the block should be projected into the same slot.',
                '2. Split the content of the $name block across multiple $name blocks such that each one only has a '
                    'single projectable node at its root. Use this when nodes in the block target different slots.',
                '3. Remove all content from the $name block, except for the node being projected.',
                if (context.preserveWhitespaces)
                  'Note: the host component has `preserveWhitespaces: true` which may cause whitespace to affect '
                      'content projection.',
                '',
                'This check can be disabled using the `extendedDiagnostics.checks.'
                    'controlFlowPreventingContentProjection = "suppress"` option of ngx.json.',
              ].join('\n'));
        });
      }
    }
  }

  bool _hasSeveralRoots(List<t.Node> children) {
    if (children.length < 2) return false;
    var roots = 0;
    for (final child in children) {
      // They do not render anything.
      if (child is t.LetDeclaration) continue;
      if (child is t.Text && !context.preserveWhitespaces && child.value.trim().isEmpty) continue;
      if (++roots > 1) return true;
    }
    return false;
  }

  // ----- @defer triggers -------------------------------------------------------

  void _deferTriggers(t.DeferredBlock block) {
    const check = ExtendedDiagnostic.deferTriggerMisconfiguration;
    final mains = block.triggers.values.toList();
    final prefetches = block.prefetchTriggers.values.toList();

    if (mains.any((t0) => t0 is t.ImmediateDeferredTrigger)) {
      if (mains.length > 1) {
        _report(check, block.sourceSpan, "The 'immediate' trigger makes additional triggers redundant.");
      }
      if (prefetches.isNotEmpty) {
        _report(check, block.sourceSpan, "Prefetch triggers have no effect because 'immediate' executes earlier.");
      }
    }
    if (mains.isEmpty && prefetches.isNotEmpty) {
      _report(
          check,
          block.sourceSpan,
          "Define a main trigger when using 'prefetch' triggers. Without an explicit main trigger, @defer defaults to "
          "'idle' and prefetch may have no effect.");
    }
    if (mains.length != 1) return;
    final main = mains.single;
    for (final pre in prefetches) {
      void timed(num? mainValue, num? preValue, String mainText, String preText) {
        final untimed = mainValue == null && preValue == null;
        if (!untimed && !(mainValue != null && preValue != null && preValue >= mainValue)) return;
        _report(
            check,
            pre.sourceSpan,
            "The Prefetch '$preText' is not scheduled before the main '$mainText', so it won't run prior to rendering. "
            'Lower the prefetch timing or remove it.');
      }

      String idle(t.IdleDeferredTrigger trigger) => trigger.timeout == null ? 'idle' : 'idle(${trigger.timeout}ms)';
      final String? same = switch ((main, pre)) {
        (final t.HoverDeferredTrigger a, final t.HoverDeferredTrigger b) when a.reference == b.reference => 'hover',
        (final t.InteractionDeferredTrigger a, final t.InteractionDeferredTrigger b) when a.reference == b.reference =>
          'interaction',
        (final t.ViewportDeferredTrigger a, final t.ViewportDeferredTrigger b)
            when a.reference == b.reference && _sameLiterals(a.options, b.options) =>
          'viewport',
        // Different expressions may become true at different times.
        (final t.BoundDeferredTrigger a, final t.BoundDeferredTrigger b)
            when _source(a) != null && _source(a) == _source(b) =>
          'when',
        (t.ImmediateDeferredTrigger(), t.ImmediateDeferredTrigger()) => 'immediate',
        (t.NeverDeferredTrigger(), t.NeverDeferredTrigger()) => 'never',
        _ => null,
      };
      if (main is t.TimerDeferredTrigger && pre is t.TimerDeferredTrigger) {
        timed(main.delay, pre.delay, 'timer(${main.delay}ms)', 'timer(${pre.delay}ms)');
      } else if (main is t.IdleDeferredTrigger && pre is t.IdleDeferredTrigger) {
        timed(main.timeout, pre.timeout, idle(main), idle(pre));
      } else if (same != null) {
        _report(check, pre.sourceSpan,
            "Prefetch '$same' matches the main trigger and provides no benefit. Remove the prefetch modifier.");
      }
    }
  }

  static String? _source(t.BoundDeferredTrigger trigger) {
    final value = trigger.value;
    return value is e.ASTWithSource ? value.source?.trim() : null;
  }

  static bool _sameLiterals(e.LiteralMap? a, e.LiteralMap? b) {
    Map<String, Object?> entries(e.LiteralMap? map) => {
          for (var i = 0; i < (map?.keys.length ?? 0); i++)
            if (map!.keys[i] case e.LiteralMapPropertyKey(:final key))
              key: switch (map.values[i]) {
                e.LiteralPrimitive(:final value) => value,
                _ => null,
              },
        };
    final first = entries(a);
    final second = entries(b);
    return first.length == second.length &&
        first.entries.every((x) => second.containsKey(x.key) && second[x.key] == x.value);
  }
}
