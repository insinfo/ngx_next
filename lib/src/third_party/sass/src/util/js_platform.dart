// ngx_next addition (not part of Dart Sass): replaces
// `package:cli_pkg/js.dart`. ngx_next only runs the Sass compiler on the Dart
// VM (the JS/Node.js builds of Dart Sass are not ported), so all of these are
// always `false`.

/// Whether this is running in a JS environment (always `false` in ngx_next).
const isJS = false;

/// Whether this is running under Node.js (always `false` in ngx_next).
const isNode = false;

/// Whether this is running in a browser (always `false` in ngx_next).
const isBrowser = false;
