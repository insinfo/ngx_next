// Ported from angular/packages/localize/src/utils/src/translations.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'messages.dart';

/// A translation message that has been processed to extract the message parts and placeholders.
class ParsedTranslation extends MessageMetadata {
  ParsedTranslation({
    required this.messageParts,
    required this.placeholderNames,
    required super.text,
    super.legacyIds,
    super.customId,
    super.meaning,
    super.description,
    super.location,
  });

  TemplateStringsArray messageParts;
  List<String> placeholderNames;
}

/// The internal structure used by the runtime localization to translate messages.
typedef ParsedTranslations = Map<MessageId, ParsedTranslation>;

class MissingTranslationError extends Error {
  MissingTranslationError(this.parsedMessage)
      : message = 'No translation found for ${describeMessage(parsedMessage)}.';

  final String type = 'MissingTranslationError';
  final ParsedMessage parsedMessage;
  final String message;

  @override
  String toString() => message;
}

bool isMissingTranslationError(Object? e) => e is MissingTranslationError;

/// Thrown by [translate] when the translation references a placeholder missing from the message.
class PlaceholderMismatchError extends Error {
  PlaceholderMismatchError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Translate the text of the `$localize` tagged-string (i.e. `messageParts` and
/// `substitutions`) using the given `translations`.
///
/// The tagged-string is parsed to extract its `messageId` which is used to find an appropriate
/// `ParsedTranslation`. If this doesn't match and there are legacy ids then try matching a
/// translation using those.
///
/// If one is found then it is used to translate the message into a new set of `messageParts` and
/// `substitutions`.
/// The translation may reorder (or remove) substitutions as appropriate.
///
/// If there is no translation with a matching message id then an error is thrown.
/// If a translation contains a placeholder that is not found in the message being translated then
/// an error is thrown.
(TemplateStringsArray, List<Object?>) translate(
  Map<String, ParsedTranslation> translations,
  TemplateStringsArray messageParts,
  List<Object?> substitutions,
) {
  final message = parseMessage(messageParts, substitutions);
  // Look up the translation using the messageId, and then the legacyId if available.
  var translation = translations[message.id];
  // If the messageId did not match a translation, try matching the legacy ids instead
  final legacyIds = message.legacyIds;
  if (legacyIds != null) {
    for (var i = 0; i < legacyIds.length && translation == null; i++) {
      translation = translations[legacyIds[i]];
    }
  }
  if (translation == null) {
    throw MissingTranslationError(message);
  }
  return (
    translation.messageParts,
    [
      for (final placeholder in translation.placeholderNames)
        if (message.substitutions.containsKey(placeholder))
          message.substitutions[placeholder]
        else
          throw PlaceholderMismatchError(
            'There is a placeholder name mismatch with the translation provided for the message '
            '${describeMessage(message)}.\n'
            'The translation contains a placeholder with name $placeholder, which does not exist '
            'in the message.',
          ),
    ],
  );
}

final RegExp _replacementCharacter = RegExp('\uFFFD');
final RegExp _placeholderPattern = RegExp(r'{\$([^}]*)}');

/// Parse the `messageParts` and `placeholderNames` out of a target `message`.
///
/// Used by `loadTranslations()` to convert target message strings into a structure that is more
/// appropriate for doing translation.
ParsedTranslation parseTranslation(TargetMessage messageString) {
  messageString = messageString.replaceAll(_replacementCharacter, '');
  // TS: `messageString.split(/{\$([^}]*)}/)` (text and captured names alternate).
  final messageParts = <String>[];
  final placeholderNames = <String>[];
  var last = 0;
  for (final match in _placeholderPattern.allMatches(messageString)) {
    messageParts.add(messageString.substring(last, match.start));
    placeholderNames.add(match.group(1)!);
    last = match.end;
  }
  messageParts.add(messageString.substring(last));
  final rawMessageParts = [
    for (final part in messageParts)
      part.startsWith(BLOCK_MARKER) ? '\\$part' : part,
  ];
  return ParsedTranslation(
    text: messageString,
    messageParts: makeTemplateObject(messageParts, rawMessageParts),
    placeholderNames: placeholderNames,
  );
}

/// Create a `ParsedTranslation` from a set of `messageParts` and `placeholderNames`.
///
/// [messageParts] The message parts to appear in the ParsedTranslation.
/// [placeholderNames] The names of the placeholders to intersperse between the `messageParts`.
ParsedTranslation makeParsedTranslation(
  List<String> messageParts, [
  List<String> placeholderNames = const <String>[],
]) {
  messageParts = [for (final part in messageParts) part.replaceAll(_replacementCharacter, '')];
  final messageString = StringBuffer(messageParts[0]);
  for (var i = 0; i < placeholderNames.length; i++) {
    messageString
      ..write(r'{$')
      ..write(placeholderNames[i])
      ..write('}')
      ..write(messageParts[i + 1]);
  }
  return ParsedTranslation(
    text: messageString.toString(),
    messageParts: makeTemplateObject(messageParts, messageParts),
    placeholderNames: placeholderNames,
  );
}

/// Create the specialized array that is passed to tagged-string tag functions.
///
/// [cooked] The message parts with their escape codes processed.
/// [raw] The message parts with their escaped codes as-is.
TemplateStringsArray makeTemplateObject(List<String> cooked, List<String> raw) =>
    TemplateStringsArray(cooked, raw);

String describeMessage(ParsedMessage message) {
  final meaning = message.meaning;
  // TS: `message.meaning && ...` (an empty meaning yields an empty string).
  final meaningString = meaning == null ? 'undefined' : (meaning.isEmpty ? '' : ' - "$meaning"');
  final legacyIds = message.legacyIds;
  final legacy = legacyIds != null && legacyIds.isNotEmpty
      ? ' [${legacyIds.map((l) => '"$l"').join(', ')}]'
      : '';
  return '"${message.id}"$legacy ("${message.text}"$meaningString)';
}
