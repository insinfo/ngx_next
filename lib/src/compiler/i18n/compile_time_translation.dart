// Compile-time translation ("inlining") of `$localize` messages.
//
// Port of the translation step of `@angular/localize/tools` (`localize-translate`, used by the
// Angular CLI `localize` option): angular/packages/localize/tools/src/translate/index.ts,
// translate/source_files/es2015_translate_plugin.ts and the `translate()` /
// `buildLocalizeReplacement()` helpers of source_file_utils.ts.
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Angular rewrites every `$localize` tagged template of the *compiled JavaScript* into a plain string
// concatenation (`"Bonjour " + name + "!"`), once per locale, with Babel. ngx does the same at code
// generation time: the code generator asks a [CompileTimeTranslator] for the translated parts of a
// message and emits the concatenation (or the runtime i18n instruction input) directly. See the
// design note in `i18n.dart`.

import '../../localize/messages.dart';
import '../../localize/tools/diagnostics.dart';
import '../../localize/tools/translate/translation_files/translation_loader.dart';
import '../../localize/tools/translate/translation_files/translation_parsers/arb_translation_parser.dart';
import '../../localize/tools/translate/translation_files/translation_parsers/simple_json_translation_parser.dart';
import '../../localize/tools/translate/translation_files/translation_parsers/translation_parser.dart';
import '../../localize/tools/translate/translation_files/translation_parsers/xliff1_translation_parser.dart';
import '../../localize/tools/translate/translation_files/translation_parsers/xliff2_translation_parser.dart';
import '../../localize/tools/translate/translation_files/translation_parsers/xtb_translation_parser.dart';
import '../../localize/translations.dart' as rt;
import 'i18n_ast.dart' as i18n;
import 'localize_utils.dart';

/// A message after translation: the static parts and the (re-ordered) substitutions to interleave
/// (`parts[0] + subs[0] + parts[1] + ... + parts[n]`).
class TranslatedMessage<T> {
  TranslatedMessage(this.messageParts, this.substitutions);

  /// The translated static parts, without metadata blocks (TS: the cooked `TemplateStringsArray`).
  final List<String> messageParts;

  /// The substitutions, ordered as the translation uses them (a translation may reorder, repeat
  /// or drop placeholders).
  final List<T> substitutions;

  /// The fully static text when [substitutions] is empty.
  String? get staticText => substitutions.isEmpty ? messageParts.join() : null;
}

/// Translates `$localize` messages of one locale at compile time.
class CompileTimeTranslator {
  CompileTimeTranslator(
    this.translations, {
    this.locale,
    this.missingTranslation = DiagnosticHandlingStrategy.error,
    Diagnostics? diagnostics,
  }) : diagnostics = diagnostics ?? Diagnostics();

  /// Creates a translator for a loaded translation bundle (see [loadTranslationBundles]).
  factory CompileTimeTranslator.forBundle(
    ParsedTranslationBundle bundle, {
    DiagnosticHandlingStrategy missingTranslation = DiagnosticHandlingStrategy.error,
  }) =>
      CompileTimeTranslator(
        bundle.translations,
        locale: bundle.locale,
        missingTranslation: missingTranslation,
        diagnostics: bundle.diagnostics,
      );

  /// The translations of the target locale, keyed by message id (and legacy ids).
  final Map<MessageId, rt.ParsedTranslation> translations;

  /// The target locale (replaces `$localize.locale` in the generated code).
  final String? locale;

  /// How a message without translation is reported (`--missing-translation`, Angular default for
  /// the translate tool: `error`; the Angular CLI default is `warning`).
  final DiagnosticHandlingStrategy missingTranslation;

  /// Collected missing-translation / placeholder-mismatch diagnostics.
  final Diagnostics diagnostics;

  /// Translates a `$localize` message given as cooked/raw parts plus its substitutions.
  ///
  /// Port of `translate()` of source_file_utils.ts: on a missing translation the diagnostic is
  /// reported with [missingTranslation] and the source message (meta blocks stripped) is used; on
  /// any other error (placeholder mismatch) an error is reported and the parts are returned as is.
  TranslatedMessage<T> translate<T>(TemplateStringsArray messageParts, List<T> substitutions) {
    try {
      final translated = rt.translate(translations, messageParts, substitutions);
      return TranslatedMessage<T>(
        translated.$1.cooked,
        translated.$2.cast<T>(),
      );
    } on rt.MissingTranslationError catch (e) {
      diagnostics.add(missingTranslation, e.message);
      // Return the parsed message because this will have the meta blocks stripped
      return TranslatedMessage<T>(e.parsedMessage.messageParts, substitutions);
    } on rt.PlaceholderMismatchError catch (e) {
      diagnostics.error(e.message);
      return TranslatedMessage<T>(messageParts.cooked, substitutions);
    }
  }

  /// Translates a template i18n [message] (after the i18n meta passes).
  ///
  /// [substitutionFor] returns the substitution (e.g. the generated expression) of each placeholder
  /// of the `$localize` form of the message, in source order.
  TranslatedMessage<T> translateMessage<T>(
    i18n.Message message,
    T Function(PlaceholderPiece placeholder) substitutionFor,
  ) {
    final localized = LocalizedMessage.fromMessage(message);
    return translate<T>(
      localized.toTemplateStringsArray(),
      [for (final ph in localized.placeHolderNames) substitutionFor(ph)],
    );
  }
}

/// The translation file parsers, in the order the Angular `localize-translate` tool tries them.
List<TranslationParser<Object?>> defaultTranslationParsers() => <TranslationParser<Object?>>[
      Xliff2TranslationParser(),
      Xliff1TranslationParser(),
      XtbTranslationParser(),
      SimpleJsonTranslationParser(),
      ArbTranslationParser(),
    ];

/// Loads the translation files of each target locale (XLIFF 1.2/2.0, XTB, JSON or ARB, detected
/// from their content).
///
/// [translationFilePaths] has, per locale, the absolute paths of its translation files (merged,
/// earlier files win); [translationFileLocales] optionally overrides the locale declared in the
/// files. Diagnostics are attached to each bundle.
List<ParsedTranslationBundle> loadTranslationBundles(
  List<List<String>> translationFilePaths, {
  List<String?> translationFileLocales = const <String?>[],
  DiagnosticHandlingStrategy duplicateTranslation = DiagnosticHandlingStrategy.warning,
  String Function(String path)? readFile,
}) {
  final loader = TranslationLoader(
    defaultTranslationParsers(),
    duplicateTranslation,
    null,
    readFile,
  );
  return loader.loadBundles(translationFilePaths, translationFileLocales);
}
