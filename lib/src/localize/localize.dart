// Ported from angular/packages/localize/src/localize/src/localize.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * TS `$localize` is a tag function carrying mutable properties (`translate`, `locale`,
//   `TRANSLATIONS`). In Dart it is the top-level callable object [$localize] (an instance of
//   [LocalizeFn] with a `call` method), so both `$localize(parts, exprs)` and
//   `$localize.translate = ...` keep the upstream shape.
// * A tagged template literal `$localize`...${a}...`` becomes
//   `$localize(const TemplateStringsArray([...cooked], [...raw]), [a])`: ngx code generators emit
//   the cooked and raw strings (see `LocalizedMessage.toTemplateStringsArray()` in the compiler).
// * Substitutions are stringified like a JS template literal (`${expr}`): strings as is, numbers
//   with JS `Number::toString` formatting (`1.0` -> `1`, see `jsNumberToString`), `null` ->
//   `'null'`, a missing expression -> `'undefined'`. Other objects use Dart's `toString()`, which
//   differs from JS for collections (`[1, 2]` vs `1,2`) and plain objects (`[object Object]`);
//   messages only interpolate display values, so this is not emulated.

import '../common/util/js.dart' show jsNumberToString;
import 'messages.dart';
import 'translations.dart';

/// A function that converts an input "message with expressions" into a translated "message with
/// expressions".
///
/// The conversion may be done in place, modifying the array passed to the function, so
/// don't assume that this has no side-effects.
///
/// The expressions must be passed in since it might be they need to be reordered for
/// different translations.
typedef TranslateFn = (TemplateStringsArray, List<Object?>) Function(
  TemplateStringsArray messageParts,
  List<Object?> expressions,
);

/// The type of the [$localize] tag (TS: `LocalizeFn`).
class LocalizeFn {
  LocalizeFn();

  /// A function that converts an input "message with expressions" into a translated "message with
  /// expressions" (installed by `loadTranslations()`).
  TranslateFn? translate;

  /// The current locale of the translated messages.
  ///
  /// Angular's compile-time translation inliner replaces reads of this value with a string literal
  /// of the current locale. ngx inlines the translations of every locale in the generated code and
  /// selects them with the `ngx.locale` compilation environment variable
  /// (`dart compile js -Dngx.locale=fr`), which is also the initial value of this property.
  String? locale = _environmentLocale.isEmpty ? null : _environmentLocale;

  /// The translations loaded at runtime, keyed by message id (installed by `loadTranslations()`).
  ///
  /// TS keeps it on a null-prototype object so that a `__proto__` id is an ordinary key; a Dart
  /// `Map` has no such issue.
  // ignore: non_constant_identifier_names
  Map<MessageId, ParsedTranslation>? TRANSLATIONS;

  /// Tag a template literal string for localization.
  ///
  /// For example:
  ///
  /// ```dart
  /// $localize(const TemplateStringsArray(['some string to localize'], ['some string to localize']));
  /// ```
  ///
  /// **Providing meaning, description and id**
  ///
  /// You can optionally specify one or more of `meaning`, `description` and `id` for a localized
  /// string by pre-pending it with a colon delimited block of the form:
  ///
  /// ```
  /// :meaning|description@@id:source message text
  /// :meaning|:source message text
  /// :description:source message text
  /// :@@id:source message text
  /// ```
  ///
  /// This format is the same as that used for `i18n` markers in Angular templates.
  ///
  /// **Naming placeholders**
  ///
  /// If the template literal string contains expressions, then the expressions will be
  /// automatically associated with placeholder names (`PH`, `PH_1`, ...). A placeholder can be
  /// named by putting the name between `:` characters directly after the expression, at the start
  /// of the next message part (`There are ${items.length}:itemCount: items`). These placeholder
  /// names are stripped out of the rendered localized string.
  ///
  /// **Escaping colon markers**
  ///
  /// If you need to use a `:` character directly at the start of a tagged string that has no
  /// metadata block, or directly after a substitution expression that has no name you must escape
  /// the `:` by preceding it with a backslash in the raw string.
  ///
  /// **Processing localized strings:**
  ///
  /// * **compile-time inlining**: ngx replaces the message with the translated parts at build time
  ///   (no `$localize` call remains).
  /// * **run-time evaluation**: [translate] (installed by `loadTranslations()`) replaces and
  ///   reorders the parts (static strings and expressions) using translations loaded at run-time.
  /// * **pass-through evaluation**: without [translate] the original message is rendered.
  ///
  /// [messageParts] a collection of the static parts of the template string.
  /// [expressions] a collection of the values of each placeholder in the template string.
  /// Returns the translated string, with the `messageParts` and `expressions` interleaved together.
  String call(TemplateStringsArray messageParts, [List<Object?> expressions = const <Object?>[]]) {
    final translateFn = translate;
    if (translateFn != null) {
      final translation = translateFn(messageParts, expressions);
      messageParts = translation.$1;
      expressions = translation.$2;
    }
    final cooked = messageParts.cooked;
    final raw = messageParts.raw;
    final first = stripBlock(cooked[0], raw[0]);
    if (cooked.length == 1) return first;
    final message = StringBuffer(first);
    final expressionCount = expressions.length;
    for (var i = 1; i < cooked.length; i++) {
      message
        ..write(i - 1 < expressionCount ? _templateLiteralString(expressions[i - 1]) : 'undefined')
        ..write(stripBlock(cooked[i], raw[i]));
    }
    return message.toString();
  }
}

/// The locale selected at compile time (`-Dngx.locale=<id>`), or empty.
const String _environmentLocale = String.fromEnvironment('ngx.locale');

/// Tag a template literal string for localization. See [LocalizeFn.call].
final LocalizeFn $localize = LocalizeFn();

/// JS template literal conversion of a substitution value (`${value}`).
String _templateLiteralString(Object? value) {
  if (value is String) return value;
  if (value is num) return jsNumberToString(value);
  return '$value';
}

/// Strip a delimited "block" from the start of the `messagePart`, if it is found.
///
/// If a marker character (:) actually appears in the content at the start of a tagged string or
/// after a substitution expression, where a block has not been provided the character must be
/// escaped with a backslash, `\:`. This function checks for this by looking at the `raw`
/// messagePart, which should still contain the backslash.
///
/// [messagePart] The cooked message part to process.
/// [rawMessagePart] The raw message part to check.
/// Returns the message part with the placeholder name stripped, if found.
/// Throws a [StateError] if the block is unterminated.
String stripBlock(String messagePart, String rawMessagePart) =>
    rawMessagePart.isNotEmpty && rawMessagePart.codeUnitAt(0) == 0x3a /* : */
        ? messagePart.substring(findEndOfBlock(messagePart, rawMessagePart) + 1)
        : messagePart;
