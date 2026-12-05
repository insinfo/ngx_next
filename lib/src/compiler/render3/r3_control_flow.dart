// Ported from angular/packages/compiler/src/render3/r3_control_flow.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * The TS `{node, errors}` result objects are Dart records.
// ignore_for_file: constant_identifier_names

import '../expression_parser/ast.dart'
    show AST, ASTWithSource, BindingPipe, EmptyExpr, RecursiveAstVisitor;
import '../ml_parser/ast.dart' as html;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import '../template_parser/binding_parser.dart' show BindingParser;
import 'r3_ast.dart' as t;
import 'util.dart' show IDENTIFIER_PATTERN, LET_PATTERN, parseLetParameters;

/// Pattern for the expression in a for loop block.
final RegExp _FOR_LOOP_EXPRESSION_PATTERN =
    RegExp(r'^\s*([0-9A-Za-z_$]*)\s+of\s+([\S\s]*)');

/// Pattern for the tracking expression in a for loop block.
final RegExp _FOR_LOOP_TRACK_PATTERN = RegExp(r'^track\s+([\S\s]*)');

/// Pattern for the `as` expression in a conditional block.
final RegExp _CONDITIONAL_ALIAS_PATTERN = RegExp(r'^(as\s+)(.*)');

/// Names of variables that are allowed to be used in the `let` expression of a `for` loop.
const Set<String> _ALLOWED_FOR_LOOP_LET_VARIABLES = <String>{
  r'$index',
  r'$first',
  r'$last',
  r'$even',
  r'$odd',
  r'$count',
};

/// Visits [nodes] (the children of a block) with the template transform [visitor].
List<t.Node> _visitChildren(html.Visitor visitor, List<html.Node> nodes) {
  return html.visitAll(visitor, nodes, nodes).cast<t.Node>().toList();
}

/// Predicate function that determines if a block with
/// a specific name cam be connected to a `for` block.
bool isConnectedForLoopBlock(String name) {
  return name == 'empty';
}

/// Predicate function that determines if a block with
/// a specific name cam be connected to an `if` block.
bool isConnectedIfLoopBlock(String name) {
  return name == 'else' || name == 'else if';
}

/// Creates an `if` loop block from an HTML AST node.
({t.IfBlock? node, List<ParseError> errors}) createIfBlock(
  html.Block ast,
  List<html.Block> connectedBlocks,
  html.Visitor visitor,
  BindingParser bindingParser,
) {
  final errors = _validateIfConnectedBlocks(connectedBlocks);
  final branches = <t.IfBlockBranch>[];
  final mainBlockParams =
      _parseConditionalBlockParameters(ast, errors, bindingParser);

  if (mainBlockParams != null) {
    branches.add(
      t.IfBlockBranch(
        mainBlockParams.expression,
        _visitChildren(visitor, ast.children),
        mainBlockParams.expressionAlias,
        ast.sourceSpan,
        ast.startSourceSpan,
        ast.endSourceSpan,
        ast.nameSpan,
        ast.i18n,
      ),
    );
  }

  for (final block in connectedBlocks) {
    if (block.name == 'else if') {
      final params =
          _parseConditionalBlockParameters(block, errors, bindingParser);

      if (params != null) {
        final children = _visitChildren(visitor, block.children);
        branches.add(
          t.IfBlockBranch(
            params.expression,
            children,
            params.expressionAlias,
            block.sourceSpan,
            block.startSourceSpan,
            block.endSourceSpan,
            block.nameSpan,
            block.i18n,
          ),
        );
      }
    } else if (block.name == 'else') {
      final children = _visitChildren(visitor, block.children);
      branches.add(
        t.IfBlockBranch(
          null,
          children,
          null,
          block.sourceSpan,
          block.startSourceSpan,
          block.endSourceSpan,
          block.nameSpan,
          block.i18n,
        ),
      );
    }
  }

  // The outer IfBlock should have a span that encapsulates all branches.
  final ifBlockStartSourceSpan =
      branches.isNotEmpty ? branches[0].startSourceSpan : ast.startSourceSpan;
  final ifBlockEndSourceSpan = branches.isNotEmpty
      ? branches[branches.length - 1].endSourceSpan
      : ast.endSourceSpan;

  var wholeSourceSpan = ast.sourceSpan;
  final lastBranch = branches.isNotEmpty ? branches[branches.length - 1] : null;
  if (lastBranch != null) {
    wholeSourceSpan = ParseSourceSpan(
        ifBlockStartSourceSpan.start, lastBranch.sourceSpan.end);
  }

  return (
    node: t.IfBlock(
      branches,
      wholeSourceSpan,
      ast.startSourceSpan,
      ifBlockEndSourceSpan,
      ast.nameSpan,
    ),
    errors: errors,
  );
}

/// Creates a `for` loop block from an HTML AST node.
({t.ForLoopBlock? node, List<ParseError> errors}) createForLoop(
  html.Block ast,
  List<html.Block> connectedBlocks,
  html.Visitor visitor,
  BindingParser bindingParser,
) {
  final errors = <ParseError>[];
  final params = _parseForLoopParameters(ast, errors, bindingParser);
  t.ForLoopBlock? node;
  t.ForLoopBlockEmpty? empty;

  for (final block in connectedBlocks) {
    if (block.name == 'empty') {
      if (empty != null) {
        errors.add(ParseError(
            block.sourceSpan, '@for loop can only have one @empty block'));
      } else if (block.parameters.isNotEmpty) {
        errors.add(
            ParseError(block.sourceSpan, '@empty block cannot have parameters'));
      } else {
        empty = t.ForLoopBlockEmpty(
          _visitChildren(visitor, block.children),
          block.sourceSpan,
          block.startSourceSpan,
          block.endSourceSpan,
          block.nameSpan,
          block.i18n,
        );
      }
    } else {
      errors.add(ParseError(
          block.sourceSpan, 'Unrecognized @for loop block "${block.name}"'));
    }
  }

  if (params != null) {
    // The `for` block has a main span that includes the `empty` branch. For only the span of the
    // main `for` body, use `mainSourceSpan`.
    final endSpan = empty?.endSourceSpan ?? ast.endSourceSpan;
    final sourceSpan = ParseSourceSpan(
      ast.sourceSpan.start,
      endSpan?.end ?? ast.sourceSpan.end,
    );
    ASTWithSource? trackExpression;
    ParseSourceSpan? trackKeywordSpan;

    final trackBy = params.trackBy;
    if (trackBy == null) {
      trackExpression = trackKeywordSpan = null;
      errors.add(ParseError(
          ast.startSourceSpan, '@for loop must have a "track" expression'));
    } else {
      trackExpression = trackBy.expression;
      trackKeywordSpan = trackBy.keywordSpan;
      _validateTrackByExpression(
          trackBy.expression, trackBy.keywordSpan, errors);
    }

    node = t.ForLoopBlock(
      params.itemName,
      params.expression,
      trackExpression,
      trackKeywordSpan,
      params.context,
      _visitChildren(visitor, ast.children),
      empty,
      sourceSpan,
      ast.sourceSpan,
      ast.startSourceSpan,
      endSpan,
      ast.nameSpan,
      ast.i18n,
    );
  }

  return (node: node, errors: errors);
}

/// Creates a switch block from an HTML AST node.
({t.SwitchBlock? node, List<ParseError> errors}) createSwitchBlock(
  html.Block ast,
  html.Visitor visitor,
  BindingParser bindingParser,
) {
  final errors = _validateSwitchBlock(ast);
  final primaryExpression = ast.parameters.isNotEmpty
      ? _parseBlockParameterToBinding(ast.parameters[0], bindingParser)
      : bindingParser.parseBinding('', false, ast.sourceSpan, 0);
  final groups = <t.SwitchBlockCaseGroup>[];
  final unknownBlocks = <t.UnknownBlock>[];
  var collectedCases = <t.SwitchBlockCase>[];
  ParseSourceSpan? firstCaseStart;
  t.SwitchExhaustiveCheck? exhaustiveCheck;

  // Here we assume that all the blocks are valid given that we validated them above.
  for (final node in ast.children) {
    if (node is! html.Block) {
      continue;
    }

    if ((node.name != 'case' || node.parameters.isEmpty) &&
        node.name != 'default' &&
        node.name != 'default never') {
      unknownBlocks
          .add(t.UnknownBlock(node.name, node.sourceSpan, node.nameSpan));
      continue;
    }

    if (exhaustiveCheck != null) {
      errors.add(
        ParseError(
          node.sourceSpan,
          '@default block with "never" parameter must be the last case in a switch',
        ),
      );
    }

    final isCase = node.name == 'case';
    AST? expression;

    if (isCase) {
      expression =
          _parseBlockParameterToBinding(node.parameters[0], bindingParser);
    } else if (node.name == 'default never') {
      if (node.parameters.isNotEmpty) {
        expression =
            _parseBlockParameterToBinding(node.parameters[0], bindingParser);
      }

      final endSourceSpan = node.endSourceSpan;
      if (node.children.isNotEmpty ||
          (endSourceSpan != null &&
              endSourceSpan.start.offset != endSourceSpan.end.offset)) {
        errors.add(
          ParseError(
            node.sourceSpan,
            '@default block with "never" parameter cannot have a body',
          ),
        );
      }

      if (collectedCases.isNotEmpty) {
        errors.add(
          ParseError(
            node.sourceSpan,
            'A @case block with no body cannot be followed by a @default block with "never" parameter',
          ),
        );
      }

      exhaustiveCheck = t.SwitchExhaustiveCheck(
        expression,
        node.sourceSpan,
        node.startSourceSpan,
        node.endSourceSpan,
        node.nameSpan,
      );
      continue;
    }

    final switchCase = t.SwitchBlockCase(
      expression,
      node.sourceSpan,
      node.startSourceSpan,
      node.endSourceSpan,
      node.nameSpan,
    );
    collectedCases.add(switchCase);

    // We need to take into account that some cases might have an empty body. ({})
    final nodeEndSourceSpan = node.endSourceSpan;
    final caseWithoutBody = node.children.isEmpty &&
        nodeEndSourceSpan != null &&
        nodeEndSourceSpan.start.offset == nodeEndSourceSpan.end.offset;

    if (caseWithoutBody) {
      firstCaseStart ??= node.sourceSpan;
      // we'll collect the cases until we find a body.
      continue;
    }

    var sourceSpan = node.sourceSpan;
    var startSourceSpan = node.startSourceSpan;
    if (firstCaseStart != null) {
      // We need to create a new sourceSpan that represents all the cases that fallthrough to a single block body
      sourceSpan = ParseSourceSpan(firstCaseStart.start, node.sourceSpan.end);
      startSourceSpan =
          ParseSourceSpan(firstCaseStart.start, node.startSourceSpan.end);
      firstCaseStart = null;
    }

    final group = t.SwitchBlockCaseGroup(
      collectedCases,
      _visitChildren(visitor, node.children),
      sourceSpan,
      startSourceSpan,
      node.endSourceSpan,
      node.nameSpan,
      node.i18n,
    );
    groups.add(group);
    collectedCases = <t.SwitchBlockCase>[];
  }

  final node = t.SwitchBlock(
    primaryExpression,
    groups,
    unknownBlocks,
    exhaustiveCheck,
    ast.sourceSpan,
    ast.startSourceSpan,
    ast.endSourceSpan,
    ast.nameSpan,
  );

  return (node: node, errors: errors);
}

class _ForLoopTrackBy {
  _ForLoopTrackBy(this.expression, this.keywordSpan);

  final ASTWithSource expression;
  final ParseSourceSpan keywordSpan;
}

class _ForLoopParameters {
  _ForLoopParameters(this.itemName, this.expression, this.context);

  final t.Variable itemName;
  _ForLoopTrackBy? trackBy;
  final ASTWithSource expression;
  final List<t.Variable> context;
}

/// Parses the parameters of a `for` loop block.
_ForLoopParameters? _parseForLoopParameters(
  html.Block block,
  List<ParseError> errors,
  BindingParser bindingParser,
) {
  if (block.parameters.isEmpty) {
    errors.add(ParseError(
        block.startSourceSpan, '@for loop does not have an expression'));
    return null;
  }

  final expressionParam = block.parameters[0];
  final secondaryParams = block.parameters.sublist(1);
  final stripped = _stripOptionalParentheses(expressionParam, errors);
  final match = stripped == null
      ? null
      : _FOR_LOOP_EXPRESSION_PATTERN.firstMatch(stripped);

  if (match == null || match[2]!.trim().isEmpty) {
    errors.add(
      ParseError(
        expressionParam.sourceSpan,
        'Cannot parse expression. @for loop expression must match the pattern "<identifier> of <expression>"',
      ),
    );
    return null;
  }

  final itemName = match[1]!;
  final rawExpression = match[2]!;
  if (_ALLOWED_FOR_LOOP_LET_VARIABLES.contains(itemName)) {
    errors.add(
      ParseError(
        expressionParam.sourceSpan,
        '@for loop item name cannot be one of ${_ALLOWED_FOR_LOOP_LET_VARIABLES.join(', ')}.',
      ),
    );
  }

  // `expressionParam.expression` contains the variable declaration and the expression of the
  // for...of statement, i.e. 'user of users' The variable of a ForOfStatement is _only_ the "const
  // user" part and does not include "of x".
  final variableName = expressionParam.expression.split(' ')[0];
  final variableSpan = ParseSourceSpan(
    expressionParam.sourceSpan.start,
    expressionParam.sourceSpan.start.moveBy(variableName.length),
  );
  final result = _ForLoopParameters(
    t.Variable(itemName, r'$implicit', variableSpan, variableSpan),
    _parseBlockParameterToBinding(expressionParam, bindingParser, rawExpression),
    _ALLOWED_FOR_LOOP_LET_VARIABLES.map((variableName) {
      // Give ambiently-available context variables empty spans at the end of
      // the start of the `for` block, since they are not explicitly defined.
      final emptySpanAfterForBlockStart = ParseSourceSpan(
        block.startSourceSpan.end,
        block.startSourceSpan.end,
      );
      return t.Variable(
        variableName,
        variableName,
        emptySpanAfterForBlockStart,
        emptySpanAfterForBlockStart,
      );
    }).toList(),
  );

  for (final param in secondaryParams) {
    final letMatch = LET_PATTERN.firstMatch(param.expression);

    if (letMatch != null) {
      final variablesSpan = ParseSourceSpan(
        param.sourceSpan.start
            .moveBy(letMatch[0]!.length - letMatch[1]!.length),
        param.sourceSpan.end,
      );
      parseLetParameters(
        param.sourceSpan,
        letMatch[1]!,
        variablesSpan,
        result.context,
        errors,
        (name, variableName, sourceSpan) {
          if (!_ALLOWED_FOR_LOOP_LET_VARIABLES.contains(variableName)) {
            errors.add(
              ParseError(
                sourceSpan,
                'Unknown "let" parameter variable "$variableName". The allowed variables are: ${_ALLOWED_FOR_LOOP_LET_VARIABLES.join(', ')}',
              ),
            );
          } else if (name == itemName) {
            errors.add(
              ParseError(
                sourceSpan,
                'Invalid @for loop "let" parameter. Variable cannot be called "$itemName"',
              ),
            );
          } else if (result.context.any((v) => v.name == name)) {
            errors.add(
              ParseError(sourceSpan,
                  'Duplicate "let" parameter variable "$variableName"'),
            );
          }
        },
        '@for loop',
      );
      continue;
    }

    final trackMatch = _FOR_LOOP_TRACK_PATTERN.firstMatch(param.expression);

    if (trackMatch != null) {
      if (result.trackBy != null) {
        errors.add(
          ParseError(param.sourceSpan,
              '@for loop can only have one "track" expression'),
        );
      } else {
        final expression = _parseBlockParameterToBinding(
            param, bindingParser, trackMatch[1]!);
        if (expression.ast is EmptyExpr) {
          errors.add(
            ParseError(block.startSourceSpan,
                '@for loop must have a "track" expression'),
          );
        }
        final keywordSpan = ParseSourceSpan(
          param.sourceSpan.start,
          param.sourceSpan.start.moveBy('track'.length),
        );
        result.trackBy = _ForLoopTrackBy(expression, keywordSpan);
      }
      continue;
    }

    errors.add(
      ParseError(param.sourceSpan,
          'Unrecognized @for loop parameter "${param.expression}"'),
    );
  }

  return result;
}

void _validateTrackByExpression(
  ASTWithSource expression,
  ParseSourceSpan parseSourceSpan,
  List<ParseError> errors,
) {
  final visitor = _PipeVisitor();
  expression.ast.visit(visitor);
  if (visitor.hasPipe) {
    errors.add(
        ParseError(parseSourceSpan, 'Cannot use pipes in track expressions'));
  }
}

/// Checks that the shape of the blocks connected to an
/// `@if` block is correct. Returns an array of errors.
List<ParseError> _validateIfConnectedBlocks(List<html.Block> connectedBlocks) {
  final errors = <ParseError>[];
  var hasElse = false;

  for (var i = 0; i < connectedBlocks.length; i++) {
    final block = connectedBlocks[i];

    if (block.name == 'else') {
      if (hasElse) {
        errors.add(
          ParseError(
              block.startSourceSpan, 'Conditional can only have one @else block'),
        );
      } else if (connectedBlocks.length > 1 &&
          i < connectedBlocks.length - 1) {
        errors.add(
          ParseError(block.startSourceSpan,
              '@else block must be last inside the conditional'),
        );
      } else if (block.parameters.isNotEmpty) {
        errors.add(ParseError(
            block.startSourceSpan, '@else block cannot have parameters'));
      }
      hasElse = true;
    } else if (block.name != 'else if') {
      errors.add(
        ParseError(block.startSourceSpan,
            'Unrecognized conditional block @${block.name}'),
      );
    }
  }

  return errors;
}

/// Checks that the shape of a `switch` block is valid. Returns an array of errors.
List<ParseError> _validateSwitchBlock(html.Block ast) {
  final errors = <ParseError>[];
  var hasDefault = false;

  if (ast.parameters.length != 1) {
    errors.add(
      ParseError(
          ast.startSourceSpan, '@switch block must have exactly one parameter'),
    );
    return errors;
  }

  for (final node in ast.children) {
    // Skip over comments and empty text nodes inside the switch block.
    // Empty text nodes can be used for formatting while comments don't affect the runtime.
    if (node is html.Comment ||
        (node is html.Text && node.value.trim().isEmpty)) {
      continue;
    }

    if (node is! html.Block ||
        (node.name != 'case' &&
            node.name != 'default' &&
            node.name != 'default never')) {
      errors.add(
        ParseError(node.sourceSpan,
            '@switch block can only contain @case and @default blocks'),
      );
      continue;
    }

    if (node.name == 'default never') {
      if (hasDefault) {
        errors.add(
          ParseError(node.startSourceSpan,
              '@switch block can only have one @default block'),
        );
      }
      hasDefault = true;
    } else if (node.name == 'default') {
      if (hasDefault) {
        errors.add(
          ParseError(node.startSourceSpan,
              '@switch block can only have one @default block'),
        );
      } else if (node.parameters.isNotEmpty) {
        errors.add(ParseError(
            node.startSourceSpan, '@default block cannot have parameters'));
      }
      hasDefault = true;
    } else if (node.name == 'case' && node.parameters.length != 1) {
      errors.add(
        ParseError(node.startSourceSpan,
            '@case block must have exactly one parameter'),
      );
    }
  }

  return errors;
}

/// Parses a block parameter into a binding AST.
/// [ast] Block parameter that should be parsed.
/// [bindingParser] Parser that the expression should be parsed with.
/// [part] Specific part of the expression that should be parsed.
ASTWithSource _parseBlockParameterToBinding(
  html.BlockParameter ast,
  BindingParser bindingParser, [
  String? part,
]) {
  int start;
  int end;

  if (part != null) {
    // Note: `lastIndexOf` here should be enough to know the start index of the expression,
    // because we know that it'll be at the end of the param. Ideally we could use the `d`
    // flag when matching via regex and get the index from `match.indices`, but it's unclear
    // if we can use it yet since it's a relatively new feature. See:
    // https://github.com/tc39/proposal-regexp-match-indices
    final lastIndex = ast.expression.lastIndexOf(part);
    start = lastIndex < 0 ? 0 : lastIndex;
    end = start + part.length;
  } else {
    start = 0;
    end = ast.expression.length;
  }

  return bindingParser.parseBinding(
    ast.expression.substring(start, end),
    false,
    ast.sourceSpan,
    ast.sourceSpan.start.offset + start,
  );
}

/// Parses the parameter of a conditional block (`if` or `else if`).
({AST expression, t.Variable? expressionAlias})?
    _parseConditionalBlockParameters(
  html.Block block,
  List<ParseError> errors,
  BindingParser bindingParser,
) {
  if (block.parameters.isEmpty) {
    errors.add(
      ParseError(
          block.startSourceSpan, 'Conditional block does not have an expression'),
    );
    return null;
  }

  final expression =
      _parseBlockParameterToBinding(block.parameters[0], bindingParser);
  t.Variable? expressionAlias;

  // Start from 1 since we processed the first parameter already.
  for (var i = 1; i < block.parameters.length; i++) {
    final param = block.parameters[i];
    final aliasMatch = _CONDITIONAL_ALIAS_PATTERN.firstMatch(param.expression);

    // For now conditionals can only have an `as` parameter.
    // We may want to rework this later if we add more.
    if (aliasMatch == null) {
      errors.add(
        ParseError(
          param.sourceSpan,
          'Unrecognized conditional parameter "${param.expression}"',
        ),
      );
    } else if (block.name != 'if' && block.name != 'else if') {
      errors.add(
        ParseError(
          param.sourceSpan,
          '"as" expression is only allowed on `@if` and `@else if` blocks',
        ),
      );
    } else if (expressionAlias != null) {
      errors.add(
        ParseError(
            param.sourceSpan, 'Conditional can only have one "as" expression'),
      );
    } else {
      final name = aliasMatch[2]!.trim();

      if (IDENTIFIER_PATTERN.hasMatch(name)) {
        final variableStart =
            param.sourceSpan.start.moveBy(aliasMatch[1]!.length);
        final variableSpan =
            ParseSourceSpan(variableStart, variableStart.moveBy(name.length));
        expressionAlias = t.Variable(name, name, variableSpan, variableSpan);
      } else {
        errors.add(
          ParseError(param.sourceSpan,
              '"as" expression must be a valid JavaScript identifier'),
        );
      }
    }
  }

  return (expression: expression, expressionAlias: expressionAlias);
}

final RegExp _spaceRegex = RegExp(r'^\s$');

/// Strips optional parentheses around from a control from expression parameter.
String? _stripOptionalParentheses(
    html.BlockParameter param, List<ParseError> errors) {
  final expression = param.expression;
  var openParens = 0;
  var start = 0;
  var end = expression.length - 1;

  for (var i = 0; i < expression.length; i++) {
    final char = expression[i];

    if (char == '(') {
      start = i + 1;
      openParens++;
    } else if (_spaceRegex.hasMatch(char)) {
      continue;
    } else {
      break;
    }
  }

  if (openParens == 0) {
    return expression;
  }

  for (var i = expression.length - 1; i > -1; i--) {
    final char = expression[i];

    if (char == ')') {
      end = i;
      openParens--;
      if (openParens == 0) {
        break;
      }
    } else if (_spaceRegex.hasMatch(char)) {
      continue;
    } else {
      break;
    }
  }

  if (openParens != 0) {
    errors.add(ParseError(param.sourceSpan, 'Unclosed parentheses in expression'));
    return null;
  }

  return expression.substring(start, end < start ? start : end);
}

class _PipeVisitor extends RecursiveAstVisitor {
  bool hasPipe = false;

  @override
  dynamic visitPipe(BindingPipe ast, dynamic context) {
    hasPipe = true;
  }
}
