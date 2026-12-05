// Test helpers for the `@angular/localize/tools` translation file specs.
//
// Ported from angular/packages/localize/tools/test/extract/translation_files/{mock_message,utils}.ts,
// plus small shims so that the Jasmine specs keep their `describe`/`it` structure.

import 'package:ngx_next/src/localize/messages.dart';
import 'package:ngx_next/src/localize/tools/extract/translation_files/format_options.dart';
import 'package:ngx_next/src/localize/translations.dart';
import 'package:test/test.dart';

/// Jasmine `describe`.
void describe(String description, void Function() body) =>
    group(description, body);

/// Jasmine `it`.
void it(String description, dynamic Function() body) => test(description, body);

/// Upstream runs each spec against the (mock) posix, windows and native file systems; ngx path
/// helpers only work on `/`-separated absolute paths, so the body runs once.
void runInEachFileSystem(void Function() body) => body();

/// Upstream `absoluteFrom()`: paths are already absolute posix paths here.
String absoluteFrom(String path) => path;

ParsedMessage mockMessage(
  String id,
  List<String> messageParts,
  List<String> placeholderNames, {
  String? customId,
  String? meaning,
  String? description,
  SourceLocation? location,
  List<String>? legacyIds,
  List<SourceLocation?>? messagePartLocations,
  Map<String, String>? associatedMessageIds,
  Map<String, SourceLocation?>? substitutionLocations,
}) {
  // TS: `messageParts[0]` is `undefined` for an empty array (`text` is not a string then).
  final text = StringBuffer(messageParts.isEmpty ? '' : messageParts[0]);
  for (var i = 1; i < messageParts.length; i++) {
    text.write('{\$${placeholderNames[i - 1]}}${messageParts[i]}');
  }
  return ParsedMessage(
    substitutions: <String, Object?>{},
    customId: customId,
    meaning: meaning,
    description: description,
    location: location,
    legacyIds: legacyIds,
    messagePartLocations: messagePartLocations,
    associatedMessageIds: associatedMessageIds,
    substitutionLocations: substitutionLocations,
    id: customId != null && customId.isNotEmpty
        ? customId
        : id, // customId trumps id
    text: text.toString(),
    messageParts: messageParts,
    placeholderNames: placeholderNames,
  );
}

SourceLocation location(
    String file, int startLine, int startCol, int endLine, int endCol) {
  return SourceLocation(
    file: absoluteFrom(file),
    start: SourcePosition(startLine, startCol),
    end: SourcePosition(endLine, endCol),
  );
}

String toAttributes(FormatOptions options) {
  var result = '';
  for (final option in options.keys) {
    result += ' $option="${options[option]}"';
  }
  return result;
}

/// Jasmine `toThrowError(message)`: matches an error whose message is exactly [message].
Matcher errorWithMessage(String message) => predicate<Object?>(
    (e) => errorMessageOf(e) == message, 'an error with message "$message"');

String errorMessageOf(Object? e) {
  if (e is FormatOptionsError) return e.message;
  if (e is StateError) return e.message;
  if (e is ArgumentError) return '${e.message}';
  final s = e.toString();
  if (e is Exception && s.startsWith('Exception: '))
    return s.substring('Exception: '.length);
  return s;
}

/// Jasmine `toEqual()` for `ParsedTranslation`s (which have no `==`).
Matcher isTranslation(ParsedTranslation expected) =>
    _TranslationMatcher(expected);

class _TranslationMatcher extends Matcher {
  _TranslationMatcher(this.expected);

  final ParsedTranslation expected;

  @override
  bool matches(Object? item, Map<dynamic, dynamic> matchState) {
    if (item is! ParsedTranslation) return false;
    return item.text == expected.text &&
        _listEq(item.messageParts.cooked, expected.messageParts.cooked) &&
        _listEq(item.messageParts.raw, expected.messageParts.raw) &&
        _listEq(item.placeholderNames, expected.placeholderNames);
  }

  static bool _listEq(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Description describe(Description description) =>
      description.add(describeTranslation(expected));

  @override
  Description describeMismatch(
    Object? item,
    Description mismatchDescription,
    Map<dynamic, dynamic> matchState,
    bool verbose,
  ) =>
      mismatchDescription.add(
        item is ParsedTranslation
            ? describeTranslation(item)
            : 'is not a ParsedTranslation',
      );
}

String describeTranslation(ParsedTranslation t) =>
    'ParsedTranslation(text: ${t.text}, cooked: ${t.messageParts.cooked}, '
    'raw: ${t.messageParts.raw}, placeholderNames: ${t.placeholderNames})';
