// Port of angular/packages/core/src/hydration/api.ts (withDomHydration,
// withIncrementalHydration) and of `verifySsrContentsIntegrity` (utils.ts).
import 'dart:async';

import '../../common/errors.dart' show RuntimeError;
import '../../common/util/console.dart' show consoleSink, consoleWarn;
import '../../common/errors.dart' show formatRuntimeError;
import '../application_ref.dart';
import '../defer/registry.dart';
import '../di/injector.dart';
import '../render/renderer.dart';
import '../transfer_state.dart';
import '../view/change_detection_scheduler.dart' show ChangeDetectionScheduler, NotificationSource;
import '../view/view.dart' show ComponentRef, ngDevModeEnabled;
import '../zone/ng_zone.dart' show NgZone;
import 'annotate.dart' show ServerHydration;
import 'client.dart';
import 'dom.dart';
import 'event_replay.dart';
import 'incremental.dart' show bootstrapIncrementalHydration;
import 'interfaces.dart';
import 'tokens.dart';

/// Port of `withDomHydration`: non-destructive hydration. On the server,
/// views record how they create their nodes, for the annotation done by
/// `renderApplication`; in the browser, views claim the server-rendered
/// nodes.
List<Object> withDomHydration() => [
      FactoryProvider(IS_HYDRATION_DOM_REUSE_ENABLED, () {
        if (isPlatformServer(inject<String>(PLATFORM_ID))) return true;
        // The server response must have hydration data.
        final transferState = inject<TransferState?>(TransferState, optional: true);
        return transferState?.get<Object?>(makeStateKey<Object?>(nghDataKey), null) != null;
      }),
      EnvironmentInitializer(_installHydration),
      FactoryProvider(APP_BOOTSTRAP_LISTENER, _cleanupWhenStable, multi: true),
    ];

void _installHydration() {
  final renderer = inject<Renderer>(Renderer);
  final dom = renderer.hydrationDom;
  if (dom == null) return;
  if (isPlatformServer(inject<String>(PLATFORM_ID))) {
    renderer.hydration = ServerHydration(dom,
        i18nSupport: inject<bool?>(IS_I18N_HYDRATION_ENABLED, optional: true) ?? false);
    return;
  }
  if (inject<bool>(IS_HYDRATION_DOM_REUSE_ENABLED)) {
    verifySsrContentsIntegrity(dom, inject<Object>(DOCUMENT));
    final transferState = inject<TransferState>(TransferState);
    final data = transferState.get<Object?>(makeStateKey<Object?>(nghDataKey), null);
    renderer.hydration = ClientHydration(renderer, dom, data is List<Object?> ? data : const []);
  } else if (ngDevModeEnabled && !_isClientRenderMode(dom, inject<Object>(DOCUMENT))) {
    consoleWarn(formatRuntimeError(
        -505,
        'Angular hydration was requested on the client, but there was no '
        'serialized information present in the server response, '
        'thus hydration was not enabled. '
        'Make sure the `provideClientHydration()` is included into the list '
        'of providers in the server part of the application configuration.'));
  }
}

/// Port of `isClientRenderModeEnabled`.
bool _isClientRenderMode(HydrationDom dom, Object document) {
  final body = dom.body(document);
  return body != null && dom.hasAttribute(body, clientRenderModeFlag);
}

/// How long an application may take to stabilize before a warning (Angular's
/// `APPLICATION_IS_STABLE_TIMEOUT`).
const Duration applicationIsStableTimeout = Duration(seconds: 10);

/// Port of `whenStableWithTimeout`.
Future<void> _whenStableWithTimeout(ApplicationRef appRef) {
  final stable = appRef.whenStable();
  if (!ngDevModeEnabled) return stable;
  // Outside the Angular zone, where the timer would keep the application
  // unstable.
  final timer = appRef.injector.get<NgZone>(NgZone).runOutsideAngular(() => Timer(
      applicationIsStableTimeout,
      () => consoleWarn(formatRuntimeError(
          -506,
          'Angular hydration expected the application to become stable (`ApplicationRef.whenStable()`), but it '
          "didn't happen within ${applicationIsStableTimeout.inMilliseconds}ms. Angular hydration logic depends on "
          'the application becoming stable as a signal to complete hydration process.'))));
  appRef.onDestroy(timer.cancel);
  return stable.whenComplete(timer.cancel);
}

Object? _cleanupWhenStable() {
  final appRef = inject<ApplicationRef>(ApplicationRef);
  final scheduler = inject<ChangeDetectionScheduler>(ChangeDetectionScheduler);
  return (ComponentRef<Object?> _) {
    final hydration = appRef.renderer.hydration;
    if (hydration is! ClientHydration) return;
    _whenStableWithTimeout(appRef).then((_) {
      if (appRef.destroyed) return;
      // Port of `cleanupDehydratedViews`.
      hydration.cleanup();
      if (ngDevModeEnabled) _printHydrationStats(appRef.injector, hydration);
      scheduler.notify(NotificationSource.renderHook);
    });
  };
}

void _printHydrationStats(Injector injector, ClientHydration hydration) {
  final incremental = injector.get<bool?>(IS_INCREMENTAL_HYDRATION_ENABLED, optional: true) ?? false;
  final registry = incremental
      ? injector.get<DehydratedBlockRegistry?>(DEHYDRATED_BLOCK_REGISTRY, optional: true)
      : null;
  consoleSink(
      'log',
      'Angular hydrated ${hydration.hydratedComponents} component(s) '
          'and ${hydration.hydratedNodes} node(s), '
          '${hydration.componentsSkippedHydration} component(s) were skipped. '
          '${registry != null ? '${registry.size} defer block(s) were configured to use incremental hydration. ' : ''}'
          'Learn more at https://angular.dev/guide/hydration.');
}

/// Port of `verifySsrContentsIntegrity`: the server added a comment as the
/// first child of `<body>`; without it, the HTML was altered (comment
/// nodes removed by a CDN or an optimizer) and cannot be hydrated.
void verifySsrContentsIntegrity(HydrationDom dom, Object document) {
  final body = dom.body(document);
  if (body == null) return;
  bool isMarker(Object node) =>
      dom.nodeType(node) == DomNodeType.comment && dom.nodeValue(node).trim() == ssrContentIntegrityMarker;
  for (var node = dom.firstChild(body); node != null; node = dom.nextSibling(node)) {
    if (isMarker(node)) return;
  }
  // The HTML parser may have moved the marker just before <body>.
  final before = dom.previousSibling(body);
  if (before != null) {
    for (var node = dom.firstChild(before); node != null; node = dom.nextSibling(node)) {
      if (isMarker(node)) return;
    }
  }
  throw RuntimeError(
      -507,
      'Angular hydration logic detected that HTML content of this page was modified after it '
      'was produced during server side rendering. Make sure that there are no optimizations '
      'that remove comment nodes from HTML during the build process, since Angular relies on '
      'HTML comments to locate DOM segments.');
}

/// Port of `withI18nSupport` (core): the hydration of components using i18n
/// blocks.
List<Object> withI18nHydrationProviders() => const [ValueProvider(IS_I18N_HYDRATION_ENABLED, true)];

/// Port of `withIncrementalHydration` (core): `hydrate` triggers of `@defer`
/// blocks. Includes event replay.
List<Object> withIncrementalHydrationProviders() => [
      ...withEventReplayProviders(),
      const ValueProvider(IS_INCREMENTAL_HYDRATION_ENABLED, true),
      FactoryProvider(DEHYDRATED_BLOCK_REGISTRY, () {
        final injector = inject<Injector>(Injector);
        return DehydratedBlockRegistry(inject<Map<String, Set<Object>>>(JSACTION_BLOCK_ELEMENT_MAP),
            inject<EventContractDetails>(JSACTION_EVENT_CONTRACT), (element) => removeListeners(injector, element));
      }),
      FactoryProvider(APP_BOOTSTRAP_LISTENER, () {
        final injector = inject<Injector>(Injector);
        var requested = false;
        return (ComponentRef<Object?> _) {
          if (requested || isPlatformServer(injector.get<String>(PLATFORM_ID))) return;
          requested = true;
          final hydration = injector.get<Renderer>(Renderer).hydration;
          if (hydration is! ClientHydration) return;
          bootstrapIncrementalHydration(injector, hydration, injector.get<Object>(DOCUMENT));
        };
      }, multi: true),
    ];
