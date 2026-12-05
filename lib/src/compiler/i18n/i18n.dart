// Barrel of the ngx compiler-side i18n (port of angular/packages/compiler/src/i18n and of
// angular/packages/compiler/src/render3/view/i18n).
//
// =================================================================================================
// DESIGN NOTE: i18n in ngx (extraction, compile-time translation, runtime translation)
// =================================================================================================
//
// Message model and ids
// ---------------------
// Template i18n is exactly Angular's: `i18n`, `i18n-<attr>`, `meaning|description@@customId`,
// ICU expressions (`plural`, `select`, nested), `<ng-container i18n>`, control flow blocks inside
// messages (`START_BLOCK_IF` placeholders), `@let`, deprecated `<!--i18n-->` comments (legacy
// extractor). The ml_parser AST is annotated by `I18nMetaVisitor` (meta.dart) with
// `i18n.Message`s / `i18n.Node`s, run twice like `parseTemplate()` does (before whitespace removal
// for the ids, after it for the message text). Every message has the same `$localize` form as in
// Angular (`LocalizedMessage` in localize_utils.dart: meta block `:meaning|desc@@id␟legacy:`,
// placeholders `:NAME@@associatedIcuId:`), so its id is bit-exact:
//   * `$localize` / XLIFF 2 / XMB / JSON / ARB id: `computeMsgId(text, meaning)` (64-bit
//     fingerprint, lib/src/localize/message_id.dart, VM and web safe),
//   * legacy ids (`enableI18nLegacyMessageIdFormat`): XLIFF 1.2 sha1 digest + XMB decimal digest.
// Existing Angular translation files therefore work unchanged with ngx.
//
// Extraction (`ngx extract-i18n`, lib/src/cli/extract_i18n.dart)
// ------------------------------------------------------------------
// Angular compiles the app and scans the output for `$localize` calls. ngx produces the same
// `ParsedMessage`s straight from the templates (template_extraction.dart), with source locations
// in the `.html` file or in the Dart file of an inline template, and serializes them with the
// ported `@angular/localize/tools` serializers (xlf, xlf2, xmb, json, arb, legacy-migrate). The
// legacy compiler serializers (serializers/xliff.dart, xliff2, xmb, xtb + MessageBundle /
// TranslationBundle / I18NHtmlParser) are ported too, for tooling and parity.
//
// Translation: two modes, chosen per build
// ----------------------------------------
// A. Compile-time translation ("inline", the default for production; Angular CLI `localize`).
//    The translation files of each target locale are loaded once per build
//    (`loadTranslationBundles`: XLIFF 1.2/2.0, XTB, JSON, ARB detected from content; several files
//    per locale are merged, earlier files win). While generating a component view for locale L,
//    the code generator calls `CompileTimeTranslator.translateMessage(message, phExpr)` for every
//    i18n message and emits the result directly:
//      * a message without placeholders becomes a plain `const String` (no runtime i18n cost at
//        all: no `$localize`, no id hashing, no lookup, no message parsing);
//      * a message with placeholders becomes the translated static parts interleaved with the
//        (possibly re-ordered / repeated / dropped) placeholder values, i.e. the input of the i18n
//        runtime instructions (element/ICU/block placeholders) or a string concatenation for
//        attributes;
//      * ICU sub-messages are translated the same way; the ICU runtime (lib/src/localize/icu.dart)
//        only selects cases with the locale plural rules.
//    One output per locale: `ngx build --localize=fr,de` runs the code generator once per locale
//    into `build/i18n/<locale>/` (an overlay of the package with the generated `*.ngx.dart` files
//    for that locale plus a generated entrypoint that registers the locale data and provides
//    `LOCALE_ID` = L and sets `$localize.locale` = L), and `dart compile js` is run per overlay.
//    The program scan, metadata extraction, template parsing and i18n meta passes are shared
//    by all locales (only the final emission is per locale), so N locales cost far less than N
//    builds. Missing translations follow `missingTranslation` (error | warning | ignore) and fall
//    back to the source text; placeholder mismatches are errors.
// B. Runtime translation (`loadTranslations`, Angular's `@angular/localize/init` mode).
//    The generated code keeps `$localize(const TemplateStringsArray(cooked, raw), [values])`
//    calls (cooked/raw strings identical to Angular's tagged templates) and the application calls
//    `loadTranslations({id: target})` (lib/localize.dart) before bootstrapping, e.g. with a JSON
//    file fetched at startup or a deferred-loaded generated const map per locale. Pass-through
//    (no translations) costs one string concatenation per message.
//    TODO(i18n): emit the precomputed message id next to the parts (ngx-only `$localize` entry
//    point) so that the runtime does not fingerprint the message on first translation.
//
// Build options (to be added to `BuildOptions` by the CLI owner): `sourceLocale` (default
// 'en-US'), `localize` (list of target locales, or all), `translationFiles` (locale -> paths),
// `missingTranslation` and `duplicateTranslation` (DiagnosticHandlingStrategy), `i18nMode`
// (inline | runtime), `enableI18nLegacyMessageIdFormat` (true), `i18nNormalizeLineEndingsInICUs`
// (false), `preserveSignificantWhitespace` (true).
// =================================================================================================

export 'compile_time_translation.dart';
export 'digest.dart';
export 'extractor_merger.dart' show ExtractionResult, extractMessages, mergeTranslations;
export 'i18n_ast.dart';
export 'i18n_html_parser.dart';
export 'i18n_parser.dart' show I18nMessageFactory, VisitNodeFn, createI18nMessageFactory;
export 'i18n_util.dart';
export 'js_compat.dart' show jsObjectKeys;
export 'localize_utils.dart';
export 'message_bundle.dart';
export 'meta.dart';
export 'serializers/placeholder.dart';
export 'serializers/serializer.dart';
export 'serializers/xliff.dart';
export 'serializers/xliff2.dart';
export 'serializers/xmb.dart' show Xmb;
export 'serializers/xml_helper.dart' show escapeXml;
export 'serializers/xtb.dart';
export 'template_extraction.dart';
export 'translation_bundle.dart';
