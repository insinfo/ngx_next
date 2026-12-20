// Port of angular/packages/platform-browser/src/browser.ts
// (bootstrapApplication / createApplication, zoneless).
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../common/location/injectables.dart' show ensureLocationInjectables;
import '../../core/application_ref.dart';
import '../../core/render/renderer.dart' show Renderer;
import '../../core/di/injector.dart';
import '../../core/platform.dart';
import '../../core/render/dom_adapter.dart';
import '../../core/transfer_state.dart';
import '../../core/view/view.dart';
import '../../devtools/backend/browser/install.dart' show installDevToolsBackend, ngxDevToolsEnabled;
import '../../seo/meta.dart';
import 'browser_dom_adapter.dart';
import 'debug_global_utils.dart' show publishBrowserGlobalUtils;
import 'dom_sanitizer_impl.dart' show provideBrowserSanitization;
import 'dom_renderer.dart';
import 'hot_update.dart';

/// Creates the platform of the page, with [extraProviders], or returns the
/// existing one (Angular's `platformBrowser`). Applications create it when
/// needed: call it to configure the platform or to destroy it.
PlatformRef platformBrowser([List<Object> extraProviders = const []]) => _platformBrowser(extraProviders);

final PlatformRef Function([List<Object> extraProviders]) _platformBrowser =
    createPlatformFactory(null, 'browser', browserPlatformInjectorProviders());

/// The providers of the platform injector in the browser.
List<Object> browserPlatformInjectorProviders() => [
      ValueProvider(DOCUMENT, web.document),
      const ValueProvider(PLATFORM_ID, 'browser'),
      FactoryProvider(DomAdapter, BrowserDomAdapter.new),
    ];

/// The injector of the platform of the page, shared by its applications.
Injector browserPlatformInjector() => createOrReusePlatformInjector(browserPlatformInjectorProviders());

/// Creates a browser application without bootstrapping a component, in the
/// platform of the page (or [platformRef]).
Future<ApplicationRef> createApplication({List<Object> providers = const [], PlatformRef? platformRef}) =>
    _createApplication(providers, platformRef, null);

Future<ApplicationRef> _createApplication(
    List<Object> providers, PlatformRef? platformRef, void Function(ApplicationRef app)? onInitialized) {
  // `providedIn` defaults of the location services (Location,
  // LocationStrategy, BrowserPlatformLocation, ViewportScroller).
  // TODO(runtime): Angular's `providedIn: 'root'` services are bundled only
  // when injected (the injector reads `token.ɵprov`). A Dart `Type` token
  // carries no static metadata, so their defaults are registered here and
  // every application bundles them: 4.4 KB gzipped for the location
  // services, 1.3 KB more for the TransferState / Title / Meta / Seo
  // providers of `browserPlatformProviders` (benchmark app, dart2js -O4).
  // Making them tree-shakable needs the compiler to register the defaults
  // of the tokens an application can inject.
  ensureLocationInjectables();
  // Dev mode: publish `window.ng` and start collecting DI debug data before
  // the first injector exists (Angular does this in `createRootComponent` /
  // `bootstrapApplication` under `ngDevMode`). Tree-shaken in release builds.
  if (ngDevModeEnabled) {
    publishBrowserGlobalUtils();
    installHotUpdateHook();
    if (ngxDevToolsEnabled) installDevToolsBackend();
  }
  final renderer = DomRenderer();
  return createApplicationRef(
    renderer: renderer,
    platformId: 'browser',
    document: web.document,
    frameScheduler: _requestAnimationFrame,
    onInitialized: onInitialized,
    platformInjector: platformRef?.injector ?? browserPlatformInjector(),
    providers: [
      ...browserPlatformProviders(renderer),
      ...providers,
    ],
  );
}

/// The providers of a browser application rendering with [renderer] (also used by the testing library's browser test platform).
/// Callers must have called `ensureLocationInjectables()`.
List<Object> browserPlatformProviders(Renderer renderer) {
  DomAdapter dom() => inject<DomAdapter>(DomAdapter);
  return [
    FactoryProvider(TransferState, () => TransferState.fromDocument(dom(), inject<String>(APP_ID))),
    FactoryProvider(Title, () => Title(dom())),
    FactoryProvider(Meta, () => Meta(dom(), renderer)),
    FactoryProvider(Seo, () => Seo(dom(), renderer, inject<Title>(Title), inject<Meta>(Meta))),
    // Before the user's providers, so a custom Sanitizer wins.
    ...provideBrowserSanitization(),
  ];
}

/// Schedules [callback] on the next animation frame (the browser's frame
/// scheduler of the zoneless scheduler).
void requestAnimationFrameScheduler(void Function() callback) => _requestAnimationFrame(callback);

/// Bootstraps [root] into the element matching its selector.
Future<ComponentRef<C>> bootstrapApplication<C>(ComponentDef<C> root,
    {List<Object> providers = const [], PlatformRef? platformRef}) async {
  ComponentRef<C>? ref;
  // With `provideClientHydration()` in [providers], the root component
  // hydrates the server-rendered content of its host element; otherwise the
  // content is replaced.
  await _createApplication(providers, platformRef, (app) => ref = app.bootstrap(root));
  return ref ?? (throw StateError('The application was destroyed before its root component was bootstrapped.'));
}

void _requestAnimationFrame(void Function() callback) {
  web.window.requestAnimationFrame(((JSNumber _) => callback()).toJS);
}
