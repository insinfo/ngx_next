// Port of angular/packages/language-service/src/completions.ts and
// attribute_completions.ts.
//
// Completion kinds handled (in Angular's dispatch order):
//  * property expressions: component members and template locals for
//    implicit receivers, members of the receiver's static type otherwise;
//  * element tags: DOM schema elements and component/directive selectors in
//    scope, plus importable ones (with auto-import edits);
//  * element attributes: inputs/outputs of present directives, attributes of
//    potential and structural directives, DOM properties and events;
//  * pipes in scope;
//  * `@` blocks, and (ngx extension) the parameters of block headers
//    (`track`, `let $index`, defer triggers, `as`, `minimum`/`after`);
//  * `@let` values.
//
// Snippets are always produced where Angular produces them when the client
// supports snippets (the API reports this with `insertTextIsSnippet`).
library;

import '../compiler/directive_matching.dart';
import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/ngx/metadata.dart';
import '../compiler/render3/r3_ast.dart' as t;
import '../compiler/render3/t2_api.dart' as t2;
import '../compiler/schema/dom_element_schema_registry.dart';
import 'api.dart';
import 'imports.dart';
import 'ls_utils.dart';
import 'symbols.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

final DomElementSchemaRegistry domSchema = DomElementSchemaRegistry();

/// Angular's `AsciiSortPriority`.
abstract final class SortPriority {
  static const first = '!';
  static const second = '"';
}

const List<String> blocksWithParens = ['if', 'else if', 'for', 'switch', 'case', 'defer'];
const List<String> blocksWithoutParens = ['else', 'empty', 'placeholder', 'error', 'loading', 'default', 'boundary'];

String buildBlockSnippet(String blockName, bool withParens) {
  if (blockName == 'for') return '$blockName (\${1:item} of \${2:items}; track \${3:\\\$index}) {\$4}';
  if (withParens) return '$blockName (\$1) {\$2}';
  return '$blockName {\$1}';
}

String _buildSnippet(String text) => '${text.replaceAll(r'$', r'\$')}="\$1"';

/// A directive, component or pipe that is in scope or can be imported.
class PotentialDirective {
  PotentialDirective(this.meta, {required this.isInScope});
  final DirectiveMeta meta;
  final bool isInScope;
  String? get selector => meta.selector;
  String get name => meta.name;
  String get key => '${meta.library.uri}#${meta.name}';
}

/// Directives in scope of [a] followed by importable ones (Angular's
/// `getPotentialTemplateDirectives`).
List<PotentialDirective> potentialDirectives(ComponentAnalysis a) =>
    a.project.cached(('potentialDirectives', a), () {
      final out = <PotentialDirective>[];
      final seen = <String>{};
      for (final d in a.scope.directives) {
        final p = PotentialDirective(d.meta, isInScope: true);
        if (seen.add(p.key)) out.add(p);
      }
      final all = a.project.cached(('potentialDeclarations', a.library.path), () => a.project.potentialDeclarations(a.library));
      for (final d in all.directives) {
        final p = PotentialDirective(d, isInScope: false);
        if (seen.add(p.key)) out.add(p);
      }
      return out;
    });

/// Completions at template offset [position] of [a].
List<LsCompletionItem> getTemplateCompletions(ComponentAnalysis a, int position) {
  final header = _blockHeaderCompletions(a, position);
  if (header != null) return header;
  final target = getTargetAtPosition(a.nodes, position);
  if (target == null) return const [];
  final ctx = target.context;
  final node = ctx.kind == TargetNodeKind.twoWayBindingContext ? ctx.nodes[0] : ctx.node;
  return _CompletionBuilder(a, node, target).get();
}

enum _NodeContext { none, elementTag, elementAttributeKey, elementAttributeValue, eventValue, twoWayBinding }

_NodeContext _nodeContextFromTarget(TargetContext target) {
  switch (target.kind) {
    case TargetNodeKind.elementInTagContext:
      return _NodeContext.elementTag;
    case TargetNodeKind.elementInBodyContext:
      return _NodeContext.elementAttributeKey;
    case TargetNodeKind.twoWayBindingContext:
      return _NodeContext.twoWayBinding;
    case TargetNodeKind.attributeInKeyContext:
      return _NodeContext.elementAttributeKey;
    case TargetNodeKind.attributeInValueContext:
      if (target.node is t.BoundEvent) return _NodeContext.eventValue;
      if (target.node is t.TextAttribute) return _NodeContext.elementAttributeValue;
      return _NodeContext.none;
    default:
      return _NodeContext.none;
  }
}

class _CompletionBuilder {
  _CompletionBuilder(this.a, this.node, this.target)
      : nodeContext = _nodeContextFromTarget(target.context),
        nodeParent = target.parent,
        position = target.position;

  final ComponentAnalysis a;
  final Object node;
  final TemplateTarget target;
  final _NodeContext nodeContext;
  final Object? nodeParent;
  final int position;

  TemplateTypes get types => a.types;

  List<LsCompletionItem> get() {
    if (_isPropertyExpressionCompletion) return _propertyExpressionCompletion();
    if (_isElementTagCompletion) return _elementTagCompletion();
    if (_isElementAttributeCompletion) {
      return _isAnimationCompletion ? _animationCompletions() : _elementAttributeCompletions();
    }
    if (node is e.BindingPipe) return _pipeCompletions();
    // Literal completions (Angular's `getLiteralCompletions`) complete
    // string-literal union members; Dart has no string literal types, so
    // there is nothing to offer for literals.
    if (_isBlockCompletion) return _blockCompletions();
    if (node is t.LetDeclaration) return _globalCompletions();
    return const [];
  }

  // ----- expressions ----------------------------------------------------------

  bool get _isPropertyExpressionCompletion =>
      node is e.PropertyRead ||
      node is e.SafePropertyRead ||
      node is e.EmptyExpr ||
      (node is t.BoundEvent && nodeContext == _NodeContext.eventValue);

  LsRange? _replacementFromAst() {
    final n = node;
    if (n is e.PropertyRead) return a.range(n.nameSpan.start, n.nameSpan.end);
    if (n is e.SafePropertyRead) return a.range(n.nameSpan.start, n.nameSpan.end);
    if (n is e.BindingPipe) return a.range(n.nameSpan.start, n.nameSpan.end);
    return null;
  }

  List<LsCompletionItem> _propertyExpressionCompletion() {
    final n = node;
    if (n is e.EmptyExpr || n is t.BoundEvent || (n is e.PropertyRead && n.receiver is e.ImplicitReceiver)) {
      return _globalCompletions();
    }
    final receiver = n is e.PropertyRead ? n.receiver : (n as e.SafePropertyRead).receiver;
    final receiverType = types.typeOf(receiver);
    if (receiverType.isDynamic) return const [];
    var replacement = _replacementFromAst();
    var optionalChain = false;
    if (n is e.PropertyRead && receiverType.isNullable && receiverType is! NeverType) {
      // Nullable receiver: complete with `?.member` replacing the `.` too
      // (Angular's automatic optional chain completions).
      final nameStart = n.nameSpan.start;
      final dot = a.templateText.lastIndexOf('.', nameStart);
      if (dot >= 0) {
        replacement = a.range(dot, n.nameSpan.end);
        optionalChain = true;
      }
    }
    return [
      for (final m in types.ts.allMembers(receiverType.nonNullable))
        _memberItem(m, replacement, insertText: optionalChain ? '?.${m.name}' : null),
    ];
  }

  LsCompletionItem _memberItem(MemberElement m, LsRange? replacement, {String? insertText}) => LsCompletionItem(
        label: m.name,
        kind: m.isMethod ? 'method' : 'property',
        detail: m.signature,
        documentation: docCommentText(m.docComment),
        insertText: insertText,
        replacementRange: replacement,
        sortText: m.name,
      );

  /// Completions without an explicit receiver: component members, template
  /// locals in scope and (in event handlers) `$event` (Angular's
  /// `getGlobalPropertyExpressionCompletion`).
  List<LsCompletionItem> _globalCompletions() {
    final replacement = _replacementFromAst();
    final scopeNode = scopeNodeAt(a.nodes, position);
    final entities = <String, Object>{};
    for (final entity in a.bound.getEntitiesInScope(scopeNode)) {
      entities.putIfAbsent(t2.templateEntityName(entity), () => entity);
    }
    final items = <LsCompletionItem>[];
    for (final m in types.ts.allMembers(types.componentType)) {
      if (entities.containsKey(m.name)) continue;
      items.add(_memberItem(m, replacement));
    }
    for (final MapEntry(key: name, value: entity) in entities.entries) {
      final kind = entity is t.Reference ? 'reference' : 'variable';
      items.add(LsCompletionItem(
        label: name,
        kind: kind,
        detail: '(${entity is t.Reference ? 'reference' : entity is t.LetDeclaration ? 'let' : 'variable'}) $name: '
            '${types.entityType(entity).display}',
        replacementRange: replacement,
        sortText: name,
      ));
    }
    final ev = types.eventAt(position);
    if (ev != null && !entities.containsKey(r'$event')) {
      items.add(LsCompletionItem(
        label: r'$event',
        kind: 'variable',
        detail: '(parameter) \$event: ${types.eventType(ev).display}',
        replacementRange: replacement,
        sortText: r'$event',
      ));
    }
    if (node is e.EmptyExpr) {
      for (final kw in const ['true', 'false', 'null']) {
        items.add(LsCompletionItem(label: kw, kind: 'keyword', sortText: kw));
      }
    }
    return items;
  }

  // ----- element tags ----------------------------------------------------------

  bool get _isElementTagCompletion {
    final n = node;
    if (n is t.Text) {
      final inText = position - n.sourceSpan.start.offset;
      return n.value.substring(0, inText.clamp(0, n.value.length)).endsWith('<');
    }
    if (n is t.Element) return nodeContext == _NodeContext.elementTag;
    return false;
  }

  List<LsCompletionItem> _elementTagCompletion() {
    final n = node;
    int start;
    int end;
    if (n is t.Element) {
      start = n.sourceSpan.start.offset + 1;
      end = start + n.name.length;
    } else {
      final text = n as t.Text;
      final inText = position - text.sourceSpan.start.offset;
      start = text.sourceSpan.start.offset + text.value.substring(0, inText).lastIndexOf('<') + 1;
      end = start;
    }
    final replacement = a.range(start, end);
    final tags = <String, PotentialDirective?>{};
    // DOM elements (Angular leaves these to other HTML extensions; ngx
    // offers them since Dart editors have no HTML-in-Dart support).
    for (final tag in domSchema.allKnownElementNames()) {
      if (tag.isEmpty || tag.startsWith(':')) continue;
      tags[tag] = null;
    }
    for (final d in potentialDirectives(a)) {
      final sel = d.selector;
      if (sel == null) continue;
      List<CssSelector> parsed;
      try {
        parsed = CssSelector.parse(sel, angularDart: d.meta.isCompat);
      } on Object {
        continue;
      }
      for (final s in parsed) {
        final el = s.element;
        if (el == null || (tags.containsKey(el) && tags[el] != null)) continue;
        if (tags.containsKey(el) && tags[el] == null && domSchema.hasElement(el, const [])) continue;
        tags[el] = d;
      }
    }
    final items = <LsCompletionItem>[];
    tags.forEach((tag, d) {
      if (d == null) {
        items.add(LsCompletionItem(
            label: tag, kind: 'element', detail: '(element) <$tag>', replacementRange: replacement, sortText: '${SortPriority.second}$tag'));
        return;
      }
      final edits = d.isInScope ? const <LsTextEdit>[] : (importEdits(a, d.meta) ?? const <LsTextEdit>[]);
      if (!d.isInScope && edits.isEmpty) return;
      items.add(LsCompletionItem(
        label: tag,
        kind: 'directive',
        detail: '(${d.meta.isComponent ? 'component' : 'directive'}) ${d.name}${d.isInScope ? '' : ' (auto-import)'}',
        documentation: docCommentText(d.meta.classInfo.docComment),
        replacementRange: replacement,
        sortText: '${SortPriority.first}$tag',
        additionalEdits: edits,
      ));
    });
    return items;
  }

  // ----- attributes ------------------------------------------------------------

  bool get _isElementAttributeCompletion =>
      (nodeContext == _NodeContext.elementAttributeKey || nodeContext == _NodeContext.twoWayBinding) &&
      (node is t.Element || node is t.BoundAttribute || node is t.TextAttribute || node is t.BoundEvent);

  /// Whether the node is `[@trigger]` or `(@trigger.phase)`.
  bool get _isAnimationCompletion => switch (node) {
        t.BoundAttribute(:final type) => type == e.BindingType.LegacyAnimation,
        t.BoundEvent(:final type) => type == e.ParsedEventType.LegacyAnimation,
        _ => false,
      };

  /// The triggers of the component, or the phases of a trigger (Angular's
  /// `getAnimationCompletions`).
  List<LsCompletionItem> _animationCompletions() {
    List<LsCompletionItem> items(List<String> names, int start, int end) => [
          for (final name in names)
            LsCompletionItem(
              label: name,
              kind: 'property',
              detail: '(animation) @$name',
              replacementRange: a.range(start, end),
              sortText: name,
            ),
        ];

    final triggers = ScopeDirective(a.meta).animationTriggerNames?.staticTriggerNames;
    final n = node;
    final key = keySpanOf(n)!;
    final start = key.start.offset;
    final end = key.end.offset;
    if (n is! t.BoundEvent) return triggers == null ? const [] : items([...triggers, '.disabled'], start, end);
    final nameEnd = start + n.name.length;
    if (position >= start && position <= nameEnd) return triggers == null ? const [] : items(triggers, start, nameEnd);
    final phase = n.phase;
    if (phase == null || position < end - phase.length || position > end) return const [];
    return items(const ['start', 'done'], end - phase.length, end);
  }

  List<LsCompletionItem> _elementAttributeCompletions() {
    t.Node element;
    final n = node;
    if (n is t.Element) {
      element = n;
    } else if (nodeParent is t.Element || nodeParent is t.Template) {
      element = nodeParent! as t.Node;
    } else {
      return const [];
    }
    final isSelfClosing = element is t.Element ? element.isSelfClosing : (element as t.Template).isSelfClosing;
    final endSpan = element is t.Element ? element.endSourceSpan : (element as t.Template).endSourceSpan;
    if (!isSelfClosing && endSpan != null && isWithin(position, endSpan)) return const [];

    LsRange? replacement;
    final key = keySpanOf(n);
    if ((n is t.BoundAttribute || n is t.BoundEvent || n is t.TextAttribute) && key != null) {
      replacement = a.spanRange(key);
    }

    var insertSnippet = false;
    if (n is t.BoundEvent && isBoundEventWithSyntheticHandler(n)) {
      replacement = a.spanRange(n.sourceSpan);
      insertSnippet = true;
    }
    if (n is t.BoundAttribute) {
      final value = n.value;
      final isEmpty = n.valueSpan == null || (value is e.ASTWithSource && value.ast is e.EmptyExpr);
      if (isEmpty) {
        replacement = a.spanRange(n.sourceSpan);
        insertSnippet = true;
      }
    }
    if (n is t.TextAttribute && n.keySpan != null) {
      final k = n.keySpan!;
      final before = k.start.offset > 0 ? a.templateText[k.start.offset - 1] : '';
      if (before == '*') {
        final after = k.end.offset < a.templateText.length ? a.templateText[k.end.offset] : '';
        if (after != '=') insertSnippet = true;
      } else if (n.value.isEmpty) {
        replacement = a.spanRange(n.sourceSpan);
        insertSnippet = true;
      }
    }
    if (n is t.Element) insertSnippet = true;

    final table = buildAttributeCompletionTable(a, element);
    final items = <LsCompletionItem>[];
    final isAttributeContext = n is t.Element || n is t.TextAttribute;
    final isElementContext = n is t.Element || nodeParent is t.Element;
    for (final completion in table.values) {
      switch (completion.kind) {
        case AttributeCompletionKind.domEvent:
          if (n is t.BoundAttribute) continue;
        case AttributeCompletionKind.domAttribute:
        case AttributeCompletionKind.domProperty:
          if (n is t.BoundEvent) continue;
        case AttributeCompletionKind.directiveInput:
          if (n is t.BoundEvent) continue;
          if (!completion.twoWayBindingSupported && nodeContext == _NodeContext.twoWayBinding) continue;
        case AttributeCompletionKind.directiveOutput:
          if (n is t.BoundAttribute) continue;
        case AttributeCompletionKind.directiveAttribute:
          if (n is t.BoundAttribute || n is t.BoundEvent) continue;
        case AttributeCompletionKind.structuralDirectiveAttribute:
          break;
      }
      _addAttributeCompletionEntries(
          items, completion, isAttributeContext, isElementContext, replacement, insertSnippet);
    }
    return items;
  }

  void _addAttributeCompletionEntries(List<LsCompletionItem> items, AttributeCompletion c, bool isAttributeContext,
      bool isElementContext, LsRange? replacement, bool insertSnippet) {
    final directive = c.directive;
    final edits = directive == null || directive.isInScope
        ? const <LsTextEdit>[]
        : (importEdits(a, directive.meta) ?? const <LsTextEdit>[]);
    if (directive != null && !directive.isInScope && edits.isEmpty) return;
    final dirDetail = directive == null
        ? null
        : '${directive.meta.isComponent ? 'component' : 'directive'} ${directive.name}${directive.isInScope ? '' : ' (auto-import)'}';
    LsCompletionItem item(String label, String kind, String sortText, {String? detail}) => LsCompletionItem(
          label: label,
          kind: kind,
          detail: detail ?? dirDetail,
          insertText: insertSnippet ? _buildSnippet(label) : null,
          insertTextIsSnippet: insertSnippet,
          replacementRange: replacement,
          sortText: sortText,
          additionalEdits: edits,
        );

    switch (c.kind) {
      case AttributeCompletionKind.directiveAttribute:
        items.add(LsCompletionItem(
          label: c.name,
          kind: 'directive',
          detail: dirDetail,
          replacementRange: replacement,
          sortText: '${SortPriority.second}${c.name}',
          additionalEdits: edits,
        ));
      case AttributeCompletionKind.structuralDirectiveAttribute:
        final prefix = isElementContext ? '*' : '';
        items.add(item('$prefix${c.name}', 'directive', '${SortPriority.second}$prefix${c.name}'));
      case AttributeCompletionKind.directiveInput:
        if (isAttributeContext || insertSnippet) {
          items.add(item('[${c.name}]', 'property', '${SortPriority.first}${c.name}'));
          if (c.twoWayBindingSupported) {
            items.add(item('[(${c.name})]', 'property', '${SortPriority.first}${c.name}_1'));
          }
          items.add(item(c.name, 'attribute', '${SortPriority.first}${c.name}_2'));
        } else {
          items.add(item(c.name, 'property', '${SortPriority.first}${c.name}'));
        }
      case AttributeCompletionKind.directiveOutput:
        if (isAttributeContext || insertSnippet) {
          items.add(item('(${c.name})', 'property', '${SortPriority.first}${c.name}'));
        } else {
          items.add(item(c.name, 'property', '${SortPriority.first}${c.name}'));
        }
      case AttributeCompletionKind.domAttribute:
        if ((isAttributeContext || insertSnippet) && c.isAlsoProperty) {
          items.add(item('[${c.name}]', 'property', '${c.name}_1', detail: '(property) ${c.name}'));
        }
      case AttributeCompletionKind.domProperty:
        if (!isAttributeContext) items.add(item(c.name, 'property', c.name, detail: '(property) ${c.name}'));
      case AttributeCompletionKind.domEvent:
        items.add(item('(${c.name})', 'property', c.name, detail: '(event) ${c.name}'));
    }
  }

  // ----- pipes -----------------------------------------------------------------

  List<LsCompletionItem> _pipeCompletions() {
    final replacement = _replacementFromAst();
    return [
      for (final p in a.scope.pipes.values)
        LsCompletionItem(
          label: p.name,
          kind: 'pipe',
          detail: '(pipe) ${p.meta.name}',
          documentation: docCommentText(p.meta.classInfo.docComment),
          replacementRange: replacement,
          sortText: p.name,
        ),
    ];
  }

  // ----- blocks ----------------------------------------------------------------

  bool get _isBlockCompletion {
    final n = node;
    if (n is t.Text) return _blockPrefix(n) != null;
    if (n is t.UnknownBlock) return isWithin(position, n.nameSpan);
    return n is t.SwitchBlock;
  }

  /// Offset of the `@` starting a partial block name before [position].
  int? _blockPrefix(t.Text n) {
    final inText = (position - n.sourceSpan.start.offset).clamp(0, n.value.length);
    final m = RegExp(r'@[a-z\s]*$').firstMatch(n.value.substring(0, inText));
    if (m == null) return null;
    return n.sourceSpan.start.offset + m.start;
  }

  List<LsCompletionItem> _blockCompletions() {
    var keywords = [...blocksWithParens, ...blocksWithoutParens];
    if (nodeParent is t.SwitchBlock || node is t.SwitchBlock) keywords = ['case', 'default'];
    LsRange? replacement;
    final n = node;
    if (n is t.Text) {
      final at = _blockPrefix(n)!;
      replacement = a.range(at + 1, position);
    } else if (n is t.UnknownBlock) {
      replacement = a.range(n.nameSpan.start.offset + 1, n.nameSpan.end.offset);
    }
    return [
      for (final name in keywords)
        LsCompletionItem(
          label: name,
          kind: 'block',
          detail: '@$name',
          insertText: buildBlockSnippet(name, blocksWithParens.contains(name)),
          insertTextIsSnippet: true,
          replacementRange: replacement,
          sortText: '${SortPriority.first}$name',
        ),
    ];
  }
}

// ---------------------------------------------------------------------------
// attribute_completions.ts
// ---------------------------------------------------------------------------

enum AttributeCompletionKind {
  domAttribute,
  domProperty,
  domEvent,
  directiveAttribute,
  structuralDirectiveAttribute,
  directiveInput,
  directiveOutput,
}

class AttributeCompletion {
  AttributeCompletion(this.kind, this.name,
      {this.directive, this.classPropertyName, this.twoWayBindingSupported = false, this.isAlsoProperty = false});
  final AttributeCompletionKind kind;

  /// Attribute, property or event name.
  final String name;
  final PotentialDirective? directive;
  final String? classPropertyName;
  final bool twoWayBindingSupported;
  final bool isAlsoProperty;
}

/// All attribute completions for [element] (Angular's
/// `buildAttributeCompletionTable`).
Map<String, AttributeCompletion> buildAttributeCompletionTable(ComponentAnalysis a, t.Node element) {
  final table = <String, AttributeCompletion>{};
  final present = <String>{};
  for (final d in a.directivesOf(element)) {
    final pd = PotentialDirective(d.meta, isInScope: true);
    present.add(pd.key);
    for (final input in d.meta.inputs) {
      final name = input.bindingPropertyName;
      if (table.containsKey(name)) continue;
      table[name] = AttributeCompletion(AttributeCompletionKind.directiveInput, name,
          directive: pd,
          classPropertyName: input.classPropertyName,
          twoWayBindingSupported: d.meta.outputs.any((o) => o.bindingPropertyName == '${name}Change'));
    }
    for (final output in d.meta.outputs) {
      final name = output.bindingPropertyName;
      if (table.containsKey(name)) continue;
      table[name] = AttributeCompletion(AttributeCompletionKind.directiveOutput, name,
          directive: pd, classPropertyName: output.classPropertyName);
    }
  }

  final elementSelector = makeElementSelector(element);
  for (final current in potentialDirectives(a)) {
    if (present.contains(current.key)) continue;
    final meta = current.meta;
    final sel = meta.selector;
    if (sel == null) continue;
    List<CssSelector> selectors;
    try {
      selectors = CssSelector.parse(sel, angularDart: meta.isCompat);
    } on Object {
      continue;
    }
    if (!isStructuralDirective(meta)) {
      final matcher = SelectorMatcher<Object?>()..addSelectables(selectors);
      for (final selector in selectors) {
        for (final (attrName, attrValue) in _selectorAttributes(selector)) {
          if (attrValue != '' || table.containsKey(attrName)) continue;
          List<CssSelector> probe;
          try {
            probe = CssSelector.parse('$elementSelector[$attrName]');
          } on Object {
            continue;
          }
          if (probe.isEmpty || !matcher.match(probe.first, null)) continue;
          final input = meta.inputs.where((i) => i.bindingPropertyName == attrName).firstOrNull;
          final output = meta.outputs.where((o) => o.bindingPropertyName == attrName).firstOrNull;
          if (input != null) {
            table[attrName] = AttributeCompletion(AttributeCompletionKind.directiveInput, attrName,
                directive: current,
                classPropertyName: input.classPropertyName,
                twoWayBindingSupported: meta.outputs.any((o) => o.bindingPropertyName == '${attrName}Change'));
          } else if (output != null) {
            table[attrName] = AttributeCompletion(AttributeCompletionKind.directiveOutput, attrName,
                directive: current, classPropertyName: output.classPropertyName);
          } else {
            table[attrName] = AttributeCompletion(AttributeCompletionKind.directiveAttribute, attrName, directive: current);
          }
        }
      }
    } else {
      for (final attrName in structuralAttributes(meta, selectors)) {
        table[attrName] =
            AttributeCompletion(AttributeCompletionKind.structuralDirectiveAttribute, attrName, directive: current);
      }
    }
  }

  if (element is t.Element) {
    for (final attribute in domSchema.allKnownAttributesOfElement(element.name)) {
      final property = domSchema.getMappedPropName(attribute);
      final isAlsoProperty = attribute == property;
      if (!table.containsKey(attribute) && isAlsoProperty) {
        table[attribute] = AttributeCompletion(AttributeCompletionKind.domAttribute, attribute, isAlsoProperty: true);
      }
    }
    for (final event in domSchema.allKnownEventsOfElement(element.name)) {
      table[event] = AttributeCompletion(AttributeCompletionKind.domEvent, event);
    }
  }
  return table;
}

Iterable<(String, String)> _selectorAttributes(CssSelector selector) sync* {
  for (var i = 0; i + 1 < selector.attrs.length; i += 2) {
    yield (selector.attrs[i], selector.attrs[i + 1]);
  }
}

/// Attributes usable as `*attr` for a structural directive (Angular's
/// `getStructuralAttributes`).
List<String> structuralAttributes(DirectiveMeta meta, List<CssSelector> selectors) {
  final out = <String>[];
  for (final selector in selectors) {
    final el = selector.element;
    if (el != null && el != 'ng-template') continue;
    final attrs = _selectorAttributes(selector).toList();
    if (!attrs.every((a) => a.$2 == '')) continue;
    final names = [for (final a in attrs) a.$1];
    String? base;
    for (final n in names) {
      if (base == null || n.length < base.length) base = n;
    }
    if (base == null) continue;
    final b = base;
    bool isValid(String attr) {
      if (attr == b) return true;
      if (!attr.startsWith(b)) return false;
      return meta.inputs.any((i) => i.bindingPropertyName == attr);
    }

    if (!names.every(isValid)) continue;
    out.add(b);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Block header parameters (ngx extension)
// ---------------------------------------------------------------------------

const List<String> _deferTriggers = ['idle', 'viewport', 'interaction', 'hover', 'immediate', 'timer'];
const List<String> _forContextVariables = [r'$index', r'$first', r'$last', r'$even', r'$odd', r'$count'];

/// Completions inside the parameter list of a block header (`@for (...)`,
/// `@defer (...)`, `@if (...)`, `@placeholder (...)`, `@loading (...)`),
/// where the text is not an expression.
List<LsCompletionItem>? _blockHeaderCompletions(ComponentAnalysis a, int position) {
  t.BlockNode? block;
  walkTemplate(a.nodes, (n) {
    if (n case final t.BlockNode bn) {
      final header = bn.startSourceSpan;
      if (header.start.offset <= position && position < header.end.offset) block = bn;
    }
  });
  final b = block;
  if (b == null) return null;
  final text = a.templateText;
  final open = text.indexOf('(', b.nameSpan.end.offset);
  if (open < 0 || open >= position || open >= b.startSourceSpan.end.offset) return null;
  final close = _matchingParen(text, open);
  if (close != null && close < position) return null;
  final params = text.substring(open + 1, position);
  final segStart = params.lastIndexOf(';') + 1;
  final isFirst = segStart == 0;
  final segment = params.substring(segStart).trimLeft();
  final word = RegExp(r'[\w$]*$').firstMatch(segment)![0]!;
  final replacement = a.range(position - word.length, position);

  LsCompletionItem keyword(String label, {String? insert, bool snippet = false, String kind = 'keyword', String? detail}) =>
      LsCompletionItem(
        label: label,
        kind: kind,
        detail: detail,
        insertText: insert,
        insertTextIsSnippet: snippet,
        replacementRange: replacement,
        sortText: '${SortPriority.first}$label',
      );

  if (b is t.ForLoopBlock) {
    if (isFirst) return null;
    if (RegExp(r'^[\w$]*$').hasMatch(segment)) {
      return [
        if (b.trackBy == null) keyword('track', insert: r'track ${1:$index}', snippet: true),
        keyword('let'),
      ];
    }
    final letMatch = RegExp(r'^let\s+(?:[\w$]+\s*=\s*[\w$]+\s*,\s*)*[\w$]+\s*=\s*([\w$]*)$').firstMatch(segment);
    if (letMatch != null) {
      return [for (final v in _forContextVariables) keyword(v, kind: 'variable', detail: _forVarDoc(v))];
    }
    return null;
  }
  if (b is t.DeferredBlock) {
    if (RegExp(r'^[\w$]*$').hasMatch(segment) || RegExp(r'^(prefetch|hydrate)\s+[\w$]*$').hasMatch(segment)) {
      final prefixed = RegExp(r'^(prefetch|hydrate)\s+').firstMatch(segment)?[1];
      if (prefixed == null) {
        return [
          keyword('on'),
          keyword('when'),
          keyword('prefetch on'),
          keyword('prefetch when'),
          keyword('hydrate on'),
          keyword('hydrate when'),
          keyword('hydrate never'),
        ];
      }
      return [keyword('on'), keyword('when'), if (prefixed == 'hydrate') keyword('never')];
    }
    if (RegExp(r'^((prefetch|hydrate)\s+)?on\s+([\w$]+(\([^)]*\))?\s*,\s*)*[\w$]*$').hasMatch(segment)) {
      return [
        for (final trigger in _deferTriggers)
          keyword(trigger,
              kind: 'keyword',
              insert: trigger == 'timer' ? r'timer(${1:500ms})' : null,
              snippet: trigger == 'timer'),
      ];
    }
    return null;
  }
  if (b is t.IfBlockBranch || b is t.IfBlock) {
    if (!isFirst && RegExp(r'^[\w$]*$').hasMatch(segment)) return [keyword('as')];
    return null;
  }
  if (b is t.DeferredBlockPlaceholder) {
    if (RegExp(r'^[\w$]*$').hasMatch(segment)) return [keyword('minimum')];
    return null;
  }
  if (b is t.DeferredBlockLoading) {
    if (RegExp(r'^[\w$]*$').hasMatch(segment)) return [keyword('after'), keyword('minimum')];
    return null;
  }
  return null;
}

String _forVarDoc(String v) => switch (v) {
      r'$index' => r'(variable) $index: int',
      r'$count' => r'(variable) $count: int',
      _ => '(variable) $v: bool',
    };

int? _matchingParen(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text.codeUnitAt(i);
    if (c == 0x28) depth++;
    if (c == 0x29) {
      depth--;
      if (depth == 0) return i;
    }
    if (c == 0x7B && depth <= 1) return null;
  }
  return null;
}
