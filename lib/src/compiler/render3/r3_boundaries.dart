// Ported from angular/packages/compiler/src/render3/r3_boundaries.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
// ignore_for_file: constant_identifier_names

import '../expression_parser/ast.dart' show AST;
import '../ml_parser/ast.dart' as html;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import '../template_parser/binding_parser.dart' show BindingParser;
import 'r3_ast.dart' as t;
import 'util.dart' show LET_PATTERN, parseLetParameters;

/// Pattern used to identify a boundary `when` expression.
final RegExp _WHEN_PATTERN = RegExp(r'^(when\s+)(.*)');

final RegExp _ALIAS_PATTERN =
    RegExp(r'^\s*[$A-Z_][0-9A-Z_$]*\s*=', caseSensitive: false);

List<t.Node> _visitChildren(html.Visitor visitor, List<html.Node> nodes) {
  return html.visitAll(visitor, nodes, nodes).cast<t.Node>().toList();
}

bool isConnectedBoundaryErrorBlock(String name) {
  return name == 'error';
}

({t.BoundaryBlock? node, List<ParseError> errors}) createBoundaryBlock(
  html.Block ast,
  List<html.Block> connectedBlocks,
  html.Visitor visitor,
  BindingParser bindingParser,
) {
  final errors = <ParseError>[];
  final errorBlocks = <t.BoundaryErrorBlock>[];

  if (ast.parameters.isNotEmpty) {
    errors.add(
        ParseError(ast.sourceSpan, '@boundary block cannot have parameters'));
  }

  for (var blockIndex = 0; blockIndex < connectedBlocks.length; blockIndex++) {
    final block = connectedBlocks[blockIndex];
    if (block.name != 'error') {
      errors.add(
        ParseError(block.sourceSpan,
            'Unrecognized @boundary connected block @${block.name}'),
      );
      continue;
    }
    final emptySpan =
        ParseSourceSpan(block.startSourceSpan.end, block.startSourceSpan.end);
    final contextVariables = <t.Variable>[
      t.Variable(r'$error', r'$error', emptySpan, emptySpan, emptySpan),
      t.Variable(r'$reset', r'$reset', emptySpan, emptySpan, emptySpan),
    ];
    AST? expression;

    for (final param in block.parameters) {
      final letMatch = LET_PATTERN.firstMatch(param.expression);
      final isAliasMatch = _ALIAS_PATTERN.hasMatch(param.expression);

      if (letMatch != null || isAliasMatch) {
        final expressionToParse =
            letMatch != null ? letMatch[1]! : param.expression;
        final variablesSpan = letMatch != null
            ? ParseSourceSpan(
                param.sourceSpan.start
                    .moveBy(letMatch[0]!.length - letMatch[1]!.length),
                param.sourceSpan.end,
              )
            : param.sourceSpan;

        parseLetParameters(
          param.sourceSpan,
          expressionToParse,
          variablesSpan,
          contextVariables,
          errors,
          (name, variableName, sourceSpan) {
            if (variableName != r'$error' && variableName != r'$reset') {
              errors.add(
                ParseError(
                  sourceSpan,
                  'Unknown context variable "$variableName". Only "\$error" and "\$reset" are allowed',
                ),
              );
            } else if (contextVariables.any((v) => v.name == name)) {
              errors.add(
                ParseError(
                    sourceSpan, 'Duplicate "let" parameter variable "$name"'),
              );
            }
          },
          '@error block',
          r'$error',
        );
        continue;
      }

      final whenMatch = _WHEN_PATTERN.firstMatch(param.expression);
      if (whenMatch != null) {
        if (expression != null) {
          errors.add(
            ParseError(param.sourceSpan,
                '@error block can only have one "when" expression'),
          );
        } else {
          final start = param.expression.indexOf(whenMatch[2]!);
          final end = start + whenMatch[2]!.length;
          final expressionAST = bindingParser.parseBinding(
            param.expression.substring(start, end),
            false,
            param.sourceSpan,
            param.sourceSpan.start.offset + start,
          );
          expression = expressionAST.ast;
        }
        continue;
      }

      errors.add(
        ParseError(
          param.sourceSpan,
          'Unrecognized @error block parameter "${param.expression}"',
        ),
      );
    }

    errorBlocks.add(
      t.BoundaryErrorBlock(
        _visitChildren(visitor, block.children),
        contextVariables,
        expression,
        block.nameSpan,
        block.sourceSpan,
        block.startSourceSpan,
        block.endSourceSpan,
        block.i18n,
      ),
    );
  }

  var hasUnconditionalErrorBlock = false;
  for (var i = 0; i < errorBlocks.length; i++) {
    final errorBlock = errorBlocks[i];
    if (errorBlock.expression == null) {
      if (hasUnconditionalErrorBlock) {
        errors.add(
          ParseError(
            errorBlock.sourceSpan,
            '@boundary block can only have one unconditional @error block',
          ),
        );
      } else if (i != errorBlocks.length - 1) {
        errors.add(
          ParseError(
            errorBlock.sourceSpan,
            'Unconditional @error block must be the last @error block in the boundary chain',
          ),
        );
      }
      hasUnconditionalErrorBlock = true;
    }
  }

  var wholeSourceSpan = ast.sourceSpan;
  final lastErrorBlock = errorBlocks.isNotEmpty ? errorBlocks.last : null;
  if (lastErrorBlock != null) {
    wholeSourceSpan = ParseSourceSpan(
        ast.startSourceSpan.start, lastErrorBlock.sourceSpan.end);
  }
  final endSourceSpan = errorBlocks.isNotEmpty
      ? errorBlocks[errorBlocks.length - 1].endSourceSpan
      : ast.endSourceSpan;

  final node = t.BoundaryBlock(
    _visitChildren(visitor, ast.children),
    errorBlocks,
    ast.nameSpan,
    wholeSourceSpan,
    ast.sourceSpan,
    ast.startSourceSpan,
    endSourceSpan,
    ast.i18n,
  );

  return (node: node, errors: errors);
}
