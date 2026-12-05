// Port of angular/packages/language-service/src/quick_info.ts and
// quick_info_built_ins.ts.
//
// Angular asks TypeScript for quick info at the type-check-block location
// of a symbol; ngx renders the equivalent display text from the declaration
// model (`(kind) Class.member: Type` plus the doc comment) as markdown.
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/parse_util.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'ls_utils.dart';
import 'symbols.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

/// Display kinds (Angular's `DisplayInfoKind`).
abstract final class DisplayKind {
  static const attribute = 'attribute';
  static const block = 'block';
  static const trigger = 'trigger';
  static const component = 'component';
  static const element = 'element';
  static const event = 'event';
  static const reference = 'reference';
  static const variable = 'variable';
  static const pipe = 'pipe';
  static const property = 'property';
  static const method = 'method';
  static const template = 'template';
  static const keyword = 'keyword';
  static const let = 'let';
  static const directive = 'directive';
}

class _QuickInfo {
  _QuickInfo(this.signature, this.start, this.end, {this.documentation, this.links = const []});
  final String signature;
  final int start;
  final int end;
  final String? documentation;
  final List<String> links;
}

/// Quick info at template offset [position] of [a].
LsHover? getQuickInfo(ComponentAnalysis a, int position) {
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return null;
  final ctx = target.context;
  final node = ctx.kind == TargetNodeKind.twoWayBindingContext ? ctx.nodes[0] : ctx.node;
  final info = _QuickInfoBuilder(a, node, target).get();
  if (info == null) return null;
  final b = StringBuffer('```dart\n${info.signature}\n```');
  if (info.documentation case final doc? when doc.isNotEmpty) b.write('\n\n$doc');
  for (final link in info.links) {
    b.write('\n\n*@see* $link');
  }
  return LsHover(b.toString(), a.range(info.start, info.end));
}

class _QuickInfoBuilder {
  _QuickInfoBuilder(this.a, this.node, this.target);
  final ComponentAnalysis a;
  final Object node;
  final TemplateTarget target;

  TemplateTypes get types => a.types;
  Object? get parent => target.parent;

  ({int start, int end}) get _span => textSpanOfNode(node);

  _QuickInfo _make(String name, String kind, {String? type, String? container, String? doc}) {
    final s = _span;
    final qualified = container == null ? name : '$container.$name';
    return _QuickInfo('($kind) $qualified${type == null ? '' : ': $type'}', s.start, s.end, documentation: doc);
  }

  _QuickInfo? get() {
    final n = node;
    if (n is t.DeferredTrigger) return quickInfoForBuiltIn(n, target.position);
    if (n is t.DeferredBlock ||
        n is t.DeferredBlockError ||
        n is t.DeferredBlockLoading ||
        n is t.DeferredBlockPlaceholder ||
        n is t.ForLoopBlock ||
        n is t.ForLoopBlockEmpty ||
        n is t.IfBlock ||
        n is t.IfBlockBranch ||
        n is t.SwitchBlock ||
        n is t.SwitchBlockCase ||
        n is t.SwitchBlockCaseGroup) {
      return quickInfoForBuiltIn(n, target.position);
    }
    if (n is e.ImplicitReceiver) return null;

    if (_isDollarAny(n)) return _dollarAny(n as e.Call);
    final p = parent;
    if (p != null && _isDollarAny(p) && identical((p as e.Call).receiver, n)) return _dollarAny(p);

    final host = p is t.Element || p is t.Template ? p as t.Node : null;
    final symbol = types.symbolOf(n, host: host);
    if (symbol == null) return null;
    return _forSymbol(symbol);
  }

  static bool _isDollarAny(Object node) =>
      node is e.Call &&
      node.receiver is e.PropertyRead &&
      (node.receiver as e.PropertyRead).receiver is e.ImplicitReceiver &&
      (node.receiver as e.PropertyRead).name == r'$any' &&
      node.args.length == 1;

  _QuickInfo _dollarAny(e.Call call) {
    final s = textSpanOfNode(call.receiver);
    return _QuickInfo(r'(method) $any: dynamic', s.start, s.end,
        documentation: 'function to cast an expression to the `dynamic` type');
  }

  _QuickInfo? _forSymbol(TemplateSymbol symbol) {
    switch (symbol) {
      case InputBindingSymbol():
        return _binding(symbol.targets, DisplayKind.property);
      case OutputBindingSymbol():
        return _binding(symbol.targets, DisplayKind.event);
      case TemplateNodeSymbol():
        final s = _span;
        return _QuickInfo('(template) ng-template', s.start, s.end,
            documentation: 'The `<ng-template>` is an Angular element for rendering HTML. It is never displayed directly.');
      case ElementSymbol():
        final matches = directiveMatchesForElementTag(symbol.element, symbol.directives, (d) => d.selector);
        if (matches.isNotEmpty) return _directive(matches.first);
        return _make(symbol.element.name, DisplayKind.element, type: types.elementHandleType.display);
      case VariableSymbol():
        return _make(symbol.variable.name, DisplayKind.variable, type: symbol.type.display);
      case LetSymbol():
        return _make(symbol.declaration.name, DisplayKind.let, type: symbol.type.display);
      case ReferenceSymbol():
        return _make(symbol.reference.name, DisplayKind.reference,
            type: symbol.type.display, doc: _classDoc(symbol.type));
      case DomBindingSymbol():
        final n = node;
        if (n is! t.TextAttribute && n is! t.BoundAttribute) return null;
        final name = n is t.TextAttribute ? n.name : (n as t.BoundAttribute).name;
        final matches = directiveMatchesForAttribute(name, symbol.host, types.directivesOfHost(symbol.host), (d) => d.selector);
        return matches.isEmpty ? null : _directive(matches.first);
      case DirectiveSymbol():
        return _directive(symbol.directive);
      case PipeSymbol():
        final transform = symbol.transform;
        final pipe = symbol.pipe;
        if (transform != null) {
          final s = _span;
          return _QuickInfo(_withKind(transform.signature, DisplayKind.pipe), s.start, s.end,
              documentation: docCommentText(transform.docComment) ?? docCommentText(pipe?.meta.classInfo.docComment));
        }
        if (pipe == null) return null;
        return _make(pipe.meta.name, DisplayKind.pipe);
      case MemberSymbol():
        final s = _span;
        final member = symbol.member;
        return _QuickInfo(member.signature, s.start, s.end, documentation: docCommentText(member.docComment));
      case ExpressionSymbol():
        final ast = symbol.ast;
        if (ast is e.PropertyRead && ast.name == r'$event' && ast.receiver is e.ImplicitReceiver) {
          return _make(r'$event', 'parameter', type: symbol.type.display);
        }
        return null;
    }
  }

  _QuickInfo? _binding(List<BindingTarget> targets, String kind) {
    if (targets.isEmpty) return null;
    final first = targets.first;
    final member = first.member;
    final s = _span;
    if (member == null) {
      return _QuickInfo('($kind) ${first.directive.name}.${first.classPropertyName}: ${first.type.display}', s.start, s.end);
    }
    return _QuickInfo(_withKind(member.signature, kind), s.start, s.end, documentation: docCommentText(member.docComment));
  }

  _QuickInfo _directive(ScopeDirective d) {
    final kind = d.isComponent ? DisplayKind.component : DisplayKind.directive;
    final s = _span;
    return _QuickInfo('($kind) ${d.name}', s.start, s.end, documentation: docCommentText(d.meta.classInfo.docComment));
  }

  String? _classDoc(DType type) {
    if (type is InterfaceType) return docCommentText(type.element.info.docComment);
    return null;
  }

  /// Replaces the leading `(kind)` of a signature (Angular's
  /// `updateQuickInfoKind`).
  static String _withKind(String signature, String kind) {
    if (signature.startsWith('(')) {
      final close = signature.indexOf(')');
      if (close > 0) return '($kind)${signature.substring(close + 1)}';
    }
    return '($kind) $signature';
  }
}

// ---------------------------------------------------------------------------
// quick_info_built_ins.ts
// ---------------------------------------------------------------------------

class _BuiltIn {
  const _BuiltIn(this.doc, this.links, this.kind);
  final String doc;
  final List<String> links;
  final String kind;
}

const String _triggerPreamble = 'A trigger to start loading the defer content after ';

const Map<String, _BuiltIn> builtInNamesToDoc = {
  '@defer': _BuiltIn(
      'A type of block that can be used to defer load the JavaScript for components, directives and pipes used inside a component template.',
      ['[Reference](https://angular.dev/guide/templates/defer#defer)'],
      DisplayKind.block),
  '@placeholder': _BuiltIn('A block for content shown prior to defer loading (Optional)',
      ['[Reference](https://angular.dev/guide/templates/defer#placeholder)'], DisplayKind.block),
  '@error': _BuiltIn('A block for content shown when defer loading errors occur (Optional)',
      ['[Reference](https://angular.dev/guide/templates/defer#error)'], DisplayKind.block),
  '@loading': _BuiltIn('A block for content shown during defer loading (Optional)',
      ['[Reference](https://angular.dev/guide/templates/defer#loading)'], DisplayKind.block),
  '@empty': _BuiltIn(
      'A block to display when the for loop variable is empty.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#providing-a-fallback-for-for-blocks-with-the-empty-block)'],
      DisplayKind.block),
  'track': _BuiltIn('Keyword to control how the for loop compares items in the list to compute updates.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#why-is-track-in-for-blocks-important)'], DisplayKind.keyword),
  'idle': _BuiltIn('${_triggerPreamble}the browser reports idle state. Accepts an optional timeout.',
      ['[Reference](https://angular.dev/guide/templates/defer#on-idle)'], DisplayKind.trigger),
  'immediate': _BuiltIn('${_triggerPreamble}the page finishes rendering.',
      ['[Reference](https://angular.dev/guide/templates/defer#on-immediate)'], DisplayKind.trigger),
  'hover': _BuiltIn('${_triggerPreamble}the element has been hovered.',
      ['[Reference](https://angular.dev/guide/templates/defer#on-hover)'], DisplayKind.trigger),
  'timer': _BuiltIn('${_triggerPreamble}a specific timeout.',
      ['[Reference](https://angular.dev/guide/templates/defer#on-timer)'], DisplayKind.trigger),
  'interaction': _BuiltIn('${_triggerPreamble}the element is clicked, touched, or focused.',
      ['[Reference](https://angular.dev/guide/templates/defer#on-interaction)'], DisplayKind.trigger),
  'viewport': _BuiltIn('${_triggerPreamble}the element enters the viewport.',
      ['[Reference](https://angular.dev/guide/templates/defer#on-viewport)'], DisplayKind.trigger),
  'prefetch': _BuiltIn(
      'Keyword that indicates that the trigger configures when prefetching the defer block contents should start. You can use `on` and `when` conditions as prefetch triggers.',
      ['[Reference](https://angular.dev/guide/templates/defer#prefetching)'],
      DisplayKind.keyword),
  'hydrate': _BuiltIn(
      "Keyword that indicates when the block's content will be hydrated. You can use `on` and `when` conditions as hydration triggers, or `hydrate never` to disable hydration for this block.",
      ['[Reference](https://angular.dev/guide/incremental-hydration)'],
      DisplayKind.keyword),
  'when': _BuiltIn(
      'Keyword that starts the expression-based trigger section. Should be followed by an expression that returns a boolean.',
      ['[Reference](https://angular.dev/guide/templates/defer#triggers)'],
      DisplayKind.keyword),
  'on': _BuiltIn(
      'Keyword that starts the event-based trigger section. Should be followed by one of the built-in triggers.',
      ['[Reference](https://angular.dev/guide/templates/defer#triggers)'],
      DisplayKind.keyword),
  // Control-flow blocks (Angular shows TypeScript's info for these; ngx
  // documents them like the defer blocks).
  '@if': _BuiltIn('Conditionally renders its content when the expression is truthy.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#conditionally-display-content-with-if-else-if-and-else)'],
      DisplayKind.block),
  '@else': _BuiltIn('Content rendered when no preceding `@if`/`@else if` condition holds.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#conditionally-display-content-with-if-else-if-and-else)'],
      DisplayKind.block),
  '@else if': _BuiltIn('Conditionally renders its content when the previous conditions are falsy and this one is truthy.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#conditionally-display-content-with-if-else-if-and-else)'],
      DisplayKind.block),
  '@for': _BuiltIn('Renders its content for each item of an iterable.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#repeat-content-with-the-for-block)'], DisplayKind.block),
  '@switch': _BuiltIn('Renders the `@case` matching the value of the expression.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#conditionally-display-content-with-the-switch-block)'],
      DisplayKind.block),
  '@case': _BuiltIn('Content rendered when the `@switch` value equals the case expression.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#conditionally-display-content-with-the-switch-block)'],
      DisplayKind.block),
  '@default': _BuiltIn('Content rendered when no `@case` of the `@switch` matches.',
      ['[Reference](https://angular.dev/guide/templates/control-flow#conditionally-display-content-with-the-switch-block)'],
      DisplayKind.block),
};

/// Quick info of a built-in block or trigger keyword (Angular's
/// `createQuickInfoForBuiltIn`).
_QuickInfo? quickInfoForBuiltIn(Object node, int position) {
  ParseSourceSpan? partSpan;
  if (node is t.DeferredTrigger) {
    final prefetch = node.prefetchSpan;
    final hydrate = node.hydrateSpan;
    final whenOrOn = node.whenOrOnSourceSpan;
    final name = node.nameSpan;
    if (prefetch != null && isWithin(position, prefetch)) {
      partSpan = prefetch;
    } else if (hydrate != null && isWithin(position, hydrate)) {
      partSpan = hydrate;
    } else if (whenOrOn != null && isWithin(position, whenOrOn)) {
      partSpan = whenOrOn;
    } else if (name != null && isWithin(position, name)) {
      partSpan = name;
    } else {
      return null;
    }
  } else if (node is t.DeferredBlock ||
      node is t.DeferredBlockError ||
      node is t.DeferredBlockLoading ||
      node is t.DeferredBlockPlaceholder) {
    partSpan = (node as t.BlockNode).nameSpan;
  } else if (node is t.ForLoopBlockEmpty && isWithin(position, node.nameSpan)) {
    partSpan = node.nameSpan;
  } else if (node is t.ForLoopBlock) {
    final track = node.trackKeywordSpan;
    if (track != null && isWithin(position, track)) {
      partSpan = track;
    } else if (isWithin(position, node.nameSpan)) {
      partSpan = node.nameSpan;
    } else {
      return null;
    }
  } else if (node is t.BlockNode && isWithin(position, node.nameSpan)) {
    partSpan = node.nameSpan;
  } else {
    return null;
  }
  final text = partSpan.toString().trim();
  final partName = text.replaceAll(RegExp(r'\s+'), ' ');
  final info = builtInNamesToDoc[partName];
  if (info == null) return null;
  final start = partSpan.start.offset + (partSpan.toString().length - partSpan.toString().trimLeft().length);
  return _QuickInfo('(${info.kind}) $partName', start, start + text.length,
      documentation: info.doc, links: info.links);
}
