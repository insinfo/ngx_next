// Ported from angular/packages/localize/tools/src/extract/translation_files/json_translation_serializer.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

import '../../../../compiler/i18n/js_compat.dart';
import '../../../messages.dart';
import 'translation_serializer.dart';
import 'utils.dart';

/// This is a semi-public bespoke serialization format that is used for testing and sometimes as a
/// format for storing translations that will be inlined at runtime.
///
/// See `SimpleJsonTranslationParser`.
class SimpleJsonTranslationSerializer implements TranslationSerializer {
  SimpleJsonTranslationSerializer(this._sourceLocale);

  final String _sourceLocale;

  @override
  String serialize(List<ParsedMessage> messages) {
    final translations = <String, String>{};
    for (final group
        in consolidateMessages(messages, (message) => message.id)) {
      final message = group[0];
      translations[message.id] = message.text;
    }
    // JS object key order: integer-like ids first (ascending), then insertion order.
    final ordered = <String, String>{
      for (final key in jsObjectKeys(translations)) key: translations[key]!,
    };
    final fileObj = <String, Object?>{
      'locale': _sourceLocale,
      'translations': ordered
    };
    return const JsonEncoder.withIndent('  ').convert(fileObj);
  }
}
