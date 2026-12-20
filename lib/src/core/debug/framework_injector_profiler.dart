// Port of angular/packages/core/src/render3/debug/framework_injector_profiler.ts.
//
// Collects, in dev mode, which dependencies each instance injected, which
// providers each injector configured and which effects were created in each
// injector. Used by `getDependenciesFromInjectable`, `getInjectorProviders`
// and `getSignalGraph` (and therefore by DevTools).
//
// Angular keys NodeInjector data by LView/TNode because its NodeInjectors are
// throwaway wrappers; ngx NodeInjectors are long-lived objects, so they key
// the tables directly. Tables are Expandos, so destroyed injectors are
// garbage collected with their data.
import '../di/injector.dart';
import '../signals/effect.dart' show EffectNodeDebug;
import '../signals/primitives/graph.dart' show ReactiveNode, ReactiveNodeKind, setPostProducerCreatedFn;
import 'injector_profiler.dart';

/// DI debug data (Angular's `DIDebugData`).
class DIDebugData {
  Expando<Map<Object, List<InjectedService>>> resolverToTokenToDependencies =
      Expando<Map<Object, List<InjectedService>>>('ngxDiDeps');
  Expando<List<ProviderRecord>> resolverToProviders = Expando<List<ProviderRecord>>('ngxDiProviders');
  Expando<List<ReactiveNode>> resolverToEffects = Expando<List<ReactiveNode>>('ngxDiEffects');
  Expando<Type> standaloneInjectorToComponent = Expando<Type>('ngxDiStandalone');

  void reset() {
    resolverToTokenToDependencies = Expando<Map<Object, List<InjectedService>>>('ngxDiDeps');
    resolverToProviders = Expando<List<ProviderRecord>>('ngxDiProviders');
    resolverToEffects = Expando<List<ReactiveNode>>('ngxDiEffects');
    standaloneInjectorToComponent = Expando<Type>('ngxDiStandalone');
  }
}

final DIDebugData _data = DIDebugData();

DIDebugData getFrameworkDIDebugData() => _data;

bool _installed = false;
void Function()? _removeProfiler;

/// Installs the framework injector profiler (Angular's
/// `setupFrameworkInjectorProfiler`). Idempotent.
void setupFrameworkInjectorProfiler() {
  if (_installed) return;
  _installed = true;
  _data.reset();
  _removeProfiler = setInjectorProfiler(_handleEvent);
  // Effects are created by the signals library, which does not know about
  // DI: attribute them to the injector of the current injection context.
  final previous = setPostProducerCreatedFn(null);
  setPostProducerCreatedFn((node) {
    previous?.call(node);
    if (node.kind == ReactiveNodeKind.effect) {
      final injector = getCurrentInjector();
      if (injector != null) {
        runInInjectorProfilerContext<void>(injector, null, () => emitEffectCreatedEvent(node));
      }
    }
  });
}

/// Removes the framework injector profiler (used by tests).
void teardownFrameworkInjectorProfiler() {
  _removeProfiler?.call();
  _removeProfiler = null;
  _installed = false;
}

void _handleEvent(InjectorProfilerEvent event) {
  switch (event) {
    case InjectedServiceEvent(:final context, :final service):
      _handleInject(context, service);
    case InjectorCreatedInstanceEvent():
      // ngx has no NgModules: standalone component injectors are not
      // created (component providers live in the element injector), so
      // there is nothing to map here.
      break;
    case ProviderConfiguredEvent(:final context, :final providerRecord):
      final injector = context.injector;
      if (injector == null) return;
      (_data.resolverToProviders[injector] ??= <ProviderRecord>[]).add(providerRecord);
    case EffectCreatedEvent(:final context, :final effect):
      _trackEffect(context.injector, effect);
    case AfterRenderEffectPhaseCreatedEvent(:final context, :final effectPhase):
      // Listed with the effects of the injector (Angular does the same).
      _trackEffect(context.injector, effectPhase);
    case InjectorToCreateInstanceEvent():
      break;
  }
}

// Port of `handleEffectCreatedEvent`: the effect is forgotten when it is
// destroyed.
void _trackEffect(Injector? injector, Object effect) {
  if (injector == null || effect is! ReactiveNode) return;
  final tracked = _data.resolverToEffects[injector] ??= <ReactiveNode>[];
  tracked.add(effect);
  if (effect case final EffectNodeDebug node) node.addDestroyFn(() => tracked.remove(effect));
}

void _handleInject(InjectorProfilerContext context, InjectedService service) {
  final injector = context.injector;
  final token = context.token;
  if (injector == null || token == null) return;
  final byToken = _data.resolverToTokenToDependencies[injector] ??= <Object, List<InjectedService>>{};
  (byToken[token] ??= <InjectedService>[]).add(InjectedService(
    token: service.token,
    value: service.value,
    flags: service.flags,
    injectedIn: injector,
  ));
}
