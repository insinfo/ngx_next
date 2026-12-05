// Ported from angular/packages/localize/src/utils/src/constants.ts and messages.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port notes:
// * A JS `TemplateStringsArray` (cooked strings plus a `raw` property) is modelled by
//   [TemplateStringsArray]; generated code creates `const` instances of it.
// * TS `undefined` optional fields are `null`.

import 'message_id.dart';

export 'message_id.dart' show computeMsgId;

/// The character used to mark the start and end of a "block" in a `$localize` tagged string.
/// A block can indicate metadata about the message or specify a name of a placeholder for a
/// substitution expressions.
///
/// For example:
///
/// ```ts
/// $localize`Hello, ${title}:title:!`;
/// $localize`:meaning|description@@id:source message text`;
/// ```
const String BLOCK_MARKER = ':';

/// The marker used to separate a message's "meaning" from its "description" in a metadata block.
///
/// For example:
///
/// ```ts
/// $localize `:correct|Indicates that the user got the answer correct: Right!`;
/// $localize `:movement|Button label for moving to the right: Right!`;
/// ```
const String MEANING_SEPARATOR = '|';

/// The marker used to separate a message's custom "id" from its "description" in a metadata block.
///
/// For example:
///
/// ```ts
/// $localize `:A welcome message on the home page@@myApp-homepage-welcome: Welcome!`;
/// ```
const String ID_SEPARATOR = '@@';

/// The marker used to separate legacy message ids from the rest of a metadata block.
///
/// For example:
///
/// ```ts
/// $localize `:@@custom-id␟2df64767cd895a8fabe3e18b94b5b6b6f9e2e3f0: Welcome!`;
/// ```
///
/// Note that this character is the "symbol for the unit separator" (␟) not the "unit separator
/// character" itself, since that has no visual representation. See https://graphemica.com/%E2%90%9F.
///
/// Here is some background for the original "unit separator character":
/// https://stackoverflow.com/questions/8695118/whats-the-file-group-record-unit-separator-control-characters-and-its-usage
const String LEGACY_ID_INDICATOR = '\u{241F}';

/// The static parts of a `$localize` tagged string: the "cooked" strings (escape sequences
/// processed) and the "raw" strings (as written in source).
///
/// The raw strings are only needed to tell an escaped block marker (`\:`) from a real one, so code
/// generators emit `const TemplateStringsArray([...], [...])` with both.
class TemplateStringsArray {
  const TemplateStringsArray(this.cooked, this.raw);

  /// The cooked strings.
  final List<String> cooked;

  /// The raw strings (TS: `TemplateStringsArray.raw`).
  final List<String> raw;

  int get length => cooked.length;

  String operator [](int index) => cooked[index];

  @override
  String toString() => 'TemplateStringsArray($cooked, raw: $raw)';
}

/// A string containing a translation source message.
///
/// I.E. the message that indicates what will be translated from.
///
/// Uses `{$placeholder-name}` to indicate a placeholder.
typedef SourceMessage = String;

/// A string containing a translation target message.
///
/// I.E. the message that indicates what will be translated to.
///
/// Uses `{$placeholder-name}` to indicate a placeholder.
typedef TargetMessage = String;

/// A string that uniquely identifies a message, to be used for matching translations.
typedef MessageId = String;

/// A position (0-based line and column) in a source file.
class SourcePosition {
  const SourcePosition(this.line, this.column);

  final int line;
  final int column;

  @override
  bool operator ==(Object other) =>
      other is SourcePosition && other.line == line && other.column == column;

  @override
  int get hashCode => Object.hash(line, column);

  @override
  String toString() => '{line: $line, column: $column}';
}

/// The location of the message in the source file.
///
/// The `line` and `column` values for the `start` and `end` properties are zero-based.
class SourceLocation {
  const SourceLocation({required this.start, required this.end, required this.file, this.text});

  final SourcePosition start;
  final SourcePosition end;

  /// The (absolute) path of the file.
  final String file;
  final String? text;

  @override
  bool operator ==(Object other) =>
      other is SourceLocation &&
      other.start == start &&
      other.end == end &&
      other.file == file &&
      other.text == text;

  @override
  int get hashCode => Object.hash(start, end, file, text);

  @override
  String toString() => '{start: $start, end: $end, file: $file, text: $text}';
}

/// Additional information that can be associated with a message.
class MessageMetadata {
  MessageMetadata({
    required this.text,
    this.legacyIds,
    this.customId,
    this.meaning,
    this.description,
    this.location,
  });

  /// A human readable rendering of the message
  String text;

  /// Legacy message ids, if provided.
  ///
  /// In legacy message formats the message id can only be computed directly from the original
  /// template source.
  ///
  /// Since this information is not available in `$localize` calls, the legacy message ids may be
  /// attached by the compiler to the `$localize` metablock so it can be used if needed at the point
  /// of translation if the translations are encoded using the legacy message id.
  List<String>? legacyIds;

  /// The id of the `message` if a custom one was specified explicitly.
  ///
  /// This id overrides any computed or legacy ids.
  String? customId;

  /// The meaning of the `message`, used to distinguish identical `messageString`s.
  String? meaning;

  /// The description of the `message`, used to aid translation.
  String? description;

  /// The location of the message in the source.
  SourceLocation? location;
}

/// Information parsed from a `$localize` tagged string that is used to translate it.
///
/// For example:
///
/// ```
/// const name = 'Jo Bloggs';
/// $localize`Hello ${name}:title@@ID:!`;
/// ```
///
/// May be parsed into:
///
/// ```
/// {
///   id: '6998194507597730591',
///   substitutions: { title: 'Jo Bloggs' },
///   messageString: 'Hello {$title}!',
///   placeholderNames: ['title'],
///   associatedMessageIds: { title: 'ID' },
/// }
/// ```
class ParsedMessage extends MessageMetadata {
  ParsedMessage({
    required this.id,
    required this.substitutions,
    required this.messageParts,
    required this.placeholderNames,
    required super.text,
    this.associatedMessageIds,
    this.substitutionLocations,
    this.messagePartLocations,
    super.legacyIds,
    super.customId,
    super.meaning,
    super.description,
    super.location,
  });

  /// The key used to look up the appropriate translation target.
  MessageId id;

  /// A mapping of placeholder names to substitution values.
  Map<String, Object?> substitutions;

  /// An optional mapping of placeholder names to associated MessageIds.
  /// This can be used to match ICU placeholders to the message that contains the ICU.
  Map<String, MessageId>? associatedMessageIds;

  /// An optional mapping of placeholder names to source locations
  Map<String, SourceLocation?>? substitutionLocations;

  /// The static parts of the message.
  List<String> messageParts;

  /// An optional mapping of message parts to source locations
  List<SourceLocation?>? messagePartLocations;

  /// The names of the placeholders that will be replaced with substitutions.
  List<String> placeholderNames;
}

/// Parse a `$localize` tagged string into a structure that can be used for translation or
/// extraction.
///
/// See [ParsedMessage] for an example.
ParsedMessage parseMessage(
  TemplateStringsArray messageParts, [
  List<Object?>? expressions,
  SourceLocation? location,
  List<SourceLocation?>? messagePartLocations,
  List<SourceLocation?> expressionLocations = const <SourceLocation?>[],
]) {
  final substitutions = <String, Object?>{};
  final substitutionLocations = <String, SourceLocation?>{};
  final associatedMessageIds = <String, MessageId>{};
  final metadata = parseMetadata(messageParts.cooked[0], messageParts.raw[0]);
  final cleanedMessageParts = <String>[metadata.text];
  final placeholderNames = <String>[];
  final messageString = StringBuffer(metadata.text);
  for (var i = 1; i < messageParts.length; i++) {
    final parsed = parsePlaceholder(messageParts.cooked[i], messageParts.raw[i]);
    final messagePart = parsed.messagePart;
    final placeholderName = parsed.placeholderName ?? computePlaceholderName(i);
    final associatedMessageId = parsed.associatedMessageId;
    messageString
      ..write(r'{$')
      ..write(placeholderName)
      ..write('}')
      ..write(messagePart);
    if (expressions != null) {
      substitutions[placeholderName] = i - 1 < expressions.length ? expressions[i - 1] : null;
      substitutionLocations[placeholderName] =
          i - 1 < expressionLocations.length ? expressionLocations[i - 1] : null;
    }
    placeholderNames.add(placeholderName);
    if (associatedMessageId != null) {
      associatedMessageIds[placeholderName] = associatedMessageId;
    }
    cleanedMessageParts.add(messagePart);
  }
  final text = messageString.toString();
  final customId = metadata.customId;
  final messageId = customId != null && customId.isNotEmpty
      ? customId
      : computeMsgId(text, metadata.meaning ?? '');
  final legacyIds = metadata.legacyIds != null
      ? metadata.legacyIds!.where((id) => id != messageId).toList()
      : <String>[];
  return ParsedMessage(
    id: messageId,
    legacyIds: legacyIds,
    substitutions: substitutions,
    substitutionLocations: substitutionLocations,
    text: text,
    customId: metadata.customId,
    meaning: metadata.meaning ?? '',
    description: metadata.description ?? '',
    messageParts: cleanedMessageParts,
    messagePartLocations: messagePartLocations,
    placeholderNames: placeholderNames,
    associatedMessageIds: associatedMessageIds,
    location: location,
  );
}

/// Parse the given message part ([cooked] + [raw]) to extract the message metadata from the text.
///
/// If the message part has a metadata block this function will extract the `meaning`,
/// `description`, `customId` and `legacyId` (if provided) from the block. These metadata properties
/// are serialized in the string delimited by `|`, `@@` and `␟` respectively.
///
/// (Note that `␟` is the `LEGACY_ID_INDICATOR` - see `constants.ts`.)
///
/// For example:
///
/// ```ts
/// `:meaning|description@@custom-id:`
/// `:meaning|@@custom-id:`
/// `:meaning|description:`
/// `:description@@custom-id:`
/// `:meaning|:`
/// `:description:`
/// `:@@custom-id:`
/// `:meaning|description@@custom-id␟legacy-id-1␟legacy-id-2:`
/// ```
MessageMetadata parseMetadata(String cooked, String raw) {
  final split = splitBlock(cooked, raw);
  final messageString = split.text;
  final block = split.block;
  if (block == null) {
    return MessageMetadata(text: messageString);
  } else {
    final legacyParts = block.split(LEGACY_ID_INDICATOR);
    final meaningDescAndId = legacyParts[0];
    final legacyIds = legacyParts.sublist(1);
    // JS `split(separator, 2)` keeps the first two pieces only (it does not keep "the rest").
    final idParts = meaningDescAndId.split(ID_SEPARATOR);
    final meaningAndDesc = idParts[0];
    final customId = idParts.length > 1 ? idParts[1] : null;
    final descParts = meaningAndDesc.split(MEANING_SEPARATOR);
    String? meaning = descParts[0];
    String? description = descParts.length > 1 ? descParts[1] : null;
    if (description == null) {
      description = meaning;
      meaning = null;
    }
    if (description == '') {
      description = null;
    }
    return MessageMetadata(
      text: messageString,
      meaning: meaning,
      description: description,
      customId: customId,
      legacyIds: legacyIds,
    );
  }
}

/// The result of [parsePlaceholder].
class ParsedPlaceholder {
  const ParsedPlaceholder(this.messagePart, [this.placeholderName, this.associatedMessageId]);

  final String messagePart;
  final String? placeholderName;
  final String? associatedMessageId;
}

/// Parse the given message part ([cooked] + [raw]) to extract any placeholder metadata from the
/// text.
///
/// If the message part has a metadata block this function will extract the `placeholderName` and
/// `associatedMessageId` (if provided) from the block.
///
/// These metadata properties are serialized in the string delimited by `@@`.
///
/// For example:
///
/// ```ts
/// `:placeholder-name@@associated-id:`
/// ```
ParsedPlaceholder parsePlaceholder(String cooked, String raw) {
  final split = splitBlock(cooked, raw);
  final block = split.block;
  if (block == null) {
    return ParsedPlaceholder(split.text);
  } else {
    final parts = block.split(ID_SEPARATOR);
    return ParsedPlaceholder(split.text, parts[0], parts.length > 1 ? parts[1] : null);
  }
}

/// Split a message part ([cooked] + [raw]) into an optional delimited "block" off the front and
/// the rest of the text of the message part.
///
/// Blocks appear at the start of message parts. They are delimited by a colon `:` character at the
/// start and end of the block.
///
/// If the block is in the first message part then it will be metadata about the whole message:
/// meaning, description, id.  Otherwise it will be metadata about the immediately preceding
/// substitution: placeholder name.
///
/// Since blocks are optional, it is possible that the content of a message block actually starts
/// with a block marker. In this case the marker must be escaped `\:`.
///
/// Returns the text of the message part and the text of the block, if it exists (`null`
/// otherwise).
({String text, String? block}) splitBlock(String cooked, String raw) {
  if (raw.isEmpty || raw[0] != BLOCK_MARKER) {
    return (text: cooked, block: null);
  } else {
    final endOfBlock = findEndOfBlock(cooked, raw);
    return (
      block: cooked.substring(1, endOfBlock),
      text: cooked.substring(endOfBlock + 1),
    );
  }
}

/// The default placeholder name of the substitution at [index] (`PH`, `PH_1`, ...).
String computePlaceholderName(int index) => index == 1 ? 'PH' : 'PH_${index - 1}';

/// Find the end of a "marked block" indicated by the first non-escaped colon.
///
/// [cooked] The cooked string (where escaped chars have been processed)
/// [raw] The raw string (where escape sequences are still in place)
///
/// Returns the index of the end of block marker. Throws a [StateError] if the block is
/// unterminated.
int findEndOfBlock(String cooked, String raw) {
  for (var cookedIndex = 1, rawIndex = 1;
      cookedIndex < cooked.length;
      cookedIndex++, rawIndex++) {
    if (rawIndex < raw.length && raw.codeUnitAt(rawIndex) == 0x5c /* \ */) {
      rawIndex++;
    } else if (cooked[cookedIndex] == BLOCK_MARKER) {
      return cookedIndex;
    }
  }
  throw StateError('Unterminated \$localize metadata block in "$raw".');
}
