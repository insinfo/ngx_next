// Port of angular/packages/platform-server/src/utils.ts (renderApplication,
// renderInternal, appendServerContextInfo, validateAllowedHosts,
// isHostAllowed) and transfer_state.ts (serializeTransferStateFactory).
import 'dart:async';

import '../../common/http/body_parser.dart' show HTTP_FETCH_MAX_RESPONSE_SIZE;
import '../../common/http/server/server_http.dart' show serverHttpProviders;
import '../../core/application_ref.dart';
import '../../core/di/injector.dart';
import '../../core/platform_tokens.dart';
import '../../core/hydration/annotate.dart' show annotateForHydration, EventTypesToReplay;
import '../../core/hydration/interfaces.dart' show ssrContentIntegrityMarker;
import '../../core/hydration/tokens.dart'
    show IS_EVENT_REPLAY_ENABLED, IS_HYDRATION_DOM_REUSE_ENABLED, IS_INCREMENTAL_HYDRATION_ENABLED;
import '../../core/primitives/event_dispatch/contract_binary.dart'
    show buildEventDispatchBootstrapCall, eventDispatchContractScript, eventDispatchScriptId;
import '../../core/render/dom_adapter.dart';
import '../../core/render/renderer.dart';
import '../../core/transfer_state.dart';
import '../../core/view/view.dart';
import '../../common/location/injectables.dart' show ensureLocationInjectables;
import '../../seo/meta.dart';
import '../../ssr/route_config.dart' show ServerRenderingFeature, serverRenderingFeatureProviders;
import 'dom.dart';
import 'html_document.dart';
import 'platform_state.dart';
import 'server_dom_adapter.dart';
import 'server_renderer.dart';
import 'inert_html.dart' show provideServerSanitization;
import 'tokens.dart';

export 'tokens.dart';

/// Callbacks run right before the document is serialized
/// (Angular's `BEFORE_APP_SERIALIZED`). They may return a Future.
const InjectionToken<List<Object?>> BEFORE_APP_SERIALIZED = InjectionToken<List<Object?>>('Server.RenderModule.BEFORE_APP_SERIALIZED');


const String _defaultServerContext = 'other';

class HostNotAllowedError extends Error {
  HostNotAllowedError(this.url);
  final String url;
  @override
  String toString() => 'NG05701: Host $url is not allowed. You can configure `allowedHosts` option.';
}

/// Renders [root] for [url] into the HTML [document] shell and returns the
/// serialized page. The application is destroyed afterwards.
///
/// The page is serialized once the application is stable: no pending
/// tasks (HTTP requests, `PendingTasks.run`, scheduled ticks).
///
/// The application can inject [request] (`REQUEST`), [requestContext]
/// (`REQUEST_CONTEXT`) and [responseInit] (`RESPONSE_INIT`), whose status and
/// headers are for the server to apply. [platformProviders] are added to the
/// platform, which every render has its own.
Future<String> renderApplication<C>(
  ComponentDef<C> root, {
  required String document,
  String url = '/',
  List<Object> providers = const [],
  List<String>? allowedHosts,
  String serverContext = 'ssr',
  Map<String, String> requestHeaders = const {},
  Duration? stabilityTimeout,
  Object? request,
  Object? requestContext,
  ResponseInit? responseInit,
  List<Object> platformProviders = const [],
}) async {
  validateAllowedHosts(url, allowedHosts);
  final doc = parseDocument(document);
  final app = await bootstrapServerApplication(
    doc,
    url: url,
    platformProviders: [
      if (request != null) ValueProvider(REQUEST, request),
      if (requestContext != null) ValueProvider(REQUEST_CONTEXT, requestContext),
      if (responseInit != null) ValueProvider(RESPONSE_INIT, responseInit),
      ...platformProviders,
    ],
    providers: [
      ValueProvider(SERVER_CONTEXT, serverContext),
      ValueProvider(REQUEST_HEADERS, requestHeaders),
      ...providers,
    ],
    onInitialized: (app) => app.bootstrap(root),
  );
  try {
    var stable = app.whenStable();
    if (stabilityTimeout != null) stable = stable.timeout(stabilityTimeout);
    await stable;
    return await renderInternal(app, doc);
  } finally {
    // Destroy in a macrotask so pending futures settle and errors surface.
    await Future<void>.delayed(Duration.zero);
    app.destroy();
  }
}

/// Creates a server application on [doc] with the server platform providers.
Future<ApplicationRef> bootstrapServerApplication(
  SDocument doc, {
  String url = '/',
  List<Object> providers = const [],
  List<Object> platformProviders = const [],
  void Function(ApplicationRef app)? onInitialized,
}) {
  // `providedIn` defaults of the location services (Location,
  // LocationStrategy, the server PlatformLocation fed from INITIAL_URL).
  ensureLocationInjectables();
  final renderer = ServerRenderer(doc);
  return createApplicationRef(
    renderer: renderer,
    platformId: 'server',
    onInitialized: onInitialized,
    document: doc,
    platformProviders: [...serverPlatformInjectorProviders(doc, url: url), ...platformProviders],
    providers: [
      ...serverPlatformProviders(doc, renderer),
      ...providers,
      // Relative HttpClient URLs resolve against the rendered URL. After the
      // application's providers, as Angular merges the server config
      // (`provideServerRendering()`) last: root interceptors such as the
      // transfer cache see the URL as the application wrote it.
      ...serverHttpProviders,
    ],
  );
}

/// Options of the server rendering of an application (the
/// `provideServerRendering` of @angular/platform-server and of @angular/ssr).
/// Server rendering needs no providers: [renderApplication] and
/// [bootstrapServerApplication] add them.
///
/// [maxResponseBodySize] is the largest body, in bytes, that `HttpClient`
/// accepts on the server (default: 1 MiB). [features] are the server routes
/// (`withRoutes`) and the application shell (`withAppShell`), for the
/// prerendering of `ngx build`.
List<Object> provideServerRendering({int? maxResponseBodySize, List<ServerRenderingFeature> features = const []}) => [
      if (maxResponseBodySize != null) ValueProvider(HTTP_FETCH_MAX_RESPONSE_SIZE, maxResponseBodySize),
      ...serverRenderingFeatureProviders(features),
    ];

/// The providers of the platform injector of a server application rendering
/// into [doc]: every render has its own platform.
List<Object> serverPlatformInjectorProviders(SDocument doc, {String url = '/'}) => [
      ValueProvider(DomAdapter, ServerDomAdapter(doc, url: Uri.parse(url))),
      ValueProvider(INITIAL_URL, url),
      ValueProvider(PlatformState, PlatformState(doc)),
    ];

/// The providers of a server application rendering into
/// [doc] with [renderer] (also used by the testing library's server test
/// platform). Callers must have called `ensureLocationInjectables()`.
List<Object> serverPlatformProviders(SDocument doc, Renderer renderer) {
  DomAdapter dom() => inject<DomAdapter>(DomAdapter);
  return [
    FactoryProvider(TransferState, TransferState.new),
    FactoryProvider(Title, () => Title(dom())),
    FactoryProvider(Meta, () => Meta(dom(), renderer)),
    FactoryProvider(Seo, () => Seo(dom(), renderer, inject<Title>(Title), inject<Meta>(Meta))),
    FactoryProvider(BEFORE_APP_SERIALIZED, () => () => _serializeTransferState(doc, renderer), multi: true),
    // Before the user's providers, so a custom Sanitizer wins.
    ...provideServerSanitization(),
  ];
}

void _serializeTransferState(SDocument doc, Renderer renderer) {
  final app = inject<ApplicationRef?>(ApplicationRef, optional: true);
  final ts = app?.injector.get<TransferState?>(TransferState, optional: true);
  if (ts == null || ts.isEmpty) return;
  final appId = app!.injector.get<String>(APP_ID);
  final script = SElement('script')
    ..setAttribute('id', '$appId-state')
    ..setAttribute('type', 'application/json')
    ..appendChild(SText(ts.toJson()));
  doc.body.appendChild(script);
}

/// Port of `renderInternal`: annotates, runs BEFORE_APP_SERIALIZED
/// callbacks and serializes the document.
Future<String> renderInternal(ApplicationRef app, SDocument doc) async {
  if (app.destroyed) return '';
  _prepareForHydration(app, doc);
  _appendServerContextInfo(app);
  final callbacks = app.injector.get<List<Object?>?>(BEFORE_APP_SERIALIZED, optional: true);
  if (callbacks != null) {
    final asyncCallbacks = <Future<Object?>>[];
    for (final cb in callbacks) {
      try {
        final r = app.injector.runInContext(() => (cb! as FutureOr<void> Function())());
        if (r is Future) asyncCallbacks.add(r);
      } catch (e, st) {
        if (!app.injector.destroyed) app.errorHandler.handleError(e, st);
      }
    }
    for (final f in asyncCallbacks) {
      try {
        await f;
      } catch (e, st) {
        if (!app.injector.destroyed) app.errorHandler.handleError(e, st);
      }
    }
  }
  if (app.destroyed) return '';
  return doc.serialize();
}

/// Port of `prepareForHydration`: annotates the DOM for hydration and
/// inserts the event replay scripts.
void _prepareForHydration(ApplicationRef app, SDocument doc) {
  final injector = app.injector;
  if (!(injector.get<bool?>(IS_HYDRATION_DOM_REUSE_ENABLED, optional: true) ?? false)) {
    // Hydration is disabled: remove the inline event replay script (if
    // present).
    _removeEventDispatchScript(doc);
    return;
  }
  _appendSsrContentIntegrityMarker(doc);
  final eventTypes = annotateForHydration(app,
      incrementalHydration: injector.get<bool?>(IS_INCREMENTAL_HYDRATION_ENABLED, optional: true) ?? false,
      eventReplay: injector.get<bool?>(IS_EVENT_REPLAY_ENABLED, optional: true) ?? false);
  if (eventTypes.isEmpty) {
    _removeEventDispatchScript(doc);
  } else {
    _insertEventRecordScript(injector.get<String>(APP_ID), doc, eventTypes,
        injector.get<String?>(CSP_NONCE, optional: true));
  }
}

/// Port of `appendSsrContentIntegrityMarker`: a comment as the first child
/// of `<body>`, checked by the browser before hydrating.
void _appendSsrContentIntegrityMarker(SDocument doc) {
  final body = doc.body;
  body.insertBefore(SComment(ssrContentIntegrityMarker), body.firstChild);
}

SElement? _findEventDispatchScript(SDocument doc) => doc.querySelector('#$eventDispatchScriptId');

void _removeEventDispatchScript(SDocument doc) => _findEventDispatchScript(doc)?.remove();

/// Port of `insertEventRecordScript`: the early event contract (Angular's
/// CLI inlines it in `index.html`; ngx inserts it unless the page already
/// has it) and its bootstrap call, right after the integrity marker so they
/// run before the content is parsed.
void _insertEventRecordScript(String appId, SDocument doc, EventTypesToReplay eventTypes, String? nonce) {
  SElement createScript(String content) {
    final script = SElement('script');
    if (nonce != null) script.setAttribute('nonce', nonce);
    script.appendChild(SText(content));
    return script;
  }

  var contract = _findEventDispatchScript(doc);
  if (contract == null) {
    contract = createScript(eventDispatchContractScript)
      ..setAttribute('type', 'text/javascript')
      ..setAttribute('id', eventDispatchScriptId);
    final body = doc.body;
    final marker = body.firstChild;
    body.insertBefore(contract, marker?.nextSibling);
  }
  final replay = createScript(buildEventDispatchBootstrapCall(appId, eventTypes.regular, eventTypes.capture));
  contract.parent!.insertBefore(replay, contract.nextSibling);
}

void _appendServerContextInfo(ApplicationRef app) {
  final context = sanitizeServerContext(
      app.injector.get<String?>(SERVER_CONTEXT, optional: true) ?? _defaultServerContext);
  for (final c in app.components) {
    app.renderer.setAttribute(c.hostElement, 'ng-server-context', context);
  }
}

String sanitizeServerContext(String serverContext) {
  final context = serverContext.replaceAll(RegExp(r'[^a-zA-Z0-9\-]'), '');
  return context.isNotEmpty ? context : _defaultServerContext;
}

/// Port of `validateAllowedHosts`. Relative URLs are always allowed.
void validateAllowedHosts(String? url, List<String>? allowedHosts) {
  if (url == null) return;
  final parsed = Uri.tryParse(url);
  if (parsed == null || !parsed.hasAuthority || parsed.host.isEmpty) return;
  String? effectivePort;
  if (parsed.hasPort) {
    effectivePort = '${parsed.port}';
  } else if (parsed.scheme == 'https') {
    effectivePort = '443';
  } else if (parsed.scheme == 'http') {
    effectivePort = '80';
  }
  final set = {for (final h in allowedHosts ?? const <String>[]) h.toLowerCase()};
  if (!isHostAllowed(parsed.host.toLowerCase(), set, effectivePort)) {
    throw HostNotAllowedError(url);
  }
}

/// Port of `isHostAllowed`.
bool isHostAllowed(String hostname, Set<String> allowedHosts, [String? port]) {
  if (allowedHosts.isEmpty) return false;
  if (allowedHosts.contains('*') ||
      allowedHosts.contains('*:*') ||
      allowedHosts.contains(hostname) ||
      allowedHosts.contains('$hostname:*')) {
    return true;
  }
  if (port != null && (allowedHosts.contains('$hostname:$port') || allowedHosts.contains('*:$port'))) {
    return true;
  }
  for (final allowedHost in allowedHosts) {
    if (!allowedHost.startsWith('*.')) continue;
    final colonIndex = allowedHost.indexOf(':');
    String domain;
    if (colonIndex != -1) {
      final allowedPort = allowedHost.substring(colonIndex + 1);
      if (allowedPort != '*' && (port == null || allowedPort != port)) continue;
      domain = allowedHost.substring(1, colonIndex);
    } else {
      domain = allowedHost.substring(1);
    }
    if (hostname.endsWith(domain)) return true;
  }
  return false;
}
