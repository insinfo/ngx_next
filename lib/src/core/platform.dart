// Port of angular/packages/core/src/platform/{platform,platform_ref,
// platform_destroy_listeners}.ts, without NgModules.
import 'di/injector.dart';
import 'view/view.dart' show ngDevModeEnabled;

/// Functions run when a platform is created (see
/// [providePlatformInitializer]).
// ignore: constant_identifier_names
const InjectionToken<List<Object?>> PLATFORM_INITIALIZER = InjectionToken<List<Object?>>('Platform Initializer');

/// Called when the platform is destroyed: the applications using it register
/// themselves here.
// ignore: constant_identifier_names
const InjectionToken<Set<void Function()>> PLATFORM_DESTROY_LISTENERS =
    InjectionToken<Set<void Function()>>('PlatformDestroyListeners');

/// The entry point of a page: the injector shared by its applications
/// (services `providedIn: 'platform'`). An application creates the platform
/// it needs, if there is none (Angular's `PlatformRef`).
class PlatformRef {
  PlatformRef._(this.injector);

  /// The parent injector of the applications of this platform.
  final Injector injector;

  final List<void Function()> _destroyListeners = [];
  bool _destroyed = false;

  bool get destroyed => _destroyed;

  /// Registers a listener to be called when the platform is destroyed.
  void onDestroy(void Function() callback) => _destroyListeners.add(callback);

  /// Destroys the platform and all its applications.
  void destroy() {
    if (_destroyed) throw StateError('NG0404: The platform has already been destroyed!');
    for (final listener in List.of(_destroyListeners)) {
      listener();
    }
    final listeners = injector.get<Set<void Function()>?>(PLATFORM_DESTROY_LISTENERS, optional: true);
    if (listeners != null) {
      for (final listener in List.of(listeners)) {
        listener();
      }
      listeners.clear();
    }
    _destroyed = true;
  }
}

/// The platform of the page. Servers render several documents at once, each
/// with its own platform, which is never shared here.
Injector? _platformInjector;

/// Creates a platform injector (the 'platform' scope) with [providers].
EnvironmentInjector createPlatformInjector(List<Object> providers, {String? name}) {
  late final EnvironmentInjector injector;
  return injector = EnvironmentInjector(
      [
        ValueProvider(PLATFORM_DESTROY_LISTENERS, <void Function()>{
          () {
            if (identical(_platformInjector, injector)) _platformInjector = null;
          }
        }),
        FactoryProvider(PlatformRef, () => PlatformRef._(inject<Injector>(Injector))),
        ...providers,
      ],
      Injector.nullInjector,
      name: name ?? 'Platform',
      scopes: const {'platform'});
}

/// Makes [injector] the platform of the page. There can be only one.
PlatformRef createPlatform(Injector injector) {
  if (getPlatform() != null) {
    throw StateError('NG0400: There can be only one platform. Destroy the previous one to create a new one.');
  }
  _platformInjector = injector;
  final platform = injector.get<PlatformRef>(PlatformRef);
  runPlatformInitializers(injector);
  return platform;
}

/// Creates a function creating the platform [name] with [providers], or
/// returning the existing one, which must be of the same kind.
/// [parentPlatformFactory] is a platform to extend.
PlatformRef Function([List<Object> extraProviders]) createPlatformFactory(
    PlatformRef Function([List<Object> extraProviders])? parentPlatformFactory, String name,
    [List<Object> providers = const []]) {
  final description = 'Platform: $name';
  final marker = _PlatformMarker(description);
  return ([List<Object> extraProviders = const []]) {
    if (getPlatform() == null) {
      final platformProviders = [...providers, ...extraProviders, ValueProvider(marker, true)];
      parentPlatformFactory != null
          ? parentPlatformFactory(platformProviders)
          : createPlatform(createPlatformInjector(platformProviders, name: description));
    }
    return assertPlatform(marker);
  };
}

/// The marker of a platform factory: unlike constant tokens, two factories
/// with the same name have different ones.
final class _PlatformMarker extends InjectionToken<bool> {
  // ignore: prefer_const_constructors_in_immutables
  _PlatformMarker(super.description);
}

/// The current platform, which must provide [requiredToken].
PlatformRef assertPlatform(Object requiredToken) {
  final platform = getPlatform();
  if (platform == null) throw StateError('NG0401: No platform exists!');
  if (ngDevModeEnabled && platform.injector.get<Object?>(requiredToken, optional: true) == null) {
    throw StateError('NG0400: A platform with a different configuration has been created. Please destroy it first.');
  }
  return platform;
}

/// The platform of the page, or null when there is none (or on servers,
/// where [PlatformRef] can be injected instead).
PlatformRef? getPlatform() => _platformInjector?.get<PlatformRef>(PlatformRef);

/// Destroys the platform of the page with all its applications.
void destroyPlatform() => getPlatform()?.destroy();

/// The injector of the platform of the page, created with [providers] when
/// there is none (Angular's `createOrReusePlatformInjector`).
Injector createOrReusePlatformInjector([List<Object> providers = const []]) {
  final existing = _platformInjector;
  if (existing != null) return existing;
  final injector = _platformInjector = createPlatformInjector(providers);
  runPlatformInitializers(injector);
  return injector;
}

/// Provides a function run, in the injection context, when the platform is
/// created:
///
/// ```dart
/// final platform = platformBrowser([providePlatformInitializer(() { ... })]);
/// bootstrapApplication(AppNgDef, platformRef: platform);
/// ```
Provider providePlatformInitializer(void Function() initializer) =>
    ValueProvider(PLATFORM_INITIALIZER, initializer, multi: true);

void runPlatformInitializers(Injector injector) {
  final initializers = injector.get<List<Object?>?>(PLATFORM_INITIALIZER, optional: true);
  if (initializers == null) return;
  runInInjectionContext(injector, () {
    for (final init in initializers) {
      (init! as void Function())();
    }
  });
}
