// Ported (and condensed) from angular/packages/core/src/di/:
// injection_token.ts, injector.ts, r3_injector.ts, null_injector.ts,
// injector_compatibility.ts, contextual.ts, provider_collection.ts.
//
// Differences from Angular:
// * Tokens are a Dart `Type` or an [InjectionToken]. There is no reflection,
//   so `providedIn: 'root'` services are looked up in [injectableRegistry],
//   which the ngx compiler fills from generated code.
// * `InjectFlags` are expressed as named parameters (optional/self/skipSelf/host),
//   matching Angular's modern `InjectOptions`.

import '../../common/errors.dart' show formatRuntimeError;
import '../debug/injector_profiler.dart' as di_profiler;
import '../view/view.dart' show ngDevModeEnabled;

/// A DI token that is not a class, e.g. `const apiUrl = InjectionToken<String>('apiUrl')`.
class InjectionToken<T> {
  const InjectionToken(this.description, {this.factory, this.providedIn = 'root'});

  final String description;

  /// When set, the token is provided in the injector of [providedIn] using
  /// this factory (equivalent to Angular's `{providedIn: 'root', factory}`).
  final T Function()? factory;

  /// `'root'`, `'platform'` or `'any'`. Only used with a [factory].
  final String providedIn;

  @override
  String toString() => 'InjectionToken $description';
}

/// Compiled metadata for an `@Injectable()` class (Angular's `ɵprov`).
class InjectableDef<T> {
  const InjectableDef({required this.token, required this.factory, this.providedIn = 'root'});

  final Type token;
  final T Function() factory;

  /// `'root'`, `'platform'` or null (must be provided explicitly).
  final String? providedIn;
}

/// Provider overrides applied to every injector created while set, in dev
/// mode (installed by TestBed's `overrideProvider`; Angular patches the
/// provider lists of the overridden definitions instead).
Map<Object, Provider>? debugProviderOverrides;

/// The factory creating the value of [p], in the injection context of the
/// injector resolving it.
Object? Function() providerFactory(Provider p) => switch (p) {
      ValueProvider(:final useValue) => () => useValue,
      FactoryProvider(:final useFactory) => useFactory,
      ClassProvider(:final useClass) => useClass,
      ExistingProvider(:final useExisting, :final multi) => existingFactory(useExisting, multi: multi),
    };

/// Whether the last [Injector.get] is optional.
bool _optionalLookup = false;

/// The factory of an alias of [token]. It is called by the lookup of the
/// alias: when that one is optional, so is the lookup of [token] (Angular
/// passes the flags to the factories of `providerToFactory`), except among
/// multi providers.
Object? Function() existingFactory(Object token, {required bool multi}) =>
    multi ? () => inject<Object?>(token) : () => inject<Object?>(token, optional: _optionalLookup);

/// Registry of `providedIn: 'root'` injectables, filled by generated code via
/// [registerInjectable].
final Map<Object, InjectableDef<Object?>> injectableRegistry = {};

void registerInjectable(InjectableDef<Object?> def) {
  injectableRegistry[def.token] = def;
}

// ---------------------------------------------------------------------------
// Providers
// ---------------------------------------------------------------------------

/// Base class of all providers.
sealed class Provider {
  const Provider(this.provide, {this.multi = false});
  final Object provide;
  final bool multi;
}

/// `{provide: X, useValue: v}`
class ValueProvider extends Provider {
  const ValueProvider(super.provide, this.useValue, {super.multi});
  final Object? useValue;
}

/// `{provide: X, useFactory: f}`; [useFactory] may call [inject].
class FactoryProvider extends Provider {
  const FactoryProvider(super.provide, this.useFactory, {super.multi});
  final Object? Function() useFactory;
}

/// `{provide: X, useExisting: Y}`
class ExistingProvider extends Provider {
  const ExistingProvider(super.provide, this.useExisting, {super.multi});
  final Object useExisting;
}

/// `{provide: X, useClass: Y}`: in Dart the class must be constructible
/// through a factory; the compiler generates `ClassProvider(X, Y.new)`-like
/// factories for `@Injectable` classes.
class ClassProvider extends Provider {
  const ClassProvider(super.provide, this.useClass, {super.multi});
  final Object? Function() useClass;
}

/// Groups providers (Angular's `EnvironmentProviders` / `makeEnvironmentProviders`).
class EnvironmentProviders {
  const EnvironmentProviders(this.providers);
  final List<Object> providers;
}

/// Runs [fn] while an environment injector is being created
/// (Angular's `provideEnvironmentInitializer` / `ENVIRONMENT_INITIALIZER`).
class EnvironmentInitializer {
  const EnvironmentInitializer(this.fn);
  final void Function() fn;
}

/// Wraps [providers] that only make sense in an environment injector (an
/// application, a route), not in the providers of a component.
EnvironmentProviders makeEnvironmentProviders(List<Object> providers) => EnvironmentProviders(providers);

/// Provides a function run, in the injection context, when the environment
/// injector it is provided in is created.
EnvironmentProviders provideEnvironmentInitializer(void Function() initializer) =>
    EnvironmentProviders([EnvironmentInitializer(initializer)]);

/// Creates an environment injector with [providers], under [parent].
EnvironmentInjector createEnvironmentInjector(List<Object> providers, EnvironmentInjector parent,
        [String? debugName]) =>
    EnvironmentInjector(providers, parent, name: debugName, scopes: const {'environment'});

// ---------------------------------------------------------------------------
// Injector
// ---------------------------------------------------------------------------

/// The end of the message of an error of the injection of [token]: the name
/// of the injector and the tokens whose creation needed it (Angular's
/// `augmentRuntimeError`).
String _injectionDetails(String? source, List<Object> path, Object token) =>
    '${source == null ? '' : ' Source: $source.'}'
    '${path.isEmpty ? '' : ' Path: ${[...path, token].map(_tokenName).join(' -> ')}.'}';

final RegExp _defaultTypeArguments = RegExp(r'<(dynamic|Object\??)(, (dynamic|Object\??))*>$');

/// The name of [token]: a generic class without the arguments its name
/// stands for (`TemplateRef`, not `TemplateRef<dynamic>`).
String _tokenName(Object token) =>
    token is Type ? token.toString().replaceFirst(_defaultTypeArguments, '') : token.toString();

/// No injector provides [token].
class NullInjectorError extends Error {
  NullInjectorError(this.token, {this.path = const [], this.source}) : _place = null;

  /// The lookup of [token] was limited to element injectors (Angular's
  /// `throwProviderNotFoundError`), all of them named [place] when it is not
  /// empty.
  NullInjectorError.inElements(this.token, [String place = ''])
      : path = const [],
        source = null,
        _place = place;

  final Object token;

  /// The tokens being created when [token] was requested, outermost first.
  final List<Object> path;

  /// The name of the injector that started the lookup.
  final String? source;
  final String? _place;

  @override
  String toString() => formatRuntimeError(
      -201,
      switch (_place) {
        null => 'No provider found for `${_tokenName(token)}`.${_injectionDetails(source, path, token)}',
        '' => 'No provider for ${_tokenName(token)} found',
        final place => 'No provider for ${_tokenName(token)} found in $place',
      });
}

/// The creation of [token] needs [token] itself.
class CyclicDependencyError extends Error {
  CyclicDependencyError(this.token, {this.path = const [], this.source});
  final Object token;

  /// The tokens being created when [token] was requested, outermost first.
  final List<Object> path;

  /// The name of the injector that started the lookup.
  final String? source;

  @override
  String toString() => formatRuntimeError(
      -200, 'Circular dependency detected for `${_tokenName(token)}`.${_injectionDetails(source, path, token)}');
}

const Object _throwIfNotFound = _ThrowIfNotFound();

class _ThrowIfNotFound {
  const _ThrowIfNotFound();
}

abstract class Injector {
  const Injector();

  /// Retrieves an instance for [token]. When [optional] is true returns null
  /// instead of throwing when not found.
  T get<T>(Object token, {bool optional = false, bool self = false, bool skipSelf = false, bool host = false}) {
    _optionalLookup = optional;
    final v = getOrNotFound(token, _throwIfNotFound, self: self, skipSelf: skipSelf, host: host);
    if (identical(v, _throwIfNotFound)) {
      if (optional) return null as T;
      throw notFoundError(token, self: self, host: host);
    }
    return v as T;
  }

  /// The error of a lookup of [token] that found nothing.
  Error notFoundError(Object token, {bool self = false, bool host = false}) =>
      NullInjectorError(token, source: debugSource);

  /// The name of the environment injector that lookups in this one reach.
  String? get debugSource => null;

  /// Lookup primitive implemented by every injector. Returns [notFound] when
  /// the token cannot be resolved.
  Object? getOrNotFound(Object token, Object? notFound, {bool self = false, bool skipSelf = false, bool host = false});

  static const Injector nullInjector = _NullInjector();

  /// Creates a standalone environment injector.
  static EnvironmentInjector create({required List<Object> providers, Injector? parent, String? name}) =>
      EnvironmentInjector(providers, parent ?? nullInjector, name: name);
}

class _NullInjector extends Injector {
  const _NullInjector();

  @override
  Object? getOrNotFound(Object token, Object? notFound,
          {bool self = false, bool skipSelf = false, bool host = false}) =>
      notFound;
}

/// Injectable handle to register teardown logic (Angular's `DestroyRef`).
/// Provided by every node injector (the component/directive's view) and by
/// environment injectors.
abstract class DestroyRef {
  /// Registers [callback]; returns a function that unregisters it. Throws
  /// when the injector or view was already [destroyed].
  void Function() onDestroy(void Function() callback);
  bool get destroyed;
}

/// Something that can be torn down when its injector is destroyed.
abstract class OnDestroy {
  void ngOnDestroy();
}

class _Record {
  _Record(this.factory, {this.multi});
  final Object? Function()? factory;
  final List<Object? Function()>? multi;
  Object? value = _notYet;
}

const Object _notYet = _Marker('NOT_YET');
const Object _circular = _Marker('CIRCULAR');

class _Marker {
  const _Marker(this.name);
  final String name;
  @override
  String toString() => name;
}

/// Port of Angular's `R3Injector`: a module-level ("environment") injector.
class EnvironmentInjector extends Injector implements DestroyRef {
  /// When [runEnvironmentInitializers] is false the [EnvironmentInitializer]s
  /// run on [resolveInjectorInitializers] instead (applications run them
  /// inside their `NgZone`, which the injector itself provides).
  EnvironmentInjector(List<Object> providers, this.parent,
      {this.name, this.scopes = const {}, bool runEnvironmentInitializers = true}) {
    _records[EnvironmentInjector] = _Record(null)..value = this;
    _records[Injector] = _Record(null)..value = this;
    _records[DestroyRef] = _Record(null)..value = this;
    final initializers = <EnvironmentInitializer>[];
    _processProviders(providers, initializers);
    if (ngDevModeEnabled) {
      final overrides = debugProviderOverrides;
      if (overrides != null) _applyProviderOverrides(overrides);
    }
    _initializers = initializers;
    if (runEnvironmentInitializers) resolveInjectorInitializers();
  }

  List<EnvironmentInitializer>? _initializers;

  /// Runs the [EnvironmentInitializer]s once (Angular's
  /// `R3Injector.resolveInjectorInitializers`).
  void resolveInjectorInitializers() {
    final initializers = _initializers;
    if (initializers == null) return;
    _initializers = null;
    final previous = setCurrentInjector(this);
    try {
      for (final init in initializers) {
        init.fn();
      }
    } finally {
      setCurrentInjector(previous);
    }
  }

  final Injector parent;
  final String? name;

  @override
  String? get debugSource => name;

  /// Scopes this injector represents, e.g. {'root'} or {'platform'}.
  final Set<String> scopes;
  final Map<Object, _Record> _records = {};
  final List<void Function()> _onDestroy = [];
  final List<OnDestroy> _destroyables = [];
  bool _destroyed = false;

  @override
  bool get destroyed => _destroyed;

  void _processProviders(List<Object> providers, List<EnvironmentInitializer> inits) {
    for (final p in providers) {
      if (p is List) {
        _processProviders(p.cast<Object>(), inits);
      } else if (p is EnvironmentProviders) {
        _processProviders(p.providers, inits);
      } else if (p is EnvironmentInitializer) {
        inits.add(p);
      } else if (p is Provider) {
        _addProvider(p);
        if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) _debugProviderConfigured(p);
      } else if (p is InjectableDef) {
        _records[p.token] = _Record(p.factory);
        if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) _debugProviderConfigured(p);
      } else if (p is Type) {
        // A class provider written as the class (Angular's `TypeProvider`):
        // the class must be an @Injectable whose generated definition is
        // registered (generated code registers the injectables reachable
        // from a component before creating it).
        final def = injectableRegistry[p];
        if (def == null) {
          throw ArgumentError('Invalid provider: $p is not an @Injectable class with a registered definition '
              '(provide its generated `${p}NgInjectable` instead).');
        }
        _records[p] = _Record(def.factory);
        if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) _debugProviderConfigured(def);
      } else {
        throw ArgumentError('Invalid provider: $p');
      }
    }
  }

  /// Replaces the providers of this injector whose token is overridden
  /// (TestBed's `overrideProvider` reaching component and directive
  /// providers, as Angular patches their definitions).
  void _applyProviderOverrides(Map<Object, Provider> overrides) {
    for (final entry in overrides.entries) {
      final existing = _records[entry.key];
      // Records without a factory are the injector's own (Injector,
      // EnvironmentInjector, DestroyRef).
      if (existing == null || (existing.factory == null && existing.multi == null)) continue;
      _records.remove(entry.key);
      _addProvider(entry.value);
    }
  }

  void _debugProviderConfigured(Object provider) => di_profiler.runInInjectorProfilerContext<void>(
      this, null, () => di_profiler.emitProviderConfiguredEvent(provider));

  void _addProvider(Provider p) {
    final factory = providerFactory(p);
    if (p.multi) {
      final existing = _records[p.provide];
      if (existing != null && existing.multi == null) {
        throw StateError('NG0209: Mixed multi-provider for ${p.provide}');
      }
      final rec = existing ?? _Record(null, multi: []);
      rec.multi!.add(factory);
      _records[p.provide] = rec;
    } else {
      _records[p.provide] = _Record(factory);
    }
  }

  @override
  void Function() onDestroy(void Function() callback) {
    if (_destroyed) throw StateError('NG0205: Injector has already been destroyed.');
    _onDestroy.add(callback);
    return () => _onDestroy.remove(callback);
  }

  @override
  Object? getOrNotFound(Object token, Object? notFound, {bool self = false, bool skipSelf = false, bool host = false}) {
    if (_destroyed) throw StateError('NG0205: Injector has already been destroyed.');
    if (!skipSelf) {
      var record = _records[token];
      if (record == null && _injectableInThisScope(token)) {
        record = _records[token] = _Record(_rootFactory(token));
        if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) {
          _debugProviderConfigured(injectableRegistry[token] ?? token);
        }
      }
      if (record != null) {
        final previous = setCurrentInjector(this);
        try {
          return _hydrate(token, record);
        } finally {
          setCurrentInjector(previous);
        }
      }
    }
    if (self) return notFound;
    return parent.getOrNotFound(token, notFound);
  }

  bool _injectableInThisScope(Object token) {
    if (token is InjectionToken && token.factory != null) {
      return token.providedIn == 'any' || scopes.contains(token.providedIn);
    }
    final def = injectableRegistry[token];
    if (def == null) return false;
    return def.providedIn == 'any' || scopes.contains(def.providedIn);
  }

  Object? Function() _rootFactory(Object token) {
    if (token is InjectionToken && token.factory != null) return token.factory!;
    return injectableRegistry[token]!.factory;
  }

  Object? _hydrate(Object token, _Record record) {
    final v = record.value;
    if (identical(v, _circular)) throw CyclicDependencyError(token);
    if (!identical(v, _notYet)) return v;
    record.value = _circular;
    try {
      final Object? created;
      if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) {
        created = _debugCreate(token, record);
      } else if (record.multi != null) {
        created = [for (final f in record.multi!) f()];
      } else {
        created = record.factory!();
      }
      record.value = created;
      if (created is OnDestroy) _destroyables.add(created);
      return created;
    } catch (e) {
      record.value = _notYet;
      if (e is NullInjectorError && e._place == null) {
        throw NullInjectorError(e.token, path: [token, ...e.path], source: name ?? e.source);
      }
      if (e is CyclicDependencyError) {
        throw CyclicDependencyError(e.token, path: [token, ...e.path], source: name ?? e.source);
      }
      rethrow;
    }
  }

  // Dev mode with an injector profiler: emits the creation events in the
  // (injector, token) profiler context (Angular's R3Injector.hydrate).
  Object? _debugCreate(Object token, _Record record) {
    final prev = di_profiler.setInjectorProfilerContext(di_profiler.InjectorProfilerContext(this, token));
    try {
      di_profiler.emitInjectorToCreateInstanceEvent(token);
      final multi = record.multi;
      final created = multi != null ? [for (final f in multi) f()] : record.factory!();
      di_profiler.emitInstanceCreatedByInjectorEvent(created);
      return created;
    } finally {
      di_profiler.setInjectorProfilerContext(prev);
    }
  }

  /// Runs [fn] in this injector's injection context.
  R runInContext<R>(R Function() fn) {
    final previous = setCurrentInjector(this);
    try {
      return fn();
    } finally {
      setCurrentInjector(previous);
    }
  }

  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    // Port of R3Injector.destroy: hooks may unregister themselves (or others)
    // while running, so they run from snapshots.
    try {
      for (final d in List.of(_destroyables)) {
        d.ngOnDestroy();
      }
      final hooks = List.of(_onDestroy);
      _onDestroy.clear();
      for (final cb in hooks) {
        cb();
      }
    } finally {
      _destroyables.clear();
      _onDestroy.clear();
      _records.clear();
    }
  }
}

// ---------------------------------------------------------------------------
// inject()
// ---------------------------------------------------------------------------

Injector? _currentInjector;

/// Sets the current injection context, returning the previous one.
Injector? setCurrentInjector(Injector? injector) {
  final prev = _currentInjector;
  _currentInjector = injector;
  return prev;
}

Injector? getCurrentInjector() => _currentInjector;

/// Injects a token from the currently active injector. Usable in field
/// initializers and constructors of components, directives, pipes and
/// services, and inside [runInInjectionContext].
T inject<T>(Object token, {bool optional = false, bool self = false, bool skipSelf = false, bool host = false}) {
  final injector = _currentInjector;
  if (injector == null) {
    throw StateError('NG0203: inject() must be called from an injection context '
        'such as a constructor, a factory function, a field initializer, or a '
        'function used with `runInInjectionContext`.');
  }
  final value = injector.get<T>(token, optional: optional, self: self, skipSelf: skipSelf, host: host);
  if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) {
    di_profiler.emitInjectEvent(
        token, value, di_profiler.InjectFlags(optional: optional, self: self, skipSelf: skipSelf, host: host));
  }
  return value;
}

R runInInjectionContext<R>(Injector injector, R Function() fn) {
  if (injector is EnvironmentInjector && injector._destroyed) {
    throw StateError('NG0205: Injector has already been destroyed.');
  }
  final prev = setCurrentInjector(injector);
  try {
    return fn();
  } finally {
    setCurrentInjector(prev);
  }
}

void assertInInjectionContext(Function debugFn) {
  if (_currentInjector == null) {
    throw StateError('NG0203: $debugFn can only be used within an injection context.');
  }
}
