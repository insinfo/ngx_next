// Ported from ngtest 5.0.0-dev.3 `lib/src/bootstrap.dart`.
// Copyright 2016, the Dart project authors. BSD license: see the LICENSE file
// in this directory.
//
// ngtest creates a test application as ngdart's `runApp` does
// (`appInjector`); here it is an AngularDart application (see
// ../core/application.dart) on the test platform of ngx_next's TestBed: the
// server DOM in the VM, the page's DOM in browsers (`TestBed.platform`, which
// `TestBed.initTestEnvironment` may change).
library;

import 'dart:async';

import '../../core/application_ref.dart' show ApplicationRef, createApplicationRefSync;
import '../../core/di/injector.dart' as di show ValueProvider;
import '../../core/render/dom_adapter.dart' show DomAdapter;
import '../../core/zone/ng_zone.dart' as core show NgZone;
import '../../testing/debug_element.dart' show activeTestRenderer;
import '../../testing/test_bed.dart' show getTestBed;
import '../../testing/test_platform.dart' show TestComponentRenderer;
import '../core/application.dart';
import '../core/di.dart' show Injector, InjectorFactory, ngxInjector;
import '../core/linker.dart';
import '../core/zone.dart';

/// Returns a future that completes with a new instantiated component.
///
/// It is treated as the root component of a temporary application for testing
/// and created within the [hostElement] provided: an element of the test
/// platform's document (with the browser test platform, a `package:web` or
/// `dart:html` element of the page). When [hostElement] is null, the
/// component is created in a new `<ng-test-bed>` element appended to the
/// document's body.
///
/// If [beforeChangeDetection] is specified, allows interacting with instance of
/// component created _before_ the initial change detection occurs; for example
/// setting up properties or state.
Future<ComponentRef<E>> bootstrapForTest<E extends Object>(
  ComponentFactory<E> componentFactory,
  Object? hostElement,
  InjectorFactory userInjector, {
  FutureOr<void> Function(Injector)? beforeComponentCreated,
  FutureOr<void> Function(E)? beforeChangeDetection,
  core.NgZone Function()? createNgZone,
}) async {
  // This should be kept in sync with 'runApp' as much as possible.
  final appRef = createTestApplication(createNgZone: createNgZone);
  final injector = createUserInjector(appRef, userInjector);
  final host = hostElement ?? createDefaultTestHost(appRef);
  UncaughtError? caughtError;
  final ngZone = appRef.injector.get<NgZone>(core.NgZone);
  final onErrorSub = ngZone.onUncaughtError.listen((e) {
    caughtError = e;
  });

  if (beforeComponentCreated != null) {
    await beforeComponentCreated(injector);
  }

  // Code works improperly when .run is typed to return FutureOr:
  // https://github.com/dart-lang/sdk/issues/32285.
  return _run<ComponentRef<E>>(appRef, ngZone, () {
    return _runAndLoadComponent(
      appRef,
      componentFactory,
      host,
      injector,
      beforeChangeDetection: beforeChangeDetection,
    ).then((ComponentRef<E> componentRef) async {
      // ComponentRef<E> is due to weirdness around type promotion:
      // https://github.com/dart-lang/sdk/issues/32284
      await ngZone.onTurnDone.first;
      // Required to prevent onTurnDone to become re-entrant, as described in
      // the bug https://github.com/angulardart/angular/issues/631. Without this
      // the .first.then((_) => ...) eventually calls stabilization, which
      // in turn triggers another zone entry/exit, which is illegal.
      //
      // Can be removed if NgZone.onTurnDone ever supports re-entry, either by
      // no longer using Streams or fixing dart:async.
      await Future<void>.value();
      await onErrorSub.cancel();
      if (caughtError != null) {
        return Future.error(
          caughtError!.error,
          caughtError!.stackTrace,
        );
      }
      return componentRef;
    });
  });
}

/// Creates the application of a test: an AngularDart application rendered by
/// a new renderer of the test platform, whose zone [createNgZone] creates
/// (ngdart's `appInjector`).
ApplicationRef createTestApplication({core.NgZone Function()? createNgZone}) {
  final platform = getTestBed().platform;
  final renderer = platform.createRenderer();
  // The renderer of the platform-neutral DOM helpers of
  // package:ngx_next/testing.dart (`textContentOf`, `dispatchEvent`, ...).
  activeTestRenderer = renderer;
  return createApplicationRefSync(
    renderer: renderer,
    platformId: platform.platformId,
    document: renderer.document,
    frameScheduler: platform.frameScheduler,
    platformProviders: platform.platformProviders(renderer),
    providers: [
      ...platform.providers(renderer),
      di.ValueProvider(TestComponentRenderer, renderer),
      ...compatApplicationProviders(ngZoneFactory: createNgZone ?? () => NgZone()),
    ],
  );
}

/// Creates the default host of a test, `<ng-test-bed>`, at the end of the
/// document's body.
Object createDefaultTestHost(ApplicationRef appRef) {
  final renderer = appRef.renderer;
  final host = renderer.createElement('ng-test-bed');
  renderer.appendChild(appRef.injector.get<DomAdapter>(DomAdapter).body, host);
  return host;
}

/// The test platform's renderer of [appRef] (see [createTestApplication]).
TestComponentRenderer testRendererOf(ApplicationRef appRef) =>
    appRef.injector.get<TestComponentRenderer>(TestComponentRenderer);

/// ngdart's `ApplicationRef.run`: runs [callback] in the zone; its errors,
/// synchronous or those of the future it returns, go to the application's
/// error handler (and are rethrown / complete the returned future).
Future<R> _run<R>(ApplicationRef appRef, NgZone ngZone, Future<R> Function() callback) {
  // **NOTE**: It might be tempting to try and optimize this, but this is
  // required otherwise tests timeout - the completer needs to be created
  // outside as Dart swallows rejected futures outside the 'onError: '
  // callback for Future.
  final completer = Completer<R>();
  ngZone.run(() {
    try {
      callback().then(completer.complete, onError: (Object e, StackTrace s) {
        completer.completeError(e, s);
        appRef.errorHandler.handleError(e, s);
      });
    } catch (e, s) {
      appRef.errorHandler.handleError(e, s);
      rethrow;
    }
  });
  return completer.future;
}

Future<ComponentRef<E>> _runAndLoadComponent<E extends Object>(
  ApplicationRef appRef,
  ComponentFactory<E> componentFactory,
  Object hostElement,
  Injector injector, {
  FutureOr<void> Function(E)? beforeChangeDetection,
}) {
  // ngdart's `componentFactory.create(injector)`: the component is not
  // checked by the application until it is registered.
  final (componentRef, rootView) = createUnattachedComponent(componentFactory, ngxInjector(injector), null);

  Future<ComponentRef<E>> loadComponent() {
    appRef.renderer.appendChild(hostElement, componentRef.location as Object);
    // ngdart's `ApplicationRef.registerRootComponent`: destroyed with the
    // application, checked by its ticks, and checked now.
    appRef.components.add(componentRef);
    appRef.attachView(rootView);
    componentRef.onDestroy(() {
      appRef.components.remove(componentRef);
      appRef.detachView(rootView);
    });
    appRef.tick();
    return Future.value(componentRef);
  }

  FutureOr<void> beforeChangeDetectionReturn;
  if (beforeChangeDetection != null) {
    beforeChangeDetectionReturn = beforeChangeDetection(componentRef.instance);
  }

  if (beforeChangeDetectionReturn is Future<void>) {
    return beforeChangeDetectionReturn.then((_) => loadComponent());
  } else {
    return loadComponent();
  }
}
