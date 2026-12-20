// Ported from angular/packages/compiler/src/template_parser/binding_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * The helpers `splitAtColon`, `splitAtPeriod` and `namespaceCssVariable` (from
//   angular/packages/compiler/src/util.ts) and the `SVG_NAMESPACE` / `MATH_ML_NAMESPACE`
//   constants (from angular/packages/compiler/src/template/pipeline/src/namespaces.ts) live in
//   this file because they are only used here so far.
// * TS `HostProperties` / `HostListeners` are `Map<String, Object?>` (values must be strings;
//   other values are reported as errors, mirroring the TS runtime check).
// * Errors thrown by the expression parser are reported as `'$e'` (TS: `${e}`).
// * `parseInterpolation` returns `null` when the value has no interpolation (TS types it as
//   non-null but returns `null` at runtime).
// ignore_for_file: constant_identifier_names

import '../core.dart' show SecurityContext;
import '../directive_matching.dart' show CssSelector;
import '../expression_parser/ast.dart'
    show
        AbsoluteSourceSpan,
        AST,
        ASTWithSource,
        BindingType,
        BoundElementProperty,
        Call,
        EmptyExpr,
        ExpressionBinding,
        ImplicitReceiver,
        KeyedRead,
        NonNullAssert,
        ParenthesizedExpression,
        ParsedEvent,
        ParsedEventType,
        ParsedProperty,
        ParsedPropertyType,
        ParsedVariable,
        PropertyRead,
        SafeKeyedRead,
        SafePropertyRead,
        TemplateBinding,
        VariableBinding;
import '../expression_parser/parser.dart' show ExpressionInterpolatedToken, Parser;
import '../ml_parser/tags.dart' show mergeNsAndName, splitNsName;
import '../parse_util.dart' show ParseError, ParseErrorLevel, ParseSourceSpan;
import '../schema/element_schema_registry.dart' show ElementSchemaRegistry;

const String _PROPERTY_PARTS_SEPARATOR = '.';
const String _ATTRIBUTE_PREFIX = 'attr';
const String _ANIMATE_PREFIX = 'animate';
const String _CLASS_PREFIX = 'class';
const String _STYLE_PREFIX = 'style';
const String _TEMPLATE_ATTR_PREFIX = '*';
const String _LEGACY_ANIMATE_PROP_PREFIX = 'animate-';

// From template/pipeline/src/namespaces.ts
const String SVG_NAMESPACE = 'svg';
const String MATH_ML_NAMESPACE = 'math';

/// TS: `interface HostProperties {[key: string]: string}`.
typedef HostProperties = Map<String, Object?>;

/// TS: `interface HostListeners {[key: string]: string}`.
typedef HostListeners = Map<String, Object?>;

/// Parses bindings in templates and in the directive host area.
class BindingParser {
  BindingParser(this._exprParser, this._schemaRegistry, this.errors);

  final Parser _exprParser;
  final ElementSchemaRegistry _schemaRegistry;
  List<ParseError> errors;

  List<ParsedProperty>? createBoundHostProperties(
    HostProperties properties,
    ParseSourceSpan sourceSpan,
  ) {
    final boundProps = <ParsedProperty>[];
    for (final propName in properties.keys) {
      final expression = properties[propName];
      if (expression is String) {
        parsePropertyBinding(
          propName,
          expression,
          true,
          false,
          sourceSpan,
          sourceSpan.start.offset,
          null,
          [],
          // Use the `sourceSpan` for  `keySpan`. This isn't really accurate, but neither is the
          // sourceSpan, as it represents the sourceSpan of the host itself rather than the
          // source of the host binding (which doesn't exist in the template). Regardless,
          // neither of these values are used in Ivy but are only here to satisfy the function
          // signature. This should likely be refactored in the future so that `sourceSpan`
          // isn't being used inaccurately.
          boundProps,
          sourceSpan,
        );
      } else {
        _reportError(
          'Value of the host property binding "$propName" needs to be a string representing an expression but got "$expression" (${_jsTypeof(expression)})',
          sourceSpan,
        );
      }
    }
    return boundProps;
  }

  List<ParsedEvent>? createDirectiveHostEventAsts(
    HostListeners hostListeners,
    ParseSourceSpan sourceSpan,
  ) {
    final targetEvents = <ParsedEvent>[];
    for (final propName in hostListeners.keys) {
      final expression = hostListeners[propName];
      if (expression is String) {
        // Use the `sourceSpan` for  `keySpan` and `handlerSpan`. This isn't really accurate, but
        // neither is the `sourceSpan`, as it represents the `sourceSpan` of the host itself
        // rather than the source of the host binding (which doesn't exist in the template).
        // Regardless, neither of these values are used in Ivy but are only here to satisfy the
        // function signature. This should likely be refactored in the future so that `sourceSpan`
        // isn't being used inaccurately.
        parseEvent(
          propName,
          expression,
          /* isAssignmentEvent */ false,
          sourceSpan,
          sourceSpan,
          [],
          targetEvents,
          sourceSpan,
        );
      } else {
        _reportError(
          'Value of the host listener "$propName" needs to be a string representing an expression but got "$expression" (${_jsTypeof(expression)})',
          sourceSpan,
        );
      }
    }
    return targetEvents;
  }

  ASTWithSource? parseInterpolation(
    String value,
    ParseSourceSpan sourceSpan,
    List<ExpressionInterpolatedToken>? interpolatedTokens,
  ) {
    final absoluteOffset = sourceSpan.fullStart.offset;

    try {
      final ast = _exprParser.parseInterpolation(
        value,
        sourceSpan,
        absoluteOffset,
        interpolatedTokens,
      );
      if (ast != null) {
        errors.addAll(ast.errors);
      }
      return ast;
    } catch (e) {
      _reportError('$e', sourceSpan);
      return _exprParser.wrapLiteralPrimitive(
          'ERROR', sourceSpan, absoluteOffset);
    }
  }

  /// Similar to `parseInterpolation`, but treats the provided string as a single expression
  /// element that would normally appear within the interpolation prefix and suffix (`{{` and `}}`).
  /// This is used for parsing the switch expression in ICUs.
  ASTWithSource parseInterpolationExpression(
      String expression, ParseSourceSpan sourceSpan) {
    final absoluteOffset = sourceSpan.start.offset;

    try {
      final ast = _exprParser.parseInterpolationExpression(
        expression,
        sourceSpan,
        absoluteOffset,
      );
      errors.addAll(ast.errors);
      return ast;
    } catch (e) {
      _reportError('$e', sourceSpan);
      return _exprParser.wrapLiteralPrimitive(
          'ERROR', sourceSpan, absoluteOffset);
    }
  }

  /// Parses the bindings in a microsyntax expression, and converts them to
  /// `ParsedProperty` or `ParsedVariable`.
  ///
  /// [tplKey] template binding name
  /// [tplValue] template binding value
  /// [sourceSpan] span of template binding relative to entire the template
  /// [absoluteValueOffset] start of the tplValue relative to the entire template
  /// [targetMatchableAttrs] potential attributes to match in the template
  /// [targetProps] target property bindings in the template
  /// [targetVars] target variables in the template
  void parseInlineTemplateBinding(
    String tplKey,
    String tplValue,
    ParseSourceSpan sourceSpan,
    int absoluteValueOffset,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
    List<ParsedVariable> targetVars,
    bool isIvyAst,
  ) {
    final absoluteKeyOffset =
        sourceSpan.start.offset + _TEMPLATE_ATTR_PREFIX.length;
    final bindings = _parseTemplateBindings(
      tplKey,
      tplValue,
      sourceSpan,
      absoluteKeyOffset,
      absoluteValueOffset,
    );

    for (final binding in bindings) {
      // sourceSpan is for the entire HTML attribute. bindingSpan is for a particular
      // binding within the microsyntax expression so it's more narrow than sourceSpan.
      final bindingSpan = moveParseSourceSpan(sourceSpan, binding.sourceSpan);
      final key = binding.key.source;
      final keySpan = moveParseSourceSpan(sourceSpan, binding.key.span);
      if (binding is VariableBinding) {
        final bindingValue = binding.value;
        final value = bindingValue != null ? bindingValue.source : r'$implicit';
        final valueSpan = bindingValue != null
            ? moveParseSourceSpan(sourceSpan, bindingValue.span)
            : null;
        targetVars
            .add(ParsedVariable(key, value, bindingSpan, keySpan, valueSpan));
      } else if (binding is ExpressionBinding && binding.value != null) {
        final bindingValue = binding.value!;
        final srcSpan = isIvyAst ? bindingSpan : sourceSpan;
        final valueSpan =
            moveParseSourceSpan(sourceSpan, bindingValue.ast.sourceSpan);
        _parsePropertyAst(
          key,
          bindingValue,
          false,
          srcSpan,
          keySpan,
          valueSpan,
          targetMatchableAttrs,
          targetProps,
        );
      } else {
        targetMatchableAttrs.add([key, '' /* value */]);
        // Since this is a literal attribute with no RHS, source span should be
        // just the key span.
        parseLiteralAttr(
          key,
          null /* value */,
          keySpan,
          absoluteValueOffset,
          null /* valueSpan */,
          targetMatchableAttrs,
          targetProps,
          keySpan,
        );
      }
    }
  }

  /// Parses the bindings in a microsyntax expression, e.g.
  /// ```html
  ///    <tag *tplKey="let value1 = prop; let value2 = localVar">
  /// ```
  ///
  /// [tplKey] template binding name
  /// [tplValue] template binding value
  /// [sourceSpan] span of template binding relative to entire the template
  /// [absoluteKeyOffset] start of the `tplKey`
  /// [absoluteValueOffset] start of the `tplValue`
  List<TemplateBinding> _parseTemplateBindings(
    String tplKey,
    String tplValue,
    ParseSourceSpan sourceSpan,
    int absoluteKeyOffset,
    int absoluteValueOffset,
  ) {
    try {
      final bindingsResult = _exprParser.parseTemplateBindings(
        tplKey,
        tplValue,
        sourceSpan,
        absoluteKeyOffset,
        absoluteValueOffset,
      );
      bindingsResult.errors.forEach(errors.add);
      for (final warning in bindingsResult.warnings) {
        _reportError(warning, sourceSpan, ParseErrorLevel.WARNING);
      }
      return bindingsResult.templateBindings;
    } catch (e) {
      _reportError('$e', sourceSpan);
      return [];
    }
  }

  void parseLiteralAttr(
    String name,
    String? value,
    ParseSourceSpan sourceSpan,
    int absoluteOffset,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
    ParseSourceSpan keySpan,
  ) {
    if (_isLegacyAnimationLabel(name)) {
      name = name.substring(1);
      keySpan = moveParseSourceSpan(
        keySpan,
        AbsoluteSourceSpan(keySpan.start.offset + 1, keySpan.end.offset),
      );
      if (value != null && value.isNotEmpty) {
        _reportError(
          'Assigning animation triggers via @prop="exp" attributes with an expression is invalid.'
          ' Use property bindings (e.g. [@prop]="exp") or use an attribute without a value (e.g. @prop) instead.',
          sourceSpan,
          ParseErrorLevel.ERROR,
        );
      }
      _parseLegacyAnimation(
        name,
        value,
        sourceSpan,
        absoluteOffset,
        keySpan,
        valueSpan,
        targetMatchableAttrs,
        targetProps,
      );
    } else {
      targetProps.add(
        ParsedProperty(
          name,
          _exprParser.wrapLiteralPrimitive(value, '', absoluteOffset),
          ParsedPropertyType.LITERAL_ATTR,
          sourceSpan,
          keySpan,
          valueSpan,
        ),
      );
    }
  }

  void parsePropertyBinding(
    String name,
    String expression,
    bool isHost,
    bool isPartOfAssignmentBinding,
    ParseSourceSpan sourceSpan,
    int absoluteOffset,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
    ParseSourceSpan keySpan,
  ) {
    if (name.isEmpty) {
      _reportError('Property name is missing in binding', sourceSpan);
    }

    var isLegacyAnimationProp = false;
    if (name.startsWith(_LEGACY_ANIMATE_PROP_PREFIX)) {
      isLegacyAnimationProp = true;
      name = name.substring(_LEGACY_ANIMATE_PROP_PREFIX.length);
      keySpan = moveParseSourceSpan(
        keySpan,
        AbsoluteSourceSpan(
          keySpan.start.offset + _LEGACY_ANIMATE_PROP_PREFIX.length,
          keySpan.end.offset,
        ),
      );
    } else if (_isLegacyAnimationLabel(name)) {
      isLegacyAnimationProp = true;
      name = name.substring(1);
      keySpan = moveParseSourceSpan(
        keySpan,
        AbsoluteSourceSpan(keySpan.start.offset + 1, keySpan.end.offset),
      );
    }

    if (isLegacyAnimationProp) {
      _parseLegacyAnimation(
        name,
        expression,
        sourceSpan,
        absoluteOffset,
        keySpan,
        valueSpan,
        targetMatchableAttrs,
        targetProps,
      );
    } else if (name.startsWith('$_ANIMATE_PREFIX$_PROPERTY_PARTS_SEPARATOR')) {
      _parseAnimation(
        name,
        parseBinding(expression, isHost, valueSpan ?? sourceSpan, absoluteOffset),
        sourceSpan,
        keySpan,
        valueSpan,
        targetMatchableAttrs,
        targetProps,
      );
    } else {
      _parsePropertyAst(
        name,
        parseBinding(expression, isHost, valueSpan ?? sourceSpan, absoluteOffset),
        isPartOfAssignmentBinding,
        sourceSpan,
        keySpan,
        valueSpan,
        targetMatchableAttrs,
        targetProps,
      );
    }
  }

  bool parsePropertyInterpolation(
    String name,
    String value,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
    ParseSourceSpan keySpan,
    List<ExpressionInterpolatedToken>? interpolatedTokens,
  ) {
    final expr =
        parseInterpolation(value, valueSpan ?? sourceSpan, interpolatedTokens);
    if (expr != null) {
      _parsePropertyAst(
        name,
        expr,
        false,
        sourceSpan,
        keySpan,
        valueSpan,
        targetMatchableAttrs,
        targetProps,
      );
      return true;
    }
    return false;
  }

  void _parsePropertyAst(
    String name,
    ASTWithSource ast,
    bool isPartOfAssignmentBinding,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan keySpan,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
  ) {
    targetMatchableAttrs.add([name, ast.source!]);
    targetProps.add(
      ParsedProperty(
        name,
        ast,
        isPartOfAssignmentBinding
            ? ParsedPropertyType.TWO_WAY
            : ParsedPropertyType.DEFAULT,
        sourceSpan,
        keySpan,
        valueSpan,
      ),
    );
  }

  void _parseAnimation(
    String name,
    ASTWithSource ast,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan keySpan,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
  ) {
    targetMatchableAttrs.add([name, ast.source!]);
    targetProps.add(
      ParsedProperty(name, ast, ParsedPropertyType.ANIMATION, sourceSpan,
          keySpan, valueSpan),
    );
  }

  void _parseLegacyAnimation(
    String name,
    String? expression,
    ParseSourceSpan sourceSpan,
    int absoluteOffset,
    ParseSourceSpan keySpan,
    ParseSourceSpan? valueSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedProperty> targetProps,
  ) {
    if (name.isEmpty) {
      _reportError('Animation trigger is missing', sourceSpan);
    }

    // This will occur when a @trigger is not paired with an expression.
    // For animations it is valid to not have an expression since */void
    // states will be applied by angular when the element is attached/detached
    final ast = parseBinding(
      (expression == null || expression.isEmpty) ? 'undefined' : expression,
      false,
      valueSpan ?? sourceSpan,
      absoluteOffset,
    );
    targetMatchableAttrs.add([name, ast.source!]);
    targetProps.add(
      ParsedProperty(
        name,
        ast,
        ParsedPropertyType.LEGACY_ANIMATION,
        sourceSpan,
        keySpan,
        valueSpan,
      ),
    );
  }

  ASTWithSource parseBinding(
    String value,
    bool isHostBinding,
    ParseSourceSpan sourceSpan,
    int absoluteOffset,
  ) {
    try {
      final ast = isHostBinding
          ? _exprParser.parseSimpleBinding(value, sourceSpan, absoluteOffset)
          : _exprParser.parseBinding(value, sourceSpan, absoluteOffset);
      errors.addAll(ast.errors);
      return ast;
    } catch (e) {
      _reportError('$e', sourceSpan);
      return _exprParser.wrapLiteralPrimitive(
          'ERROR', sourceSpan, absoluteOffset);
    }
  }

  BoundElementProperty createBoundElementProperty(
    String? elementSelector,
    ParsedProperty boundProp, [
    bool skipValidation = false,
    bool mapPropertyName = true,
  ]) {
    if (boundProp.isLegacyAnimation) {
      return BoundElementProperty(
        boundProp.name,
        BindingType.LegacyAnimation,
        SecurityContext.NONE,
        boundProp.expression,
        null,
        boundProp.sourceSpan,
        boundProp.keySpan,
        boundProp.valueSpan,
      );
    }

    String? unit;
    BindingType? bindingType;
    String? boundPropertyName;
    final parts = boundProp.name.split(_PROPERTY_PARTS_SEPARATOR);
    List<SecurityContext>? securityContexts;

    // Check for special cases (prefix style, attr, class)
    if (parts.length > 1) {
      if (parts[0] == _ATTRIBUTE_PREFIX) {
        boundPropertyName = parts.sublist(1).join(_PROPERTY_PARTS_SEPARATOR);
        if (!skipValidation || boundPropertyName.startsWith(':')) {
          _validatePropertyOrAttributeName(
              boundPropertyName, boundProp.sourceSpan, true);
        }
        securityContexts = _calcPossibleSecurityContexts(
          _schemaRegistry,
          elementSelector,
          boundPropertyName,
          true,
        );

        final nsSeparatorIdx = boundPropertyName.indexOf(':');
        if (nsSeparatorIdx > -1) {
          final ns = boundPropertyName.substring(0, nsSeparatorIdx);
          final name = boundPropertyName.substring(nsSeparatorIdx + 1);
          boundPropertyName = mergeNsAndName(ns, name);
        }

        bindingType = BindingType.Attribute;
      } else if (parts[0] == _CLASS_PREFIX) {
        // Class names can contain dots (e.g. `px-3.5`), so everything after the prefix is the name.
        boundPropertyName = parts.sublist(1).join(_PROPERTY_PARTS_SEPARATOR);
        bindingType = BindingType.Class;
        securityContexts = [SecurityContext.NONE];
      } else if (parts[0] == _STYLE_PREFIX) {
        unit = parts.length > 2 ? parts[2] : null;
        final boundName = parts[1];
        if (!boundName.startsWith('--')) {
          boundPropertyName = boundName;
        } else {
          try {
            boundPropertyName = namespaceCssVariable(boundName);
          } catch (e) {
            _reportError(_errorMessage(e), boundProp.sourceSpan);
          }
        }
        bindingType = BindingType.Style;
        securityContexts = [SecurityContext.STYLE];
      } else if (parts[0] == _ANIMATE_PREFIX) {
        boundPropertyName = boundProp.name;
        bindingType = BindingType.Animation;
        securityContexts = [SecurityContext.NONE];
      }
    }

    // If not a special case, use the full property name
    if (boundPropertyName == null) {
      final mappedPropName = _schemaRegistry.getMappedPropName(boundProp.name);
      boundPropertyName = mapPropertyName ? mappedPropName : boundProp.name;
      final (ns, name) = splitNsName(boundPropertyName, false);
      if (ns != null) {
        bindingType = BindingType.Attribute;
      } else {
        bindingType = boundProp.type == ParsedPropertyType.TWO_WAY
            ? BindingType.TwoWay
            : BindingType.Property;
      }
      securityContexts = _calcPossibleSecurityContexts(
        _schemaRegistry,
        elementSelector,
        mappedPropName,
        bindingType == BindingType.Attribute,
      );
      if (ns != null) {
        if (!skipValidation || name.toLowerCase().startsWith('on')) {
          _validatePropertyOrAttributeName(
              '$ns:$name', boundProp.sourceSpan, true);
        }
      } else if (!skipValidation || boundPropertyName.startsWith(':')) {
        _validatePropertyOrAttributeName(
            mappedPropName, boundProp.sourceSpan, false);
      }
    }

    return BoundElementProperty(
      boundPropertyName,
      bindingType!,
      securityContexts![0],
      boundProp.expression,
      unit,
      boundProp.sourceSpan,
      boundProp.keySpan,
      boundProp.valueSpan,
    );
  }

  void parseEvent(
    String name,
    String expression,
    bool isAssignmentEvent,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan handlerSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedEvent> targetEvents,
    ParseSourceSpan keySpan,
  ) {
    if (name.isEmpty) {
      _reportError('Event name is missing in binding', sourceSpan);
    }

    if (_isLegacyAnimationLabel(name)) {
      name = name.substring(1);
      keySpan = moveParseSourceSpan(
        keySpan,
        AbsoluteSourceSpan(keySpan.start.offset + 1, keySpan.end.offset),
      );
      _parseLegacyAnimationEvent(
        name,
        expression,
        sourceSpan,
        handlerSpan,
        targetEvents,
        keySpan,
      );
    } else {
      _parseRegularEvent(
        name,
        expression,
        isAssignmentEvent,
        sourceSpan,
        handlerSpan,
        targetMatchableAttrs,
        targetEvents,
        keySpan,
      );
    }
  }

  List<SecurityContext> calcPossibleSecurityContexts(
    String selector,
    String propName,
    bool isAttribute,
  ) {
    final prop = _schemaRegistry.getMappedPropName(propName);
    return _calcPossibleSecurityContexts(
        _schemaRegistry, selector, prop, isAttribute);
  }

  ({String eventName, String? target}) parseEventListenerName(String rawName) {
    final parts = splitAtColon(rawName, [null, rawName]);
    return (eventName: parts[1]!, target: parts[0]);
  }

  ({String eventName, String? phase}) parseLegacyAnimationEventName(
      String rawName) {
    final matches = splitAtPeriod(rawName, [rawName, null]);
    return (
      eventName: matches[0]!,
      phase: matches[1] == null ? null : matches[1]!.toLowerCase(),
    );
  }

  void _parseLegacyAnimationEvent(
    String name,
    String expression,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan handlerSpan,
    List<ParsedEvent> targetEvents,
    ParseSourceSpan keySpan,
  ) {
    final parsed = parseLegacyAnimationEventName(name);
    final eventName = parsed.eventName;
    final phase = parsed.phase;
    final ast = _parseAction(expression, handlerSpan);
    targetEvents.add(
      ParsedEvent(
        eventName,
        phase,
        ParsedEventType.LegacyAnimation,
        ast,
        sourceSpan,
        handlerSpan,
        keySpan,
      ),
    );

    if (eventName.isEmpty) {
      _reportError('Animation event name is missing in binding', sourceSpan);
    }
    if (phase != null && phase.isNotEmpty) {
      if (phase != 'start' && phase != 'done') {
        _reportError(
          'The provided animation output phase value "$phase" for "@$eventName" is not supported (use start or done)',
          sourceSpan,
        );
      }
    } else {
      _reportError(
        'The animation trigger output event (@$eventName) is missing its phase value name (start or done are currently supported)',
        sourceSpan,
      );
    }
  }

  void _parseRegularEvent(
    String name,
    String expression,
    bool isAssignmentEvent,
    ParseSourceSpan sourceSpan,
    ParseSourceSpan handlerSpan,
    List<List<String>> targetMatchableAttrs,
    List<ParsedEvent> targetEvents,
    ParseSourceSpan keySpan,
  ) {
    // long format: 'target: eventName'
    final parsed = parseEventListenerName(name);
    final eventName = parsed.eventName;
    final target = parsed.target;
    final prevErrorCount = errors.length;
    final ast = _parseAction(expression, handlerSpan);
    final isValid = errors.length == prevErrorCount;
    targetMatchableAttrs.add([name, ast.source!]);

    // Don't try to validate assignment events if there were other
    // parsing errors to avoid adding more noise to the error logs.
    if (isAssignmentEvent && isValid && !_isAllowedAssignmentEvent(ast)) {
      _reportError('Unsupported expression in a two-way binding', sourceSpan);
    }

    var eventType = ParsedEventType.Regular;
    if (isAssignmentEvent) {
      eventType = ParsedEventType.TwoWay;
    }
    if (name.startsWith('$_ANIMATE_PREFIX$_PROPERTY_PARTS_SEPARATOR')) {
      eventType = ParsedEventType.Animation;
    }

    targetEvents.add(
      ParsedEvent(eventName, target, eventType, ast, sourceSpan, handlerSpan,
          keySpan),
    );
    // Don't detect directives for event names for now,
    // so don't add the event name to the matchableAttrs
  }

  ASTWithSource _parseAction(String value, ParseSourceSpan sourceSpan) {
    final absoluteOffset = sourceSpan.start.offset;

    try {
      final ast = _exprParser.parseAction(value, sourceSpan, absoluteOffset);
      errors.addAll(ast.errors);
      if (ast.ast is EmptyExpr) {
        _reportError('Empty expressions are not allowed', sourceSpan);
        return _exprParser.wrapLiteralPrimitive(
            'ERROR', sourceSpan, absoluteOffset);
      }
      return ast;
    } catch (e) {
      _reportError('$e', sourceSpan);
      return _exprParser.wrapLiteralPrimitive(
          'ERROR', sourceSpan, absoluteOffset);
    }
  }

  void _reportError(
    String message,
    ParseSourceSpan sourceSpan, [
    ParseErrorLevel level = ParseErrorLevel.ERROR,
  ]) {
    errors.add(ParseError(sourceSpan, message, level));
  }

  /// [propName] the name of the property / attribute
  /// [sourceSpan]
  /// [isAttr] true when binding to an attribute
  void _validatePropertyOrAttributeName(
    String propName,
    ParseSourceSpan sourceSpan,
    bool isAttr,
  ) {
    final report = isAttr
        ? _schemaRegistry.validateAttribute(propName)
        : _schemaRegistry.validateProperty(propName);
    if (report.error) {
      _reportError(report.msg!, sourceSpan, ParseErrorLevel.ERROR);
    }
  }

  /// Returns whether a parsed AST is allowed to be used within the event side of a two-way binding.
  /// [ast] Parsed AST to be checked.
  bool _isAllowedAssignmentEvent(AST ast) {
    if (ast is ASTWithSource) {
      return _isAllowedAssignmentEvent(ast.ast);
    }

    if (ast is NonNullAssert) {
      return _isAllowedAssignmentEvent(ast.expression);
    }

    if (ast is Call &&
        ast.args.length == 1 &&
        ast.receiver is PropertyRead &&
        (ast.receiver as PropertyRead).name == r'$any' &&
        (ast.receiver as PropertyRead).receiver is ImplicitReceiver) {
      return _isAllowedAssignmentEvent(ast.args[0]);
    }

    if (ast is PropertyRead || ast is KeyedRead) {
      if (!_hasRecursiveSafeReceiver(ast)) {
        return true;
      }
    }

    return false;
  }
}

bool _hasRecursiveSafeReceiver(AST ast) {
  if (ast is SafePropertyRead || ast is SafeKeyedRead) {
    return true;
  }

  if (ast is ParenthesizedExpression) {
    return _hasRecursiveSafeReceiver(ast.expression);
  }

  if (ast is PropertyRead) {
    return _hasRecursiveSafeReceiver(ast.receiver);
  }
  if (ast is KeyedRead) {
    return _hasRecursiveSafeReceiver(ast.receiver);
  }
  if (ast is Call) {
    return _hasRecursiveSafeReceiver(ast.receiver);
  }

  return false;
}

bool _isLegacyAnimationLabel(String name) {
  return name.startsWith('@');
}

List<SecurityContext> calcPossibleSecurityContexts(
  ElementSchemaRegistry registry,
  String? selector,
  String propName,
  bool isAttribute,
) =>
    _calcPossibleSecurityContexts(registry, selector, propName, isAttribute);

// Implementation of [calcPossibleSecurityContexts]. It is also reachable under a private name
// because `BindingParser` has a method with the same name that shadows the top-level function.
List<SecurityContext> _calcPossibleSecurityContexts(
  ElementSchemaRegistry registry,
  String? selector,
  String propName,
  bool isAttribute,
) {
  final List<SecurityContext> ctxs;
  String? namespaceKey;
  String? baseSelector;
  if (selector != null && selector.isNotEmpty) {
    final split = splitNsName(selector, false);
    namespaceKey = split.$1;
    baseSelector = split.$2;
  } else {
    namespaceKey = null;
    baseSelector = selector;
  }
  SecurityContext nameToContext(String elName) {
    final (nsStr, name) = splitNsName(elName, false);
    final ns = nsStr ?? namespaceKey;
    final fullName = (ns != null && ns.isNotEmpty) ? ':$ns:$name' : name;
    return registry.securityContext(fullName, propName, isAttribute);
  }

  final allKnownElements = registry.allKnownElementNames();
  if (baseSelector == null) {
    ctxs = allKnownElements.map(nameToContext).toList();
  } else {
    ctxs = <SecurityContext>[];
    // Only the elements matter: the operators of AngularDart are accepted.
    for (final selector in CssSelector.parse(baseSelector, angularDart: true)) {
      final element = selector.element;
      var elementNames = (element != null && element.isNotEmpty)
          ? <String>[element]
          : allKnownElements;
      if (element != null &&
          element.isNotEmpty &&
          !registry.hasElement(element, [])) {
        final svgElement = ':$SVG_NAMESPACE:$element';
        final mathElement = ':$MATH_ML_NAMESPACE:$element';
        if (registry.hasElement(svgElement, [])) {
          elementNames = [svgElement];
        } else if (registry.hasElement(mathElement, [])) {
          elementNames = [mathElement];
        }
      }
      final notElementNames = selector.notSelectors
          .where((selector) => selector.isElementSelector())
          .map((selector) => selector.element?.toLowerCase())
          .toSet();
      final possibleElementNames = elementNames.where((elName) {
        final elNameLowerCase = elName.toLowerCase();
        return !notElementNames.contains(elNameLowerCase) &&
            !notElementNames.contains(splitNsName(elNameLowerCase).$2);
      });

      ctxs.addAll(possibleElementNames.map(nameToContext));
    }
  }
  if (ctxs.isEmpty) return [SecurityContext.NONE];
  // TS: `Array.from(new Set(ctxs)).sort()`. The enum values are the numbers 0-6, whose default
  // (string) sort order matches their numeric order.
  final unique = ctxs.toSet().toList()
    ..sort((a, b) => a.index.compareTo(b.index));
  return unique;
}

/// Compute a new ParseSourceSpan based off an original `sourceSpan` by using
/// absolute offsets from the specified `absoluteSpan`.
///
/// [sourceSpan] original source span
/// [absoluteSpan] absolute source span to move to
ParseSourceSpan moveParseSourceSpan(
  ParseSourceSpan sourceSpan,
  AbsoluteSourceSpan absoluteSpan,
) {
  // The difference of two absolute offsets provide the relative offset
  final startDiff = absoluteSpan.start - sourceSpan.start.offset;
  final endDiff = absoluteSpan.end - sourceSpan.end.offset;
  return ParseSourceSpan(
    sourceSpan.start.moveBy(startDiff),
    sourceSpan.end.moveBy(endDiff),
    sourceSpan.fullStart.moveBy(startDiff),
    sourceSpan.details,
  );
}

// ---------------------------------------------------------------------------------------------
// From angular/packages/compiler/src/util.ts
// ---------------------------------------------------------------------------------------------

List<String?> splitAtColon(String input, List<String?> defaultValues) {
  return _splitAt(input, ':', defaultValues);
}

List<String?> splitAtPeriod(String input, List<String?> defaultValues) {
  return _splitAt(input, '.', defaultValues);
}

List<String?> _splitAt(
  String input,
  String character,
  List<String?> defaultValues,
) {
  final characterIndex = input.indexOf(character);
  if (characterIndex == -1) return defaultValues;
  return [
    input.substring(0, characterIndex).trim(),
    input.substring(characterIndex + 1).trim(),
  ];
}

String namespaceCssVariable(String varName) {
  // TODO: Enforce this in v23. This is a breaking change.
  //       Enable tests under platform-browser and compiler matching "has a single hyphen".
  // g3-only-start
  // if (varName.startsWith('--global-') && !varName.startsWith('--global--')) {
  //   throw new Error(
  //     `CSS variable "${varName}" has a single hyphen after "--global". ` +
  //       `Use two hyphens ("--global--${varName.substring('--global-'.length)}") to opt-out of namespacing.`,
  //   );
  // }
  // g3-only-end

  if (varName.startsWith('--global--')) {
    return '--${varName.substring('--global--'.length)}';
  } else {
    return '--%NS%${varName.substring('--'.length)}';
  }
}

// ---------------------------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------------------------

/// Approximation of the JS `typeof` operator used in error messages.
String _jsTypeof(Object? value) {
  if (value == null) return 'object';
  if (value is String) return 'string';
  if (value is num) return 'number';
  if (value is bool) return 'boolean';
  if (value is Function) return 'function';
  return 'object';
}

/// TS: `(e as Error).message`.
String _errorMessage(Object e) {
  if (e is StateError) return e.message;
  if (e is ArgumentError) return '${e.message}';
  if (e is UnsupportedError) return e.message ?? '$e';
  return '$e';
}
