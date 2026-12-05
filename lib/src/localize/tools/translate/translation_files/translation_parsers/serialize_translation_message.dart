// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/serialize_translation_message.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../../compiler/ml_parser/ast.dart';
import '../../../../../compiler/parse_util.dart';
import '../../../../translations.dart';
import '../message_serialization/message_serializer.dart';
import '../message_serialization/target_message_renderer.dart';
import 'translation_utils.dart';

/// The result of [serializeTranslationMessage].
class SerializedTranslationMessage {
  SerializedTranslationMessage(
      this.translation, this.parseErrors, this.serializeErrors);

  final ParsedTranslation? translation;
  final List<ParseError> parseErrors;
  final List<ParseError> serializeErrors;
}

/// Serialize the given [element] into a parsed translation using the given [config].
SerializedTranslationMessage serializeTranslationMessage(
  Element element,
  MessageSerializerConfig config,
) {
  final result = parseInnerRange(element);
  final rootNodes = result.rootNodes;
  final parseErrors = result.errors;
  try {
    final serializer =
        MessageSerializer<ParsedTranslation>(TargetMessageRenderer(), config);
    final translation = serializer.serialize(rootNodes);
    return SerializedTranslationMessage(
        translation, parseErrors, const <ParseError>[]);
  } on ParseError catch (e) {
    // TS catches any error and casts it to `ParseError`; only `ParseError`s are thrown by the
    // serializer, so other (programming) errors are left to propagate here.
    return SerializedTranslationMessage(null, parseErrors, <ParseError>[e]);
  }
}
