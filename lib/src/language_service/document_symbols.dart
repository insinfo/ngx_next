// Port of angular/packages/language-service/src/document_symbols.ts: an
// outline of the template (blocks, elements, structural directives,
// template references/variables, `@let`, `<ng-content>`).
//
// Kinds use LSP `SymbolKind` names: `function` for blocks, `field` for
// elements, `class` for structural directive templates, `variable` for
// template locals, `interface` for `<ng-content>`, `key` for keywords.
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/parse_util.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'template_analysis.dart';

typedef DocumentSymbol = ({String name, String kind, LsRange range, List<Object> children});

const int _maxExpressionLength = 30;

String _expressionText(e.AST? expr) {
  if (expr == null) return '';
  if (expr is e.ASTWithSource && expr.source != null) {
    final source = expr.source!.trim();
    if (source.length > _maxExpressionLength) return '${source.substring(0, _maxExpressionLength)}…';
    return source;
  }
  return '…';
}

/// Document symbols of [a]'s template.
List<DocumentSymbol> getTemplateDocumentSymbols(ComponentAnalysis a) => _SymbolBuilder(a).build();

class _SymbolBuilder {
  _SymbolBuilder(this.a);
  final ComponentAnalysis a;
  final List<List<Object>> _stack = [];
  final Set<t.Variable> _processed = Set.identity();

  List<DocumentSymbol> build() {
    final root = <Object>[];
    _stack.add(root);
    _visitAll(a.nodes);
    return root.cast<DocumentSymbol>();
  }

  LsRange _r(ParseSourceSpan s) => a.spanRange(s);

  void _add(String name, String kind, ParseSourceSpan span, [void Function()? children]) {
    final kids = <Object>[];
    _stack.last.add((name: name, kind: kind, range: _r(span), children: kids));
    if (children != null) {
      _stack.add(kids);
      children();
      _stack.removeLast();
    }
  }

  void _visitAll(List<t.Node> nodes) {
    for (final n in nodes) {
      _visit(n);
    }
  }

  void _visit(t.Node n) {
    switch (n) {
      case t.IfBlock():
        for (var i = 0; i < n.branches.length; i++) {
          final branch = n.branches[i];
          final alias = branch.expressionAlias;
          final aliasText = alias != null ? '; as ${alias.name}' : '';
          String name;
          if (branch.expression == null) {
            name = '@else';
          } else if (i == 0) {
            name = '@if (${_expressionText(branch.expression)}$aliasText)';
          } else {
            name = '@else if (${_expressionText(branch.expression)}$aliasText)';
          }
          _add(name, 'function', branch.sourceSpan, () {
            if (alias != null) {
              _processed.add(alias);
              _add('as ${alias.name}', 'variable', alias.keySpan);
            }
            _visitAll(branch.children);
          });
        }
      case t.ForLoopBlock():
        _add('@for (${n.item.name} of ${_expressionText(n.expression)})', 'function', n.mainBlockSpan, () {
          _processed.add(n.item);
          _add('let ${n.item.name}', 'variable', n.item.keySpan);
          for (final v in n.contextVariables) {
            _processed.add(v);
            if (v.name != v.value) _add('let ${v.name}', 'variable', v.keySpan);
          }
          _visitAll(n.children);
          if (n.empty case final empty?) _visit(empty);
        });
      case t.ForLoopBlockEmpty():
        _add('@empty', 'function', n.sourceSpan, () => _visitAll(n.children));
      case t.SwitchBlock():
        _add('@switch (${_expressionText(n.expression)})', 'function', n.sourceSpan, () => _visitAll(n.groups));
      case t.SwitchBlockCaseGroup():
        if (n.cases.isEmpty) return;
        var hasDefault = false;
        final labels = <String>[];
        for (final c in n.cases) {
          if (c.expression == null) {
            hasDefault = true;
            labels.add('@default');
          } else {
            labels.add('@case (${_expressionText(c.expression)})');
          }
        }
        _add(labels.join(' | '), hasDefault ? 'key' : 'function', n.sourceSpan, () => _visitAll(n.children));
      case t.DeferredBlock():
        final triggers = _triggers(n.triggers);
        _add(triggers.isEmpty ? '@defer' : '@defer (${triggers.join('; ')})', 'function', n.mainBlockSpan, () {
          final prefetch = _triggers(n.prefetchTriggers);
          if (prefetch.isNotEmpty) _add('prefetch ${prefetch.join('; ')}', 'key', n.startSourceSpan);
          final hydrate = _triggers(n.hydrateTriggers);
          if (hydrate.isNotEmpty) _add('hydrate ${hydrate.join('; ')}', 'key', n.startSourceSpan);
          _visitAll(n.children);
          if (n.placeholder case final p?) _visit(p);
          if (n.loading case final l?) _visit(l);
          if (n.error case final err?) _visit(err);
        });
      case t.DeferredBlockPlaceholder():
        final min = n.minimumTime;
        _add(min != null ? '@placeholder (minimum ${_ms(min)}ms)' : '@placeholder', 'function', n.sourceSpan,
            () => _visitAll(n.children));
      case t.DeferredBlockLoading():
        final timings = [
          if (n.afterTime case final after?) 'after ${_ms(after)}ms',
          if (n.minimumTime case final min?) 'minimum ${_ms(min)}ms',
        ];
        _add(timings.isEmpty ? '@loading' : '@loading (${timings.join('; ')})', 'function', n.sourceSpan,
            () => _visitAll(n.children));
      case t.DeferredBlockError():
        _add('@error', 'function', n.sourceSpan, () => _visitAll(n.children));
      case t.BoundaryBlock():
        _add('@boundary', 'function', n.mainBlockSpan, () {
          _visitAll(n.children);
          _visitAll(n.errorBlocks);
        });
      case t.BoundaryErrorBlock():
        final expr = n.expression;
        _add(expr != null ? '@error (when ${_expressionText(expr)})' : '@error', 'function', n.sourceSpan, () {
          for (final v in n.contextVariables) {
            _processed.add(v);
            _add('let ${v.name}', 'variable', v.keySpan);
          }
          _visitAll(n.children);
        });
      case t.Element():
        _add('<${n.name}>', 'field', n.sourceSpan, () {
          for (final r in n.references) {
            _visit(r);
          }
          _visitAll(n.children);
        });
      case t.Template():
        final structural = _structuralDirectiveName(n);
        final name = structural ?? (n.tagName != null ? '<${n.tagName}>' : '<ng-template>');
        _add(name, structural != null ? 'class' : 'field', n.sourceSpan, () {
          for (final r in n.references) {
            _visit(r);
          }
          for (final v in n.variables) {
            if (!_processed.add(v)) continue;
            final valueSpan = v.valueSpan;
            final isAs = valueSpan != null && v.value != r'$implicit' && valueSpan.start.offset < v.keySpan.start.offset;
            final alias = structural != null && v.value != r'$implicit' && isAs;
            _add(alias ? 'as ${v.name}' : 'let ${v.name}', 'variable', v.keySpan);
          }
          _visitAll(n.children);
        });
      case t.Content():
        final selector = n.selector.isNotEmpty && n.selector != '*' ? ' select="${n.selector}"' : '';
        _add('<ng-content$selector>', 'interface', n.sourceSpan, () => _visitAll(n.children));
      case t.Reference():
        _add('#${n.name}', 'variable', n.keySpan);
      case t.Variable():
        if (_processed.add(n)) _add('let ${n.name}', 'variable', n.keySpan);
      case t.LetDeclaration():
        _add('@let ${n.name}', 'variable', n.nameSpan);
      case t.ContentBlock():
        _visitAll(n.children);
      default:
        break;
    }
  }

  static String _ms(num v) => v == v.truncate() ? '${v.toInt()}' : '$v';

  List<String> _triggers(t.DeferredBlockTriggers triggers) {
    final out = <String>[];
    if (triggers.when case final w?) out.add('when ${_expressionText(w.value)}');
    if (triggers.idle != null) out.add('on idle');
    if (triggers.immediate != null) out.add('on immediate');
    if (triggers.timer case final timer?) out.add('on timer(${_ms(timer.delay)}ms)');
    if (triggers.viewport case final v?) out.add(v.reference != null ? 'on viewport(${v.reference})' : 'on viewport');
    if (triggers.interaction case final i?) {
      out.add(i.reference != null ? 'on interaction(${i.reference})' : 'on interaction');
    }
    if (triggers.hover case final h?) out.add(h.reference != null ? 'on hover(${h.reference})' : 'on hover');
    if (triggers.never != null) out.add('on never');
    return out;
  }

  /// Display name of a structural directive template (Angular's
  /// `getStructuralDirectiveInfo`).
  String? _structuralDirectiveName(t.Template template) {
    if (template.templateAttrs.isEmpty) return null;
    final textAttrs = template.templateAttrs.whereType<t.TextAttribute>().toList();
    final boundAttrs = template.templateAttrs.whereType<t.BoundAttribute>().toList();
    if (textAttrs.isNotEmpty) {
      final directiveName = textAttrs.first.name;
      final lower = directiveName.toLowerCase();
      final primary = boundAttrs.where((a) => a.name.toLowerCase() == lower).firstOrNull;
      if (primary != null) return '*$directiveName (${_expressionText(primary.value)})';
      final keyed = boundAttrs.where((a) {
        if (!a.name.toLowerCase().startsWith(lower) || a.name.length <= directiveName.length) return false;
        return RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(a.name.substring(directiveName.length));
      }).firstOrNull;
      if (keyed != null) {
        final item = template.variables.where((v) => v.value == r'$implicit').firstOrNull;
        final itemName = item?.name ?? 'item';
        final raw = keyed.name.substring(directiveName.length);
        final keyword = raw[0].toLowerCase() + raw.substring(1);
        return '*$directiveName (let $itemName $keyword ${_expressionText(keyed.value)})';
      }
      if (boundAttrs.isNotEmpty) return '*$directiveName (${_expressionText(boundAttrs.first.value)})';
      return '*$directiveName';
    }
    if (boundAttrs.isNotEmpty) {
      final first = boundAttrs.first;
      return '*${first.name} (${_expressionText(first.value)})';
    }
    return null;
  }
}
