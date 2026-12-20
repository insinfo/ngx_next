// Port of angular/packages/platform-browser/src/hydration.ts:
// `provideClientHydration()` and its features. Platform-neutral: the same
// providers configure the server application (annotation of the rendered
// DOM) and the browser application (hydration of that DOM).
import '../common/errors.dart' show RuntimeError, formatRuntimeError;
import '../common/http/transfer_cache.dart' show HttpTransferCacheOptions, withHttpTransferCache;
import '../common/util/console.dart' show consoleWarn;
import '../core/application_ref.dart';
import '../core/di/injector.dart';
import '../core/hydration/api.dart';
import '../core/hydration/cache.dart';
import '../core/hydration/event_replay.dart' show withEventReplayProviders;
import '../core/hydration/tokens.dart' show IS_ENABLED_BLOCKING_INITIAL_NAVIGATION;
import '../core/stability_debug.dart' show provideStabilityDebugging;
import '../core/transfer_state.dart';
import '../core/view/view.dart' show ComponentRef, ngDevModeEnabled;

/// The kinds of hydration features (Angular's `HydrationFeatureKind`).
enum HydrationFeatureKind {
  noHttpTransferCache,
  httpTransferCacheOptions,
  i18nSupport,
  eventReplay,
  incrementalHydration,
  noIncrementalHydration,
}

/// A feature of [provideClientHydration] (Angular's `HydrationFeature`).
class HydrationFeature {
  const HydrationFeature._(this.kind, [this.providers = const []]);

  final HydrationFeatureKind kind;
  final List<Object> providers;
}

/// Disables the HTTP transfer cache (Angular's `withNoHttpTransferCache`).
HydrationFeature withNoHttpTransferCache() => const HydrationFeature._(HydrationFeatureKind.noHttpTransferCache);

/// Configures the HTTP transfer cache (Angular's
/// `withHttpTransferCacheOptions`).
HydrationFeature withHttpTransferCacheOptions(HttpTransferCacheOptions options) =>
    HydrationFeature._(HydrationFeatureKind.httpTransferCacheOptions, withHttpTransferCache(options));

/// Hydrates the components using i18n blocks, which are rendered from scratch
/// in the browser otherwise (Angular's `withI18nSupport`).
HydrationFeature withI18nSupport() => HydrationFeature._(HydrationFeatureKind.i18nSupport, withI18nHydrationProviders());

/// Replays the events users trigger before the application is hydrated
/// (Angular's `withEventReplay`): the server inlines a small event
/// contract script recording them.
HydrationFeature withEventReplay() => HydrationFeature._(HydrationFeatureKind.eventReplay, withEventReplayProviders());

/// Enables incremental hydration: `@defer` blocks with `hydrate` triggers
/// stay dehydrated until a trigger fires (Angular's
/// `withIncrementalHydration`). Enabled by default; includes event replay.
HydrationFeature withIncrementalHydration() =>
    HydrationFeature._(HydrationFeatureKind.incrementalHydration, withIncrementalHydrationProviders());

/// Disables incremental hydration (Angular's `withNoIncrementalHydration`).
HydrationFeature withNoIncrementalHydration() =>
    const HydrationFeature._(HydrationFeatureKind.noIncrementalHydration);

/// Port of `provideEnabledBlockingInitialNavigationDetector`.
void _detectEnabledBlockingInitialNavigation() {
  if (inject<bool?>(IS_ENABLED_BLOCKING_INITIAL_NAVIGATION, optional: true) ?? false) {
    consoleWarn(formatRuntimeError(
        5001,
        'Configuration error: found both hydration and enabledBlocking initial navigation '
        'in the same application, which is a contradiction.'));
  }
}

/// Enables non-destructive hydration (Angular's `provideClientHydration`):
/// add it to the providers of both the server and the browser application.
///
/// The server annotates the rendered DOM; the browser reuses it instead of
/// re-creating it. With the default features, HTTP responses fetched on the
/// server are reused (`withHttpTransferCache`), `@defer` blocks with
/// `hydrate` triggers are hydrated incrementally and events triggered
/// before hydration are replayed.
EnvironmentProviders provideClientHydration([List<HydrationFeature> features = const []]) {
  final providers = <Object>[];
  final kinds = <HydrationFeatureKind>{};
  for (final feature in features) {
    kinds.add(feature.kind);
    providers.addAll(feature.providers);
  }
  final hasHttpTransferCacheOptions = kinds.contains(HydrationFeatureKind.httpTransferCacheOptions);
  if (ngDevModeEnabled) {
    if (kinds.contains(HydrationFeatureKind.noHttpTransferCache) && hasHttpTransferCacheOptions) {
      throw RuntimeError(
          5001,
          'Configuration error: found both withHttpTransferCacheOptions() and withNoHttpTransferCache() '
          'in the same call to provideClientHydration(), which is a contradiction.');
    }
    if (kinds.contains(HydrationFeatureKind.incrementalHydration) &&
        kinds.contains(HydrationFeatureKind.noIncrementalHydration)) {
      throw RuntimeError(
          5001,
          'Configuration error: found both withIncrementalHydration() and withNoIncrementalHydration() '
          'in the same call to provideClientHydration(), which is a contradiction.');
    }
  }
  return EnvironmentProviders([
    if (ngDevModeEnabled) ...[
      const EnvironmentInitializer(_detectEnabledBlockingInitialNavigation),
      provideStabilityDebugging(),
    ],
    ...withDomHydration(),
    if (!kinds.contains(HydrationFeatureKind.noHttpTransferCache) && !hasHttpTransferCacheOptions)
      ...withHttpTransferCache(),
    if (!kinds.contains(HydrationFeatureKind.noIncrementalHydration) &&
        !kinds.contains(HydrationFeatureKind.incrementalHydration))
      ...withIncrementalHydrationProviders(),
    ...providers,
    FactoryProvider(
      CACHE_ACTIVE,
      () => CacheState(
        isActive: true,
        getTransferState: (injector) => injector.get<TransferState?>(TransferState, optional: true),
      ),
    ),
    FactoryProvider(
      APP_BOOTSTRAP_LISTENER,
      () {
        final appRef = inject<ApplicationRef>(ApplicationRef);
        final cacheState = inject<CacheState>(CACHE_ACTIVE);
        return (ComponentRef<Object?> _) {
          appRef.whenStable().then((_) => cacheState.isActive = false);
        };
      },
      multi: true,
    ),
  ]);
}
