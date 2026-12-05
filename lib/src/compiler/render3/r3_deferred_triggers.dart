// Ported from angular/packages/compiler/src/render3/r3_deferred_triggers.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * Errors that TS throws as `new Error(msg)` and catches to report `(e as Error).message` are
//   thrown as [StateError]s here and reported through their `message`.
// * Times are `num` values (an `int` whenever the value is integral), see [parseDeferredTime].
// ignore_for_file: constant_identifier_names

import '../chars.dart' as chars;
import '../expression_parser/ast.dart'
    show
        AST,
        ASTWithSource,
        ImplicitReceiver,
        LiteralArray,
        LiteralMap,
        LiteralMapPropertyKey,
        LiteralPrimitive,
        PropertyRead,
        RecursiveAstVisitor;
import '../expression_parser/lexer.dart' as lex show Lexer, Token, TokenType;
import '../ml_parser/ast.dart' as html;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import '../template_parser/binding_parser.dart' show BindingParser;
import 'r3_ast.dart' as t;
import 'util.dart' show jsSlice;

/// Pattern for a timing value in a trigger.
final RegExp _TIME_PATTERN = RegExp(r'^\d+\.?\d*(ms|s)?$');

/// Pattern for a separator between keywords in a trigger expression.
final RegExp _SEPARATOR_PATTERN = RegExp(r'^\s$');

/// Pairs of characters that form syntax that is comma-delimited.
const Map<int, int> _COMMA_DELIMITED_SYNTAX = <int, int>{
  chars.$LBRACE: chars.$RBRACE, // Object literals
  chars.$LBRACKET: chars.$RBRACKET, // Array literals
  chars.$LPAREN: chars.$RPAREN, // Function calls
};

/// Possible types of `on` triggers.
enum _OnTriggerType {
  IDLE('idle'),
  TIMER('timer'),
  INTERACTION('interaction'),
  IMMEDIATE('immediate'),
  HOVER('hover'),
  VIEWPORT('viewport'),
  // Unused in TS as well (`never` is parsed by `parseNeverTrigger`); kept for parity.
  // ignore: unused_field
  NEVER('never');

  const _OnTriggerType(this.value);

  final String value;

  @override
  String toString() => value;
}

/// Function that validates the structure of a reference-based trigger.
typedef _ReferenceTriggerValidator = void Function(
    _OnTriggerType type, List<_ParsedParameter> parameters);

/// Parsed information about a defer trigger parameter.
class _ParsedParameter {
  _ParsedParameter({required this.expression, required this.start});

  /// Expression of the parameter.
  final String expression;

  /// Index within the trigger at which the parameter starts.
  final int start;
}

String _messageOf(Object e) {
  if (e is StateError) return e.message;
  return '$e';
}

/// Parses a `when` deferred trigger.
void parseNeverTrigger(
  html.BlockParameter param,
  t.DeferredBlockTriggers triggers,
  List<ParseError> errors,
) {
  final expression = param.expression;
  final sourceSpan = param.sourceSpan;
  final neverIndex = expression.indexOf('never');
  final neverSourceSpan = ParseSourceSpan(
    sourceSpan.start.moveBy(neverIndex),
    sourceSpan.start.moveBy(neverIndex + 'never'.length),
  );
  final prefetchSpan = _getPrefetchSpan(expression, sourceSpan);
  final hydrateSpan = _getHydrateSpan(expression, sourceSpan);

  // This is here just to be safe, we shouldn't enter this function
  // in the first place if a block doesn't have the "on" keyword.
  if (neverIndex == -1) {
    errors.add(ParseError(
        sourceSpan, 'Could not find "never" keyword in expression'));
  } else {
    _trackTrigger(
      'never',
      triggers,
      errors,
      t.NeverDeferredTrigger(
          neverSourceSpan, sourceSpan, prefetchSpan, null, hydrateSpan),
    );
  }
}

/// Parses a `when` deferred trigger.
void parseWhenTrigger(
  html.BlockParameter param,
  BindingParser bindingParser,
  t.DeferredBlockTriggers triggers,
  List<ParseError> errors,
) {
  final expression = param.expression;
  final sourceSpan = param.sourceSpan;
  final whenIndex = expression.indexOf('when');
  final whenSourceSpan = ParseSourceSpan(
    sourceSpan.start.moveBy(whenIndex),
    sourceSpan.start.moveBy(whenIndex + 'when'.length),
  );
  final prefetchSpan = _getPrefetchSpan(expression, sourceSpan);
  final hydrateSpan = _getHydrateSpan(expression, sourceSpan);

  // This is here just to be safe, we shouldn't enter this function
  // in the first place if a block doesn't have the "when" keyword.
  if (whenIndex == -1) {
    errors.add(
        ParseError(sourceSpan, 'Could not find "when" keyword in expression'));
  } else {
    final start = getTriggerParametersStart(expression, whenIndex + 1);
    final parsed = bindingParser.parseBinding(
      jsSlice(expression, start),
      false,
      sourceSpan,
      sourceSpan.start.offset + start,
    );
    _trackTrigger(
      'when',
      triggers,
      errors,
      t.BoundDeferredTrigger(
          parsed, sourceSpan, prefetchSpan, whenSourceSpan, hydrateSpan),
    );
  }
}

/// Parses an `on` trigger
void parseOnTrigger(
  html.BlockParameter param,
  BindingParser bindingParser,
  t.DeferredBlockTriggers triggers,
  List<ParseError> errors,
  t.DeferredBlockPlaceholder? placeholder,
) {
  final expression = param.expression;
  final sourceSpan = param.sourceSpan;
  final onIndex = expression.indexOf('on');
  final onSourceSpan = ParseSourceSpan(
    sourceSpan.start.moveBy(onIndex),
    sourceSpan.start.moveBy(onIndex + 'on'.length),
  );
  final prefetchSpan = _getPrefetchSpan(expression, sourceSpan);
  final hydrateSpan = _getHydrateSpan(expression, sourceSpan);

  // This is here just to be safe, we shouldn't enter this function
  // in the first place if a block doesn't have the "on" keyword.
  if (onIndex == -1) {
    errors.add(
        ParseError(sourceSpan, 'Could not find "on" keyword in expression'));
  } else {
    final start = getTriggerParametersStart(expression, onIndex + 1);
    final isHydrationTrigger = expression.startsWith('hydrate');
    final parser = _OnTriggerParser(
      expression,
      bindingParser,
      start,
      sourceSpan,
      triggers,
      errors,
      isHydrationTrigger
          ? _validateHydrateReferenceBasedTrigger
          : _validatePlainReferenceBasedTrigger,
      isHydrationTrigger,
      prefetchSpan,
      onSourceSpan,
      hydrateSpan,
    );
    parser.parse();
  }
}

ParseSourceSpan? _getPrefetchSpan(String expression, ParseSourceSpan sourceSpan) {
  if (!expression.startsWith('prefetch')) {
    return null;
  }
  return ParseSourceSpan(
      sourceSpan.start, sourceSpan.start.moveBy('prefetch'.length));
}

ParseSourceSpan? _getHydrateSpan(String expression, ParseSourceSpan sourceSpan) {
  if (!expression.startsWith('hydrate')) {
    return null;
  }
  return ParseSourceSpan(
      sourceSpan.start, sourceSpan.start.moveBy('hydrate'.length));
}

class _OnTriggerParser {
  _OnTriggerParser(
    this._expression,
    this._bindingParser,
    this._start,
    this._span,
    this._triggers,
    this._errors,
    this._validator,
    this._isHydrationTrigger,
    this._prefetchSpan,
    this._onSourceSpan,
    this._hydrateSpan,
  ) : _tokens = lex.Lexer().tokenize(jsSlice(_expression, _start));

  int _index = 0;
  final List<lex.Token> _tokens;

  final String _expression;
  final BindingParser _bindingParser;
  final int _start;
  final ParseSourceSpan _span;
  final t.DeferredBlockTriggers _triggers;
  final List<ParseError> _errors;
  final _ReferenceTriggerValidator _validator;
  final bool _isHydrationTrigger;
  final ParseSourceSpan? _prefetchSpan;
  final ParseSourceSpan _onSourceSpan;
  final ParseSourceSpan? _hydrateSpan;

  void parse() {
    while (_tokens.isNotEmpty && _index < _tokens.length) {
      final token = _token();

      if (!token.isIdentifier()) {
        _unexpectedToken(token);
        break;
      }

      // An identifier immediately followed by a comma or the end of
      // the expression cannot have parameters so we can exit early.
      if (_isFollowedByOrLast(chars.$COMMA)) {
        _consumeTrigger(token, []);
        _advance();
      } else if (_isFollowedByOrLast(chars.$LPAREN)) {
        _advance(); // Advance to the opening paren.
        final prevErrors = _errors.length;
        final parameters = _consumeParameters();
        if (_errors.length != prevErrors) {
          break;
        }
        _consumeTrigger(token, parameters);
        _advance(); // Advance past the closing paren.
      } else if (_index < _tokens.length - 1) {
        _unexpectedToken(_tokens[_index + 1]);
      }

      _advance();
    }
  }

  void _advance() {
    _index++;
  }

  bool _isFollowedByOrLast(int char) {
    if (_index == _tokens.length - 1) {
      return true;
    }

    return _tokens[_index + 1].isCharacter(char);
  }

  lex.Token _token() {
    return _tokens[_index < _tokens.length - 1 ? _index : _tokens.length - 1];
  }

  void _consumeTrigger(lex.Token identifier, List<_ParsedParameter> parameters) {
    final triggerNameStartSpan =
        _span.start.moveBy(_start + identifier.index - _tokens[0].index);
    final nameSpan = ParseSourceSpan(
      triggerNameStartSpan,
      triggerNameStartSpan.moveBy(identifier.strValue.length),
    );
    final endSpan =
        triggerNameStartSpan.moveBy(_token().end - identifier.index);

    // Put the prefetch and on spans with the first trigger
    // This should maybe be refactored to have something like an outer OnGroup AST
    // Since triggers can be grouped with commas "on hover(x), interaction(y)"
    final isFirstTrigger = identifier.index == 0;
    final onSourceSpan = isFirstTrigger ? _onSourceSpan : null;
    final prefetchSourceSpan = isFirstTrigger ? _prefetchSpan : null;
    final hydrateSourceSpan = isFirstTrigger ? _hydrateSpan : null;
    final sourceSpan = ParseSourceSpan(
      isFirstTrigger ? _span.start : triggerNameStartSpan,
      endSpan,
    );

    try {
      final name = identifier.toString();
      if (name == _OnTriggerType.IDLE.value) {
        _trackTriggerOn(
          'idle',
          _createIdleTrigger(
            parameters,
            nameSpan,
            sourceSpan,
            prefetchSourceSpan,
            onSourceSpan,
            hydrateSourceSpan,
          ),
        );
      } else if (name == _OnTriggerType.TIMER.value) {
        _trackTriggerOn(
          'timer',
          _createTimerTrigger(
            parameters,
            nameSpan,
            sourceSpan,
            _prefetchSpan,
            _onSourceSpan,
            _hydrateSpan,
          ),
        );
      } else if (name == _OnTriggerType.INTERACTION.value) {
        _trackTriggerOn(
          'interaction',
          _createInteractionTrigger(
            parameters,
            nameSpan,
            sourceSpan,
            _prefetchSpan,
            _onSourceSpan,
            _hydrateSpan,
            _validator,
          ),
        );
      } else if (name == _OnTriggerType.IMMEDIATE.value) {
        _trackTriggerOn(
          'immediate',
          _createImmediateTrigger(
            parameters,
            nameSpan,
            sourceSpan,
            _prefetchSpan,
            _onSourceSpan,
            _hydrateSpan,
          ),
        );
      } else if (name == _OnTriggerType.HOVER.value) {
        _trackTriggerOn(
          'hover',
          _createHoverTrigger(
            parameters,
            nameSpan,
            sourceSpan,
            _prefetchSpan,
            _onSourceSpan,
            _hydrateSpan,
            _validator,
          ),
        );
      } else if (name == _OnTriggerType.VIEWPORT.value) {
        _trackTriggerOn(
          'viewport',
          _createViewportTrigger(
            _start,
            _isHydrationTrigger,
            _bindingParser,
            parameters,
            nameSpan,
            sourceSpan,
            _prefetchSpan,
            _onSourceSpan,
            _hydrateSpan,
            _validator,
          ),
        );
      } else {
        throw StateError('Unrecognized trigger type "$identifier"');
      }
    } catch (e) {
      _error(identifier, _messageOf(e));
    }
  }

  List<_ParsedParameter> _consumeParameters() {
    final parameters = <_ParsedParameter>[];

    if (!_token().isCharacter(chars.$LPAREN)) {
      _unexpectedToken(_token());
      return parameters;
    }

    _advance();

    final commaDelimStack = <int>[];
    var tokens = <lex.Token>[];

    while (_index < _tokens.length) {
      final token = _token();

      // Stop parsing if we've hit the end character and we're outside of a comma-delimited syntax.
      // Note that we don't need to account for strings here since the lexer already parsed them
      // into string tokens.
      if (token.isCharacter(chars.$RPAREN) && commaDelimStack.isEmpty) {
        if (tokens.isNotEmpty) {
          parameters.add(_ParsedParameter(
              expression: _tokenRangeText(tokens), start: tokens[0].index));
        }
        break;
      }

      // In the `on` microsyntax "top-level" commas (e.g. ones outside of an parameters) separate
      // the different triggers (e.g. `on idle,timer(500)`). This is problematic, because the
      // function-like syntax also implies that multiple parameters can be passed into the
      // individual trigger (e.g. `on foo(a, b)`). To avoid tripping up the parser with commas that
      // are part of other sorts of syntax (object literals, arrays), we treat anything inside
      // a comma-delimited syntax block as plain text.
      if (token.type == lex.TokenType.Character &&
          _COMMA_DELIMITED_SYNTAX.containsKey(token.numValue)) {
        commaDelimStack.add(_COMMA_DELIMITED_SYNTAX[token.numValue]!);
      }

      if (commaDelimStack.isNotEmpty &&
          token.isCharacter(commaDelimStack[commaDelimStack.length - 1])) {
        commaDelimStack.removeLast();
      }

      // If we hit a comma outside of a comma-delimited syntax, it means
      // that we're at the top level and we're starting a new parameter.
      if (commaDelimStack.isEmpty &&
          token.isCharacter(chars.$COMMA) &&
          tokens.isNotEmpty) {
        parameters.add(_ParsedParameter(
            expression: _tokenRangeText(tokens), start: tokens[0].index));
        _advance();
        tokens = <lex.Token>[];
        continue;
      }

      // Otherwise treat the token as a plain text character in the current parameter.
      tokens.add(token);
      _advance();
    }

    if (!_token().isCharacter(chars.$RPAREN) || commaDelimStack.isNotEmpty) {
      _error(_token(), 'Unexpected end of expression');
    }

    if (_index < _tokens.length - 1 &&
        !_tokens[_index + 1].isCharacter(chars.$COMMA)) {
      _unexpectedToken(_tokens[_index + 1]);
    }

    return parameters;
  }

  String _tokenRangeText(List<lex.Token> tokens) {
    if (tokens.isEmpty) {
      return '';
    }

    return jsSlice(
      _expression,
      _start + tokens[0].index,
      _start + tokens[tokens.length - 1].end,
    );
  }

  void _trackTriggerOn(String name, t.DeferredTrigger trigger) {
    _trackTrigger(name, _triggers, _errors, trigger);
  }

  void _error(lex.Token token, String message) {
    final newStart = _span.start.moveBy(_start + token.index);
    final newEnd = newStart.moveBy(token.end - token.index);
    _errors.add(ParseError(ParseSourceSpan(newStart, newEnd), message));
  }

  void _unexpectedToken(lex.Token token) {
    _error(token, 'Unexpected token "$token"');
  }
}

/// Adds a trigger to a map of triggers.
void _trackTrigger(
  String name,
  t.DeferredBlockTriggers allTriggers,
  List<ParseError> errors,
  t.DeferredTrigger trigger,
) {
  if (allTriggers[name] != null) {
    errors.add(ParseError(
        trigger.sourceSpan, 'Duplicate "$name" trigger is not allowed'));
  } else {
    allTriggers[name] = trigger;
  }
}

t.IdleDeferredTrigger _createIdleTrigger(
  List<_ParsedParameter> parameters,
  ParseSourceSpan nameSpan,
  ParseSourceSpan sourceSpan,
  ParseSourceSpan? prefetchSpan,
  ParseSourceSpan? onSourceSpan,
  ParseSourceSpan? hydrateSpan,
) {
  if (parameters.length > 1) {
    throw StateError(
        '"${_OnTriggerType.IDLE}" trigger can only have zero or one parameters');
  }

  num? timeout;
  if (parameters.isNotEmpty) {
    timeout = parseDeferredTime(parameters[0].expression);
    if (timeout == null) {
      throw StateError(
          'Could not parse time value of trigger "${_OnTriggerType.IDLE}"');
    }
  }

  return t.IdleDeferredTrigger(
    nameSpan,
    sourceSpan,
    prefetchSpan,
    onSourceSpan,
    hydrateSpan,
    timeout,
  );
}

t.TimerDeferredTrigger _createTimerTrigger(
  List<_ParsedParameter> parameters,
  ParseSourceSpan nameSpan,
  ParseSourceSpan sourceSpan,
  ParseSourceSpan? prefetchSpan,
  ParseSourceSpan? onSourceSpan,
  ParseSourceSpan? hydrateSpan,
) {
  if (parameters.length != 1) {
    throw StateError(
        '"${_OnTriggerType.TIMER}" trigger must have exactly one parameter');
  }

  final delay = parseDeferredTime(parameters[0].expression);

  if (delay == null) {
    throw StateError(
        'Could not parse time value of trigger "${_OnTriggerType.TIMER}"');
  }

  return t.TimerDeferredTrigger(
    delay,
    nameSpan,
    sourceSpan,
    prefetchSpan,
    onSourceSpan,
    hydrateSpan,
  );
}

t.ImmediateDeferredTrigger _createImmediateTrigger(
  List<_ParsedParameter> parameters,
  ParseSourceSpan nameSpan,
  ParseSourceSpan sourceSpan,
  ParseSourceSpan? prefetchSpan,
  ParseSourceSpan? onSourceSpan,
  ParseSourceSpan? hydrateSpan,
) {
  if (parameters.isNotEmpty) {
    throw StateError(
        '"${_OnTriggerType.IMMEDIATE}" trigger cannot have parameters');
  }

  return t.ImmediateDeferredTrigger(
    nameSpan,
    sourceSpan,
    prefetchSpan,
    onSourceSpan,
    hydrateSpan,
  );
}

t.HoverDeferredTrigger _createHoverTrigger(
  List<_ParsedParameter> parameters,
  ParseSourceSpan nameSpan,
  ParseSourceSpan sourceSpan,
  ParseSourceSpan? prefetchSpan,
  ParseSourceSpan? onSourceSpan,
  ParseSourceSpan? hydrateSpan,
  _ReferenceTriggerValidator validator,
) {
  validator(_OnTriggerType.HOVER, parameters);
  return t.HoverDeferredTrigger(
    parameters.isNotEmpty ? parameters[0].expression : null,
    nameSpan,
    sourceSpan,
    prefetchSpan,
    onSourceSpan,
    hydrateSpan,
  );
}

t.InteractionDeferredTrigger _createInteractionTrigger(
  List<_ParsedParameter> parameters,
  ParseSourceSpan nameSpan,
  ParseSourceSpan sourceSpan,
  ParseSourceSpan? prefetchSpan,
  ParseSourceSpan? onSourceSpan,
  ParseSourceSpan? hydrateSpan,
  _ReferenceTriggerValidator validator,
) {
  validator(_OnTriggerType.INTERACTION, parameters);
  return t.InteractionDeferredTrigger(
    parameters.isNotEmpty ? parameters[0].expression : null,
    nameSpan,
    sourceSpan,
    prefetchSpan,
    onSourceSpan,
    hydrateSpan,
  );
}

t.ViewportDeferredTrigger _createViewportTrigger(
  int start,
  bool isHydrationTrigger,
  BindingParser bindingParser,
  List<_ParsedParameter> parameters,
  ParseSourceSpan nameSpan,
  ParseSourceSpan sourceSpan,
  ParseSourceSpan? prefetchSpan,
  ParseSourceSpan? onSourceSpan,
  ParseSourceSpan? hydrateSpan,
  _ReferenceTriggerValidator validator,
) {
  validator(_OnTriggerType.VIEWPORT, parameters);

  String? reference;
  LiteralMap? options;

  if (parameters.isEmpty) {
    reference = options = null;
  } else if (!parameters[0].expression.startsWith('{')) {
    reference = parameters[0].expression;
    options = null;
  } else {
    final parsed = bindingParser.parseBinding(
      parameters[0].expression,
      false,
      sourceSpan,
      sourceSpan.start.offset + start + parameters[0].start,
    );

    final parsedAst = parsed.ast;
    if (parsedAst is! LiteralMap) {
      throw StateError(
          'Options parameter of the "viewport" trigger must be an object literal');
    } else if (parsedAst.keys.any((key) => key.kind == 'spread')) {
      throw StateError('Spread operator are not allowed in this context');
    } else if (parsedAst.keys.any(
        (key) => key is LiteralMapPropertyKey && key.key == 'root')) {
      throw StateError(
        'The "root" option is not supported in the options parameter of the "viewport" trigger',
      );
    }

    final triggerIndex = parsedAst.keys.indexWhere(
      (key) => key is LiteralMapPropertyKey && key.key == 'trigger',
    );

    if (triggerIndex == -1) {
      reference = null;
      options = parsedAst;
    } else {
      final value = parsedAst.values[triggerIndex];

      if (value is! PropertyRead || value.receiver is! ImplicitReceiver) {
        throw StateError(
            '"trigger" option of the "viewport" trigger must be an identifier');
      }

      reference = value.name;
      final keys = [...parsedAst.keys]..removeAt(triggerIndex);
      final values = [...parsedAst.values]..removeAt(triggerIndex);
      options = LiteralMap(
        parsedAst.span,
        parsedAst.sourceSpan,
        keys,
        values,
      );
    }
  }

  if (isHydrationTrigger && reference != null) {
    throw StateError('"viewport" hydration trigger cannot have a "trigger"');
  } else if (options != null) {
    final dynamicNode = _DynamicAstValidator.findDynamicNode(options);

    if (dynamicNode != null) {
      throw StateError(
        'Options of the "viewport" trigger must be an object '
        'literal containing only literal values, but "${dynamicNode.runtimeType}" was found',
      );
    }
  }

  return t.ViewportDeferredTrigger(
    reference,
    options,
    nameSpan,
    sourceSpan,
    prefetchSpan,
    onSourceSpan,
    hydrateSpan,
  );
}

/// Checks whether the structure of a non-hydrate reference-based trigger is valid.
/// [type] Type of the trigger being validated.
/// [parameters] Parameters of the trigger.
void _validatePlainReferenceBasedTrigger(
    _OnTriggerType type, List<_ParsedParameter> parameters) {
  if (parameters.length > 1) {
    throw StateError('"$type" trigger can only have zero or one parameters');
  }
}

/// Checks whether the structure of a hydrate trigger is valid.
/// [type] Type of the trigger being validated.
/// [parameters] Parameters of the trigger.
void _validateHydrateReferenceBasedTrigger(
    _OnTriggerType type, List<_ParsedParameter> parameters) {
  if (type == _OnTriggerType.VIEWPORT) {
    if (parameters.length > 1) {
      throw StateError(
          'Hydration trigger "$type" cannot have more than one parameter');
    }
    return;
  }

  if (parameters.isNotEmpty) {
    throw StateError('Hydration trigger "$type" cannot have parameters');
  }
}

/// Gets the index within an expression at which the trigger parameters start.
int getTriggerParametersStart(String value, [int startPosition = 0]) {
  var hasFoundSeparator = false;

  for (var i = startPosition; i < value.length; i++) {
    if (_SEPARATOR_PATTERN.hasMatch(value[i])) {
      hasFoundSeparator = true;
    } else if (hasFoundSeparator) {
      return i;
    }
  }

  return -1;
}

/// Parses a time expression from a deferred trigger to
/// milliseconds. Returns null if it cannot be parsed.
///
/// Dart port: the result is an `int` when it is integral (e.g. `500ms` -> `500`,
/// `1.5s` -> `1500`) and a `double` otherwise (e.g. `0.5ms` -> `0.5`).
num? parseDeferredTime(String value) {
  final match = _TIME_PATTERN.firstMatch(value);

  if (match == null) {
    return null;
  }

  // TS: `parseFloat(time) * (units === 's' ? 1000 : 1)` where `time` is the whole match.
  final time = match[0]!;
  final units = match[1];
  var numeric = units == null ? time : time.substring(0, time.length - units.length);
  if (numeric.endsWith('.')) numeric = numeric.substring(0, numeric.length - 1);
  final result = double.parse(numeric) * (units == 's' ? 1000 : 1);
  if (result.isFinite && result == result.truncateToDouble()) {
    return result.toInt();
  }
  return result;
}

class _DynamicAstValidator extends RecursiveAstVisitor {
  AST? _dynamicNode;

  static AST? findDynamicNode(AST ast) {
    final visitor = _DynamicAstValidator();
    visitor.visit(ast);
    return visitor._dynamicNode;
  }

  @override
  dynamic visit(AST ast, [dynamic context]) {
    if (ast is! ASTWithSource &&
        ast is! LiteralPrimitive &&
        ast is! LiteralArray &&
        ast is! LiteralMap) {
      _dynamicNode = ast;
    } else {
      super.visit(ast, context);
    }
  }
}
