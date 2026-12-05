// Ported from angular/packages/compiler/src/render3/r3_content_blocks.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../ml_parser/ast.dart' as html;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import 'r3_ast.dart' as t;
import 'util.dart' show IDENTIFIER_PATTERN, LET_PATTERN;

/// Creates a content block from an HTML AST node.
({t.ContentBlock? node, List<ParseError> errors}) createContentBlock(
  html.Block ast,
  html.Visitor visitor,
) {
  final errors = <ParseError>[];
  if (ast.parameters.isEmpty || ast.parameters.length > 2) {
    errors.add(
      ParseError(
        ast.startSourceSpan,
        '@content block must have one or two parameters, e.g. '
        '"@content(header)" or "@content(items; let item, index)"',
      ),
    );
    return (node: null, errors: errors);
  }

  final nameParam = ast.parameters[0];
  final name = nameParam.expression.trim();
  if (name.contains(',')) {
    errors.add(
      ParseError(ast.startSourceSpan,
          '@content block must have exactly one name parameter'),
    );
    return (node: null, errors: errors);
  }

  if (!IDENTIFIER_PATTERN.hasMatch(name)) {
    errors.add(
      ParseError(nameParam.sourceSpan,
          '@content name must be a valid JavaScript identifier'),
    );
    return (node: null, errors: errors);
  }

  final variables = _parseContentBlockVariables(ast, errors);
  if (variables == null) {
    return (node: null, errors: errors);
  }

  final node = t.ContentBlock(
    name,
    variables,
    html.visitAll(visitor, ast.children, ast.children).cast<t.Node>().toList(),
    ast.nameSpan,
    ast.sourceSpan,
    ast.startSourceSpan,
    ast.endSourceSpan,
    ast.i18n,
  );
  return (node: node, errors: errors);
}

/// Parses the variables of a content block.
List<t.Variable>? _parseContentBlockVariables(
    html.Block ast, List<ParseError> errors) {
  final variables = <t.Variable>[];
  if (ast.parameters.length < 2) {
    return variables;
  }

  final varsParam = ast.parameters[1];
  final varsExpr = varsParam.expression.trim();
  final letMatch = LET_PATTERN.firstMatch(varsExpr);
  if (letMatch == null) {
    errors.add(
      ParseError(
        varsParam.sourceSpan,
        '@content block variables must start with "let", e.g. "let item, index"',
      ),
    );
    return null;
  }

  final varNames = letMatch[1]!.split(',').map((v) => v.trim()).toList();
  final variablesRawString = letMatch[1]!;
  final variablesStartOffset =
      varsParam.expression.indexOf(variablesRawString);
  final variablesStartLocation =
      varsParam.sourceSpan.start.moveBy(variablesStartOffset);

  var searchIndex = 0;
  for (var varName in varNames) {
    if (varName == '') {
      errors.add(ParseError(
          varsParam.sourceSpan, 'Invalid variable name in @content block'));
      continue;
    }

    ParseSourceSpan varSpan;
    final index = variablesRawString.indexOf(varName, searchIndex);
    final varStart = variablesStartLocation.moveBy(index);

    if (varName.contains('=')) {
      final eqIndex = varName.indexOf('=');
      final namePart = varName.substring(0, eqIndex).trim();
      final fullVarSpan =
          ParseSourceSpan(varStart, varStart.moveBy(varName.length));

      errors.add(
        ParseError(fullVarSpan,
            '@content block variables cannot be assigned a value'),
      );

      varName = namePart;
      varSpan = ParseSourceSpan(varStart, varStart.moveBy(varName.length));
    } else {
      varSpan = ParseSourceSpan(varStart, varStart.moveBy(varName.length));
    }

    if (!IDENTIFIER_PATTERN.hasMatch(varName)) {
      errors.add(
        ParseError(varSpan,
            'Variable name "$varName" must be a valid JavaScript identifier'),
      );
      searchIndex = index + varName.length;
      continue;
    }

    if (variables.any((v) => v.name == varName)) {
      errors.add(
        ParseError(
            varSpan, 'Duplicate variable name "$varName" in @content block'),
      );
      searchIndex = index + varName.length;
      continue;
    }

    // @content block variables cannot be assigned an explicit value in the template
    // (e.g. "let item = value"). Instead, they are assigned an argument of the calling render function
    // based on their positional index. For example if we have a @content block like
    // "@content(items; let item, index)" the render function for that block will be called like
    // "render(items, ctx[0], ctx[1])".
    variables.add(t.Variable(varName, '', varSpan, varSpan));
    searchIndex = index + varName.length;
  }
  return variables;
}
