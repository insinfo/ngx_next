// Selects the platform's `navigator.serviceWorker` with a conditional
// import: package:web in the browser, none elsewhere (VM/server).
export 'container_stub.dart' if (dart.library.js_interop) 'container_web.dart';
