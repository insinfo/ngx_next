// Ported from angular/packages/compiler/src/i18n/i18n_html_parser.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Dart port note: TS `implements HtmlParser` (structural). Here the parser wraps an [HtmlParser]
// and extends it so it can be used wherever an `HtmlParser` is expected.

import '../ml_parser/html_parser.dart';
import '../ml_parser/lexer.dart' show TokenizeOptions;
import '../ml_parser/parser.dart' show ParseTreeResult;
import 'digest.dart' show digest;
import 'extractor_merger.dart';
import 'serializers/serializer.dart';
import 'serializers/xliff.dart' show Xliff;
import 'serializers/xliff2.dart' show Xliff2;
import 'serializers/xmb.dart' show Xmb;
import 'serializers/xtb.dart' show Xtb;
import 'translation_bundle.dart';

class I18NHtmlParser extends HtmlParser {
  I18NHtmlParser(
    this._htmlParser, [
    String? translations,
    String? translationsFormat,
    MissingTranslationStrategy missingTranslation = MissingTranslationStrategy.warning,
    I18nConsole? console,
  ]) : _translationBundle = translations != null && translations.isNotEmpty
            ? TranslationBundle.load(
                translations,
                'i18n',
                createSerializer(translationsFormat),
                missingTranslation,
                console,
              )
            : TranslationBundle(null, null, digest, null, missingTranslation, console);

  final HtmlParser _htmlParser;
  final TranslationBundle _translationBundle;

  @override
  ParseTreeResult parse(String source, String url, [TokenizeOptions? options]) {
    final parseResult = _htmlParser.parse(source, url, options ?? const TokenizeOptions());

    if (parseResult.errors.isNotEmpty) {
      return ParseTreeResult(parseResult.rootNodes, parseResult.errors);
    }

    return mergeTranslations(
        parseResult.rootNodes, _translationBundle, const <String>[], const <String, List<String>>{});
  }
}

/// Creates the serializer of a translation file [format] (`xlf`/`xliff` by default, `xlf2`,
/// `xliff2`, `xmb`, `xtb`; case insensitive).
Serializer createSerializer([String? format]) {
  final f = (format == null || format.isEmpty ? 'xlf' : format).toLowerCase();

  switch (f) {
    case 'xmb':
      return Xmb();
    case 'xtb':
      return Xtb();
    case 'xliff2':
    case 'xlf2':
      return Xliff2();
    case 'xliff':
    case 'xlf':
    default:
      return Xliff();
  }
}
