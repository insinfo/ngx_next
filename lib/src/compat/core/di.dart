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
import '../../core/di/node_providers.dart' show HostVisibleProvider;
import '../../core/view/view.dart' show NodeInjector, dynamicInjectorLookup;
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
T multiValue<T>(Object token, Object? value) => _compatValue<T>(token, value);

/// The injector of a `@GenerateInjector` (generated `<name>$Injector`
/// functions): AngularDart [providers] under [parent].
Injector generatedInjector(Object? providers, Injector parent) =>
    compatInjector(core.EnvironmentInjector(compatProviders(providers, modulesFirst: true), ngxInjector(parent)));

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

/// The AngularDart injector (ngdart `Injector`): returns the value of a
/// token ([get]).
///
/// The injectors of an application are ngx_next injectors (`Injector` of
/// `package:ngx_next/core.dart`): an AngularDart dependency typed
/// [Injector], `ComponentRef.injector` and the other AngularDart APIs
/// returning injectors give them as [Injector]s ([compatInjector]). The
/// AngularDart APIs taking an injector accept any [Injector], including
/// classes implementing it (test fakes): ngx_next sees those through
/// [ngxInjector], which asks their [get].
abstract class Injector {
  const Injector();

  /// An injector providing nothing.
  const factory Injector.empty() = _EmptyInjector;

  /// An injector providing the values of [providers], by token, under
  /// [parent] (ngdart `Injector.map`).
  factory Injector.map(Map<Object, Object> providers, [Injector? parent]) => compatInjector(core.EnvironmentInjector(
        [for (final e in providers.entries) core.ValueProvider(e.key, e.value)],
        ngxInjector(parent ?? const Injector.empty()),
      ));

  /// The value of [token]; when nothing provides it, [notFoundValue] if
  /// given, otherwise an error is thrown. The token [Injector] gives this
  /// injector.
  dynamic get(Object token, [Object? notFoundValue = throwIfNotFound]);

  /// The value of the class token [token].
  T provideType<T extends Object>(Type token) => get(token) as T;

  /// The value of the class token [token], or null.
  T? provideTypeOptional<T extends Object>(Type token) => get(token, null) as T?;

  /// The value of [token].
  T provideToken<T extends Object>(OpaqueToken<T> token) => get(token) as T;

  /// The value of [token], or null.
  T? provideTokenOptional<T extends Object>(OpaqueToken<T> token) => get(token, null) as T?;
}

/// The default `notFoundValue` of [Injector.get]: throw when nothing
/// provides the token (ngdart `throwIfNotFound`).
const Object throwIfNotFound = _Sentinel('throwIfNotFound');
const Object _notFound = _Sentinel('notFound');

class _Sentinel {
  const _Sentinel(this.name);
  final String name;
  @override
  String toString() => name;
}

final Expando<Injector> _compatInjectors = Expando('compatInjector');
final Expando<core.Injector> _ngxInjectors = Expando('ngxInjector');

/// The AngularDart [Injector] of the ngx_next [injector] (always the same
/// object for an ngx_next injector).
Injector compatInjector(core.Injector injector) {
  if (injector is _NgxInjectorOfCompat) return injector._injector;
  if (identical(injector, core.Injector.nullInjector)) return const Injector.empty();
  return _compatInjectors[injector] ??= _CompatInjectorOfNgx(injector);
}

/// The ngx_next injector of the AngularDart [injector] (always the same
/// object for an AngularDart injector): the ngx_next injector it views, or
/// one asking its [Injector.get].
core.Injector ngxInjector(Injector injector) => switch (injector) {
      _CompatInjectorOfNgx(:final _injector) => _injector,
      _EmptyInjector() => core.Injector.nullInjector,
      _ => _ngxInjectors[injector] ??= _NgxInjectorOfCompat(injector),
    };

/// The value of an AngularDart dependency on [token] from the value [value]
/// ngx_next injected for it: the [Injector] of an ngx_next injector, the
/// `List<T>` of a [MultiToken].
T _compatValue<T>(Object token, Object? value) {
  if (value is core.Injector && identical(token, Injector)) return compatInjector(value) as T;
  return (token is MultiToken ? token._cast(value) : value) as T;
}

/// An ngx_next injector seen as an AngularDart one.
final class _CompatInjectorOfNgx extends Injector {
  _CompatInjectorOfNgx(this._injector);

  final core.Injector _injector;

  @override
  dynamic get(Object token, [Object? notFoundValue = throwIfNotFound]) {
    if (identical(token, Injector)) return this;
    // ngdart's `ElementInjector.get`: the `Visibility.local` directives are
    // not visible to it.
    final injector = _injector;
    final value = injector is NodeInjector
        ? dynamicInjectorLookup(() => injector.getOrNotFound(token, _notFound))
        : injector.getOrNotFound(token, _notFound);
    if (identical(value, _notFound)) {
      if (identical(notFoundValue, throwIfNotFound)) throw core.NullInjectorError(token);
      return notFoundValue;
    }
    return _compatValue<Object?>(token, value);
  }

  @override
  String toString() => 'Injector($_injector)';
}

/// The injector providing nothing (ngdart `Injector.empty()`).
final class _EmptyInjector extends Injector {
  const _EmptyInjector();

  @override
  dynamic get(Object token, [Object? notFoundValue = throwIfNotFound]) {
    if (identical(token, Injector)) return this;
    if (identical(notFoundValue, throwIfNotFound)) throw core.NullInjectorError(token);
    return notFoundValue;
  }
}

/// An AngularDart injector that is not an ngx_next one (a class implementing
/// [Injector]) seen as an ngx_next injector. It has no hierarchy: `self`,
/// `skipSelf` and `host` lookups ask it too.
final class _NgxInjectorOfCompat extends core.Injector {
  _NgxInjectorOfCompat(this._injector);

  final Injector _injector;

  @override
  Object? getOrNotFound(Object token, Object? notFound,
      {bool self = false, bool skipSelf = false, bool host = false}) {
    if (identical(token, core.Injector)) return this;
    final value = _injector.get(token, _notFound);
    return identical(value, _notFound) ? notFound : value;
  }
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

/// The ngx_next token of the AngularDart token [token]: the ngx_next
/// injector for [Injector].
Object _ngxToken(Object token) => identical(token, Injector) ? core.Injector : token;

/// A `deps:` entry: a token, or a list of a token and `Optional()`,
/// `Self()`, `SkipSelf()`, `Host()` (ngcompiler's `dependencies.dart`).
Object? Function() _dependency(Object dep) {
  if (dep is! List) return () => _compatValue<Object?>(dep, core.inject<Object?>(_ngxToken(dep)));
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
  final ngxToken = _ngxToken(t);
  return () => _compatValue<Object?>(
      t, core.inject<Object?>(ngxToken, optional: optional, self: self, skipSelf: skipSelf, host: host));
}

/// Converts AngularDart providers (lists, [Module]s, [Provider]s, types)
/// into ngx_next providers. ngx_next providers pass through.
///
/// Order follows ngcompiler (`analyzer/di/modules.dart`): a module's
/// `include`s come before its `provide`s, and the entries of a list keep
/// their order, except in a `@GenerateInjector` ([modulesFirst]), where its
/// [Module]s and lists come before its other entries. As in the ngx_next injectors, the
/// last provider of a token wins, and every provider of a [MultiToken]
/// contributes to its list.
List<Object> compatProviders(Object? providers, {bool modulesFirst = false}) {
  final out = <Object>[];
  _flatten(providers, out, modulesFirst);
  return out;
}

/// The public providers of a component that has `viewProviders` too.
///
/// As in ngcompiler (`provider_parser.dart`), a view provider of a token that
/// is also in [providers] replaces its provider (or adds a value to a
/// [MultiToken]) and is as public as it. The others are those of
/// [componentViewProviders].
List<Object> componentProviders(Object? providers, Object? viewProviders) {
  final out = compatProviders(providers);
  final tokens = {for (final p in out) _tokenOf(p)};
  return out
    ..addAll([
      for (final p in compatProviders(viewProviders))
        if (tokens.contains(_tokenOf(p))) HostVisibleProvider(_tokenOf(p), p),
    ]);
}

/// The `viewProviders` of a component whose tokens are not in its [providers]
/// (see [componentProviders]).
// TODO(compat): in ngdart, the directives of the element of the component
// replaced these providers for its view, and the projected content saw them.
List<Object> componentViewProviders(Object? providers, Object? viewProviders) {
  final tokens = {for (final p in compatProviders(providers)) _tokenOf(p)};
  return compatProviders(viewProviders)..removeWhere((p) => tokens.contains(_tokenOf(p)));
}

Object _tokenOf(Object provider) => switch (provider) {
      core.Provider(:final provide) => provide,
      core.InjectableDef(:final token) => token,
      _ => provider,
    };

void _flatten(Object? p, List<Object> out, bool modulesFirst) {
  if (p == null) return;
  if (p is List) {
    if (modulesFirst) {
      for (final e in p) {
        if (e is Module || e is List) _flatten(e, out, true);
      }
    }
    for (final e in p) {
      if (!modulesFirst || e is! Module && e is! List) _flatten(e, out, modulesFirst);
    }
  } else if (p is Module) {
    for (final m in p.include) {
      _flatten(m, out, modulesFirst);
    }
    for (final e in p.provide) {
      _flatten(e, out, modulesFirst);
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
