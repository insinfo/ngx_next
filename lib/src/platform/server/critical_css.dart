import '../../third_party/beasties/compiler.dart';
import '../../third_party/beasties/runtime.dart';

/// Inlines the critical CSS of rendered pages, so that the browser shows them
/// without waiting for their stylesheets (what `@angular/ssr` does with the
/// pages it renders, with the same library).
///
/// The rules that match something in the page go in a `<style>` in its place,
/// with the fonts they use, which are also preloaded; the `<link>` then loads
/// the whole stylesheet without blocking, or does it in a `<noscript>`. The
/// rest of the page does not change.
///
/// Create one for the application and use it for every page: the stylesheets
/// are read only then, and pages with the same elements share the result.
///
/// ```dart
/// final criticalCss = CriticalCss({'styles.css': File('web/styles.css').readAsStringSync()});
///
/// final html = criticalCss.inline(await renderApplication(AppNgDef, document: indexHtml, url: url));
/// ```
///
/// In a stylesheet, the comment `/* beasties:include */` makes the next rule
/// critical in every page and `/* beasties:exclude */` in none; with `start`
/// and `end` after it, the rules between the two. A `<link>` with the attribute
/// `data-beasties-skip` stays as it is.
class CriticalCss {
  /// [stylesheets] has the CSS of each stylesheet by the URL with which the
  /// pages link it, with or without what is before it (`styles.css` is also
  /// `/app/styles.css?v=2`).
  ///
  /// [onWarning] receives the selectors that were not understood and the
  /// stylesheets that pages link and [stylesheets] has not.
  ///
  /// [publicPath] (for the `index.html` of `ngx build`, as the Angular CLI
  /// runs Beasties) makes [stylesheets] the files of an output, by their path
  /// in it, which pages link under [publicPath] (the deploy URL; empty
  /// without one); other remote stylesheets are left as they are.
  CriticalCss(Map<String, String> stylesheets, {void Function(String message)? onWarning, String? publicPath})
      : _processor = CriticalCssProcessor(
          [for (final MapEntry(:key, :value) in stylesheets.entries) compileCriticalStylesheet(value, href: key)],
          inlineFonts: true,
          preloadFonts: true,
          onWarning: onWarning,
          publicPath: publicPath,
        ) {
    if (onWarning == null) return;
    for (final sheet in _processor.stylesheets) {
      for (final warning in sheet.warnings) {
        onWarning('${sheet.href}: $warning');
      }
    }
  }

  final CriticalCssProcessor _processor;

  /// The page [html] with its critical CSS.
  ///
  /// [nonce] is the one of the Content Security Policy of the response for the
  /// `<style>` and the `<script>` written in the page; by default, the
  /// `ngCspNonce` of the page.
  String inline(String html, {String? nonce}) => _processor.process(html, nonce: nonce);
}
