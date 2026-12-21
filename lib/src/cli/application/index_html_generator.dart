// Port of the Angular CLI's `IndexHtmlGenerator`
// (angular-cli/packages/angular/build/src/utils/index-file/index-html-generator.ts,
// @angular/build 22.3.0) and `generateIndexHtml`
// (builders/application/index-html-generator.ts): the transformations of
// `index.html`, in the CLI's order.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Common: `augmentIndexHtml`, then the inlined fonts and the nonce with
// `optimization.fonts.inline`. Client page: the critical CSS with
// `optimization.styles.inlineCritical`, then the nonce, then the auto-CSP.
//
// With prerendering (`generateDedicatedSSRContent`), the client page also
// gets the `ngcm` attribute, and the page of the server rendering
// (`index.server.html`) the event dispatch contract and the nonce.
import 'augment_index_html.dart';
import 'auto_csp.dart';
import 'inline_critical_css.dart';
import 'inline_fonts.dart';
import 'nonce.dart';
import 'options.dart';
import 'ssr_plugins.dart';

/// The maximum number of module preload link elements that should be added
/// for initial scripts.
const int modulePreloadMax = 10;

/// A file of the build that the index HTML file can load initially (the
/// CLI's `InitialFileRecord`).
class InitialFile {
  const InitialFile({required this.name, required this.type, this.entrypoint = false, this.depth = 0});

  final String name;

  /// `script` or `style`.
  final String type;
  final bool entrypoint;
  final int depth;
}

class IndexHtmlProcessResult {
  IndexHtmlProcessResult(this.csrContent, this.warnings, this.errors, {this.ssrContent});

  final String csrContent;

  /// The page of the server rendering; null without prerendering.
  final String? ssrContent;
  final List<String> warnings;
  final List<String> errors;
}

/// `generateIndexHtml` for the browser output: [initialFiles] by their path
/// in the output, [readAsset] reads a file of the output, and [references]
/// maps the URLs with which the source references files of the build to them.
/// [stylesheets] has the CSS files of the output by their path, for the
/// critical CSS; [fonts] inlines the font stylesheets.
Future<IndexHtmlProcessResult> generateIndexHtml({
  required String html,
  required ApplicationOptions options,
  required Map<String, InitialFile> initialFiles,
  required String Function(String file) readAsset,
  required List<(String name, bool isModule)> entrypoints,
  Map<String, String> references = const {},
  Map<String, String>? deferredChunksIntegrity,
  String? lang,
  String? Function(String locale)? languageDirection,
  Map<String, String>? chunksIntegrity,
  String? baseHref,
  Map<String, String> stylesheets = const {},
  InlineFontsProcessor? fonts,
}) async {
  final index = options.index!;
  final hints = <IndexHint>[];
  if (index.preloadInitial) {
    final modulePreloads = <(IndexHint, int)>[];
    for (final MapEntry(key: url, value: file) in initialFiles.entries) {
      // Entry points are already referenced in the HTML.
      if (file.entrypoint) continue;
      if (file.type == 'script') {
        modulePreloads.add((IndexHint(url, 'modulepreload'), file.depth));
      } else if (file.type == 'style') {
        // Provide an "as" value of "style" to ensure external URLs which may not have a
        // file extension are treated as stylesheets.
        hints.add(IndexHint(url, 'preload', as: 'style'));
      }
    }
    // Limit the number of module preloads with smallest depth given priority.
    modulePreloads.sort((a, b) => a.$2.compareTo(b.$2));
    hints.addAll(modulePreloads.take(modulePreloadMax).map((h) => h.$1));
  }

  final warnings = <String>[];
  final errors = <String>[];
  final files = [
    for (final MapEntry(key: file, value: record) in initialFiles.entries)
      IndexFile(file, name: record.name, extension: file.substring(file.lastIndexOf('.'))),
  ];

  // Common plugins.
  final augmented = augmentIndexHtml(AugmentIndexHtmlOptions(
    html: html,
    baseHref: baseHref ?? options.baseHref,
    deployUrl: options.deployUrl,
    sri: options.subresourceIntegrity,
    crossOrigin: options.crossOrigin,
    files: files,
    loadOutputFile: readAsset,
    entrypoints: entrypoints,
    lang: lang,
    languageDirection: languageDirection,
    hints: hints,
    references: references,
    deferredChunksIntegrity: deferredChunksIntegrity,
    chunksIntegrity: chunksIntegrity,
  ));
  warnings.addAll(augmented.warnings);
  errors.addAll(augmented.errors);
  var content = augmented.content;
  if (options.inlineFonts) {
    try {
      content = await (fonts ?? InlineFontsProcessor(minify: options.minifyStyles)).process(content);
    } on StateError catch (e) {
      errors.add(e.message);
    }
    content = addNonce(content);
  }
  final common = content;
  // CSR plugins.
  if (options.inlineCritical) {
    final critical = inlineCriticalCss(content, stylesheets, deployUrl: options.deployUrl);
    warnings.addAll(critical.warnings);
    errors.addAll(critical.errors);
    content = critical.content;
  }
  content = addNonce(content);
  // SSR plugins.
  String? ssrContent;
  if (options.generateDedicatedSsrContent) {
    content = addNgcmAttribute(content);
    ssrContent = addNonce(addEventDispatchContract(common));
  }
  // Auto-CSP (as the last step; not with SSR, see the options).
  if (options.autoCsp) {
    content = autoCsp(content,
        unsafeEval: options.autoCspUnsafeEval, wasmUnsafeEval: options.compiler == ApplicationCompiler.dart2wasm);
  }
  return IndexHtmlProcessResult(content, warnings, errors, ssrContent: ssrContent);
}
