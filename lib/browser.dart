/// Browser platform: `bootstrapApplication`, DOM renderer (package:web).
library;

export 'src/platform/browser/bootstrap.dart' hide browserPlatformProviders, requestAnimationFrameScheduler;
export 'src/platform/browser/browser_dom_adapter.dart';
export 'src/platform/browser/dom_renderer.dart' show DomRenderer, BrowserDomEvent;
export 'src/platform/hydration.dart';
