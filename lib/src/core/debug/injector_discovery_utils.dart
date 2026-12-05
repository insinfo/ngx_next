// Port of angular/packages/core/src/render3/util/injector_discovery_utils.ts.
//
// Relies on the data collected by the framework injector profiler
// (framework_injector_profiler.dart), installed in dev mode by
// `publishDefaultGlobalUtils` (or explicitly with
// `setupFrameworkInjectorProfiler`).
import '../di/chained_injector.dart';
import '../di/injector.dart';
import '../render/renderer.dart';
import '../view/control_flow.dart' show ViewContainerRef;
import '../view/view.dart';
import 'framework_injector_profiler.dart';
import 'injector_profiler.dart';

/// Tokens every element injector provides (Angular's special providers).
const List<Object> specialProviderTokens = [
  ElementRef,
  ViewContainerRef,
  ChangeDetectorRef,
  Renderer,
  DestroyRef,
  Injector,
];

/// Metadata of an injector (Angular's `ɵgetInjectorMetadata`).
class InjectorMetadata {
  const InjectorMetadata(this.type, this.source);

  /// `'element'`, `'environment'` or `'null'`.
  final String type;

  /// The element of an element injector, the name of an environment
  /// injector, null for the null injector.
  final Object? source;
}

/// Returns the metadata of [injector], or null for unsupported injectors.
InjectorMetadata? getInjectorMetadata(Injector injector) {
  if (injector is NodeInjector) return InjectorMetadata('element', injector.element);
  if (injector is EnvironmentInjector) return InjectorMetadata('environment', injector.name);
  if (identical(injector, Injector.nullInjector)) return const InjectorMetadata('null', null);
  return null;
}

/// The injector [injector] delegates to, or null (Angular's
/// `getInjectorParent`).
Injector? getInjectorParent(Injector injector) {
  if (injector is EnvironmentInjector) return injector.parent;
  if (injector is NodeInjector) {
    // The root of a component created with an environment injector is a
    // ChainedInjector: continue with its module side (Angular's
    // getModuleInjectorOfNodeInjector).
    final parent = injector.parent;
    return parent is ChainedInjector ? parent.parentInjector : parent;
  }
  if (injector is ChainedInjector) return injector.parentInjector;
  if (injector is EmbeddedViewInjector) return injector.declarationInjector;
  return null;
}

/// Returns [injector] followed by every injector a lookup may reach, ending
/// with the null injector (Angular's `ɵgetInjectorResolutionPath`).
List<Injector> getInjectorResolutionPath(Injector injector) {
  final path = <Injector>[injector];
  var current = injector;
  while (true) {
    final parent = getInjectorParent(current);
    if (parent == null) break;
    // Embedded view injectors are lookup helpers, not part of the tree.
    if (parent is! EmbeddedViewInjector) path.add(parent);
    current = parent;
  }
  return path;
}

/// Returns the providers configured in [injector] (Angular's
/// `ɵgetInjectorProviders`).
List<ProviderRecord> getInjectorProviders(Injector injector) {
  final data = getFrameworkDIDebugData();
  if (injector is NodeInjector) {
    final local = injector.debugLocalInjector;
    final records = local == null ? const <ProviderRecord>[] : (data.resolverToProviders[local] ?? const []);
    final viewTokens = <Object>{};
    final cmp = injector.componentRef;
    final viewProviders = cmp?.def.viewProviders?.call();
    if (viewProviders != null) {
      for (final p in flattenProviders(viewProviders)) {
        viewTokens.add(providerToken(p));
      }
    }
    return [
      for (final r in records)
        ProviderRecord(
            token: r.token,
            provider: r.provider,
            isViewProvider: viewTokens.contains(r.token),
            importPath: cmp == null ? null : [cmp.def.type]),
      for (final t in specialProviderTokens) ProviderRecord(token: t, provider: t),
    ];
  }
  if (injector is EnvironmentInjector) {
    return List<ProviderRecord>.of(data.resolverToProviders[injector] ?? const []);
  }
  if (identical(injector, Injector.nullInjector)) return const [];
  throw ArgumentError('getInjectorProviders only supports NodeInjector and EnvironmentInjector');
}

/// The dependencies an instance created by [injector] for [token] injected
/// (Angular's `ɵgetDependenciesFromInjectable`), or null when [injector]
/// did not create one.
({Object instance, List<InjectedService> dependencies})? getDependenciesFromInjectable(
    Injector injector, Object token) {
  final instance = injector.get<Object?>(token, self: true, optional: true);
  if (instance == null) {
    throw StateError('Unable to determine instance of $token in given injector');
  }
  final raw = getFrameworkDIDebugData().resolverToTokenToDependencies[injector]?[token] ?? const [];
  final resolutionPath = getInjectorResolutionPath(injector);
  final dependencies = <InjectedService>[];
  for (final dep in raw) {
    final flags = dep.flags ?? const InjectFlags();
    final formatted = InjectedService(token: dep.token, value: dep.value, flags: flags);
    for (var i = 0; i < resolutionPath.length; i++) {
      final candidate = resolutionPath[i];
      if (i == 0 && flags.skipSelf) continue;
      if (flags.host && candidate is EnvironmentInjector) break;
      final depToken = dep.token;
      Object? found;
      if (depToken != null) {
        try {
          found = candidate.get<Object?>(depToken, self: true, optional: true);
        } catch (_) {
          found = null;
        }
      }
      if (found != null) {
        if (flags.host) {
          final first = resolutionPath.first.get<Object?>(depToken!,
              optional: true, self: flags.self, skipSelf: flags.skipSelf, host: true);
          if (first != null) formatted.providedIn = candidate;
          break;
        }
        formatted.providedIn = candidate;
        break;
      }
      if (i == 0 && flags.self) break;
    }
    dependencies.add(formatted);
  }
  return (instance: instance, dependencies: dependencies);
}
