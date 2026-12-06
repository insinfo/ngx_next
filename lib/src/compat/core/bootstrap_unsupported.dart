// `runApp` / `runAppAsync` outside the browser (the VM, where AngularDart
// components are tested with `TestBed` against the server DOM): the
// browser bootstrap (bootstrap.dart) is only exported on the web.
library;

import 'di.dart';
import 'linker.dart';

/// Starts an AngularDart application: only supported in the browser.
ComponentRef<T> runApp<T extends Object>(ComponentFactory<T> componentFactory,
        {InjectorFactory createInjector = _identityInjector}) =>
    throw _unsupported();

/// Starts an AngularDart application: only supported in the browser.
Future<ComponentRef<T>> runAppAsync<T extends Object>(
  ComponentFactory<T> componentFactory, {
  required Future<void> Function(Injector) beforeComponentCreated,
  InjectorFactory createInjector = _identityInjector,
}) =>
    throw _unsupported();

Injector _identityInjector(Injector parent) => parent;

UnsupportedError _unsupported() => UnsupportedError(
    'runApp requires a browser. In the VM, create components with TestBed (package:ngx_next/testing.dart).');
