// Ported from angular/packages/localize/tools/src/translate/translation_files/translation_loader.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:io' show File;

import '../../../../compiler/i18n/js_compat.dart';
import '../../diagnostics.dart';
import 'translation_parsers/translation_parser.dart';

/// Reads the contents of the file at [path] (UTF-8).
typedef TranslationFileReader = String Function(String path);

String _readFileSync(String path) => File(path).readAsStringSync();

/// Use this class to load a collection of translation files from disk.
class TranslationLoader {
  /// [readFile] replaces the upstream `ReadonlyFileSystem` (defaults to reading via `dart:io`).
  TranslationLoader(
    this._translationParsers,
    this._duplicateTranslation, [
    this._diagnostics,
    TranslationFileReader? readFile,
  ]) : _readFile = readFile ?? _readFileSync;

  final List<TranslationParser<Object?>> _translationParsers;
  final DiagnosticHandlingStrategy _duplicateTranslation;

  /// @deprecated (upstream)
  final Diagnostics? _diagnostics;
  final TranslationFileReader _readFile;

  /// Load and parse the translation files into a collection of `TranslationBundles`.
  ///
  /// [translationFilePaths] An array, per locale, of absolute paths to translation files.
  ///
  /// For each locale to be translated, there is an element in [translationFilePaths]. Each element
  /// is an array of absolute paths to translation files for that locale.
  /// If the array contains more than one translation file, then the translations are merged.
  /// If allowed by the `duplicateTranslation` property, when more than one translation has the same
  /// message id, the message from the earlier translation file in the array is used.
  /// For example, if the files are `[app.xlf, lib-1.xlf, lib-2.xlif]` then a message that appears
  /// in `app.xlf` will override the same message in `lib-1.xlf` or `lib-2.xlf`.
  ///
  /// [translationFileLocales] An array of locales for each of the translation files.
  ///
  /// If there is a locale provided in [translationFileLocales] then this is used rather than a
  /// locale extracted from the file itself.
  /// If there is neither a provided locale nor a locale parsed from the file, then an error is
  /// thrown.
  /// If there are both a provided locale and a locale parsed from the file, and they are not the
  /// same, then a warning is reported.
  List<ParsedTranslationBundle> loadBundles(
    List<List<String>> translationFilePaths,
    List<String?> translationFileLocales,
  ) {
    final bundles = <ParsedTranslationBundle>[];
    for (var index = 0; index < translationFilePaths.length; index++) {
      final providedLocale = index < translationFileLocales.length
          ? translationFileLocales[index]
          : null;
      bundles.add(_mergeBundles(translationFilePaths[index], providedLocale));
    }
    return bundles;
  }

  /// Load all the translations from the file at the given [filePath].
  ParsedTranslationBundle _loadBundle(String filePath, String? providedLocale) {
    final fileContents = _readFile(filePath);
    final unusedParsers =
        <TranslationParser<Object?>, ParseAnalysis<Object?>>{};
    for (final translationParser in _translationParsers) {
      final result = translationParser.analyze(filePath, fileContents);
      if (result is! CanParseAnalysis) {
        unusedParsers[translationParser] = result;
        continue;
      }

      final parsed =
          translationParser.parse(filePath, fileContents, result.hint);
      final parsedLocale = parsed.locale;
      final diagnostics = parsed.diagnostics;
      if (diagnostics.hasErrors) {
        throw Exception(
          diagnostics.formatDiagnostics(
              'The translation file "$filePath" could not be parsed.'),
        );
      }

      // TS: `providedLocale || parsedLocale` (an empty provided locale is falsy).
      final locale = providedLocale != null && providedLocale.isNotEmpty
          ? providedLocale
          : parsedLocale;
      if (locale == null) {
        throw Exception(
          'The translation file "$filePath" does not contain a target locale and no explicit '
          'locale was provided for this file.',
        );
      }

      if (parsedLocale != null &&
          providedLocale != null &&
          parsedLocale != providedLocale) {
        diagnostics.warn(
          'The provided locale "$providedLocale" does not match the target locale '
          '"$parsedLocale" found in the translation file "$filePath".',
        );
      }

      // If we were passed a diagnostics object then copy the messages over to it.
      _diagnostics?.merge(diagnostics);

      return ParsedTranslationBundle(
        locale: locale,
        translations: parsed.translations,
        diagnostics: diagnostics,
      );
    }

    final diagnosticsMessages = <String>[];
    unusedParsers.forEach((parser, result) {
      diagnosticsMessages.add(
        result.diagnostics.formatDiagnostics(
          '\n${parser.runtimeType} cannot parse translation file.',
        ),
      );
    });
    throw Exception(
      'There is no "TranslationParser" that can parse this translation file: $filePath.'
      '${diagnosticsMessages.join('\n')}',
    );
  }

  /// There is more than one `filePath` for this locale, so load each as a bundle and then merge
  /// them all together.
  ParsedTranslationBundle _mergeBundles(
      List<String> filePaths, String? providedLocale) {
    final bundles = [
      for (final filePath in filePaths) _loadBundle(filePath, providedLocale)
    ];
    final bundle = bundles[0];
    for (var i = 1; i < bundles.length; i++) {
      final nextBundle = bundles[i];
      if (nextBundle.locale != bundle.locale) {
        final diagnostics = _diagnostics;
        if (diagnostics != null) {
          final previousFiles =
              filePaths.sublist(0, i).map((f) => '"$f"').join(', ');
          diagnostics.warn(
            'When merging multiple translation files, the target locale "${nextBundle.locale}" '
            'found in "${filePaths[i]}" does not match the target locale "${bundle.locale}" '
            'found in earlier files [$previousFiles].',
          );
        }
      }
      for (final messageId in jsObjectKeys(nextBundle.translations)) {
        if (bundle.translations[messageId] != null) {
          _diagnostics?.add(
            _duplicateTranslation,
            'Duplicate translations for message "$messageId" when merging "${filePaths[i]}".',
          );
        } else {
          bundle.translations[messageId] = nextBundle.translations[messageId]!;
        }
      }
    }
    return bundle;
  }
}
