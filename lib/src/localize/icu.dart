// ICU message runtime: parsing and case selection of the ICU expressions carried by localized
// messages.
//
// Ported (semantics) from angular/packages/core/src/render3/i18n/i18n_parse.ts
// (`parseICUBlock`, `i18nParseTextIntoPartsAndICU`), i18n_apply.ts (`getCaseIndex`) and
// angular/packages/core/src/i18n/localization.ts (`getPluralCase`).
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// What is faithful to Angular:
// * splitting text into literal parts and top-level `{...}` blocks (brace matching, including
//   Angular's handling of unbalanced braces);
// * an ICU block is recognised by its header `<expression>, select|plural,`; other types
//   (`selectordinal`, ...) are not ICUs for Angular either and stay literal blocks;
// * plural case keys are normalised like Angular (`=0` -> `0`, `\s*(?:=)?(\w+)\s*`);
// * case selection (`getCaseIndex`): exact match of the stringified value first; then, for
//   `plural`, the CLDR category of `parseInt(value)` for the locale, falling back to `other`; for
//   `select`, `other`; otherwise no case (renders nothing);
// * `#` inside plural cases is literal text (Angular does not implement ICU `#`).
//
// What is ngx-specific:
// * Angular's runtime parses the post-processed message (`�0�`-style markers) into DOM create /
//   update op-codes. ngx's runtime works on the `$localize` message format produced by the
//   compiler (`serializeIcuNode`): the ICU expression is a placeholder name (`VAR_PLURAL`) and the
//   placeholders inside cases are `{NAME}` blocks. Non-ICU blocks are therefore placeholders
//   ([IcuPlaceholderRef]); `{$NAME}` (the `Message.messageString` spelling) is accepted too.
// * [IcuMessage.render] renders a case to a string with placeholder values from a map; the view
//   runtime uses [IcuMessage.caseIndex] / [IcuCase.nodes] to build DOM instead.

import '../common/i18n/locale_data.dart' show Plural, getLocalePluralCase;
import '../common/util/js.dart' show jsNumberToString, jsParseInt;
import 'localize.dart' show $localize;

/// Returns the CLDR plural category name (`zero`, `one`, `two`, `few`, `many` or `other`) of
/// [value].
typedef IcuPluralFn = String Function(num value);

/// Angular's `DEFAULT_LOCALE_ID`.
const String _defaultLocaleId = 'en-US';

/// The ICU type (Angular's `IcuType`).
enum IcuType { select, plural }

/// A node of an ICU case (or of a text containing ICUs).
sealed class IcuNode {
  const IcuNode();
}

/// Literal text.
final class IcuText extends IcuNode {
  const IcuText(this.value);

  final String value;

  @override
  String toString() => 'IcuText($value)';
}

/// A `{NAME}` block that is not an ICU: a placeholder.
final class IcuPlaceholderRef extends IcuNode {
  const IcuPlaceholderRef(this.name, this.source);

  /// The placeholder name (trimmed, without a leading `$`).
  final String name;

  /// The block content as written between the braces (rendered back as `{source}` when no value
  /// is provided for [name]).
  final String source;

  @override
  String toString() => 'IcuPlaceholderRef($name)';
}

/// One case of an ICU expression.
final class IcuCase {
  const IcuCase(this.key, this.nodes);

  /// The case key (`other`, `male`, or the number of an `=N` plural case without the `=`).
  final String key;

  /// The content of the case.
  final List<IcuNode> nodes;

  @override
  String toString() => 'IcuCase($key, $nodes)';
}

/// A parsed ICU expression (`{VAR_PLURAL, plural, =0 {none} other {many}}`).
final class IcuMessage extends IcuNode {
  IcuMessage(this.type, this.expression, this.cases)
      : keys = List<String>.unmodifiable([for (final c in cases) c.key]);

  final IcuType type;

  /// The name of the value the ICU switches on (e.g. `VAR_PLURAL`).
  final String expression;
  final List<IcuCase> cases;

  /// The case keys, in order (Angular's `TIcu.cases`).
  final List<String> keys;

  /// Returns the index of the case selected by [value] (TS: `getCaseIndex`), or `null` when no case
  /// matches.
  ///
  /// [pluralFn] gives the plural category; it defaults to the rules of [locale] (or
  /// `$localize.locale`, or `en-US`).
  int? caseIndex(Object? value, {String? locale, IcuPluralFn? pluralFn}) {
    final bindingValue = _stringify(value);
    var index = keys.indexOf(bindingValue);
    if (index == -1) {
      switch (type) {
        case IcuType.plural:
          final resolvedCase = getPluralCase(
            bindingValue,
            pluralFn ?? pluralFnForLocale(locale ?? $localize.locale ?? _defaultLocaleId),
          );
          index = keys.indexOf(resolvedCase);
          if (index == -1 && resolvedCase != 'other') {
            index = keys.indexOf('other');
          }
        case IcuType.select:
          index = keys.indexOf('other');
      }
    }
    return index == -1 ? null : index;
  }

  /// The case selected by [value], or `null`.
  IcuCase? select(Object? value, {String? locale, IcuPluralFn? pluralFn}) {
    final index = caseIndex(value, locale: locale, pluralFn: pluralFn);
    return index == null ? null : cases[index];
  }

  /// Renders the case selected by `params[expression]`, substituting placeholders (and nested
  /// ICUs) from [params].
  String render(Map<String, Object?> params, {String? locale, IcuPluralFn? pluralFn}) {
    final out = StringBuffer();
    _renderIcu(this, params, out, locale, pluralFn);
    return out.toString();
  }

  @override
  String toString() => 'IcuMessage($type, $expression, $cases)';
}

/// Angular's `getPluralCase(value, locale)`: the plural category of `parseInt(value, 10)`.
String getPluralCase(String value, IcuPluralFn pluralFn) => pluralFn(jsParseInt(value, 10));

final Map<String, IcuPluralFn> _pluralFns = <String, IcuPluralFn>{};

/// The [IcuPluralFn] of [locale], from the registered locale data (`getLocalePluralCase`).
///
/// Throws when no data is registered for [locale] (as Angular does).
IcuPluralFn pluralFnForLocale(String locale) {
  final cached = _pluralFns[locale];
  if (cached != null) return cached;
  final plural = getLocalePluralCase(locale);
  String fn(num value) {
    final result = plural(value);
    // TS: `pluralMapping[plural] ?? 'other'` with pluralMapping = zero..many.
    return result == Plural.other ? 'other' : result.name;
  }

  if (_pluralFns.length < 64) _pluralFns[locale] = fn;
  return fn;
}

// TS: /^\s*(�\d+:?\d*�)\s*,\s*(select|plural)\s*,/ (Angular's runtime markers); ngx messages
// carry the placeholder name of the ICU expression instead.
final RegExp _icuBlockRegexp = RegExp(r'^\s*([^\s,{}]+)\s*,\s*(select|plural)\s*,');
final RegExp _pluralKeyRegexp = RegExp(r'\s*(?:=)?(\w+)\s*');

final Map<String, List<IcuNode>> _parseCache = <String, List<IcuNode>>{};
const int _parseCacheLimit = 512;

/// Parses [text] into literal parts, placeholders and ICU expressions.
///
/// The result is immutable and cached per string (translated messages are constant).
List<IcuNode> parseIcuText(String text) {
  final cached = _parseCache[text];
  if (cached != null) return cached;
  final nodes = List<IcuNode>.unmodifiable(_toNodes(_splitParts(text)));
  if (_parseCache.length < _parseCacheLimit) _parseCache[text] = nodes;
  return nodes;
}

/// Parses a message that is a single ICU expression (`{VAR_SELECT, select, a {..} other {..}}`).
///
/// Returns `null` when [message] is not exactly one ICU expression (surrounding whitespace
/// allowed).
IcuMessage? parseIcuMessage(String message) {
  IcuMessage? icu;
  for (final node in parseIcuText(message)) {
    if (node is IcuMessage) {
      if (icu != null) return null;
      icu = node;
    } else if (node is IcuText) {
      if (node.value.trim().isNotEmpty) return null;
    } else {
      return null;
    }
  }
  return icu;
}

/// Renders [text] (literal parts, `{NAME}` placeholders and ICU expressions) with [params].
///
/// ICU expressions select their case with `params[icu.expression]`.
String renderIcuText(
  String text,
  Map<String, Object?> params, {
  String? locale,
  IcuPluralFn? pluralFn,
}) {
  final out = StringBuffer();
  _renderNodes(parseIcuText(text), params, out, locale, pluralFn);
  return out.toString();
}

void _renderNodes(
  List<IcuNode> nodes,
  Map<String, Object?> params,
  StringBuffer out,
  String? locale,
  IcuPluralFn? pluralFn,
) {
  for (final node in nodes) {
    switch (node) {
      case IcuText(:final value):
        out.write(value);
      case IcuPlaceholderRef(:final name, :final source):
        if (params.containsKey(name)) {
          out.write(_stringify(params[name]));
        } else {
          out
            ..write('{')
            ..write(source)
            ..write('}');
        }
      case IcuMessage():
        _renderIcu(node, params, out, locale, pluralFn);
    }
  }
}

void _renderIcu(
  IcuMessage icu,
  Map<String, Object?> params,
  StringBuffer out,
  String? locale,
  IcuPluralFn? pluralFn,
) {
  final selected = icu.select(params[icu.expression], locale: locale, pluralFn: pluralFn);
  if (selected != null) _renderNodes(selected.nodes, params, out, locale, pluralFn);
}

/// JS `String(value)` as used by Angular's `renderStringify` for the ICU binding value; a missing
/// value is `undefined`.
String _stringify(Object? value) {
  if (value is String) return value;
  if (value is num) return jsNumberToString(value);
  if (value == null) return 'undefined';
  return '$value';
}

/// A part produced by [_splitParts]: literal text, a non-ICU block's content, or an ICU.
final class _Part {
  const _Part.text(this.text)
      : isBlock = false,
        icu = null;
  const _Part.block(this.text)
      : isBlock = true,
        icu = null;
  const _Part.icu(IcuMessage this.icu)
      : isBlock = true,
        text = '';

  final bool isBlock;
  final String text;
  final IcuMessage? icu;
}

/// Breaks [pattern] into strings and top level `{...}` blocks (TS: `i18nParseTextIntoPartsAndICU`).
///
/// Text and blocks alternate (`[text, block, text, ..., text]`) for well-formed input; blocks that
/// are ICU expressions are parsed.
List<_Part> _splitParts(String? pattern) {
  if (pattern == null || pattern.isEmpty) return const <_Part>[];

  var prevPos = 0;
  var depth = 0;
  final results = <_Part>[];
  final len = pattern.length;
  for (var pos = 0; pos < len; pos++) {
    final c = pattern.codeUnitAt(pos);
    if (c == 0x7d /* } */) {
      if (depth > 0) depth--;

      if (depth == 0) {
        // End of the block.
        final block = pattern.substring(prevPos, pos);
        if (_icuBlockRegexp.hasMatch(block)) {
          results.add(_Part.icu(_parseIcuBlock(block)));
        } else {
          results.add(_Part.block(block));
        }

        prevPos = pos + 1;
      }
    } else if (c == 0x7b /* { */) {
      if (depth == 0) {
        results.add(_Part.text(pattern.substring(prevPos, pos)));
        prevPos = pos + 1;
      }
      depth++;
    }
  }

  results.add(_Part.text(pattern.substring(prevPos)));
  return results;
}

/// Parses the content of an ICU block (without the outer braces) (TS: `parseICUBlock`).
IcuMessage _parseIcuBlock(String pattern) {
  final header = _icuBlockRegexp.firstMatch(pattern)!;
  final expression = header.group(1)!;
  final type = header.group(2) == 'select' ? IcuType.select : IcuType.plural;
  pattern = pattern.substring(header.end);

  final keys = <String>[];
  final values = <List<IcuNode>>[];
  final parts = _splitParts(pattern);
  // Looking for (key block)+ sequence. One of the keys has to be "other".
  for (var pos = 0; pos < parts.length;) {
    var key = parts[pos++].text.trim();
    if (type == IcuType.plural) {
      // Key can be "=x", we just want "x"
      key = key.replaceFirstMapped(_pluralKeyRegexp, (m) => m[1]!);
    }
    if (key.isNotEmpty) {
      keys.add(key);
    }

    final body = pos < parts.length ? parts[pos++] : null;
    final List<IcuNode> blocks = body == null
        ? const <IcuNode>[]
        : body.icu != null
            ? <IcuNode>[body.icu!]
            : _toNodes(_splitParts(body.text));
    if (keys.length > values.length) {
      values.add(List<IcuNode>.unmodifiable(blocks));
    }
  }

  return IcuMessage(type, expression, [
    for (var i = 0; i < keys.length; i++)
      IcuCase(keys[i], i < values.length ? values[i] : const <IcuNode>[]),
  ]);
}

List<IcuNode> _toNodes(List<_Part> parts) {
  final nodes = <IcuNode>[];
  for (final part in parts) {
    final icu = part.icu;
    if (icu != null) {
      nodes.add(icu);
    } else if (part.isBlock) {
      var name = part.text.trim();
      if (name.startsWith(r'$')) name = name.substring(1);
      nodes.add(IcuPlaceholderRef(name, part.text));
    } else if (part.text.isNotEmpty) {
      nodes.add(IcuText(part.text));
    }
  }
  return nodes;
}
