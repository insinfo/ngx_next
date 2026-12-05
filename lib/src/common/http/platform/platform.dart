// Selects the platform implementation of the http package with a
// conditional import, so that `provideHttpClient()` (and `withFetch()`,
// `withXhr()`, `withJsonpSupport()`) pick the right backend in a single
// application configuration shared by the browser and the server build:
//
// * web (dart2js/dart2wasm): `fetch`, `XMLHttpRequest` and `<script>` JSONP
//   through package:web;
// * VM: `dart:io`'s HttpClient.
//
// The neutral libraries never import dart:io or package:web directly: each
// compiler only sees the branch for its own platform.
export 'platform_stub.dart' if (dart.library.js_interop) 'platform_web.dart' if (dart.library.io) 'platform_io.dart';
