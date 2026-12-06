// AngularDart dependency injection API, ported from ngdart 8.0.0-dev.4
// (lib/src/meta/di_providers.dart, di_tokens.dart, di_modules.dart,
// lib/src/di/injector.dart) on top of the ngx_next injectors.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// AngularDart providers name classes (`ClassProvider(Foo)`) and functions
// (`FactoryProvider(Foo, createFoo)`) whose dependencies its compiler reads
// from their signatures. The ngx compiler does the same for the providers of
// AngularDart-dialect components, directives and `@GenerateInjector`s: it
// registers a factory per class and function it finds in them
// ([registerClassFactory] / [registerFunctionFactory], called from the
// generated `ngxInit`), and [compatProviders] turns the provider objects into
// ngx_next providers using those factories.
library;

import '../../core/di/injector.dart' as core;
import '../../core/metadata.dart' show Host, Optional, Self, SkipSelf;

/// Default of [Provider.useValue] when no value is provided.
const Object noValueProvided = '__noValueProvided__';

/// A token for dependency injection that is not a class (ngdart
/// `OpaqueToken`). Two tokens are the same when they are identical (const
/// canonicalization: same type argument and name). It is an ngx_next
/// [core.InjectionToken], usable by Angular-dialect code as is.
class OpaqueToken<T extends Object> extends core.InjectionToken<T> {
  const OpaqueToken([String uniqueName = '']) : super(uniqueName);

  @override
  String toString() => "OpaqueToken<$T>('$description')";
}

/// A token whose providers are all collected into a `List<T>`: every
/// AngularDart provider of it is a multi provider (in ngx_next terms, an
/// `InjectionToken<List<T>>` whose providers are `multi: true`).
class MultiToken<T extends Object> extends OpaqueToken<List<T>> {
  const MultiToken([super.uniqueName]);

  @override
  String toString() => "MultiToken<$T>('$description')";

  /// The value of this token as a `List<T>` (ngx_next injectors collect
  /// multi providers into a `List<Object?>`).
  List<T>? _cast(Object? value) => value == null ? null : (value is List<T> ? value : (value as List).cast<T>());
}

/// The value [value] injected for [token] typed as AngularDart expects: the
/// `List<T>` of a [MultiToken] (generated code calls it for the
/// `@Inject(token)` dependencies of the AngularDart dialect).
T multiValue<T>(Object token, Object? value) => (token is MultiToken ? token._cast(value) : value) as T;

/// The injector of a `@GenerateInjector` (generated `<name>$Injector`
/// functions): AngularDart [providers] under [parent].
Injector generatedInjector(Object? providers, core.Injector parent) =>
    Injector(core.EnvironmentInjector(compatProviders(providers), parent));

/// Creates a [Provider] (ngdart `provide`).
Provider<T> provide<T extends Object>(
  Object token, {
  Type? useClass,
  Object useValue = noValueProvided,
  Object? useExisting,
  Function? useFactory,
  List<Object>? deps,
}) =>
    Provider<T>(token,
        useClass: useClass, useValue: useValue, useExisting: useExisting, useFactory: useFactory, deps: deps);

/// Describes how to create the value of a token (ngdart `Provider`).
class Provider<T extends Object> {
  const factory Provider(
    Object token, {
    Type? useClass,
    Object useValue,
    Object? useExisting,
    Function? useFactory,
    List<Object>? deps,
  }) = Provider<T>._;

  const Provider._(
    this.token, {
    this.useClass,
    this.useValue = noValueProvided,
    this.useExisting,
    this.useFactory,
    this.deps,
  });

  final Object token;
  final Type? useClass;
  final Object useValue;
  final Object? useExisting;
  final Function? useFactory;
  final List<Object>? deps;
}

/// Provides a class instance (`ClassProvider(Foo)` or `ClassProvider(Foo,
/// useClass: FooImpl)`).
class ClassProvider<T extends Object> extends Provider<T> {
  const factory ClassProvider(Type type, {Type useClass}) = ClassProvider<T>._;
  const factory ClassProvider.forToken(core.InjectionToken<T> token, {Type useClass}) = ClassProvider<T>._;
  const ClassProvider._(super.token, {Type? useClass}) : super._(useClass: useClass ?? token as Type);
}

/// Provides the value of another token.
class ExistingProvider<T extends Object> extends Provider<T> {
  const factory ExistingProvider(Type type, Object useExisting) = ExistingProvider<T>._;
  const factory ExistingProvider.forToken(core.InjectionToken<T> token, Object useExisting) = ExistingProvider<T>._;
  const ExistingProvider._(super.token, Object useExisting) : super._(useExisting: useExisting);
}

/// Provides the result of a function, whose parameters are injected (or
/// given by [deps]).
class FactoryProvider<T extends Object> extends Provider<T> {
  const factory FactoryProvider(Type type, Function useFactory, {List<Object>? deps}) = FactoryProvider<T>._;
  const factory FactoryProvider.forToken(core.InjectionToken<T> token, Function useFactory, {List<Object>? deps}) =
      FactoryProvider<T>._;
  const FactoryProvider._(super.token, Function useFactory, {super.deps}) : super._(useFactory: useFactory);
}

/// Provides a constant value.
class ValueProvider<T extends Object> extends Provider<T> {
  const factory ValueProvider(Type type, T useValue) = ValueProvider<T>._;
  const factory ValueProvider.forToken(core.InjectionToken<T> token, T useValue) = ValueProvider<T>._;
  const ValueProvider._(super.token, T useValue) : super._(useValue: useValue);
}

/// A group of providers and other modules (ngdart `Module`). [provide] may
/// also hold ngx_next providers (`package:ngx_next` `ClassProvider` and
/// others), as the compat router's `routerProviders`.
class Module {
  const factory Module({List<Module> include, List<Object> provide}) = Module._;
  const Module._({this.include = const [], this.provide = const []});

  final List<Module> include;
  final List<Object> provide;
}

/// Creates an [Injector] whose parent is [parent] (the type of the
/// `<name>$Injector` functions generated for `@GenerateInjector`).
typedef InjectorFactory = Injector Function(Injector parent);

/// AngularDart's `Injector` API on an ngx_next injector. As a DI token it is
/// the ngx_next `Injector` (an extension type is its representation type at
/// run time).
extension type Injector(core.Injector _injector) implements core.Injector {
  /// An injector providing nothing.
  factory Injector.empty() => Injector(core.Injector.nullInjector);

  /// An injector providing the values of [providers], by token.
  factory Injector.map(Map<Object, Object> providers, [Injector? parent]) => Injector(core.EnvironmentInjector(
        [for (final e in providers.entries) core.ValueProvider(e.key, e.value)],
        parent ?? core.Injector.nullInjector,
      ));

  /// The value of [token], or [notFoundValue] when given and nothing
  /// provides it (ngdart `Injector.get`).
  dynamic get(Object token, [Object? notFoundValue = _throwIfNotFound]) {
    final value = _injector.getOrNotFound(token, _notFound);
    if (identical(value, _notFound)) {
      if (identical(notFoundValue, _throwIfNotFound)) throw core.NullInjectorError(token);
      return notFoundValue;
    }
    return token is MultiToken ? token._cast(value) : value;
  }

  /// The value of the class token [token].
  T provideType<T extends Object>(Type token) => get(token) as T;

  /// The value of the class token [token], or null.
  T? provideTypeOptional<T extends Object>(Type token) => get(token, null) as T?;

  /// The value of [token].
  T provideToken<T extends Object>(OpaqueToken<T> token) => get(token) as T;

  /// The value of [token], or null.
  T? provideTokenOptional<T extends Object>(OpaqueToken<T> token) => get(token, null) as T?;
}

const Object _throwIfNotFound = _Sentinel('throwIfNotFound');
const Object _notFound = _Sentinel('notFound');

class _Sentinel {
  const _Sentinel(this.name);
  final String name;
  @override
  String toString() => name;
}

// ---------------------------------------------------------------------------
// Factories registered by generated code.
// ---------------------------------------------------------------------------

final Map<Type, Object? Function()> _classFactories = {};
final Map<Function, Object? Function()> _functionFactories = {};

/// Registers how to create [type] (its constructor with injected
/// arguments). Called by the `ngxInit` of generated libraries for every class
/// named by AngularDart providers.
void registerClassFactory(Type type, Object? Function() factory) {
  _classFactories[type] = factory;
}

/// Registers how to call [function] with injected arguments.
void registerFunctionFactory(Function function, Object? Function() factory) {
  _functionFactories[function] = factory;
}

Object? Function() _classFactory(Type type) {
  final factory = _classFactories[type];
  if (factory != null) return factory;
  final def = core.injectableRegistry[type];
  if (def != null) return def.factory;
  throw ArgumentError('No factory for $type: the ngx compiler registers the classes of the providers of '
      'AngularDart components, directives and @GenerateInjector. Provide it with ClassProvider($type) '
      'in one of them.');
}

Object? Function() _functionFactory(Function function, List<Object>? deps) {
  if (deps != null) {
    final resolvers = [for (final d in deps) _dependency(d)];
    return () => Function.apply(function, [for (final r in resolvers) r()]);
  }
  final factory = _functionFactories[function];
  if (factory != null) return factory;
  if (function is Object? Function()) return function;
  throw ArgumentError('No factory for $function: the ngx compiler registers the functions of '
      'FactoryProviders of AngularDart components, directives and @GenerateInjector.');
}

/// A `deps:` entry: a token, or a list of a token and `Optional()`,
/// `Self()`, `SkipSelf()`, `Host()` (ngcompiler's `dependencies.dart`).
Object? Function() _dependency(Object dep) {
  if (dep is! List) return () => core.inject<Object?>(dep);
  Object? token;
  var optional = false, self = false, skipSelf = false, host = false;
  for (final o in dep) {
    if (o is Optional) {
      optional = true;
    } else if (o is Self) {
      self = true;
    } else if (o is SkipSelf) {
      skipSelf = true;
    } else if (o is Host) {
      host = true;
    } else {
      token = o;
    }
  }
  final t = token!;
  return () => core.inject<Object?>(t, optional: optional, self: self, skipSelf: skipSelf, host: host);
}

/// Converts AngularDart providers (lists, [Module]s, [Provider]s, types)
/// into ngx_next providers. ngx_next providers pass through.
///
/// Order follows ngcompiler (`analyzer/di/modules.dart`): in a list, the
/// providers of [Module]s come first, then the other entries; a module's
/// `include`s come before its `provide`s. As in the ngx_next injectors, the
/// last provider of a token wins, and every provider of a [MultiToken]
/// contributes to its list.
List<Object> compatProviders(Object? providers) {
  final out = <Object>[];
  _flatten(providers, out);
  return out;
}

void _flatten(Object? p, List<Object> out) {
  if (p == null) return;
  if (p is List) {
    for (final e in p) {
      if (e is Module) _flatten(e, out);
    }
    for (final e in p) {
      if (e is! Module) _flatten(e, out);
    }
  } else if (p is Module) {
    for (final m in p.include) {
      _flatten(m, out);
    }
    for (final e in p.provide) {
      _flatten(e, out);
    }
  } else if (p is Provider) {
    out.add(_convert(p));
  } else if (p is Type) {
    out.add(core.ClassProvider(p, _classFactory(p)));
  } else {
    // ngx_next providers, InjectableDefs, EnvironmentProviders...
    out.add(p);
  }
}

core.Provider _convert(Provider<Object> p) {
  final token = p.token;
  final multi = token is MultiToken;
  if (!identical(p.useValue, noValueProvided)) return core.ValueProvider(token, p.useValue, multi: multi);
  final factory = p.useFactory;
  if (factory != null) return core.FactoryProvider(token, _functionFactory(factory, p.deps), multi: multi);
  final existing = p.useExisting;
  if (existing != null) return core.ExistingProvider(token, existing, multi: multi);
  final type = p.useClass ?? token;
  if (type is! Type) throw ArgumentError('Provider of $token has no useClass, useValue, useExisting or useFactory');
  return core.ClassProvider(token, _classFactory(type), multi: multi);
}
