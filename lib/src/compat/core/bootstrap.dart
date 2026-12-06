// AngularDart bootstrap (ngdart 8.0.0-dev.4 lib/src/bootstrap/run.dart and
// modules.dart) on the ngx_next browser platform.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// Like ngdart's `runApp`, the application runs with zone-based change
// detection (every task of the Angular zone ends with an application tick),
// provides `NgZone`, `ApplicationRef`, `ExceptionHandler`, `ComponentLoader`
// and `appId`, and creates the user's injector (`createInjector`, usually a
// generated `<name>$Injector`) under the application's injector.
library;

import 'dart:async';

import 'package:web/web.dart' as web;

import '../../common/location/injectables.dart' show ensureLocationInjectables;
import '../../core/application_ref.dart';
import '../../core/di/injector.dart' as core;
import '../../core/view/view.dart' show ErrorHandler;
import '../../core/zone/ng_zone.dart' as ngzone show NgZone;
import '../../core/zone/ng_zone_scheduling.dart' show provideZoneChangeDetection;
import '../../platform/browser/bootstrap.dart' show browserPlatformProviders, requestAnimationFrameScheduler;
import '../../platform/browser/dom_renderer.dart' show DomRenderer;
import 'di.dart';
import 'linker.dart';
import 'zone.dart';

/// A random 3 letter application id (ngdart `appId`), used to scope the
/// styles of the application.
const appId = core.InjectionToken<String>('appId');

/// Starts the application: creates the root component of [componentFactory]
/// in the element matching its selector (appended to `document.body` when
/// there is none), with the injector returned by [createInjector].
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
    final injector = _userInjector(app, createInjector);
    return beforeComponentCreated(injector).then((_) => zone.run(() => _create(app, componentFactory, injector)));
  });
}

Injector _identityInjector(Injector parent) => parent;

ApplicationRef _createApplication() {
  ensureLocationInjectables();
  final renderer = DomRenderer();
  return createApplicationRefSync(
    renderer: renderer,
    platformId: 'browser',
    document: web.document,
    frameScheduler: requestAnimationFrameScheduler,
    providers: [
      ...browserPlatformProviders(renderer),
      provideZoneChangeDetection(),
      // ngdart's `minimalApp()` (bootstrap/modules.dart).
      core.ValueProvider(appId, _randomAppId()),
      const core.ValueProvider(ComponentLoader, ComponentLoader()),
      const core.ValueProvider(ExceptionHandler, ExceptionHandler()),
      core.FactoryProvider(ErrorHandler, () => _ExceptionHandlerBridge()),
    ],
  );
}

ComponentRef<T> _bootstrap<T extends Object>(
        ApplicationRef app, ComponentFactory<T> factory, InjectorFactory createInjector) =>
    _create(app, factory, _userInjector(app, createInjector));

Injector _userInjector(ApplicationRef app, InjectorFactory createInjector) {
  final injector = createInjector(Injector(app.injector));
  final bridge = app.errorHandler;
  if (bridge is _ExceptionHandlerBridge) bridge.injector = injector;
  return injector;
}

ComponentRef<T> _create<T extends Object>(ApplicationRef app, ComponentFactory<T> factory, Injector injector) {
  // ngdart's `ApplicationRef.bootstrap` replaces the element matching the
  // selector, or appends the component to the body. ngx_next renders into
  // the existing element (clearing its content).
  Object? host;
  if (web.document.querySelector(factory.selector) == null) {
    host = web.document.createElement(_tagFromSelector(factory.selector));
    web.document.body!.append(host as web.Node);
  }
  return ComponentRef<T>(app.bootstrap<T>(factory.def, hostElement: host, environmentInjector: injector));
}

/// The ngx_next `ErrorHandler` of AngularDart applications: reports to the
/// `ExceptionHandler` of the user's injector (which may replace it).
class _ExceptionHandlerBridge extends ErrorHandler {
  Injector? injector;

  @override
  void handleError(Object error, [StackTrace? stackTrace]) {
    final handler = injector?.get(ExceptionHandler, null) as ExceptionHandler? ?? const ExceptionHandler();
    handler(error, stackTrace);
  }
}

String _randomAppId() {
  final random = DateTime.now().microsecondsSinceEpoch;
  final codes = [for (var i = 0; i < 3; i++) 97 + (random >> (i * 5)) % 26];
  return String.fromCharCodes(codes);
}

String _tagFromSelector(String selector) {
  final m = RegExp(r'^[a-zA-Z][\w-]*').firstMatch(selector.split(',').first.trim());
  return m?.group(0) ?? 'div';
}
