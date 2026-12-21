// Port of the Angular CLI's `addNonce` and `findNonce`
// (angular-cli/packages/angular/build/src/utils/index-file/nonce.ts,
// @angular/build 22.3.0): the CSP nonce of the page (its `ngCspNonce`
// attribute) on its inline scripts and styles and on the stylesheet and
// module preload links.
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import 'html_rewriting_stream.dart';

final RegExp _nonceAttribute = RegExp('ngCspNonce', caseSensitive: false);

const Set<String> _targetLinkRels = {'stylesheet', 'modulepreload'};

/// [html] with the nonce of its `ngCspNonce` attribute on the `<script>`,
/// `<style>` and stylesheet and module preload `<link>` elements without one.
String addNonce(String html) {
  final nonce = findNonce(html);
  if (nonce == null) return html;
  late final RewritingStream rewriter;
  rewriter = RewritingStream(onStartTag: (tag, raw) {
    final name = tag.tagName;
    if (name == 'style' || name == 'script' || name == 'link') {
      var isTarget = name != 'link';
      var hasNonce = false;
      for (final attr in tag.attrs) {
        if (attr.name == 'nonce') {
          hasNonce = true;
          break;
        }
        if (name == 'link' && attr.name == 'rel' && attr.value.isNotEmpty) {
          final tokens = attr.value.trim().toLowerCase().split(RegExp(r'\s+'));
          if (tokens.any(_targetLinkRels.contains)) isTarget = true;
        }
      }
      if (isTarget && !hasNonce) tag.attrs.add(HtmlAttribute('nonce', nonce));
    }
    rewriter.emitStartTag(tag);
  });
  return rewriter.transform(html);
}

/// The value of the first `ngCspNonce` attribute of [html], if any.
String? findNonce(String html) {
  // Inexpensive check to avoid parsing the HTML when we're sure there's no nonce.
  if (!_nonceAttribute.hasMatch(html)) return null;
  String? nonce;
  RewritingStream(onStartTag: (tag, raw) {
    if (nonce != null) return;
    final attr = tag.attrs.where((a) => _nonceAttribute.hasMatch(a.name)).firstOrNull;
    if (attr != null && attr.value.isNotEmpty) nonce = attr.value;
  }).transform(html);
  return nonce;
}
