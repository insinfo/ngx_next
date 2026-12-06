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
// Both modes share the same generated view code (lib/src/compiler/codegen/i18n_codegen.dart, a
// port of the template pipeline i18n phases): each message becomes a static field of the
// component's root view holding the runtime message string (with Angular's `�#1�` /
// `�*2:1�` / `�0�` markers, post-processed by `i18nPostprocess`), consumed by the
// ported i18n runtime (lib/src/core/i18n/i18n.dart: `ɵɵi18nStart/End/Exp/Apply` semantics,
// translations that move / remove elements, ICU switching with the plural rules of `LOCALE_ID`).
// A. Compile-time translation ("inline", Angular CLI `localize`).
//    `ngx build --translation fr=messages.fr.xlf [--missing-translation error|warning|ignore]`
//    loads the translation files of each target locale once per build (`loadTranslationBundles`:
//    XLIFF 1.2/2.0, XTB, JSON, ARB detected from content; several files per locale are merged,
//    earlier files win). The code generator translates every message with
//    `CompileTimeTranslator.translateMessage` and emits, per message,
//      `ngx.i18nLocale == 'fr' ? '<translated runtime string>' : ... : <runtime form (B)>`
//    where `ngx.i18nLocale` is `String.fromEnvironment('ngx.locale')`: compiling with
//    `-Dngx.locale=fr` folds the selection, so only the French strings are kept (no `$localize`,
//    no id hashing, no lookup). `$localize.locale` defaults to the same define (plural rules;
//    the locale data must be registered). `ngx build --localize web/main.dart` then runs
//    `dart compile js -Dngx.locale=<L>` once per locale into `build/i18n/<L>/` (`--output-path`).
//    Missing translations follow `missingTranslation` and fall back to the source text;
//    placeholder mismatches are errors (`BuildStats.translationDiagnostics`).
// B. Runtime translation (`loadTranslations`, Angular's `@angular/localize/init` mode).
//    The generated code keeps `$localize(const TemplateStringsArray(cooked, raw), [values])`
//    calls (cooked/raw strings identical to Angular's tagged templates) and the application calls
//    `loadTranslations({id: target})` (lib/localize.dart) before bootstrapping, e.g. with a JSON
//    file fetched at startup or a deferred-loaded generated const map per locale. Pass-through
//    (no translations) costs one string concatenation per message.
//    TODO(i18n): emit the precomputed message id next to the parts (ngx-only `$localize` entry
//    point) so that the runtime does not fingerprint the message on first translation.
//
// TODO(i18n): build options not ported yet: `sourceLocale`, `duplicateTranslation`,
// `i18nNormalizeLineEndingsInICUs`; automatic registration of the locale data of each target
// locale (the Angular CLI imports `@angular/common/locales/global/<L>`).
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
