// Port of angular/packages/core/src/render3/di_setup.ts (`providersResolver`,
// `resolveProvider`, multi provider factories) and of the provider part of
// `ɵɵProvidersFeature` / `initializeDirectives` (view/directives.ts).
//
// Angular resolves the `providers` / `viewProviders` of the directives
// matched on an element once per template (first create pass) into the
// TView data, and keeps per-LView factory slots that are replaced by the
// instances on first injection. ngx does the same with a [NodeProviders]
// table built once per element site (a lazily initialized static of the
// generated view, or cached per component definition) and a value array in
// each `NodeInjector`.
import 'injector.dart';

/// One provider slot of an element (Angular's `NodeInjectorFactory`).
final class NodeProviderRecord {
  NodeProviderRecord._single(this.factory, {required this.isViewProvider, required bool destroyHook})
      : multi = null,
        multiDestroyHooks = null,
        _destroyHook = destroyHook;

  NodeProviderRecord._multi(Object? Function() first, {required this.isViewProvider, required bool destroyHook})
      : factory = null,
        multi = [first],
        multiDestroyHooks = [destroyHook],
        _destroyHook = false;

  /// Factory of a single provider.
  final Object? Function()? factory;

  /// Factories of a multi provider, in resolution order.
  final List<Object? Function()>? multi;

  /// For [multi]: whether the instance created by the factory at the same
  /// index gets its `ngOnDestroy` called (class / type providers).
  final List<bool>? multiDestroyHooks;

  final bool _destroyHook;

  /// Whether an instance created by [factory] gets its `ngOnDestroy` called
  /// when the element is destroyed (Angular's `registerDestroyHooksIfSupported`:
  /// class and type providers only).
  bool get destroyHook => _destroyHook;

  /// Whether the provider was declared in a component's `viewProviders`.
  /// Its factory can see the view providers of the element (Angular's
  /// `NodeInjectorFactory.canSeeViewProviders`).
  final bool isViewProvider;

  /// For a multi provider of the providers block: how many of the first
  /// [multi] factories come from the component (Angular's
  /// `componentProviders`).
  int componentProviders = 0;

  /// For a multi provider of the view providers block: index of the multi
  /// provider of the providers block with the same token, or -1. The value
  /// seen from the component's view is the component's providers, then the
  /// view providers, then the providers of the other directives (Angular's
  /// `multiViewProvidersFactoryResolver`).
  int providerIndex = -1;
}

/// A provider of a component that `@Host()` lookups from its view find too,
/// as they find its `viewProviders`: AngularDart's view providers of a token
/// that is also in `providers`.
final class HostVisibleProvider {
  const HostVisibleProvider(this.token, this.provider);
  final Object token;
  final Object provider;
}

/// The resolved `viewProviders` and `providers` of the component and
/// directives of an element (Angular's provider block of a `TNode`: the
/// view providers first, then the providers).
final class NodeProviders {
  NodeProviders._();

  /// Resolves the providers of an element: the component's [viewProviders]
  /// and [componentProviders], then the providers of each directive in
  /// matching order ([directiveProviders]). When several providers have the
  /// same token, the last one wins; multi providers are merged.
  factory NodeProviders.resolve({
    List<Object>? viewProviders,
    List<Object>? componentProviders,
    List<List<Object>?> hostDirectiveProviders = const [],
    List<List<Object>?> directiveProviders = const [],
  }) {
    final table = NodeProviders._();
    if (!const bool.fromEnvironment('ngx.prod')) {
      table._debugDirectives = (host: hostDirectiveProviders, others: directiveProviders);
    }
    // viewProviders first: they have priority over providers (see
    // `initializeDirectives`).
    if (viewProviders != null) table._resolve(viewProviders, isComponent: true, isViewProvider: true);
    // The component overrides the directives it hosts, which come before it.
    for (final p in hostDirectiveProviders) {
      if (p != null) table._resolve(p, isComponent: false, isViewProvider: false);
    }
    if (componentProviders != null) table._resolve(componentProviders, isComponent: true, isViewProvider: false);
    for (final p in directiveProviders) {
      if (p != null) table._resolve(p, isComponent: false, isViewProvider: false);
    }
    return table;
  }

  /// The providers of the directives of the element (dev mode).
  ({List<List<Object>?> host, List<List<Object>?> others})? _debugDirectives;

  /// The providers of the same element with another component (dev mode): see
  /// TestBed's `overrideComponent`.
  NodeProviders debugWithComponent({List<Object>? viewProviders, List<Object>? providers}) => NodeProviders.resolve(
        viewProviders: viewProviders,
        componentProviders: providers,
        hostDirectiveProviders: _debugDirectives?.host ?? const [],
        directiveProviders: _debugDirectives?.others ?? const [],
      );

  /// Tokens of the slots: `[0, viewProvidersCount)` are view providers.
  final List<Object> tokens = [];
  final List<NodeProviderRecord> records = [];

  /// Number of slots holding view providers.
  int viewProvidersCount = 0;

  /// The providers as declared (flattened), with whether each one is a view
  /// provider. Read by the dev-mode injector profiler.
  final List<(Object provider, bool isViewProvider)> declared = [];

  /// Whether any provider is a class, whose instance may have an
  /// `ngOnDestroy`.
  bool hasDestroyHooks = false;

  int get length => tokens.length;
  bool get isEmpty => tokens.isEmpty;

  /// Index of the slot providing [token] in `[start, end)`, or -1.
  int indexOf(Object token, int start, int end) {
    final t = tokens;
    for (var i = start; i < end; i++) {
      if (t[i] == token) return i;
    }
    return -1;
  }

  /// The tokens of the [HostVisibleProvider]s, if any.
  Set<Object>? hostTokens;

  void _resolve(Object provider, {required bool isComponent, required bool isViewProvider}) {
    if (provider is HostVisibleProvider) {
      (hostTokens ??= {}).add(provider.token);
      _resolve(provider.provider, isComponent: isComponent, isViewProvider: isViewProvider);
      return;
    }
    if (provider is List) {
      for (final Object? p in provider) {
        if (p != null) _resolve(p, isComponent: isComponent, isViewProvider: isViewProvider);
      }
      return;
    }
    final Object token;
    final Object? Function() factory;
    final bool multi;
    final bool destroyHook;
    switch (provider) {
      case ValueProvider(:final provide, :final useValue, multi: final m):
        token = provide;
        factory = () => useValue;
        multi = m;
        destroyHook = false;
      case FactoryProvider(:final provide, :final useFactory, multi: final m):
        token = provide;
        factory = useFactory;
        multi = m;
        destroyHook = false;
      case ClassProvider(:final provide, :final useClass, multi: final m):
        token = provide;
        factory = useClass;
        multi = m;
        destroyHook = true;
      case ExistingProvider(:final provide, :final useExisting, multi: final m):
        token = provide;
        // Resolved from the element (`ɵɵdirectiveInject`): the alias can be
        // a directive or a provider of the same element.
        factory = existingFactory(useExisting, multi: m);
        multi = m;
        destroyHook = false;
      case InjectableDef(token: final t, factory: final f):
        // A type provider (`providers: [Service]`).
        token = t;
        factory = f;
        multi = false;
        destroyHook = true;
      case Type():
        // A type provider written as the class: its generated definition
        // (registered before the component is created), as in
        // EnvironmentInjector.
        final def = injectableRegistry[provider];
        if (def == null) {
          throw ArgumentError('Invalid provider for an element injector: $provider is not an @Injectable class with '
              'a registered definition (provide its generated `${provider}NgInjectable` instead).');
        }
        token = provider;
        factory = def.factory;
        multi = false;
        destroyHook = true;
      case EnvironmentProviders():
      case EnvironmentInitializer():
        throw ArgumentError('NG0207: Environment providers (${provider.runtimeType}) cannot be used in the providers '
            'of a component or directive.');
      default:
        throw ArgumentError('Invalid provider for an element injector: $provider. Expected a Provider, an '
            '@Injectable definition or a list of them.');
    }
    declared.add((provider, isViewProvider));
    if (destroyHook) hasDestroyHooks = true;

    const begin = 0;
    final end = tokens.length;
    final viewCount = viewProvidersCount;
    if (!multi) {
      final record = NodeProviderRecord._single(factory, isViewProvider: isViewProvider, destroyHook: destroyHook);
      final existing = indexOf(token, isViewProvider ? begin : begin + viewCount, end);
      if (existing == -1) {
        _push(token, record, isViewProvider);
      } else {
        records[existing] = record;
      }
      return;
    }

    // Multi providers: one aggregating slot in the view providers block and
    // one in the providers block, linked together (see `resolveProvider`).
    final providersIndex = indexOf(token, begin + viewCount, end);
    final viewProvidersIndex = indexOf(token, begin, begin + viewCount);
    final providersExist = providersIndex >= 0;
    final viewProvidersExist = viewProvidersIndex >= 0;
    if ((isViewProvider && !viewProvidersExist) || (!isViewProvider && !providersExist)) {
      final record = NodeProviderRecord._multi(factory, isViewProvider: isViewProvider, destroyHook: destroyHook);
      if (isComponent && !isViewProvider) record.componentProviders++;
      if (!isViewProvider && viewProvidersExist) records[viewProvidersIndex].providerIndex = tokens.length;
      _push(token, record, isViewProvider);
    } else {
      final record = records[isViewProvider ? viewProvidersIndex : providersIndex];
      final factories = record.multi;
      if (factories == null) {
        throw StateError('NG0209: Mixed multi-provider for $token.');
      }
      factories.add(factory);
      record.multiDestroyHooks!.add(destroyHook);
      if (!isViewProvider && isComponent) record.componentProviders++;
    }
  }

  void _push(Object token, NodeProviderRecord record, bool isViewProvider) {
    if (isViewProvider) {
      // View providers are all resolved before any provider (they come
      // first in `NodeProviders.resolve`), so appending keeps them in the
      // first block.
      assert(tokens.length == viewProvidersCount, 'view providers must be resolved first');
      viewProvidersCount++;
    }
    tokens.add(token);
    records.add(record);
  }
}
