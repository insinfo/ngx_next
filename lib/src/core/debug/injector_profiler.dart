// Port of angular/packages/core/src/render3/debug/injector_profiler.ts.
//
// The DI runtime emits these events only when `ngDevModeEnabled` is true and
// a profiler is installed ([injectorProfilerEnabled]), so release builds do
// not contain any of it.
import '../di/injector.dart';

/// Kind of an injector profiler event (Angular's `InjectorProfilerEventType`).
enum InjectorProfilerEventType {
  /// A token was injected (`inject()`).
  inject,

  /// An injector created an instance.
  instanceCreatedByInjector,

  /// An injector configured a provider.
  providerConfigured,

  /// An effect was created.
  effectCreated,

  /// An after-render effect phase was created.
  afterRenderEffectPhaseCreated,

  /// An injector is about to create an instance of a token.
  injectorToCreateInstanceEvent,
}

/// The injector and the token being constructed when an event fires
/// (Angular's `InjectorProfilerContext`).
class InjectorProfilerContext {
  const InjectorProfilerContext(this.injector, this.token);

  /// The injector the event is about (a `NodeInjector` for directives).
  final Injector? injector;

  /// The token whose instance is being created, if any.
  final Object? token;
}

/// Injection options of an `inject()` call (Angular's `InjectOptions`).
class InjectFlags {
  const InjectFlags({this.optional = false, this.self = false, this.skipSelf = false, this.host = false});
  final bool optional;
  final bool self;
  final bool skipSelf;
  final bool host;

  Map<String, Object?> toJson() => {'optional': optional, 'self': self, 'skipSelf': skipSelf, 'host': host};
}

/// A dependency injected into an instance (Angular's `InjectedService`).
class InjectedService {
  InjectedService({this.token, required this.value, this.flags, this.providedIn, this.injectedIn});

  /// The injected token.
  final Object? token;

  /// The injected value.
  final Object? value;

  /// Options used to inject the token.
  final InjectFlags? flags;

  /// The injector that provided the value (filled by
  /// `getDependenciesFromInjectable`).
  Injector? providedIn;

  /// The node injector of the instance the dependency was injected into.
  final Injector? injectedIn;
}

/// A provider configured in an injector (Angular's `ProviderRecord`).
class ProviderRecord {
  ProviderRecord({required this.token, required this.provider, this.isViewProvider = false, this.importPath});

  /// The token the provider provides.
  final Object token;

  /// The provider: a `Provider`, an `InjectableDef`, or a `Type` for
  /// directives/components and framework tokens.
  final Object provider;

  /// Whether it is a `viewProviders` entry of a component.
  bool isViewProvider;

  /// Path of containers that imported the provider. ngx has no NgModules, so
  /// this is only ever the standalone component for component providers.
  List<Object>? importPath;
}

/// Base class of injector profiler events.
sealed class InjectorProfilerEvent {
  const InjectorProfilerEvent(this.context);
  final InjectorProfilerContext context;
  InjectorProfilerEventType get type;
}

class InjectedServiceEvent extends InjectorProfilerEvent {
  const InjectedServiceEvent(super.context, this.service);
  final InjectedService service;
  @override
  InjectorProfilerEventType get type => InjectorProfilerEventType.inject;
}

class InjectorToCreateInstanceEvent extends InjectorProfilerEvent {
  const InjectorToCreateInstanceEvent(super.context, this.token);
  final Object token;
  @override
  InjectorProfilerEventType get type => InjectorProfilerEventType.injectorToCreateInstanceEvent;
}

class InjectorCreatedInstanceEvent extends InjectorProfilerEvent {
  const InjectorCreatedInstanceEvent(super.context, this.instance);
  final Object? instance;
  @override
  InjectorProfilerEventType get type => InjectorProfilerEventType.instanceCreatedByInjector;
}

class ProviderConfiguredEvent extends InjectorProfilerEvent {
  const ProviderConfiguredEvent(super.context, this.providerRecord);
  final ProviderRecord providerRecord;
  @override
  InjectorProfilerEventType get type => InjectorProfilerEventType.providerConfigured;
}

class EffectCreatedEvent extends InjectorProfilerEvent {
  const EffectCreatedEvent(super.context, this.effect);

  /// The effect's reactive node.
  final Object effect;
  @override
  InjectorProfilerEventType get type => InjectorProfilerEventType.effectCreated;
}

class AfterRenderEffectPhaseCreatedEvent extends InjectorProfilerEvent {
  const AfterRenderEffectPhaseCreatedEvent(super.context, this.effectPhase);

  /// The reactive node of the phase.
  final Object effectPhase;
  @override
  InjectorProfilerEventType get type => InjectorProfilerEventType.afterRenderEffectPhaseCreated;
}

typedef InjectorProfiler = void Function(InjectorProfilerEvent event);

InjectorProfilerContext _context = const InjectorProfilerContext(null, null);

/// The current profiler context.
InjectorProfilerContext getInjectorProfilerContext() => _context;

/// Sets the profiler context, returning the previous one.
InjectorProfilerContext setInjectorProfilerContext(InjectorProfilerContext context) {
  final previous = _context;
  _context = context;
  return previous;
}

final List<InjectorProfiler> _callbacks = <InjectorProfiler>[];
bool _enabled = false;

/// Whether an injector profiler is installed. Read by the DI runtime (behind
/// `ngDevModeEnabled`) before emitting events.
bool get injectorProfilerEnabled => _enabled;

/// Installs an injector profiler, or removes all of them with null
/// (Angular's `setInjectorProfiler`). Returns a remover.
void Function() setInjectorProfiler(InjectorProfiler? profiler) {
  if (profiler != null) {
    if (!_callbacks.contains(profiler)) _callbacks.add(profiler);
    _enabled = true;
    return () {
      _callbacks.remove(profiler);
      _enabled = _callbacks.isNotEmpty;
    };
  }
  _callbacks.clear();
  _enabled = false;
  return () {};
}

void injectorProfiler(InjectorProfilerEvent event) {
  for (var i = 0; i < _callbacks.length; i++) {
    _callbacks[i](event);
  }
}

/// Emits a [ProviderConfiguredEvent] for [provider] in the current context.
void emitProviderConfiguredEvent(Object provider, {bool isViewProvider = false, Object? token}) {
  final t = token ?? providerToken(provider);
  injectorProfiler(ProviderConfiguredEvent(
      _context, ProviderRecord(token: t, provider: provider, isViewProvider: isViewProvider)));
}

/// The token provided by [provider].
Object providerToken(Object provider) => switch (provider) {
      Provider(:final provide) => provide,
      InjectableDef(:final token) => token,
      _ => provider,
    };

void emitInjectorToCreateInstanceEvent(Object token) =>
    injectorProfiler(InjectorToCreateInstanceEvent(_context, token));

void emitInstanceCreatedByInjectorEvent(Object? instance) =>
    injectorProfiler(InjectorCreatedInstanceEvent(_context, instance));

void emitInjectEvent(Object token, Object? value, InjectFlags flags) =>
    injectorProfiler(InjectedServiceEvent(_context, InjectedService(token: token, value: value, flags: flags)));

void emitEffectCreatedEvent(Object effect) => injectorProfiler(EffectCreatedEvent(_context, effect));

void emitAfterRenderEffectPhaseCreatedEvent(Object effectPhase) =>
    injectorProfiler(AfterRenderEffectPhaseCreatedEvent(_context, effectPhase));

/// Runs [callback] with ([injector], [token]) as the profiler context
/// (Angular's `runInInjectorProfilerContext`).
R runInInjectorProfilerContext<R>(Injector injector, Object? token, R Function() callback) {
  final prev = setInjectorProfilerContext(InjectorProfilerContext(injector, token));
  try {
    return callback();
  } finally {
    setInjectorProfilerContext(prev);
  }
}

/// Creates the instance of [token] in an element injector, between the
/// events of its creation.
R debugCreateInstance<R>(Injector injector, Object token, R Function() create) =>
    runInInjectorProfilerContext(injector, token, () {
      emitInjectorToCreateInstanceEvent(token);
      final instance = create();
      emitInstanceCreatedByInjectorEvent(instance);
      return instance;
    });
