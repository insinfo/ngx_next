// Port of angular/packages/language-service/src/semantic_tokens.ts.
//
// Angular classifies the tag names of components as `class`. ngx also
// classifies template-local symbols and component members read from
// expressions, since inline templates are plain string literals to the
// Dart analysis server and get no other semantic highlighting.
// Tokens are returned in the LSP relative encoding
// (deltaLine, deltaStart, length, type, modifiers).
library;

import '../compiler/expression_parser/ast.dart' as e;
import '../compiler/render3/r3_ast.dart' as t;
import 'linked_editing.dart';
import 'template_analysis.dart';
import 'template_target.dart';
import 'types.dart';

/// Angular's `TokenType` (the TypeScript semantic token legend).
const List<String> semanticTokenTypes = [
  'class',
  'enum',
  'interface',
  'namespace',
  'typeParameter',
  'type',
  'parameter',
  'variable',
  'enumMember',
  'property',
  'function',
  'member',
];

/// Angular's `TokenModifier`.
const List<String> semanticTokenModifiers = ['declaration', 'static', 'async', 'readonly', 'defaultLibrary', 'local'];

abstract final class _T {
  static const klass = 0;
  static const variable = 7;
  static const property = 9;
  static const function = 10;
  static const member = 11;
}

abstract final class _M {
  static const declaration = 1 << 0;
  static const readonly = 1 << 3;
  static const local = 1 << 5;
}

/// A token in template offsets.
typedef TemplateToken = ({int start, int end, int type, int modifiers});

List<TemplateToken> templateTokens(ComponentAnalysis a) {
  final out = <TemplateToken>[];
  void add(int start, int end, int type, [int modifiers = 0]) {
    if (end > start) out.add((start: start, end: end, type: type, modifiers: modifiers));
  }

  // Component tags (Angular's ClassificationVisitor).
  walkTemplate(a.nodes, (n) {
    if (n is! t.Element) return;
    final isComponent = a.directivesOf(n).any((d) => d.isComponent && _selectsTag(d.selector, n.name));
    if (!isComponent) return;
    final open = n.startSourceSpan.start.offset + 1;
    add(open, open + sourceTagNameLength(a, n, open), _T.klass);
    final end = n.endSourceSpan;
    if (!n.isSelfClosing && end != null && !identical(end, n.startSourceSpan)) {
      final close = end.start.offset + 2;
      add(close, close + sourceTagNameLength(a, n, close), _T.klass);
    }
  });

  // Template locals (declarations).
  walkTemplate(a.nodes, (n) {
    for (final attr in attributeNodesOf(n)) {
      if (attr is t.Reference || attr is t.Variable) {
        final k = keySpanOf(attr)!;
        add(k.start.offset, k.end.offset, _T.variable, _M.declaration | _M.local);
      }
    }
    if (n is t.ForLoopBlock) {
      add(n.item.keySpan.start.offset, n.item.keySpan.end.offset, _T.variable, _M.declaration | _M.local);
      for (final v in n.contextVariables) {
        if (v.keySpan.end.offset > v.keySpan.start.offset && v.name != v.value) {
          add(v.keySpan.start.offset, v.keySpan.end.offset, _T.variable, _M.declaration | _M.local);
        }
      }
    }
    if (n is t.IfBlockBranch) {
      final alias = n.expressionAlias;
      if (alias != null) add(alias.keySpan.start.offset, alias.keySpan.end.offset, _T.variable, _M.declaration | _M.local);
    }
    if (n is t.LetDeclaration) {
      add(n.nameSpan.start.offset, n.nameSpan.end.offset, _T.variable, _M.declaration | _M.readonly | _M.local);
    }
  });

  // Expressions.
  final types = a.types;
  for (final root in allExpressions(a.nodes)) {
    walkExpression(root, (ast) {
      if (ast is e.BindingPipe) {
        add(ast.nameSpan.start, ast.nameSpan.end, _T.function);
        return;
      }
      if (ast is! e.PropertyRead && ast is! e.SafePropertyRead) return;
      final name = ast is e.PropertyRead ? ast.nameSpan : (ast as e.SafePropertyRead).nameSpan;
      if (ast is e.PropertyRead && ast.receiver is e.ImplicitReceiver) {
        final entity = a.bound.getExpressionTarget(ast);
        if (entity != null) {
          add(name.start, name.end, _T.variable, _M.local | (entity is t.LetDeclaration ? _M.readonly : 0));
          return;
        }
      }
      final member = types.memberOfRead(ast);
      if (member == null) return;
      add(name.start, name.end, member.kind == MemberKind.method ? _T.member : _T.property,
          member.field?.isFinal == true ? _M.readonly : 0);
    });
  }
  out.sort((x, y) => x.start.compareTo(y.start));
  return out;
}

bool _selectsTag(String? selector, String tag) {
  if (selector == null) return false;
  return RegExp('(^|,)\\s*${RegExp.escape(tag)}(?![-\\w])').hasMatch(selector);
}

/// Encodes absolute tokens `(line, character, length, type, modifiers)`
/// sorted by position into the LSP relative format.
List<int> encodeSemanticTokens(List<(int, int, int, int, int)> tokens) {
  tokens.sort((x, y) => x.$1 != y.$1 ? x.$1.compareTo(y.$1) : x.$2.compareTo(y.$2));
  final data = <int>[];
  var prevLine = 0;
  var prevChar = 0;
  var lastEnd = (-1, -1);
  for (final tk in tokens) {
    // Overlapping tokens are not allowed.
    if (tk.$1 == lastEnd.$1 && tk.$2 < lastEnd.$2) continue;
    final deltaLine = tk.$1 - prevLine;
    final deltaChar = deltaLine == 0 ? tk.$2 - prevChar : tk.$2;
    data
      ..add(deltaLine)
      ..add(deltaChar)
      ..add(tk.$3)
      ..add(tk.$4)
      ..add(tk.$5);
    prevLine = tk.$1;
    prevChar = tk.$2;
    lastEnd = (tk.$1, tk.$2 + tk.$3);
  }
  return data;
}

/// Tokens of [a] in file coordinates `(line, character, length, type,
/// modifiers)`; tokens spanning escapes or lines are dropped.
List<(int, int, int, int, int)> fileTokens(ComponentAnalysis a) {
  final out = <(int, int, int, int, int)>[];
  for (final tk in templateTokens(a)) {
    final r = a.range(tk.start, tk.end);
    if (r.start.line != r.end.line) continue;
    out.add((r.start.line, r.start.character, r.end.character - r.start.character, tk.type, tk.modifiers));
  }
  return out;
}
