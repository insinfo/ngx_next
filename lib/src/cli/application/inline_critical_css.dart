// Port of the Angular CLI's `inlineCriticalCss`
// (angular-cli/packages/angular/build/src/utils/index-file/inline-critical-css.ts,
// @angular/build 22.3.0): the critical CSS of `index.html`, with Beasties.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The CLI runs Beasties with `preload: 'media-script'`, `noscriptFallback`,
// `inlineFonts`, the nonce of the page's `ngCspNonce`, `pruneSource`,
// `reduceInlineStyles` and `mergeStylesheets` off, and the stylesheets read
// from the output (`path`, with `publicPath` the deploy URL): the options of
// `CriticalCss` (lib/src/platform/server/critical_css.dart) with the public
// path of Beasties' pipeline of files: the stylesheets are those of the output
// linked under the deploy URL, and the other remote ones are left as they are.
//
// TODO(application): Beasties' `compress: minify`. The port of Beasties only
// has the compressed serialization of the critical CSS (that of `minify`), so
// the critical CSS is compressed without `optimization.styles.minify` too.
import '../../platform/server/critical_css.dart';
import 'augment_index_html.dart' show IndexHtmlTransformResult;

/// [html] with the critical CSS of the stylesheets it links, whose contents
/// [stylesheets] has by their path in the output, linked under [deployUrl].
IndexHtmlTransformResult inlineCriticalCss(String html, Map<String, String> stylesheets, {String? deployUrl}) {
  final warnings = <String>[];
  final criticalCss = CriticalCss(stylesheets, onWarning: warnings.add, publicPath: deployUrl ?? '');
  final content = criticalCss.inline(html);
  // Clean up value from value less attributes (`nomodule="" defer=""` ->
  // `nomodule defer`), which the serialization of the rewriting stream writes.
  return IndexHtmlTransformResult(content.replaceAllMapped(RegExp(r'(\s(?:defer|nomodule))=""'), (m) => m[1]!),
      warnings: warnings);
}
