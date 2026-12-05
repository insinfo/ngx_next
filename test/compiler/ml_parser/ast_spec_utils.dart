// Ported from angular/packages/compiler/test/ml_parser/ast_spec_utils.ts

import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/parser.dart';
import 'package:ngx_next/src/compiler/parse_util.dart';

List<List<Object?>> humanizeDom(ParseTreeResult parseResult,
    [bool addSourceSpan = false]) {
  if (parseResult.errors.isNotEmpty) {
    final errorString = parseResult.errors.join('\n');
    throw StateError('Unexpected parse errors:\n$errorString');
  }

  return humanizeNodes(parseResult.rootNodes, addSourceSpan);
}

List<List<Object?>> humanizeDomSourceSpans(ParseTreeResult parseResult) {
  return humanizeDom(parseResult, true);
}

List<List<Object?>> humanizeNodes(List<html.Node> nodes,
    [bool addSourceSpan = false]) {
  final humanizer = _Humanizer(addSourceSpan);
  html.visitAll(humanizer, nodes);
  return humanizer.result;
}

String humanizeLineColumn(ParseLocation location) {
  return '${location.line}:${location.col}';
}

class _Humanizer extends html.Visitor {
  _Humanizer(this.includeSourceSpan);

  final bool includeSourceSpan;
  final List<List<Object?>> result = [];
  int elDepth = 0;

  @override
  Object? visitElement(html.Element element, Object? context) {
    final res =
        _appendContext(element, [html.Element, element.name, elDepth++]);
    if (element.isSelfClosing) {
      res.add('#selfClosing');
    }
    if (includeSourceSpan) {
      res.add(element.startSourceSpan.toString());
      res.add(element.endSourceSpan?.toString());
    }
    result.add(res);
    html.visitAll(this, element.attrs);
    html.visitAll(this, element.children);
    elDepth--;
    return null;
  }

  @override
  Object? visitAttribute(html.Attribute attribute, Object? context) {
    final valueTokens = attribute.valueTokens ?? [];
    final res = _appendContext(attribute, [
      html.Attribute,
      attribute.name,
      attribute.value,
      ...valueTokens.map((token) => token.parts),
    ]);
    result.add(res);
    return null;
  }

  @override
  Object? visitText(html.Text text, Object? context) {
    final res = _appendContext(text, [
      html.Text,
      text.value,
      elDepth,
      ...text.tokens.map((token) => token.parts),
    ]);
    result.add(res);
    return null;
  }

  @override
  Object? visitComment(html.Comment comment, Object? context) {
    final res = _appendContext(comment, [html.Comment, comment.value, elDepth]);
    result.add(res);
    return null;
  }

  @override
  Object? visitExpansion(html.Expansion expansion, Object? context) {
    final res = _appendContext(expansion, [
      html.Expansion,
      expansion.switchValue,
      expansion.type,
      elDepth++,
    ]);
    result.add(res);
    html.visitAll(this, expansion.cases);
    elDepth--;
    return null;
  }

  @override
  Object? visitExpansionCase(
      html.ExpansionCase expansionCase, Object? context) {
    final res = _appendContext(expansionCase, [
      html.ExpansionCase,
      expansionCase.value,
      elDepth,
    ]);
    result.add(res);
    return null;
  }

  @override
  Object? visitBlock(html.Block block, Object? context) {
    final res = _appendContext(block, [html.Block, block.name, elDepth++]);
    if (includeSourceSpan) {
      res.add(block.startSourceSpan.toString());
      res.add(block.endSourceSpan?.toString());
    }
    result.add(res);
    html.visitAll(this, block.parameters);
    html.visitAll(this, block.children);
    elDepth--;
    return null;
  }

  @override
  Object? visitBlockParameter(html.BlockParameter parameter, Object? context) {
    result.add(
        _appendContext(parameter, [html.BlockParameter, parameter.expression]));
    return null;
  }

  @override
  Object? visitLetDeclaration(html.LetDeclaration decl, Object? context) {
    final res =
        _appendContext(decl, [html.LetDeclaration, decl.name, decl.value]);

    if (includeSourceSpan) {
      res.add(decl.nameSpan.toString());
      res.add(decl.valueSpan.toString());
    }

    result.add(res);
    return null;
  }

  List<Object?> _appendContext(html.Node ast, List<Object?> input) {
    if (!includeSourceSpan) return input;
    input.add(ast.sourceSpan.toString());
    if (ast.sourceSpan.fullStart.offset != ast.sourceSpan.start.offset) {
      input.add(
        ast.sourceSpan.fullStart.file.content.substring(
          ast.sourceSpan.fullStart.offset,
          ast.sourceSpan.end.offset,
        ),
      );
    }
    return input;
  }
}
