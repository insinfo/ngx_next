// Port of angular/packages/service-worker/src/provider.ts and module.ts.
import 'dart:async';

import '../common/util/console.dart';
import '../core/application_ref.dart';
import '../core/di/injector.dart';
import '../core/view/view.dart' show ngDevModeEnabled;
import 'container.dart';
import 'errors.dart';
import 'low_level.dart';
import 'platform/container.dart' as platform;
import 'push.dart';
import 'update.dart';

/// The URL of the service worker script to register.
const InjectionToken<String> SCRIPT = InjectionToken<String>('NGSW_REGISTER_SCRIPT');

/// The browser's `navigator.serviceWorker`, or null where service workers
/// are not supported (and on the VM/server).
///
/// Angular reads the `navigator` global; ngx_next injects it so that it can
/// be replaced, e.g. by `MockServiceWorkerContainer` in tests.
const InjectionToken<SwContainer?> SERVICE_WORKER_CONTAINER =
    InjectionToken<SwContainer?>('NgswServiceWorkerContainer', factory: platform.defaultServiceWorkerContainer);

/// A [SwRegistrationOptions.registrationStrategy] factory: the worker is
/// registered when the returned stream emits its first value.
typedef SwRegistrationStrategyFactory = Stream<Object?> Function();

/// Options for `provideServiceWorker()`; also a DI token, so the options can
/// be provided separately (for example computed at runtime):
///
/// ```dart
/// providers: [
///   provideServiceWorker('ngsw-worker.js'),
///   FactoryProvider(SwRegistrationOptions, () => SwRegistrationOptions(enabled: inject<Env>(Env).isProd)),
/// ]
/// ```
class SwRegistrationOptions {
  const SwRegistrationOptions({this.enabled, this.updateViaCache, this.type, this.scope, this.registrationStrategy});

  /// Whether the ServiceWorker will be registered and the related services
  /// (such as `SwPush` and `SwUpdate`) will attempt to communicate and
  /// interact with it. Default: true.
  final bool? enabled;

  /// When the browser consults the HTTP cache when it tries to update the
  /// service worker or any scripts that are imported via `importScripts()`
  /// (`ServiceWorkerRegistration.updateViaCache`).
  final SwUpdateViaCache? updateViaCache;

  /// The type of the ServiceWorker script to register: `classic` (default)
  /// or `module`.
  final SwWorkerType? type;

  /// A URL that defines the ServiceWorker's registration scope; that is, what
  /// range of URLs it can control.
  final String? scope;

  /// When the ServiceWorker is registered: a `String` or a
  /// [SwRegistrationStrategyFactory].
  ///
  /// The default behavior of registering once the application stabilizes
  /// is designed to register the ServiceWorker as soon as possible but
  /// without affecting the application's first time load. The options are:
  ///
  /// - `registerWhenStable:<timeout>`: register as soon as the application
  ///   stabilizes (no pending tasks) but no later than `<timeout>`
  ///   milliseconds. `<timeout>` is required. Without it, the ServiceWorker
  ///   is registered (asynchronously) right away instead of waiting for the
  ///   application to stabilize.
  /// - `registerImmediately`: register immediately.
  /// - `registerWithDelay:<timeout>`: register after `<timeout>` ms. If
  ///   `<timeout>` is omitted, it defaults to `0`, which registers the
  ///   ServiceWorker as soon as possible but still asynchronously.
  /// - A [SwRegistrationStrategyFactory]: the ServiceWorker is registered
  ///   when the returned stream emits its first value.
  ///
  /// Default: `'registerWhenStable:30000'`.
  final Object? registrationStrategy;
}

/// The application initializer of `provideServiceWorker()`: registers the
/// service worker (according to the registration strategy) and forwards
/// controller changes to the worker as `INITIALIZE` messages.
void ngswAppInitializer() {
  if (isPlatformServer(inject<String?>(PLATFORM_ID, optional: true) ?? 'browser')) return;

  final options = inject<SwRegistrationOptions>(SwRegistrationOptions);
  final sw = inject<SwContainer?>(SERVICE_WORKER_CONTAINER, optional: true);
  if (sw == null || options.enabled == false) return;

  final script = inject<String>(SCRIPT);
  final appRef = inject<ApplicationRef>(ApplicationRef);

  // Wait for service worker controller changes, and fire an INITIALIZE
  // action when a new SW becomes active. This allows the SW to initialize
  // itself even if there is no application traffic. (ngx_next is zoneless:
  // there is no zone to run this outside of.)
  void onControllerChange() => sw.controller?.postMessage(const {'action': 'INITIALIZE'});
  sw.addControllerChangeListener(onControllerChange);
  appRef.onDestroy(() => sw.removeControllerChangeListener(onControllerChange));

  final Future<void> readyToRegister;
  final strategy = options.registrationStrategy;
  if (strategy is SwRegistrationStrategyFactory) {
    final ready = Completer<void>();
    late final StreamSubscription<Object?> sub;
    sub = strategy().listen((_) {
      if (ready.isCompleted) return;
      ready.complete();
      sub.cancel();
    });
    readyToRegister = ready.future;
  } else {
    final parts = ((strategy as String?) ?? 'registerWhenStable:30000').split(':');
    final args = parts.sublist(1);
    switch (parts.first) {
      case 'registerImmediately':
        readyToRegister = Future<void>.value();
      case 'registerWithDelay':
        // `+args[0] || 0`
        readyToRegister = _delayWithTimeout(_jsToNumber(args.firstOrNull));
      case 'registerWhenStable':
        readyToRegister = Future.any([appRef.whenStable(), _delayWithTimeout(_jsToNumber(args.firstOrNull))]);
      default:
        // Unknown strategy.
        throw RuntimeError(SwRuntimeErrorCode.unknownRegistrationStrategy,
            ngDevModeEnabled ? 'Unknown ServiceWorker registration strategy: ${options.registrationStrategy}' : null);
    }
  }

  // Don't return anything to avoid blocking the application until the SW is
  // registered. Catch and log the error if SW registration fails to avoid an
  // uncaught error.
  readyToRegister.then((_) {
    // If the registration strategy has resolved after the application has
    // been explicitly destroyed by the user (e.g., by navigating away to
    // another application), we simply should not register the worker.
    if (appRef.destroyed) return;

    sw.register(script, scope: options.scope, updateViaCache: options.updateViaCache, type: options.type).catchError(
        (Object err) => consoleError(formatRuntimeError(SwRuntimeErrorCode.serviceWorkerRegistrationFailed,
            ngDevModeEnabled ? 'Service worker registration failed with: $err' : null)));
  });
}

/// `setTimeout(resolve, timeout)`: NaN and negative delays are 0.
Future<void> _delayWithTimeout(double timeout) {
  final completer = Completer<void>();
  Timer(Duration(milliseconds: timeout.isFinite && timeout > 0 ? timeout.truncate() : 0), completer.complete);
  return completer.future;
}

/// JavaScript's unary `+` on a string (`Number(s)`); NaN for null.
double _jsToNumber(String? s) {
  if (s == null) return double.nan;
  final t = s.trim();
  if (t.isEmpty) return 0;
  final lower = t.toLowerCase();
  for (final (prefix, radix) in const [('0x', 16), ('0o', 8), ('0b', 2)]) {
    if (lower.startsWith(prefix)) return int.tryParse(t.substring(2), radix: radix)?.toDouble() ?? double.nan;
  }
  if (t == 'Infinity' || t == '+Infinity') return double.infinity;
  if (t == '-Infinity') return double.negativeInfinity;
  // `double.parse` also accepts forms `Number()` rejects (`NaN`, `1d`...).
  if (!RegExp(r'^[+-]?(\d+\.?\d*|\.\d+)([eE][+-]?\d+)?$').hasMatch(t)) return double.nan;
  return double.parse(t);
}

/// The [NgswCommChannel] factory of `provideServiceWorker()`: disabled on
/// the server, when `enabled` is false and where service workers are not
/// supported.
NgswCommChannel ngswCommChannelFactory() {
  final opts = inject<SwRegistrationOptions>(SwRegistrationOptions);
  final injector = inject<Injector>(Injector);
  final isBrowser = !isPlatformServer(inject<String?>(PLATFORM_ID, optional: true) ?? 'browser');
  return NgswCommChannel(
    isBrowser && opts.enabled != false ? inject<SwContainer?>(SERVICE_WORKER_CONTAINER, optional: true) : null,
    injector,
  );
}

/// Sets up providers to register the given Angular Service Worker [script]
/// and to inject `SwUpdate` and `SwPush`.
///
/// If `enabled` is set to false in [options], the services behave as if
/// service workers are not supported by the browser, and the service worker
/// is not registered.
///
/// ```dart
/// bootstrapApplication(AppComponent, providers: [
///   provideServiceWorker('ngsw-worker.js', SwRegistrationOptions(enabled: !isDevMode)),
/// ]);
/// ```
EnvironmentProviders provideServiceWorker(String script, [SwRegistrationOptions options = const SwRegistrationOptions()]) =>
    EnvironmentProviders([
      ..._serviceProviders,
      ValueProvider(SCRIPT, script),
      ValueProvider(SwRegistrationOptions, options),
      const FactoryProvider(NgswCommChannel, ngswCommChannelFactory),
      provideAppInitializer(ngswAppInitializer),
    ]);

const List<Object> _serviceProviders = [swPushInjectableDef, swUpdateInjectableDef];

/// [SwPush] as an `@Injectable()` class (not provided in root): list it in
/// `providers` (Angular's `providers: [SwPush]`); it injects
/// [NgswCommChannel].
const InjectableDef<SwPush> swPushInjectableDef =
    InjectableDef<SwPush>(token: SwPush, factory: _swPushFactory, providedIn: null);

/// [SwUpdate] as an `@Injectable()` class (not provided in root); see
/// [swPushInjectableDef].
const InjectableDef<SwUpdate> swUpdateInjectableDef =
    InjectableDef<SwUpdate>(token: SwUpdate, factory: _swUpdateFactory, providedIn: null);

SwPush _swPushFactory() => SwPush(inject<NgswCommChannel>(NgswCommChannel));
SwUpdate _swUpdateFactory() => SwUpdate(inject<NgswCommChannel>(NgswCommChannel));

/// Angular's `ServiceWorkerModule` (ngx_next has no NgModules: [register]
/// returns the providers to add to the application).
abstract final class ServiceWorkerModule {
  /// Registers the given Angular Service Worker script; see
  /// [provideServiceWorker].
  static EnvironmentProviders register(String script, [SwRegistrationOptions options = const SwRegistrationOptions()]) =>
      EnvironmentProviders([..._serviceProviders, provideServiceWorker(script, options)]);
}
