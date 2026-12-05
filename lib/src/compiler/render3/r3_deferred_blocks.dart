// Ported from angular/packages/compiler/src/render3/r3_deferred_blocks.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * The TS `{node, errors}` result objects are Dart records.
// * Errors thrown while parsing connected blocks are [StateError]s (TS: `Error`), whose message is
//   reported.
// ignore_for_file: constant_identifier_names

import '../ml_parser/ast.dart' as html;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import '../template_parser/binding_parser.dart' show BindingParser;
import 'r3_ast.dart' as t;
import 'r3_deferred_triggers.dart'
    show
        getTriggerParametersStart,
        parseDeferredTime,
        parseNeverTrigger,
        parseOnTrigger,
        parseWhenTrigger;
import 'util.dart' show jsSlice;

/// Pattern to identify a `prefetch when` trigger.
final RegExp _PREFETCH_WHEN_PATTERN = RegExp(r'^prefetch\s+when\s');

/// Pattern to identify a `prefetch on` trigger.
final RegExp _PREFETCH_ON_PATTERN = RegExp(r'^prefetch\s+on\s');

/// Pattern to identify a `hydrate when` trigger.
final RegExp _HYDRATE_WHEN_PATTERN = RegExp(r'^hydrate\s+when\s');

/// Pattern to identify a `hydrate on` trigger.
final RegExp _HYDRATE_ON_PATTERN = RegExp(r'^hydrate\s+on\s');

/// Pattern to identify a `hydrate never` trigger.
final RegExp _HYDRATE_NEVER_PATTERN = RegExp(r'^hydrate\s+never(\s*)$');

/// Pattern to identify a `minimum` parameter in a block.
final RegExp _MINIMUM_PARAMETER_PATTERN = RegExp(r'^minimum\s');

/// Pattern to identify a `after` parameter in a block.
final RegExp _AFTER_PARAMETER_PATTERN = RegExp(r'^after\s');

/// Pattern to identify a `when` parameter in a block.
final RegExp _WHEN_PARAMETER_PATTERN = RegExp(r'^when\s');

/// Pattern to identify a `on` parameter in a block.
final RegExp _ON_PARAMETER_PATTERN = RegExp(r'^on\s');

/// Pattern to identify a `name` parameter in a block.
final RegExp _NAME_PARAMETER_PATTERN = RegExp(r'^name\s+');

final RegExp _BLOCK_NAME_PATTERN = RegExp(r'^[a-zA-Z_$][a-zA-Z0-9_$]*$');

List<t.Node> _visitChildren(html.Visitor visitor, List<html.Node> nodes) {
  return html.visitAll(visitor, nodes, nodes).cast<t.Node>().toList();
}

String _messageOf(Object e) {
  if (e is StateError) return e.message;
  return '$e';
}

/// Predicate function that determines if a block with
/// a specific name cam be connected to a `defer` block.
bool isConnectedDeferLoopBlock(String name) {
  return name == 'placeholder' || name == 'loading' || name == 'error';
}

/// Creates a deferred block from an HTML AST node.
({t.DeferredBlock node, List<ParseError> errors}) createDeferredBlock(
  html.Block ast,
  List<html.Block> connectedBlocks,
  html.Visitor visitor,
  BindingParser bindingParser,
) {
  final errors = <ParseError>[];
  final connected = _parseConnectedBlocks(connectedBlocks, errors, visitor);
  final placeholder = connected.placeholder;
  final loading = connected.loading;
  final error = connected.error;
  final primary =
      _parsePrimaryTriggers(ast, bindingParser, errors, placeholder);

  // The `defer` block has a main span encompassing all of the connected branches as well.
  var lastEndSourceSpan = ast.endSourceSpan;
  var endOfLastSourceSpan = ast.sourceSpan.end;
  if (connectedBlocks.isNotEmpty) {
    final lastConnectedBlock = connectedBlocks[connectedBlocks.length - 1];
    lastEndSourceSpan = lastConnectedBlock.endSourceSpan;
    endOfLastSourceSpan = lastConnectedBlock.sourceSpan.end;
  }

  final sourceSpanWithConnectedBlocks = ParseSourceSpan(
    ast.sourceSpan.start,
    endOfLastSourceSpan,
  );

  final node = t.DeferredBlock(
    _visitChildren(visitor, ast.children),
    primary.triggers,
    primary.prefetchTriggers,
    primary.hydrateTriggers,
    placeholder,
    loading,
    error,
    ast.nameSpan,
    sourceSpanWithConnectedBlocks,
    ast.sourceSpan,
    ast.startSourceSpan,
    lastEndSourceSpan,
    primary.definedName,
    ast.i18n,
  );

  return (node: node, errors: errors);
}

({
  t.DeferredBlockPlaceholder? placeholder,
  t.DeferredBlockLoading? loading,
  t.DeferredBlockError? error,
}) _parseConnectedBlocks(
  List<html.Block> connectedBlocks,
  List<ParseError> errors,
  html.Visitor visitor,
) {
  t.DeferredBlockPlaceholder? placeholder;
  t.DeferredBlockLoading? loading;
  t.DeferredBlockError? error;

  for (final block in connectedBlocks) {
    try {
      if (!isConnectedDeferLoopBlock(block.name)) {
        errors.add(ParseError(
            block.startSourceSpan, 'Unrecognized block "@${block.name}"'));
        break;
      }

      switch (block.name) {
        case 'placeholder':
          if (placeholder != null) {
            errors.add(
              ParseError(
                block.startSourceSpan,
                '@defer block can only have one @placeholder block',
              ),
            );
          } else {
            placeholder = _parsePlaceholderBlock(block, visitor);
          }
          break;

        case 'loading':
          if (loading != null) {
            errors.add(
              ParseError(
                block.startSourceSpan,
                '@defer block can only have one @loading block',
              ),
            );
          } else {
            loading = _parseLoadingBlock(block, visitor);
          }
          break;

        case 'error':
          if (error != null) {
            errors.add(
              ParseError(block.startSourceSpan,
                  '@defer block can only have one @error block'),
            );
          } else {
            error = _parseErrorBlock(block, visitor);
          }
          break;
      }
    } catch (e) {
      errors.add(ParseError(block.startSourceSpan, _messageOf(e)));
    }
  }

  return (placeholder: placeholder, loading: loading, error: error);
}

t.DeferredBlockPlaceholder _parsePlaceholderBlock(
    html.Block ast, html.Visitor visitor) {
  num? minimumTime;

  for (final param in ast.parameters) {
    if (_MINIMUM_PARAMETER_PATTERN.hasMatch(param.expression)) {
      if (minimumTime != null) {
        throw StateError(
            '@placeholder block can only have one "minimum" parameter');
      }

      final parsedTime = parseDeferredTime(
        jsSlice(param.expression, getTriggerParametersStart(param.expression)),
      );

      if (parsedTime == null) {
        throw StateError('Could not parse time value of parameter "minimum"');
      }

      minimumTime = parsedTime;
    } else {
      throw StateError(
          'Unrecognized parameter in @placeholder block: "${param.expression}"');
    }
  }

  return t.DeferredBlockPlaceholder(
    _visitChildren(visitor, ast.children),
    minimumTime,
    ast.nameSpan,
    ast.sourceSpan,
    ast.startSourceSpan,
    ast.endSourceSpan,
    ast.i18n,
  );
}

t.DeferredBlockLoading _parseLoadingBlock(
    html.Block ast, html.Visitor visitor) {
  num? afterTime;
  num? minimumTime;

  for (final param in ast.parameters) {
    if (_AFTER_PARAMETER_PATTERN.hasMatch(param.expression)) {
      if (afterTime != null) {
        throw StateError('@loading block can only have one "after" parameter');
      }

      final parsedTime = parseDeferredTime(
        jsSlice(param.expression, getTriggerParametersStart(param.expression)),
      );

      if (parsedTime == null) {
        throw StateError('Could not parse time value of parameter "after"');
      }

      afterTime = parsedTime;
    } else if (_MINIMUM_PARAMETER_PATTERN.hasMatch(param.expression)) {
      if (minimumTime != null) {
        throw StateError(
            '@loading block can only have one "minimum" parameter');
      }

      final parsedTime = parseDeferredTime(
        jsSlice(param.expression, getTriggerParametersStart(param.expression)),
      );

      if (parsedTime == null) {
        throw StateError('Could not parse time value of parameter "minimum"');
      }

      minimumTime = parsedTime;
    } else {
      throw StateError(
          'Unrecognized parameter in @loading block: "${param.expression}"');
    }
  }

  return t.DeferredBlockLoading(
    _visitChildren(visitor, ast.children),
    afterTime,
    minimumTime,
    ast.nameSpan,
    ast.sourceSpan,
    ast.startSourceSpan,
    ast.endSourceSpan,
    ast.i18n,
  );
}

t.DeferredBlockError _parseErrorBlock(html.Block ast, html.Visitor visitor) {
  if (ast.parameters.isNotEmpty) {
    throw StateError('@error block cannot have parameters');
  }

  return t.DeferredBlockError(
    _visitChildren(visitor, ast.children),
    ast.nameSpan,
    ast.sourceSpan,
    ast.startSourceSpan,
    ast.endSourceSpan,
    ast.i18n,
  );
}

({
  t.DeferredBlockTriggers triggers,
  t.DeferredBlockTriggers prefetchTriggers,
  t.DeferredBlockTriggers hydrateTriggers,
  String? definedName,
}) _parsePrimaryTriggers(
  html.Block ast,
  BindingParser bindingParser,
  List<ParseError> errors,
  t.DeferredBlockPlaceholder? placeholder,
) {
  final triggers = t.DeferredBlockTriggers();
  final prefetchTriggers = t.DeferredBlockTriggers();
  final hydrateTriggers = t.DeferredBlockTriggers();
  String? definedName;

  for (final param in ast.parameters) {
    // The lexer ignores the leading spaces so we can assume
    // that the expression starts with a keyword.
    if (_WHEN_PARAMETER_PATTERN.hasMatch(param.expression)) {
      parseWhenTrigger(param, bindingParser, triggers, errors);
    } else if (_ON_PARAMETER_PATTERN.hasMatch(param.expression)) {
      parseOnTrigger(param, bindingParser, triggers, errors, placeholder);
    } else if (_PREFETCH_WHEN_PATTERN.hasMatch(param.expression)) {
      parseWhenTrigger(param, bindingParser, prefetchTriggers, errors);
    } else if (_PREFETCH_ON_PATTERN.hasMatch(param.expression)) {
      parseOnTrigger(
          param, bindingParser, prefetchTriggers, errors, placeholder);
    } else if (_HYDRATE_WHEN_PATTERN.hasMatch(param.expression)) {
      parseWhenTrigger(param, bindingParser, hydrateTriggers, errors);
    } else if (_HYDRATE_ON_PATTERN.hasMatch(param.expression)) {
      parseOnTrigger(
          param, bindingParser, hydrateTriggers, errors, placeholder);
    } else if (_HYDRATE_NEVER_PATTERN.hasMatch(param.expression)) {
      parseNeverTrigger(param, hydrateTriggers, errors);
    } else if (_NAME_PARAMETER_PATTERN.hasMatch(param.expression)) {
      if (definedName != null) {
        errors.add(ParseError(
            param.sourceSpan, 'Cannot specify multiple name parameters'));
      } else {
        final name = jsSlice(param.expression, 5).trim();
        if (name.startsWith("'") ||
            name.startsWith('"') ||
            name.endsWith("'") ||
            name.endsWith('"')) {
          errors.add(
            ParseError(param.sourceSpan,
                'Block names cannot be quoted in @defer blocks'),
          );
        } else if (!_BLOCK_NAME_PATTERN.hasMatch(name)) {
          errors.add(ParseError(param.sourceSpan, 'Invalid block name "$name"'));
        } else {
          definedName = name;
        }
      }
    } else {
      errors.add(ParseError(param.sourceSpan, 'Unrecognized trigger'));
    }
  }

  if (hydrateTriggers.never != null && hydrateTriggers.length > 1) {
    errors.add(
      ParseError(
        ast.startSourceSpan,
        'Cannot specify additional `hydrate` triggers if `hydrate never` is present',
      ),
    );
  }

  return (
    triggers: triggers,
    prefetchTriggers: prefetchTriggers,
    hydrateTriggers: hydrateTriggers,
    definedName: definedName,
  );
}
