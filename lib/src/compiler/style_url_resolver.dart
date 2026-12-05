// Ported from angular/packages/compiler/src/style_url_resolver.ts
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

// Some of the code comes from WebComponents.JS
// https://github.com/webcomponents/webcomponentsjs/blob/master/src/HTMLImports/path.js

/// Whether [url] is a style URL the compiler can resolve: a relative URL or a
/// `package:` / `asset:` URL. Absolute paths (`/...`, `//...`), empty/`null`
/// URLs and URLs with any other scheme are not resolvable.
bool isStyleUrlResolvable(String? url) {
  if (url == null || url.isEmpty || url[0] == '/') return false;
  final schemeMatch = _urlWithSchemaRegexp.firstMatch(url);
  return schemeMatch == null ||
      schemeMatch[1] == 'package' ||
      schemeMatch[1] == 'asset';
}

final RegExp _urlWithSchemaRegexp = RegExp(r'^([^:/?#]+):');
