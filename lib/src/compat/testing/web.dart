// The `NgTestBed` and `NgTestFixture` of the ngx_test entry points
// (package:ngx_next/compat/ngx_test/...) in browsers, typed with
// `package:web` elements as in ngx_test 9.0.0-dev.2 (the package:web fork of
// ngtest): `NgTestFixture.rootElement` is an `Element`, and hosts are
// `Element`s.
//
// They are extension types over the platform-neutral classes (bed.dart,
// fixture.dart): at run time they are those classes, and only the members
// whose types differ are redeclared. Like ngx_test, they need a browser.
library;

import 'dart:async';

import 'package:web/web.dart' as web;

import '../core/di.dart' show Injector, InjectorFactory;
import '../core/linker.dart' show ComponentFactory;
import 'bed.dart' as base;
import 'fixture.dart' as base;
import 'stabilizer.dart';

Injector _defaultRootInjector(Injector parent) => parent;

/// An immutable builder for creating a pre-configured AngularDart
/// application (ngx_test's `NgTestBed`, see the platform-neutral
/// `NgTestBed` of package:ngx_next/compat/ngtest/ngtest.dart).
extension type NgTestBed<T extends Object>._(base.NgTestBed<T> _bed) implements base.NgTestBed<T> {
  /// Create a new [NgTestBed] that uses the provided [component] factory,
  /// creating it in [host] (by default a new `<ng-test-bed>` element
  /// appended to the document's body).
  factory NgTestBed(
    ComponentFactory<T> component, {
    web.Element? host,
    InjectorFactory rootInjector = _defaultRootInjector,
    bool watchAngularLifecycle = true,
  }) =>
      NgTestBed._(base.NgTestBed<T>(component,
          host: host, rootInjector: rootInjector, watchAngularLifecycle: watchAngularLifecycle));

  /// Same as [NgTestBed.new].
  factory NgTestBed.forComponent(
    ComponentFactory<T> component, {
    web.Element? host,
    InjectorFactory rootInjector = _defaultRootInjector,
    bool watchAngularLifecycle = true,
  }) =>
      NgTestBed<T>(component, host: host, rootInjector: rootInjector, watchAngularLifecycle: watchAngularLifecycle);

  /// See `NgTestBed.addInjector`.
  NgTestBed<T> addInjector(InjectorFactory factory) => NgTestBed._(_bed.addInjector(factory));

  /// See `NgTestBed.addProviders`.
  NgTestBed<T> addProviders(Iterable<Object> providers) => NgTestBed._(_bed.addProviders(providers));

  /// See `NgTestBed.addStabilizers`.
  NgTestBed<T> addStabilizers(Iterable<NgTestStabilizerFactory> stabilizers) =>
      NgTestBed._(_bed.addStabilizers(stabilizers));

  /// See `NgTestBed.create`.
  Future<NgTestFixture<T>> create({
    FutureOr<void> Function(Injector)? beforeComponentCreated,
    FutureOr<void> Function(T instance)? beforeChangeDetection,
  }) =>
      // At run time an NgTestFixture<T> is a base.NgTestFixture<T>.
      _bed.create(beforeComponentCreated: beforeComponentCreated, beforeChangeDetection: beforeChangeDetection)
          as Future<NgTestFixture<T>>;

  /// See `NgTestBed.fork`.
  NgTestBed<E> fork<E extends T>({
    web.Element? host,
    ComponentFactory<E>? component,
    InjectorFactory? rootInjector,
    NgTestStabilizerFactory? stabilizer,
  }) =>
      NgTestBed<E>._(
          _bed.fork<E>(host: host, component: component, rootInjector: rootInjector, stabilizer: stabilizer));

  /// See `NgTestBed.setComponent`.
  NgTestBed<E> setComponent<E extends T>(ComponentFactory<E> component) => NgTestBed<E>._(_bed.setComponent(component));

  /// See `NgTestBed.setHost`.
  NgTestBed<T> setHost(web.Element host) => NgTestBed._(_bed.setHost(host));
}

/// A running test (ngx_test's `NgTestFixture`, see the platform-neutral
/// `NgTestFixture` of package:ngx_next/compat/ngtest/ngtest.dart).
extension type NgTestFixture<T>._(base.NgTestFixture<T> _fixture) implements base.NgTestFixture<T> {
  /// Root element.
  web.Element get rootElement => _fixture.rootElement as web.Element;
}
