// Ported from angular/packages/compiler/test/expression_parser/utils/unparser.ts

import 'package:ngx_next/src/compiler/expression_parser/ast.dart';

class _Unparser extends AstVisitor {
  // (re)set by unparse()
  String _expression = '';

  String unparse(AST ast) {
    _expression = '';
    _visit(ast);
    return _expression;
  }

  @override
  dynamic visitPropertyRead(PropertyRead ast, dynamic context) {
    _visit(ast.receiver);
    _expression +=
        ast.receiver is ImplicitReceiver || ast.receiver is ThisReceiver
            ? ast.name
            : '.${ast.name}';
  }

  @override
  dynamic visitUnary(Unary ast, dynamic context) {
    final previous = _expression;
    _expression = '';
    _visit(ast.expr);
    final inner = _expression;
    _expression = previous;

    if (ast.isPrefix) {
      final space = inner.startsWith(ast.operator[0]) ? ' ' : '';
      _expression += '${ast.operator}$space$inner';
    } else {
      _expression += '$inner${ast.operator}';
    }
  }

  @override
  dynamic visitBinary(Binary ast, dynamic context) {
    _visit(ast.left);
    _expression += ' ${ast.operation} ';
    _visit(ast.right);
  }

  @override
  dynamic visitChain(Chain ast, dynamic context) {
    final len = ast.expressions.length;
    for (var i = 0; i < len; i++) {
      _visit(ast.expressions[i]);
      _expression += i == len - 1 ? ';' : '; ';
    }
  }

  @override
  dynamic visitConditional(Conditional ast, dynamic context) {
    _visit(ast.condition);
    _expression += ' ? ';
    _visit(ast.trueExp);
    _expression += ' : ';
    _visit(ast.falseExp);
  }

  @override
  dynamic visitPipe(BindingPipe ast, dynamic context) {
    _expression += '(';
    _visit(ast.exp);
    _expression += ' | ${ast.name}';
    for (final arg in ast.args) {
      _expression += ':';
      _visit(arg);
    }
    _expression += ')';
  }

  @override
  dynamic visitCall(Call ast, dynamic context) {
    _visit(ast.receiver);
    _expression += '(';
    var isFirst = true;
    for (final arg in ast.args) {
      if (!isFirst) _expression += ', ';
      isFirst = false;
      _visit(arg);
    }
    _expression += ')';
  }

  @override
  dynamic visitSafeCall(SafeCall ast, dynamic context) {
    _visit(ast.receiver);
    _expression += '?.(';
    var isFirst = true;
    for (final arg in ast.args) {
      if (!isFirst) _expression += ', ';
      isFirst = false;
      _visit(arg);
    }
    _expression += ')';
  }

  @override
  dynamic visitImplicitReceiver(ImplicitReceiver ast, dynamic context) {}

  @override
  dynamic visitThisReceiver(ThisReceiver ast, dynamic context) {}

  @override
  dynamic visitInterpolation(Interpolation ast, dynamic context) {
    for (var i = 0; i < ast.strings.length; i++) {
      _expression += ast.strings[i];
      if (i < ast.expressions.length) {
        _expression += '{{ ';
        _visit(ast.expressions[i]);
        _expression += ' }}';
      }
    }
  }

  @override
  dynamic visitKeyedRead(KeyedRead ast, dynamic context) {
    _visit(ast.receiver);
    _expression += '[';
    _visit(ast.key);
    _expression += ']';
  }

  @override
  dynamic visitLiteralArray(LiteralArray ast, dynamic context) {
    _expression += '[';
    var isFirst = true;
    for (final expression in ast.expressions) {
      if (!isFirst) _expression += ', ';
      isFirst = false;
      _visit(expression);
    }

    _expression += ']';
  }

  @override
  dynamic visitLiteralMap(LiteralMap ast, dynamic context) {
    _expression += '{';
    var isFirst = true;
    for (var i = 0; i < ast.keys.length; i++) {
      if (!isFirst) _expression += ', ';
      isFirst = false;
      final key = ast.keys[i];

      switch (key) {
        case LiteralMapSpreadKey():
          _expression += '...';
        case LiteralMapPropertyKey():
          // TS: JSON.stringify(key.key)
          _expression += key.quoted ? '"${key.key}"' : key.key;
          _expression += ': ';
      }

      _visit(ast.values[i]);
    }

    _expression += '}';
  }

  @override
  dynamic visitLiteralPrimitive(LiteralPrimitive ast, dynamic context) {
    final value = ast.value;
    if (value is String) {
      _expression += '"$value"';
    } else if (value is num) {
      _expression += jsNumberToString(value);
    } else {
      _expression += '$value';
    }
  }

  @override
  dynamic visitPrefixNot(PrefixNot ast, dynamic context) {
    _expression += '!';
    _visit(ast.expression);
  }

  @override
  dynamic visitTypeofExpression(TypeofExpression ast, dynamic context) {
    _expression += 'typeof ';
    _visit(ast.expression);
  }

  @override
  dynamic visitVoidExpression(VoidExpression ast, dynamic context) {
    _expression += 'void ';
    _visit(ast.expression);
  }

  @override
  dynamic visitNonNullAssert(NonNullAssert ast, dynamic context) {
    _visit(ast.expression);
    _expression += '!';
  }

  @override
  dynamic visitSafePropertyRead(SafePropertyRead ast, dynamic context) {
    _visit(ast.receiver);
    _expression += '?.${ast.name}';
  }

  @override
  dynamic visitSafeKeyedRead(SafeKeyedRead ast, dynamic context) {
    _visit(ast.receiver);
    _expression += '?.[';
    _visit(ast.key);
    _expression += ']';
  }

  @override
  dynamic visitTemplateLiteral(TemplateLiteral ast, dynamic context) {
    _expression += '`';
    for (var i = 0; i < ast.elements.length; i++) {
      _visit(ast.elements[i]);
      final expression = i < ast.expressions.length ? ast.expressions[i] : null;
      if (expression != null) {
        _expression += r'${';
        _visit(expression);
        _expression += '}';
      }
    }
    _expression += '`';
  }

  @override
  dynamic visitTemplateLiteralElement(
      TemplateLiteralElement ast, dynamic context) {
    _expression += ast.text;
  }

  @override
  dynamic visitTaggedTemplateLiteral(
      TaggedTemplateLiteral ast, dynamic context) {
    _visit(ast.tag);
    _visit(ast.template);
  }

  @override
  dynamic visitParenthesizedExpression(
      ParenthesizedExpression ast, dynamic context) {
    _expression += '(';
    _visit(ast.expression);
    _expression += ')';
  }

  @override
  dynamic visitRegularExpressionLiteral(
      RegularExpressionLiteral ast, dynamic context) {
    _expression += '/${ast.body}/${ast.flags ?? ''}';
  }

  @override
  dynamic visitSpreadElement(SpreadElement ast, dynamic context) {
    _expression += '...';
    _visit(ast.expression);
  }

  @override
  dynamic visitArrowFunction(ArrowFunction ast, dynamic context) {
    if (ast.parameters.length == 1) {
      _expression += ast.parameters[0].name;
    } else {
      _expression += '(${ast.parameters.map((e) => e.name).join(', ')})';
    }
    _expression += ' => ';
    _visit(ast.body);
  }

  void _visit(AST ast) {
    ast.visit(this);
  }
}

final _sharedUnparser = _Unparser();

String unparse(AST ast) {
  return _sharedUnparser.unparse(ast);
}

/// (unparsed AST, original source code of AST)
typedef UnparsedWithSpan = (String, String);

List<UnparsedWithSpan> unparseWithSpan(ASTWithSource ast) {
  final unparsed = <UnparsedWithSpan>[];
  final source = ast.source!;
  _RecursiveSpanUnparser(source).visitAll([ast.ast], unparsed);
  return unparsed;
}

class _RecursiveSpanUnparser extends RecursiveAstVisitor {
  _RecursiveSpanUnparser(this.source);

  final String source;

  void _recordUnparsed(
      AST ast, String spanKey, List<UnparsedWithSpan> unparsedList) {
    final (int start, int end) = switch (spanKey) {
      'nameSpan' => ((ast as ASTWithName).nameSpan.start, ast.nameSpan.end),
      'argumentSpan' => switch (ast) {
          Call() => (ast.argumentSpan.start, ast.argumentSpan.end),
          SafeCall() => (ast.argumentSpan.start, ast.argumentSpan.end),
          _ => throw StateError('no argumentSpan'),
        },
      _ => (ast.span.start, ast.span.end),
    };
    final prefix = spanKey == 'span' ? '' : '[$spanKey] ';
    final src = _jsSubstring(source, start, end);
    unparsedList.add((unparse(ast), prefix + src));
  }

  @override
  dynamic visit(AST ast, [dynamic context]) {
    final unparsedList = context as List<UnparsedWithSpan>;
    _recordUnparsed(ast, 'span', unparsedList);
    if (ast is ASTWithName) {
      _recordUnparsed(ast, 'nameSpan', unparsedList);
    }
    if (ast is Call || ast is SafeCall) {
      _recordUnparsed(ast, 'argumentSpan', unparsedList);
    }
    ast.visit(this, unparsedList);
  }
}

String _jsSubstring(String s, int start, int end) {
  start = start.clamp(0, s.length);
  end = end.clamp(0, s.length);
  return start <= end ? s.substring(start, end) : s.substring(end, start);
}
