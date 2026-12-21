// Port of the Angular CLI's `autoCsp`
// (angular-cli/packages/angular/build/src/utils/index-file/auto-csp.ts,
// @angular/build 22.3.0): a hash-based strict Content Security Policy for the
// scripts of the page (https://web.dev/articles/strict-csp#choose-hash).
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import 'dart:convert';

import '../../common/http/sha256.dart' show sha256Bytes;
import 'html_rewriting_stream.dart';

/// The attributes of a sourced script that the loader script keeps.
class _SrcScriptTag {
  _SrcScriptTag({required this.src, this.type, required this.async, required this.defer, this.integrity, this.crossOrigin});

  final String src;
  final String? type;
  final bool async;
  final bool defer;
  final String? integrity;
  final String? crossOrigin;
}

/// All MIME types associated with JavaScript according to the HTML specification:
/// https://html.spec.whatwg.org/multipage/scripting.html#javascript-mime-type
const Set<String> _javascriptMimeTypes = {
  'application/ecmascript',
  'application/javascript',
  'application/x-ecmascript',
  'application/x-javascript',
  'text/ecmascript',
  'text/javascript',
  'text/javascript1.0',
  'text/javascript1.1',
  'text/javascript1.2',
  'text/javascript1.3',
  'text/javascript1.4',
  'text/javascript1.5',
  'text/jscript',
  'text/livescript',
  'text/x-ecmascript',
  'text/x-javascript',
};

/// Whether [mimeType] is a MIME type associated with JavaScript.
bool isJavascriptMimeType(String mimeType) =>
    _javascriptMimeTypes.contains(mimeType.split(';').first.trim().toLowerCase());

/// Whether a `<script>` with the `type` [scriptType] is loaded by the loader
/// script.
bool _shouldDynamicallyLoad(String? scriptType) =>
    scriptType == null || scriptType.trim().toLowerCase() == 'module' || isJavascriptMimeType(scriptType);

/// The CSP hash of the inline script [scriptText] (with its whitespace).
String hashTextContent(String scriptText) {
  // Normalize CRLF to LF to ensure consistent since the rewriter might normalize the line endings.
  final hash = base64Encode(sha256Bytes(utf8.encode(scriptText.replaceAll(RegExp('\r\n?'), '\n'))));
  return "'sha256-$hash'";
}

/// [html] with a loader script for each run of consecutive `<script src>`
/// elements, and a `<meta>` CSP at the start of `<head>` with the hashes of
/// its inline scripts (the loaders included).
///
/// [wasmUnsafeEval] (not in the CLI, whose applications are JavaScript)
/// adds `'wasm-unsafe-eval'`, without which the browser does not compile the
/// WebAssembly module of a dart2wasm application.
String autoCsp(String html, {bool unsafeEval = false, bool wasmUnsafeEval = false}) {
  StartTag? openedScriptTag;
  var scriptContent = <_SrcScriptTag>[];
  final hashes = <String>[];
  late final RewritingStream rewriter;

  void emitLoaderScript() {
    final loaderScript = _createLoaderScript(scriptContent);
    hashes.add(hashTextContent(loaderScript));
    rewriter.emitRaw('<script>$loaderScript</script>');
    scriptContent = [];
  }

  rewriter = RewritingStream(
    onStartTag: (tag, raw) {
      if (tag.tagName == 'script') {
        openedScriptTag = tag;
        final src = tag.attribute('src');
        if (src != null && src.isNotEmpty) {
          final scriptType = tag.attribute('type');
          if (_shouldDynamicallyLoad(scriptType)) {
            final crossOrigin = tag.attribute('crossorigin');
            scriptContent.add(_SrcScriptTag(
              src: src,
              type: scriptType,
              async: tag.attribute('async') != null,
              defer: tag.attribute('defer') != null,
              integrity: tag.attribute('integrity'),
              crossOrigin: crossOrigin == '' ? 'anonymous' : crossOrigin,
            ));
            // Skip writing my script tag until we've read it all.
            return;
          }
        }
      }
      // The first start tag that is not a `<script src>` after a run of them.
      if (scriptContent.isNotEmpty) emitLoaderScript();
      rewriter.emitStartTag(tag);
    },
    onText: (text, raw) {
      final opened = openedScriptTag;
      if (opened != null && (opened.attribute('src') ?? '').isEmpty) hashes.add(hashTextContent(raw));
      rewriter.emitText(text);
    },
    onEndTag: (tag, raw) {
      final opened = openedScriptTag;
      if (opened != null && tag.tagName == 'script') {
        final src = opened.attribute('src');
        final scriptType = opened.attribute('type');
        openedScriptTag = null;
        // The closing tag of a script of the loader script.
        if (src != null && src.isNotEmpty && _shouldDynamicallyLoad(scriptType)) return;
      }
      if (tag.tagName == 'head' || tag.tagName == 'body' || tag.tagName == 'html') {
        // Write the loader script if a string of <script>s were the last opening tag of the document.
        if (scriptContent.isNotEmpty) emitLoaderScript();
      }
      rewriter.emitEndTag(tag);
    },
  );
  final rewritten = rewriter.transform(html);

  // Second pass to add the header.
  late final RewritingStream secondPass;
  secondPass = RewritingStream(onStartTag: (tag, raw) {
    secondPass.emitStartTag(tag);
    if (tag.tagName == 'head') {
      secondPass.emitRaw(
          '<meta http-equiv="Content-Security-Policy" content="${_strictCsp(hashes, unsafeEval: unsafeEval, wasmUnsafeEval: wasmUnsafeEval)}">');
    }
  });
  return secondPass.transform(rewritten);
}

/// A strict Content Security Policy for mitigating XSS (csp.withgoogle.com),
/// with the browser fallbacks and without Trusted Types.
String _strictCsp(List<String> hashes, {required bool unsafeEval, required bool wasmUnsafeEval}) {
  final scriptSrc = ["'strict-dynamic'", ...hashes];
  // Fallback for Safari. All modern browsers supporting strict-dynamic will
  // ignore the 'https:' fallback.
  scriptSrc.add('https:');
  // 'unsafe-inline' is only ignored in presence of a hash or nonce.
  if (hashes.isNotEmpty) scriptSrc.add("'unsafe-inline'");
  if (unsafeEval) scriptSrc.add("'unsafe-eval'");
  if (wasmUnsafeEval) scriptSrc.add("'wasm-unsafe-eval'");
  return [
    'script-src ${scriptSrc.join(' ')};',
    "object-src 'none';",
    "base-uri 'self';",
  ].join();
}

/// `encodeURI` of JavaScript.
String _encodeUri(String s) {
  const unreserved = r"""ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_.!~*'();/?:@&=+$,#""";
  final out = StringBuffer();
  for (final c in s.runes) {
    if (c < 128 && unreserved.contains(String.fromCharCode(c))) {
      out.writeCharCode(c);
    } else {
      for (final b in utf8.encode(String.fromCharCode(c))) {
        out.write('%${b.toRadixString(16).toUpperCase().padLeft(2, '0')}');
      }
    }
  }
  return out.toString();
}

String _json(Object? value) => jsonEncode(value).replaceAll('<', r'\u003c');

/// The script that loads the scripts of [srcList].
String _createLoaderScript(List<_SrcScriptTag> srcList) {
  if (srcList.isEmpty) throw StateError('Cannot create a loader script with no scripts to load.');
  final formatted = srcList.map((s) {
    // URI encoding means value can't escape string, JS, or HTML context.
    final srcAttr = _encodeUri(s.src).replaceAll("'", r"\'");
    return "['$srcAttr', ${_json(s.type ?? '')}, ${s.async}, ${s.defer}, ${_json(s.integrity)}, ${_json(s.crossOrigin)}]";
  }).join(',');
  return '''
(() => {
  const scripts = [$formatted];
  scripts.forEach(function(scriptUrl) {
    const s = document.createElement('script');
    s.src = scriptUrl[0];
    s.type = scriptUrl[1];
    s.async = scriptUrl[2];
    s.defer = scriptUrl[3];
    if (scriptUrl[4]) {
      s.integrity = scriptUrl[4];
    }
    if (scriptUrl[5]) {
      s.crossOrigin = scriptUrl[5];
    }
    document.lastElementChild.appendChild(s);
  });
})();
''';
}
