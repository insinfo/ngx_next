// Port of the Angular CLI's `augmentIndexHtml`
// (angular-cli/packages/angular/build/src/utils/index-file/augment-index-html.ts,
// @angular/build 22.3.0): the base href, the locale (`lang` and `dir`), and
// the scripts, stylesheets and hints of the build in `index.html`.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Addition for Dart applications: the `index.html` of `ngx serve` loads the
// application itself (`<script defer src="main.dart.js">`) and links the
// global stylesheets of `web/` (`<link rel="stylesheet" href="styles.css">`).
// The elements that reference a file of the build ([AugmentIndexHtmlOptions.
// references]) are updated in place (URL, `crossorigin`, `integrity`); the
// files that no element references are inserted, as the CLI does for all of
// them.
import 'dart:convert';
import 'dart:io';

import '../../common/http/server/sha512.dart' show sha384;
import '../../third_party/path/path.dart' as p;
import 'html_rewriting_stream.dart';
import 'options.dart' show CrossOrigin;

/// RegExp to check if a URL is resolvable: absolute (starting with
/// http/https) or relative (starting with `./`, `../`, or `/`).
final RegExp _resolvableUrl = RegExp(r'^(?:\.{0,2}\/|https?:\/\/)', caseSensitive: false);

/// A file of the build (the CLI's `FileInfo`).
class IndexFile {
  const IndexFile(this.file, {this.name = '', required this.extension});

  /// The path of the file in the browser output, with `/` separators.
  final String file;

  /// The name of the bundle (`main`, `styles`).
  final String name;

  /// `.js`, `.mjs` or `.css`.
  final String extension;
}

/// A link hint (`preload`, `modulepreload`, ...).
class IndexHint {
  const IndexHint(this.url, this.mode, {this.as});

  final String url;
  final String mode;
  final String? as;
}

/// The result of an index HTML transformation.
class IndexHtmlTransformResult {
  IndexHtmlTransformResult(this.content, {this.warnings = const [], this.errors = const []});

  final String content;
  final List<String> warnings;
  final List<String> errors;
}

class AugmentIndexHtmlOptions {
  AugmentIndexHtmlOptions({
    required this.html,
    this.baseHref,
    this.deployUrl,
    this.sri = false,
    this.crossOrigin = CrossOrigin.none,
    required this.files,
    required this.loadOutputFile,
    required this.entrypoints,
    this.lang,
    this.languageDirection,
    this.hints = const [],
    this.imageDomains,
    this.chunksIntegrity,
    this.references = const {},
    this.deferredChunksIntegrity,
  });

  final String html;
  final String? baseHref;
  final String? deployUrl;
  final bool sri;

  /// The `crossorigin` attribute of the elements that support CORS.
  final CrossOrigin crossOrigin;

  /// The files of the build.
  final List<IndexFile> files;

  /// The contents of a file of the build, by its path in the output.
  final String Function(String file) loadOutputFile;

  /// The order of insertion of [files], by name, and whether they are
  /// modules.
  final List<(String name, bool isModule)> entrypoints;

  /// The locale of the document.
  final String? lang;

  /// The direction (`ltr` or `rtl`) of a locale from its locale data, null
  /// when there is none (see [languageDirectionFromLocales]).
  final String? Function(String locale)? languageDirection;
  final List<IndexHint> hints;
  final List<String>? imageDomains;

  /// Integrity metadata of the module URLs that `index.html` does not
  /// reference (lazy chunks loaded with `import()`).
  final Map<String, String>? chunksIntegrity;

  /// The files of the build that the source references, by the URL it
  /// references them with (`main.dart.js` for the bundle `main-<hash>.js`):
  /// the elements are updated instead of new ones being inserted.
  final Map<String, String> references;

  /// Integrity metadata of the part files of dart2js (`@defer`), by their
  /// path in the output. dart2js loads them with classic scripts, which an
  /// import map does not cover: with [sri], a script before the others
  /// defines dart2js' `dartDeferredLibraryLoader` hook, which loads them with
  /// their `integrity` (and the `crossorigin` and `nonce` dart2js gives them).
  final Map<String, String>? deferredChunksIntegrity;
}

/// The script defining `dartDeferredLibraryLoader` for the part files with
/// [integrity] (by file name), loaded with [crossOrigin].
///
/// dart2js calls the hook with the URL of a part (its `deferredPartUris`
/// entry, resolved against the URL of the main script, with a
/// `?dart2jsRetry=<n>` query when it tries again), a success callback and an
/// error callback; it gives its own part scripts the `nonce` and the
/// `crossOrigin` of the main script.
///
/// TODO(application): with Trusted Types enforced, the URL must be a
/// TrustedScriptURL (dart2js creates its own with a `dart:deferred-loading`
/// policy, which the hook does not get).
String dartDeferredLibraryLoaderScript(Map<String, String> integrity, CrossOrigin crossOrigin) {
  final sorted = Map.fromEntries(integrity.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  final json = jsonEncode(sorted).replaceAll('<', r'\u003c');
  final cors = crossOrigin == CrossOrigin.none ? '' : 't.crossOrigin=${jsonEncode(crossOrigin.value)};';
  return '<script>(function(){var i=$json;self.dartDeferredLibraryLoader=function(u,s,e){'
      'var t=document.createElement("script"),'
      'n=decodeURIComponent(String(u).split(/[?#]/)[0].split("/").pop()),'
      'c=document.querySelector("script[nonce]");'
      'if(i[n])t.integrity=i[n];$cors'
      'if(c)t.nonce=c.nonce||c.getAttribute("nonce");'
      't.src=u;t.addEventListener("load",function(){s()},false);'
      't.addEventListener("error",function(x){e(x)},false);'
      'document.head.appendChild(t)}})();</script>';
}

/// The Subresource Integrity metadata of [content] (`sha384-<base64>`).
String sriIntegrity(String content) => sriIntegrityOfBytes(utf8.encode(content));

/// The Subresource Integrity metadata of [bytes].
String sriIntegrityOfBytes(List<int> bytes) => 'sha384-${base64Encode(sha384(bytes))}';

/// The `integrity` attribute of [content].
String generateSriAttributes(String content) => 'integrity="${sriIntegrity(content)}"';

/// [value] with [deployUrl] in front, unless it is root-relative, absolute or
/// protocol relative.
String generateUrl(String value, String? deployUrl) {
  if (deployUrl == null || deployUrl.isEmpty) return value;
  if (RegExp(r'^((?:\w+:)?\/\/|data:|chrome:|\/)').hasMatch(value)) return value;
  return '$deployUrl$value';
}

void _updateAttribute(StartTag tag, String name, String value) {
  final i = tag.attrs.indexWhere((a) => a.name == name);
  if (i == -1) {
    tag.attrs.add(HtmlAttribute(name, value));
  } else {
    tag.attrs[i] = HtmlAttribute(name, value);
  }
}

/// The path of a file of the output that [url] (an attribute of the source)
/// names, relative to the document, or null when it is not one: absolute,
/// root-relative, with a scheme, or leaving the document's directory.
String? _documentRelativePath(String url) {
  if (url.isEmpty || RegExp(r'^((?:\w+:)?\/\/|data:|chrome:|\/|#)').hasMatch(url) || RegExp(r'^[A-Za-z][\w+.-]*:').hasMatch(url)) {
    return null;
  }
  final cut = url.indexOf(RegExp('[?#]'));
  final path = cut < 0 ? url : url.substring(0, cut);
  final segments = <String>[];
  for (final s in Uri.decodeComponent(path).split('/')) {
    if (s.isEmpty || s == '.') continue;
    if (s == '..') {
      if (segments.isEmpty) return null;
      segments.removeLast();
    } else {
      segments.add(s);
    }
  }
  return segments.join('/');
}

/// `augmentIndexHtml`.
IndexHtmlTransformResult augmentIndexHtml(AugmentIndexHtmlOptions params) {
  final warnings = <String>[];
  final errors = <String>[];
  final AugmentIndexHtmlOptions(:loadOutputFile, :files, :entrypoints, :sri, :deployUrl, :lang, :baseHref, :html) =
      params;

  var crossOrigin = params.crossOrigin;
  if (sri && crossOrigin == CrossOrigin.none) crossOrigin = CrossOrigin.anonymous;

  final stylesheets = <String>{};
  final scripts = <String, bool>{};

  // Sort files in the order we want to insert them by entrypoint.
  for (final (entrypoint, isModule) in entrypoints) {
    for (final IndexFile(:extension, :file, :name) in files) {
      if (name != entrypoint || scripts.containsKey(file) || stylesheets.contains(file)) continue;
      switch (extension) {
        case '.js':
          // Also, non entrypoints need to be loaded as no module as they can contain problematic code.
          scripts[file] = isModule;
        case '.mjs':
          if (!isModule) {
            // It would be very confusing to link an `*.mjs` file in a non-module script context,
            // so we disallow it entirely.
            throw StateError('`.mjs` files *must* set `isModule` to `true`.');
          }
          scripts[file] = true;
        case '.css':
          stylesheets.add(file);
      }
    }
  }

  // The files that elements of the source reference: updated in place.
  final referenced = <String, String>{
    for (final MapEntry(:key, :value) in params.references.entries)
      if (scripts.containsKey(value) || stylesheets.contains(value)) key: value,
  };
  final inPlace = <String>{};
  if (referenced.isNotEmpty) {
    RewritingStream(onStartTag: (tag, raw) {
      final url = switch (tag.tagName) {
        'script' => tag.attribute('src'),
        'link' when _isStylesheet(tag) => tag.attribute('href'),
        _ => null,
      };
      final path = url == null ? null : _documentRelativePath(url);
      if (referenced[path] case final file?) inPlace.add(file);
    }).transform(html);
  }

  var scriptTags = <String>[];
  for (final MapEntry(key: src, value: isModule) in scripts.entries) {
    if (inPlace.contains(src)) continue;
    final attrs = ['src="${generateUrl(src, deployUrl)}"'];
    // This is also need for non entry-points as they may contain problematic code.
    attrs.add(isModule ? 'type="module"' : 'defer');
    if (crossOrigin != CrossOrigin.none) attrs.add('crossorigin="${crossOrigin.value}"');
    if (sri) attrs.add(generateSriAttributes(loadOutputFile(src)));
    scriptTags.add('<script ${attrs.join(' ')}></script>');
  }

  String? subResourceIntegrityTag;
  var headerLinkTags = <String>[];
  var bodyLinkTags = <String>[];

  // Emit an integrity-only import map so the browser can validate lazy chunks
  // resolved via dynamic `import()` (which otherwise carry no SRI metadata).
  // The block is placed first inside `<head>` so it precedes any module
  // script, as required by the import-map spec.
  final chunksIntegrity = params.chunksIntegrity;
  if (sri && chunksIntegrity != null && chunksIntegrity.isNotEmpty) {
    // Stable iteration order for reproducible builds.
    final sorted = chunksIntegrity.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    final integrity = <String, String>{
      for (final MapEntry(key: url, value: hash) in sorted)
        (_resolvableUrl.hasMatch(generateUrl(url, deployUrl)) ? generateUrl(url, deployUrl) : './${generateUrl(url, deployUrl)}'):
            hash,
    };
    final json = jsonEncode({'integrity': integrity}).replaceAll('<', r'\u003c');
    subResourceIntegrityTag = '<script type="importmap">$json</script>';
  }
  // Written first in `<head>` (after `<base>`), like the import map, but also
  // without a base href.
  String? deferredLoaderTag;
  final deferred = params.deferredChunksIntegrity;
  if (sri && deferred != null && deferred.isNotEmpty) {
    deferredLoaderTag = dartDeferredLibraryLoaderScript(
        {for (final MapEntry(:key, :value) in deferred.entries) key.substring(key.lastIndexOf('/') + 1): value},
        crossOrigin);
  }

  for (final src in stylesheets) {
    if (inPlace.contains(src)) continue;
    final attrs = ['rel="stylesheet"', 'href="${generateUrl(src, deployUrl)}"'];
    if (crossOrigin != CrossOrigin.none) attrs.add('crossorigin="${crossOrigin.value}"');
    if (sri) attrs.add(generateSriAttributes(loadOutputFile(src)));
    headerLinkTags.add('<link ${attrs.join(' ')}>');
  }

  for (final hint in params.hints) {
    final attrs = ['rel="${hint.mode}"', 'href="${generateUrl(hint.url, deployUrl)}"'];
    if (hint.mode != 'modulepreload' && crossOrigin != CrossOrigin.none) {
      // Value is considered anonymous by the browser when not present or empty
      attrs.add(crossOrigin == CrossOrigin.anonymous ? 'crossorigin' : 'crossorigin="${crossOrigin.value}"');
    }
    if (hint.mode == 'preload' || hint.mode == 'prefetch') {
      final dot = hint.url.lastIndexOf('.');
      final slash = hint.url.lastIndexOf('/');
      switch (dot > slash ? hint.url.substring(dot) : '') {
        case '.js':
          attrs.add('as="script"');
        case '.css':
          attrs.add('as="style"');
        default:
          if (hint.as != null) attrs.add('as="${hint.as}"');
      }
    }
    if (sri && (hint.mode == 'preload' || hint.mode == 'prefetch' || hint.mode == 'modulepreload')) {
      attrs.add(generateSriAttributes(loadOutputFile(hint.url)));
    }
    final tag = '<link ${attrs.join(' ')}>';
    if (hint.mode == 'modulepreload') {
      // Module preloads should be placed by the inserted script elements in the body since
      // they are only useful in combination with the scripts.
      bodyLinkTags.add(tag);
    } else {
      headerLinkTags.add(tag);
    }
  }

  final dir = lang == null ? null : _getLanguageDirection(lang, params.languageDirection, warnings);
  final baseTagExists = html.contains('<base');
  final foundPreconnects = <String>{};

  /// Updates an element of the source that references a file of the build.
  void updateReference(StartTag tag, String attribute) {
    final url = tag.attribute(attribute);
    if (url == null) return;
    final path = _documentRelativePath(url);
    final file = path == null ? null : referenced[path];
    if (file == null) return;
    _updateAttribute(tag, attribute, generateUrl(file, deployUrl));
    if (crossOrigin != CrossOrigin.none) _updateAttribute(tag, 'crossorigin', crossOrigin.value);
    if (sri) _updateAttribute(tag, 'integrity', sriIntegrity(loadOutputFile(file)));
  }

  late final RewritingStream rewriter;
  rewriter = RewritingStream(
    onStartTag: (tag, raw) {
      switch (tag.tagName) {
        case 'html':
          // Adjust document locale if specified
          if (lang != null) _updateAttribute(tag, 'lang', lang);
          if (dir != null) _updateAttribute(tag, 'dir', dir);
        case 'head':
          // Base href should be added before any link, meta tags
          if (!baseTagExists && baseHref != null) {
            rewriter
              ..emitStartTag(tag)
              ..emitRaw('<base href="$baseHref">');
            if (subResourceIntegrityTag != null) rewriter.emitRaw(subResourceIntegrityTag!);
            if (deferredLoaderTag != null) rewriter.emitRaw(deferredLoaderTag!);
            deferredLoaderTag = null;
            return;
          }
          // Without a base href, the CLI writes no import map (whose integrity
          // it then does not check); here it is written first in <head>.
          if (!baseTagExists && (deferredLoaderTag != null || subResourceIntegrityTag != null)) {
            rewriter.emitStartTag(tag);
            if (subResourceIntegrityTag != null) rewriter.emitRaw(subResourceIntegrityTag!);
            if (deferredLoaderTag != null) rewriter.emitRaw(deferredLoaderTag!);
            subResourceIntegrityTag = null;
            deferredLoaderTag = null;
            return;
          }
        case 'base':
          // Adjust base href if specified
          if (baseHref != null) _updateAttribute(tag, 'href', baseHref);
          if (subResourceIntegrityTag != null) rewriter.emitRaw(subResourceIntegrityTag!);
          if (deferredLoaderTag != null) {
            // After the element itself, unlike the import map of the CLI
            // (which the browser then reads before `<base>`).
            rewriter
              ..emitStartTag(tag)
              ..emitRaw(deferredLoaderTag!);
            deferredLoaderTag = null;
            return;
          }
        case 'link':
          if (tag.attribute('rel') == 'preconnect') {
            final href = tag.attribute('href');
            if (href != null && href.isNotEmpty) foundPreconnects.add(href);
          }
          if (_isStylesheet(tag)) updateReference(tag, 'href');
        case 'script':
          updateReference(tag, 'src');
        default:
          if (tag.selfClosing && !validSelfClosingTags.contains(tag.tagName)) {
            errors.add("Invalid self-closing element in index HTML file: '$raw'.");
            return;
          }
      }
      rewriter.emitStartTag(tag);
    },
    onEndTag: (tag, raw) {
      switch (tag.tagName) {
        case 'head':
          for (final linkTag in headerLinkTags) {
            rewriter.emitRaw(linkTag);
          }
          if (params.imageDomains case final domains?) {
            for (final domain in domains) {
              if (!foundPreconnects.contains(domain)) {
                rewriter.emitRaw('<link rel="preconnect" href="$domain" data-ngimg>');
              }
            }
          }
          headerLinkTags = [];
        case 'body':
          for (final linkTag in bodyLinkTags) {
            rewriter.emitRaw(linkTag);
          }
          bodyLinkTags = [];
          // Add script tags
          for (final scriptTag in scriptTags) {
            rewriter.emitRaw(scriptTag);
          }
          scriptTags = [];
      }
      rewriter.emitEndTag(tag);
    },
  );
  var content = rewriter.transform(html);
  // Without <head> nor <base>.
  if (deferredLoaderTag != null) content = '$deferredLoaderTag$content';
  return IndexHtmlTransformResult(
    headerLinkTags.isNotEmpty || scriptTags.isNotEmpty
        // In case no body/head tags are not present (dotnet partial templates)
        ? '${headerLinkTags.join()}${scriptTags.join()}$content'
        : content,
    warnings: warnings,
    errors: errors,
  );
}

bool _isStylesheet(StartTag tag) =>
    tag.attribute('rel')?.toLowerCase().split(RegExp(r'\s+')).contains('stylesheet') ?? false;

String? _getLanguageDirection(String locale, String? Function(String)? direction, List<String> warnings) {
  final dir = direction?.call(locale);
  if (dir == null) {
    warnings.add("Locale data for '$locale' cannot be found. 'dir' attribute will not be set for this locale.");
  }
  return dir;
}

/// The direction of a locale from the locale libraries of ngx in
/// [localesDir] (`package:ngx_next/locales/`): those of the locale, else of
/// its language (`en` for `en-US`), as the CLI's
/// `getLanguageDirectionFromLocales` reads `@angular/common/locales`.
String? Function(String locale) languageDirectionFromLocales(String localesDir) => (locale) {
      final normalized = locale.replaceAll('_', '-');
      for (final candidate in {normalized, normalized.split('-').first}) {
        final file = File(p.join(localesDir, '${candidate.replaceAll('-', '_').toLowerCase()}.dart'));
        if (!file.existsSync()) continue;
        final dir = RegExp(r"^  directionality: '(\w+)',", multiLine: true).firstMatch(file.readAsStringSync())?[1];
        if (dir != null) return dir;
      }
      return null;
    };

/// The elements that may be self-closing in an index HTML file.
const Set<String> validSelfClosingTags = {
  'area', 'base', 'br', 'col', 'embed', 'hr', 'img', 'input', 'link', 'meta', 'param', 'source', 'track', //
  'wbr',
  // SVG tags
  'animate', 'animateMotion', 'animateTransform', 'circle', 'ellipse', 'feBlend', 'feColorMatrix',
  'feComponentTransfer', 'feComposite', 'feConvolveMatrix', 'feDiffuseLighting', 'feDisplacementMap',
  'feDistantLight', 'feDropShadow', 'feFlood', 'feFuncA', 'feFuncB', 'feFuncG', 'feFuncR', 'feGaussianBlur',
  'feImage', 'feMerge', 'feMergeNode', 'feMorphology', 'feOffset', 'fePointLight', 'feSpecularLighting',
  'feSpotLight', 'feTile', 'feTurbulence', 'line', 'path', 'polygon', 'polyline', 'rect', 'text', 'tspan',
  'linearGradient', 'radialGradient', 'stop', 'image', 'pattern', 'defs', 'g', 'marker', 'mask', 'style',
  'symbol', 'use', 'view',
  // MathML tags
  'mspace', 'mphantom', 'mrow', 'mfrac', 'msqrt', 'mroot', 'mstyle', 'merror', 'mpadded', 'mtable',
};
