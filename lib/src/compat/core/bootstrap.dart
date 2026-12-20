// AngularDart bootstrap (ngdart 8.0.0-dev.4 lib/src/bootstrap/run.dart and
// modules.dart) on the ngx_next browser platform.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// Like ngdart's `runApp`, the application runs with zone-based change
// detection (every task of the Angular zone ends with an application tick),
// provides `NgZone`, `ApplicationRef`, `ExceptionHandler`, `ComponentLoader`
// and `appId`, and creates the user's injector (`createInjector`, usually a
// generated `<name>$Injector`) under the application's injector (see
// application.dart).
library;

import 'dart:async';

import 'package:web/web.dart' as web;

import '../../common/location/injectables.dart' show ensureLocationInjectables;
import '../../core/application_ref.dart';
import '../../core/zone/ng_zone.dart' as ngzone show NgZone;
import '../../platform/browser/bootstrap.dart' show browserPlatformInjector, browserPlatformProviders, requestAnimationFrameScheduler;
import '../../platform/browser/dom_renderer.dart' show DomRenderer;
import '../../platform/browser/hot_update.dart' show installHotUpdateHook;
import 'application.dart';
import 'di.dart';
import 'linker.dart';
import 'testability.dart' show registerTestability;

/// Starts the application: creates the root component of [componentFactory]
/// in the element matching its selector (appended to `document.body` when
/// there is none), with the injector returned by [createInjector].
// TODO(compat): ngdart replaced the element of the page with a new one, and
// also threw the errors of the first change detection.
ComponentRef<T> runApp<T extends Object>(ComponentFactory<T> componentFactory,
    {InjectorFactory createInjector = _identityInjector}) {
  final app = _createApplication();
  return app.injector.get<ngzone.NgZone>(ngzone.NgZone).run(() => _bootstrap(app, componentFactory, createInjector));
}

/// Like [runApp], awaiting [beforeComponentCreated] (given the user's
/// injector) before creating the root component.
Future<ComponentRef<T>> runAppAsync<T extends Object>(
  ComponentFactory<T> componentFactory, {
  required Future<void> Function(Injector) beforeComponentCreated,
  InjectorFactory createInjector = _identityInjector,
}) {
  final app = _createApplication();
  final zone = app.injector.get<ngzone.NgZone>(ngzone.NgZone);
  return zone.run(() {
    final injector = createUserInjector(app, createInjector);
    return beforeComponentCreated(injector).then((_) => zone.run(() => _create(app, componentFactory, injector)));
  });
}

Injector _identityInjector(Injector parent) => parent;

ApplicationRef _createApplication() {
  ensureLocationInjectables();
  installHotUpdateHook();
  final renderer = DomRenderer();
  return createApplicationRefSync(
    renderer: renderer,
    platformId: 'browser',
    document: web.document,
    frameScheduler: requestAnimationFrameScheduler,
    platformInjector: browserPlatformInjector(),
    providers: [
      ...browserPlatformProviders(renderer),
      ...compatApplicationProviders(),
    ],
  );
}

ComponentRef<T> _bootstrap<T extends Object>(
        ApplicationRef app, ComponentFactory<T> factory, InjectorFactory createInjector) =>
    _create(app, factory, createUserInjector(app, createInjector));

ComponentRef<T> _create<T extends Object>(ApplicationRef app, ComponentFactory<T> factory, Injector injector) {
  // ngdart's `ApplicationRef.bootstrap` replaces the element matching the
  // selector, or appends the component to the body. ngx_next renders into
  // the existing element (clearing its content).
  Object? host;
  if (web.document.querySelector(factory.selector) == null) {
    host = web.document.createElement(_tagFromSelector(factory.selector));
    web.document.body!.append(host as web.Node);
  }
  final ref = ComponentRef<T>(app.bootstrap(factory.def, hostElement: host, environmentInjector: ngxInjector(injector)));
  registerTestability(injector, ref.location as Object);
  return ref;
}

String _tagFromSelector(String selector) {
  final m = RegExp(r'^[a-zA-Z][\w-]*').firstMatch(selector.split(',').first.trim());
  return m?.group(0) ?? 'div';
}
