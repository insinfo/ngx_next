// Ported from angular/packages/compiler/src/render3/util.ts (template-parsing helpers only), plus
// the small helpers imported by the render3 template parsing / binding code from:
//   * angular/packages/compiler/src/render3/view/util.ts (`createCssSelectorFromNode`)
//   * angular/packages/compiler/src/style_url_resolver.ts (`isStyleUrlResolvable`)
//   * angular/packages/compiler/src/render3/view/i18n/util.ts (i18n attribute helpers)
//   * angular/packages/compiler/src/template/pipeline/src/ingest.ts (`isI18nRootNode`)
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The output-AST helpers of render3/util.ts (`typeWithParameters`, `R3Reference`, ...) belong to
// the code generator and are not ported here.
// ignore_for_file: constant_identifier_names, non_constant_identifier_names

import '../directive_matching.dart' show CssSelector;
import '../expression_parser/ast.dart' show BindingType;
import '../ml_parser/tags.dart' show isNgTemplate, splitNsName;
import '../parse_util.dart' show ParseError, ParseSourceSpan;
import 'r3_ast.dart' as t;

// ---------------------------------------------------------------------------------------------
// render3/util.ts
// ---------------------------------------------------------------------------------------------

/// Pattern to group a string into leading whitespace, non whitespace, and trailing whitespace.
/// Useful for getting the variable name span when a span can contain leading and trailing space.
final RegExp _CHARACTERS_IN_SURROUNDING_WHITESPACE_PATTERN =
    RegExp(r'(\s*)(\S+)(\s*)');

/// Pattern used to validate a JavaScript identifier.
final RegExp IDENTIFIER_PATTERN =
    RegExp(r'^[$A-Z_][0-9A-Z_$]*$', caseSensitive: false);

/// Pattern used to identify a `let` parameter.
final RegExp LET_PATTERN = RegExp(r'^let\s+([\S\s]*)');

/// Parses the `let` parameter of a `@for` or `@error` block.
///
/// [sourceSpan] The source span of the entire `let` parameter.
/// [expression] The expression string of the `let` parameter, e.g., `"foo = $implicit, bar = $index"`.
/// [span] The source span of the expression string.
/// [context] The variable context to append parsed variables to.
/// [errors] The array of parsing errors to append to.
/// [messagePrefix] The prefix to use in error messages (e.g. '@for loop').
/// [defaultImplicitVariableName] An optional default variable name to use if no value is provided.
void parseLetParameters(
  ParseSourceSpan sourceSpan,
  String expression,
  ParseSourceSpan span,
  List<t.Variable> context,
  List<ParseError> errors,
  void Function(String name, String variableName, ParseSourceSpan sourceSpan)
      validateLet,
  String messagePrefix, [
  String? defaultImplicitVariableName,
]) {
  final parts = expression.split(',');
  var startSpan = span.start;
  for (final part in parts) {
    final expressionParts = part.split('=');
    final name = expressionParts[0].trim();
    final variableName = expressionParts.length == 2
        ? expressionParts[1].trim()
        : (defaultImplicitVariableName ?? '');

    if (name.isEmpty || variableName.isEmpty) {
      errors.add(
        ParseError(
          sourceSpan,
          'Invalid $messagePrefix "let" parameter. Parameter should match the pattern "<name> = <variable name>"',
        ),
      );
    } else if (!IDENTIFIER_PATTERN.hasMatch(name)) {
      errors.add(
        ParseError(
            sourceSpan, '"let" parameter must be a valid JavaScript identifier'),
      );
    } else {
      validateLet(name, variableName, sourceSpan);

      final keyMatch = _CHARACTERS_IN_SURROUNDING_WHITESPACE_PATTERN
          .firstMatch(expressionParts[0]);
      final keyLeadingWhitespace = keyMatch?[1];
      final keyName = keyMatch?[2];
      final keySpan = keyLeadingWhitespace != null
          ? ParseSourceSpan(
              /* strip leading spaces */
              startSpan.moveBy(keyLeadingWhitespace.length),
              /* advance to end of the variable name */
              startSpan.moveBy(keyLeadingWhitespace.length + keyName!.length),
            )
          : span;

      ParseSourceSpan? valueSpan;
      if (expressionParts.length == 2) {
        final valueMatch = _CHARACTERS_IN_SURROUNDING_WHITESPACE_PATTERN
            .firstMatch(expressionParts[1]);
        final valueLeadingWhitespace = valueMatch?[1];
        final implicit = valueMatch?[2];
        valueSpan = valueLeadingWhitespace != null
            ? ParseSourceSpan(
                startSpan.moveBy(expressionParts[0].length +
                    1 +
                    valueLeadingWhitespace.length),
                startSpan.moveBy(
                  expressionParts[0].length +
                      1 +
                      valueLeadingWhitespace.length +
                      implicit!.length,
                ),
              )
            : null;
      }
      final variableSpan =
          ParseSourceSpan(keySpan.start, valueSpan?.end ?? keySpan.end);
      context.add(
          t.Variable(name, variableName, variableSpan, keySpan, valueSpan));
    }
    startSpan =
        startSpan.moveBy(part.length + 1 /* add 1 to move past the comma */);
  }
}

// ---------------------------------------------------------------------------------------------
// render3/view/util.ts
// ---------------------------------------------------------------------------------------------

/// Creates a `CssSelector` from an AST node.
CssSelector createCssSelectorFromNode(t.Node node) {
  // TS: `node: t.Element | t.Template`.
  final elementName = node is t.Element ? node.name : 'ng-template';
  final attributes = getAttrsForDirectiveMatching(node);
  final cssSelector = CssSelector();
  final elementNameNoNs = splitNsName(elementName).$2;

  cssSelector.setElement(elementNameNoNs);

  attributes.forEach((name, value) {
    final nameNoNs = splitNsName(name).$2;

    cssSelector.addAttribute(nameNoNs, value);
    if (name.toLowerCase() == 'class') {
      final classes = value.trim().split(RegExp(r'\s+'));
      for (final className in classes) {
        cssSelector.addClassName(className);
      }
    }
  });

  return cssSelector;
}

/// Extract a map of properties to values for a given element or template node, which can be used
/// by the directive matching machinery.
///
/// [elOrTpl] the element or template in question
/// Returns an object set up for directive matching. For attributes on the element/template, this
/// object maps a property name to its (static) value. For any bindings, this map simply maps the
/// property name to an empty string.
Map<String, String> getAttrsForDirectiveMatching(t.Node elOrTpl) {
  final attributesMap = <String, String>{};

  if (elOrTpl is t.Template &&
      (elOrTpl.tagName == null ||
          elOrTpl.tagName!.isEmpty ||
          !isNgTemplate(elOrTpl.tagName!))) {
    for (final a in elOrTpl.templateAttrs) {
      attributesMap[_attrName(a)] = '';
    }
  } else {
    final List<t.TextAttribute> attributes;
    final List<t.BoundAttribute> inputs;
    final List<t.BoundEvent> outputs;
    if (elOrTpl is t.Element) {
      attributes = elOrTpl.attributes;
      inputs = elOrTpl.inputs;
      outputs = elOrTpl.outputs;
    } else if (elOrTpl is t.Template) {
      attributes = elOrTpl.attributes;
      inputs = elOrTpl.inputs;
      outputs = elOrTpl.outputs;
    } else {
      throw ArgumentError.value(
          elOrTpl, 'elOrTpl', 'Expected an Element or a Template');
    }
    for (final a in attributes) {
      if (!isI18nAttribute(a.name)) {
        attributesMap[a.name] = a.value;
      }
    }

    for (final i in inputs) {
      if (i.type == BindingType.Property || i.type == BindingType.TwoWay) {
        attributesMap[i.name] = '';
      }
    }
    for (final o in outputs) {
      attributesMap[o.name] = '';
    }
  }

  return attributesMap;
}

String _attrName(t.Node attr) {
  if (attr is t.TextAttribute) return attr.name;
  if (attr is t.BoundAttribute) return attr.name;
  throw ArgumentError.value(attr, 'attr', 'Expected a template attribute');
}

// ---------------------------------------------------------------------------------------------
// style_url_resolver.ts
// ---------------------------------------------------------------------------------------------

// Some of the code comes from WebComponents.JS
// https://github.com/webcomponents/webcomponentsjs/blob/master/src/HTMLImports/path.js

bool isStyleUrlResolvable(String? url) {
  if (url == null || url.isEmpty || url[0] == '/') return false;
  final schemeMatch = _URL_WITH_SCHEMA_REGEXP.firstMatch(url);
  return schemeMatch == null ||
      schemeMatch[1] == 'package' ||
      schemeMatch[1] == 'asset';
}

final RegExp _URL_WITH_SCHEMA_REGEXP = RegExp(r'^([^:/?#]+):');

// ---------------------------------------------------------------------------------------------
// render3/view/i18n/util.ts
// ---------------------------------------------------------------------------------------------

/// Name of the i18n attributes *
const String I18N_ATTR = 'i18n';
const String I18N_ATTR_PREFIX = 'i18n-';

/// Prefix of var expressions used in ICUs
const String I18N_ICU_VAR_PREFIX = 'VAR_';

bool isI18nAttribute(String name) {
  return name == I18N_ATTR || name.startsWith(I18N_ATTR_PREFIX);
}

// ---------------------------------------------------------------------------------------------
// template/pipeline/src/ingest.ts
// ---------------------------------------------------------------------------------------------

/// A placeholder of an i18n message (TS: `MessagePlaceholder` from i18n/i18n_ast.ts).
///
/// TODO(i18n): replace with the real `MessagePlaceholder` once i18n/i18n_ast.ts is ported.
class I18nMessagePlaceholder {
  I18nMessagePlaceholder(this.text, this.sourceSpan);

  /// The text contents of the placeholder
  final String text;

  /// The source span of the placeholder
  final ParseSourceSpan sourceSpan;
}

/// Minimal stand-in for `i18n.Message` (i18n/i18n_ast.ts): the root i18n meta of a translatable
/// element or ICU expansion. Only the members needed by the R3 template transform are declared.
///
/// TODO(i18n): the real `Message` class must implement (or replace) this interface once the i18n
/// sub-system (i18n_ast.ts, i18n_parser.ts and render3/view/i18n/meta.ts) is ported.
abstract interface class I18nRootMessage {
  /// Maps placeholder names to their contents (TS: `Message.placeholders`).
  Map<String, I18nMessagePlaceholder> get placeholders;
}

/// TS: `isI18nRootNode(meta?: i18n.I18nMeta): meta is i18n.Message`.
bool isI18nRootNode(Object? meta) {
  return meta is I18nRootMessage;
}

// ---------------------------------------------------------------------------------------------
// JS string helpers
// ---------------------------------------------------------------------------------------------

/// JavaScript `String.prototype.slice` semantics (negative indices count from the end, indices
/// are clamped to the string bounds).
String jsSlice(String value, int start, [int? end]) {
  final len = value.length;
  var from = start < 0 ? len + start : start;
  var to = end == null ? len : (end < 0 ? len + end : end);
  if (from < 0) from = 0;
  if (from > len) from = len;
  if (to < 0) to = 0;
  if (to > len) to = len;
  if (to <= from) return '';
  return value.substring(from, to);
}
