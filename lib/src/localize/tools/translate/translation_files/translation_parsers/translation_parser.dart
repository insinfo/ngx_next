// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_parsers/translation_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import '../../../../messages.dart';
import '../../../../translations.dart';
import '../../../diagnostics.dart';

/// Information about whether a [TranslationParser] can parse a given file.
///
/// TS: `type ParseAnalysis<Hint> = CanParseAnalysis<Hint> | CannotParseAnalysis`.
sealed class ParseAnalysis<Hint> {
  const ParseAnalysis(this.diagnostics);

  /// Whether the parser can parse the file ([CanParseAnalysis]) or not ([CannotParseAnalysis]).
  bool get canParse;

  final Diagnostics diagnostics;
}

/// Indicates that a parser can parse a given file, with a hint that can be used to speed up
/// actual parsing.
final class CanParseAnalysis<Hint> extends ParseAnalysis<Hint> {
  const CanParseAnalysis(super.diagnostics, this.hint);

  @override
  bool get canParse => true;

  final Hint hint;
}

/// Indicates that a parser cannot parse a given file with diagnostics as why this is.
///
/// Typed as `ParseAnalysis<Never>` so that it is a `ParseAnalysis<Hint>` for every `Hint`.
final class CannotParseAnalysis extends ParseAnalysis<Never> {
  const CannotParseAnalysis(super.diagnostics);

  @override
  bool get canParse => false;
}

/// An object that holds translations that have been parsed from a translation file.
class ParsedTranslationBundle {
  ParsedTranslationBundle({
    this.locale,
    Map<MessageId, ParsedTranslation>? translations,
    Diagnostics? diagnostics,
  })  : translations = translations ?? <MessageId, ParsedTranslation>{},
        diagnostics = diagnostics ?? Diagnostics();

  String? locale;
  Map<MessageId, ParsedTranslation> translations;
  Diagnostics diagnostics;
}

/// Implement this interface to provide a class that can parse the contents of a translation file.
///
/// The `analyze()` method can return a hint that can be used by the `parse()` method to speed
/// up parsing. This allows the parser to do significant work to determine if the file can be parsed
/// without duplicating the work when it comes to actually parsing the file.
///
/// Example usage:
///
/// ```dart
/// final parser = getParser();
/// final analysis = parser.analyze(filePath, content);
/// if (analysis is CanParseAnalysis<Hint>) {
///   return parser.parse(filePath, content, analysis.hint);
/// }
/// ```
abstract interface class TranslationParser<Hint> {
  /// Analyze the file to see if this parser can parse the given file.
  ///
  /// [filePath] The absolute path to the translation file.
  /// [contents] The contents of the translation file.
  /// Returns information indicating whether the file can be parsed by this parser.
  ParseAnalysis<Hint> analyze(String filePath, String contents);

  /// Parses the given file, extracting the target locale and translations.
  ///
  /// Note that this method should not throw an error. Check the `bundle.diagnostics` property for
  /// potential parsing errors and warnings.
  ///
  /// [filePath] The absolute path to the translation file.
  /// [contents] The contents of the translation file.
  /// [hint] A value that can be used by the parser to speed up parsing of the file. This will
  /// have been provided as the return result from calling `analyze()`.
  /// Returns the translation bundle parsed from the file.
  ParsedTranslationBundle parse(String filePath, String contents, Hint hint);
}
