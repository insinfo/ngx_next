// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/arb_translation_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

import '../../../../../compiler/i18n/js_compat.dart';
import '../../../../translations.dart';
import '../../../diagnostics.dart';
import 'translation_parser.dart';

/// The decoded contents of an ARB file (TS: `ArbJsonObject`): message ids map to target message
/// strings, `@`-prefixed keys hold metadata and `@@locale` holds the target locale.
typedef ArbJsonObject = Map<String, Object?>;

/// A translation parser that can parse JSON formatted as an Application Resource Bundle (ARB).
///
/// See https://github.com/google/app-resource-bundle/wiki/ApplicationResourceBundleSpecification
///
/// ```
/// {
///   "@@locale": "en-US",
///   "message-id": "Target message string",
///   "@message-id": {
///     "type": "text",
///     "description": "Some description text",
///     "x-locations": [
///       {
///         "start": {"line": 23, "column": 145},
///         "end": {"line": 24, "column": 53},
///         "file": "some/file.ts"
///       },
///       ...
///     ]
///   },
///   ...
/// }
/// ```
class ArbTranslationParser implements TranslationParser<ArbJsonObject> {
  @override
  ParseAnalysis<ArbJsonObject> analyze(String filePath, String contents) {
    final diagnostics = Diagnostics();
    if (!contents.contains('"@@locale"')) {
      return CannotParseAnalysis(diagnostics);
    }
    try {
      // We can parse this file if it is valid JSON and contains the `"@@locale"` property.
      return CanParseAnalysis<ArbJsonObject>(
          diagnostics, _tryParseArbFormat(contents));
    } on FormatException {
      diagnostics.warn('File is not valid JSON.');
      return CannotParseAnalysis(diagnostics);
    }
  }

  @override
  ParsedTranslationBundle parse(String filePath, String contents,
      [ArbJsonObject? hint]) {
    final arb = hint ?? _tryParseArbFormat(contents);
    final bundle = ParsedTranslationBundle(locale: arb['@@locale'] as String);

    for (final messageId in jsObjectKeys(arb)) {
      if (messageId.startsWith('@')) {
        // Skip metadata keys
        continue;
      }
      final targetMessage = arb[messageId] as String;
      bundle.translations[messageId] = parseTranslation(targetMessage);
    }
    return bundle;
  }

  /// Throws a [FormatException] if [contents] is not valid JSON or has no string `@@locale`.
  ArbJsonObject _tryParseArbFormat(String contents) {
    final json = jsonDecode(contents);
    if (json is! Map<String, Object?> || json['@@locale'] is! String) {
      throw const FormatException('Missing @@locale property.');
    }
    return json;
  }
}
