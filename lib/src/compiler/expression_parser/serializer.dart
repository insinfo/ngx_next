// Ported from angular/packages/compiler/src/expression_parser/serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:math' as math;

import 'ast.dart' as expr;

/// Serializes the given AST into a normalized string format.
String serialize(expr.ASTWithSource expression) {
  return expression.visit(_SerializeExpressionVisitor()) as String;
}

class _SerializeExpressionVisitor extends expr.AstVisitor {
  String _visit(expr.AST ast, dynamic context) =>
      ast.visit(this, context) as String;

  @override
  String visitUnary(expr.Unary ast, dynamic context) {
    final inner = _visit(ast.expr, context);

    if (ast.isPrefix) {
      final space = inner.startsWith(ast.operator[0]) ? ' ' : '';
      return '${ast.operator}$space$inner';
    }

    return '$inner${ast.operator}';
  }

  @override
  String visitBinary(expr.Binary ast, dynamic context) {
    return '${_visit(ast.left, context)} ${ast.operation} ${_visit(ast.right, context)}';
  }

  @override
  String visitChain(expr.Chain ast, dynamic context) {
    return ast.expressions.map((e) => _visit(e, context)).join('; ');
  }

  @override
  String visitConditional(expr.Conditional ast, dynamic context) {
    return '${_visit(ast.condition, context)} ? ${_visit(ast.trueExp, context)} : '
        '${_visit(ast.falseExp, context)}';
  }

  @override
  String visitThisReceiver(expr.ThisReceiver ast, dynamic context) {
    return 'this';
  }

  @override
  String visitImplicitReceiver(expr.ImplicitReceiver ast, dynamic context) {
    return '';
  }

  @override
  String visitInterpolation(expr.Interpolation ast, dynamic context) {
    return _interleave<String>(
      ast.strings,
      ast.expressions.map((e) => _visit(e, context)).toList(),
    ).join('');
  }

  @override
  String visitKeyedRead(expr.KeyedRead ast, dynamic context) {
    return '${_visit(ast.receiver, context)}[${_visit(ast.key, context)}]';
  }

  @override
  String visitLiteralArray(expr.LiteralArray ast, dynamic context) {
    return '[${ast.expressions.map((e) => _visit(e, context)).join(', ')}]';
  }

  @override
  String visitLiteralMap(expr.LiteralMap ast, dynamic context) {
    final entries = _zip<String, String>(
      ast.keys.map((literal) {
        if (literal is expr.LiteralMapPropertyKey) {
          return literal.quoted ? "'${literal.key}'" : literal.key;
        }
        return '...';
      }).toList(),
      ast.values.map((value) => _visit(value, context)).toList(),
    ).map((pair) => '${pair.$1}: ${pair.$2}').join(', ');
    return '{$entries}';
  }

  @override
  String visitLiteralPrimitive(expr.LiteralPrimitive ast, dynamic context) {
    final value = ast.value;
    if (value == null) return 'null';

    if (value is num) return expr.jsNumberToString(value);
    if (value is bool) return value.toString();
    if (value is expr.Undefined) return 'undefined';
    if (value is String) return "'${value.replaceAll("'", r"\'")}'";
    throw StateError('Unsupported primitive type: $value');
  }

  @override
  String visitPipe(expr.BindingPipe ast, dynamic context) {
    return '${_visit(ast.exp, context)} | ${ast.name}';
  }

  @override
  String visitPrefixNot(expr.PrefixNot ast, dynamic context) {
    return '!${_visit(ast.expression, context)}';
  }

  @override
  String visitNonNullAssert(expr.NonNullAssert ast, dynamic context) {
    return '${_visit(ast.expression, context)}!';
  }

  @override
  String visitPropertyRead(expr.PropertyRead ast, dynamic context) {
    if (ast.receiver is expr.ImplicitReceiver ||
        ast.receiver is expr.ThisReceiver) {
      return ast.name;
    } else {
      return '${_visit(ast.receiver, context)}.${ast.name}';
    }
  }

  @override
  String visitSafePropertyRead(expr.SafePropertyRead ast, dynamic context) {
    return '${_visit(ast.receiver, context)}?.${ast.name}';
  }

  @override
  String visitSafeKeyedRead(expr.SafeKeyedRead ast, dynamic context) {
    return '${_visit(ast.receiver, context)}?.[${_visit(ast.key, context)}]';
  }

  @override
  String visitCall(expr.Call ast, dynamic context) {
    return '${_visit(ast.receiver, context)}('
        '${ast.args.map((e) => _visit(e, context)).join(', ')})';
  }

  @override
  String visitSafeCall(expr.SafeCall ast, dynamic context) {
    return '${_visit(ast.receiver, context)}?.('
        '${ast.args.map((e) => _visit(e, context)).join(', ')})';
  }

  @override
  String visitTypeofExpression(expr.TypeofExpression ast, dynamic context) {
    return 'typeof ${_visit(ast.expression, context)}';
  }

  @override
  String visitVoidExpression(expr.VoidExpression ast, dynamic context) {
    return 'void ${_visit(ast.expression, context)}';
  }

  @override
  String visitRegularExpressionLiteral(
      expr.RegularExpressionLiteral ast, dynamic context) {
    return '/${ast.body}/${ast.flags ?? ''}';
  }

  @override
  String visitArrowFunction(expr.ArrowFunction ast, dynamic context) {
    String params;

    if (ast.parameters.length == 1) {
      params = ast.parameters[0].name;
    } else {
      params = '(${ast.parameters.map((e) => e.name).join(', ')})';
    }

    return '$params => ${_visit(ast.body, context)}';
  }

  @override
  String visitASTWithSource(expr.ASTWithSource ast, dynamic context) {
    return _visit(ast.ast, context);
  }

  @override
  String visitTemplateLiteral(expr.TemplateLiteral ast, dynamic context) {
    var result = '';
    for (var i = 0; i < ast.elements.length; i++) {
      result += _visit(ast.elements[i], context);
      final expression = i < ast.expressions.length ? ast.expressions[i] : null;
      if (expression != null) {
        result += '\${${_visit(expression, context)}}';
      }
    }
    return '`$result`';
  }

  @override
  String visitTemplateLiteralElement(
      expr.TemplateLiteralElement ast, dynamic context) {
    return ast.text;
  }

  @override
  String visitTaggedTemplateLiteral(
      expr.TaggedTemplateLiteral ast, dynamic context) {
    return _visit(ast.tag, context) + _visit(ast.template, context);
  }

  @override
  String visitSpreadElement(expr.SpreadElement ast, dynamic context) {
    return '...${_visit(ast.expression, context)}';
  }

  /// Dart port: not defined in TS, where the missing method yields `undefined`, which
  /// `Array.prototype.join` renders as an empty string (e.g. `foo(bar, )`).
  @override
  String visitEmptyExpr(expr.EmptyExpr ast, dynamic context) {
    return '';
  }

  @override
  String visitParenthesizedExpression(
      expr.ParenthesizedExpression ast, dynamic context) {
    return '(${_visit(ast.expression, context)})';
  }
}

/// Zips the two input arrays into a single array of pairs of elements at the same index.
List<(Left, Right)> _zip<Left, Right>(List<Left> left, List<Right> right) {
  if (left.length != right.length) throw StateError('Array lengths must match');

  return [for (var i = 0; i < left.length; i++) (left[i], right[i])];
}

/// Interleaves the two arrays, starting with the first item on the left, then the first item
/// on the right, second item from the left, and so on. When the first array's items are exhausted,
/// the remaining items from the other array are included with no interleaving.
List<T> _interleave<T>(List<T> left, List<T> right) {
  final result = <T>[];

  for (var index = 0; index < math.max(left.length, right.length); index++) {
    if (index < left.length) result.add(left[index]);
    if (index < right.length) result.add(right[index]);
  }

  return result;
}
