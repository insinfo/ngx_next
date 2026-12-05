/// Service worker: port of `@angular/service-worker` (Angular 22).
///
/// ```dart
/// bootstrapApplication(App, providers: [
///   provideServiceWorker('ngsw-worker.js', SwRegistrationOptions(enabled: !isDevMode)),
/// ]);
///
/// class UpdateService {
///   final SwUpdate updates = inject<SwUpdate>(SwUpdate);
///
///   void watch() => updates.versionUpdates
///       .where((e) => e is VersionReadyEvent)
///       .listen((_) => document.location.reload());
/// }
/// ```
///
/// The worker itself (`ngsw-worker.js`) is written in Dart and compiled by
/// `ngx ngsw-config --worker`, which also generates `ngsw.json` from
/// `ngsw-config.json` (same formats as Angular's; see
/// `package:ngx_next/service_worker_config.dart`).
///
/// Observables are Dart streams, as in `package:ngx_next/http.dart`:
/// `versionUpdates`, `unrecoverable`, `messages`, `notificationClicks`... are
/// broadcast streams; `checkForUpdate()`, `activateUpdate()`,
/// `requestSubscription()` and `unsubscribe()` return futures.
///
/// `navigator.serviceWorker` is injected with [SERVICE_WORKER_CONTAINER]
/// (null on the server and where unsupported); tests provide
/// `MockServiceWorkerContainer`.
library;

export 'src/service_worker/container.dart';
export 'src/service_worker/errors.dart' show SwRuntimeErrorCode;
export 'src/service_worker/low_level.dart'
    show
        NgswCommChannel,
        SwVersion,
        VersionEvent,
        VersionDetectedEvent,
        VersionInstallationFailedEvent,
        VersionReadyEvent,
        NoNewVersionDetectedEvent,
        UnrecoverableStateEvent,
        SwOperationError,
        errSwNotSupported;
export 'src/service_worker/provider.dart'
    show
        provideServiceWorker,
        SwRegistrationOptions,
        SwRegistrationStrategyFactory,
        ServiceWorkerModule,
        SERVICE_WORKER_CONTAINER,
        SCRIPT,
        swPushInjectableDef,
        swUpdateInjectableDef,
        ngswAppInitializer,
        ngswCommChannelFactory;
export 'src/service_worker/push.dart' show SwPush, SwNotificationEvent, SwPushSubscriptionChange;
export 'src/service_worker/update.dart' show SwUpdate;
