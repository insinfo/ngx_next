// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/simple_json_translation_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

import '../../../../../compiler/i18n/js_compat.dart';
import '../../../../messages.dart';
import '../../../../translations.dart';
import '../../../diagnostics.dart';
import '../../../path_utils.dart';
import 'translation_parser.dart';

/// The decoded contents of a simple JSON translation file (TS: `SimpleJsonFile`):
///
/// ```json
/// {
///   "locale": "fr",
///   "translations": {
///     "message-id": "Target message string",
///     ...
///   }
/// }
/// ```
typedef SimpleJsonFile = Map<String, Object?>;

/// A translation parser that can parse JSON that has the form:
///
/// ```
/// {
///   "locale": "...",
///   "translations": {
///     "message-id": "Target message string",
///     ...
///   }
/// }
/// ```
///
/// See `SimpleJsonTranslationSerializer`.
class SimpleJsonTranslationParser implements TranslationParser<SimpleJsonFile> {
  @override
  ParseAnalysis<SimpleJsonFile> analyze(String filePath, String contents) {
    final diagnostics = Diagnostics();
    // For this to be parsable, the extension must be `.json` and the contents must include "locale"
    // and "translations" keys.
    if (extname(filePath) != '.json' ||
        !(contents.contains('"locale"') &&
            contents.contains('"translations"'))) {
      diagnostics.warn('File does not have .json extension.');
      return CannotParseAnalysis(diagnostics);
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException {
      diagnostics.warn('File is not valid JSON.');
      return CannotParseAnalysis(diagnostics);
    }
    if (decoded == null) {
      // TS: reading `null.locale` throws, which is reported as invalid JSON.
      diagnostics.warn('File is not valid JSON.');
      return CannotParseAnalysis(diagnostics);
    }
    final json =
        decoded is Map<String, Object?> ? decoded : const <String, Object?>{};
    if (!json.containsKey('locale')) {
      diagnostics.warn('Required "locale" property missing.');
      return CannotParseAnalysis(diagnostics);
    }
    if (json['locale'] is! String) {
      diagnostics.warn('The "locale" property is not a string.');
      return CannotParseAnalysis(diagnostics);
    }
    if (!json.containsKey('translations')) {
      diagnostics.warn('Required "translations" property missing.');
      return CannotParseAnalysis(diagnostics);
    }
    final translations = json['translations'];
    // TS: `typeof json.translations !== 'object'` (`null` and arrays are objects).
    if (translations != null && translations is! Map && translations is! List) {
      diagnostics.warn('The "translations" is not an object.');
      return CannotParseAnalysis(diagnostics);
    }
    return CanParseAnalysis<SimpleJsonFile>(diagnostics, json);
  }

  @override
  ParsedTranslationBundle parse(String filePath, String contents,
      [SimpleJsonFile? hint]) {
    final json = hint ?? (jsonDecode(contents) as SimpleJsonFile);
    final parsedLocale = json['locale'] as String?;
    final translations = json['translations'];
    final parsedTranslations = <MessageId, ParsedTranslation>{};
    // TS: `for (const messageId in translations)` (integer-like keys first).
    if (translations is Map<String, Object?>) {
      for (final messageId in jsObjectKeys(translations)) {
        parsedTranslations[messageId] =
            parseTranslation(translations[messageId] as String);
      }
    } else if (translations is List) {
      for (var i = 0; i < translations.length; i++) {
        parsedTranslations['$i'] = parseTranslation(translations[i] as String);
      }
    }
    return ParsedTranslationBundle(
      locale: parsedLocale,
      translations: parsedTranslations,
      diagnostics: Diagnostics(),
    );
  }
}
