// Port of ngrouter 4.0.0-dev.3 `test/regression/routing_state_crash_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/router/LICENSE.
//
// ngx_next: the app runs on TestBed (zone change detection, application
// errors handled by the app's [ErrorHandler]) instead of `runApp`;
// [ErrorHandler] replaces AngularDart's `ExceptionHandler` and
// `NgZone.onTurnDone` replaces `Testability.whenStable`.
import 'dart:async';

import 'package:ngx_next/common.dart' show NgIf;
import 'package:ngx_next/core.dart';
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'routing_state_crash_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('should not crash entire app when a routed component throws', () async {
    TestBed.configureTestingModule(
      providers: [
        provideZoneChangeDetection(),
        ValueProvider(ErrorHandler, LoggingExceptionHandler()),
      ],
      rethrowApplicationErrors: false,
    );
    final fixture = TestBed.createComponent(ng.AppComponentNgDef);
    final appComponent = fixture.componentInstance;
    fixture.autoDetectChanges();
    Future<void> onStable() => appComponent.onStable;

    Object query(String selector) => querySelector(fixture.nativeElement, selector)!;

    final locationStrategy = appComponent._locationStrategy;
    final routeContainer = query('.route-container');

    await onStable();
    expect(_logs, isEmpty);
    expect(locationStrategy.path(), isEmpty);
    expect(textContentOf(routeContainer), contains('Home Page'));

    // "Navigate" to /another
    await appComponent.updateUrl('/another');
    expect(_logs, isEmpty);
    expect(textContentOf(routeContainer), contains('Another Page'));

    // "Navigate" to /throws.
    await appComponent.updateUrl('/throws');
    expect(_logs, [contains('$IntentionalException')]);
    // Since navigation fails, we should still be at the previous route.
    expect(textContentOf(routeContainer), contains('Another Page'));

    // "Navigate" back to /home.
    _logs.clear();
    await appComponent.updateUrl('/home');
    expect(_logs, isEmpty);
    expect(textContentOf(routeContainer), contains('Home Page'));
  });
}

/// Exceptions that have been caught by the [ExceptionHandler].
final _logs = <String>[];

class ServiceThatThrows {
  bool get getterThatThrows {
    throw IntentionalException();
  }
}

/// A custom [ErrorHandler] that writes to the top-level [_logs] field.
class LoggingExceptionHandler implements ErrorHandler {
  LoggingExceptionHandler() {
    _logs.clear();
  }

  @override
  void handleError(Object exception, [StackTrace? stack]) {
    _logs.add('$exception: $stack');

    if (exception is! IntentionalException) {
      // ignore: avoid_print
      print('$exception\n$stack');
    }
  }
}

@Component(
  selector: 'app',
  template: r'''
    <form class="url-form" (submit)="updateUrl(urlBar.value)">
      <label for="url-bar">Mock URL: </label>
      <input #urlBar id="url-bar" [value]="currentUrl" />
      <button type="submit">Update</button>
    </form>

    Navigation:
    <a routerLink="/home">Home</a> |
    <a routerLink="/throws">Throws</a> |
    <a routerLink="/another">Another</a>

    Page:
    <div class="route-container">
      <router-outlet [routes]="routes"></router-outlet>
    </div>
  ''',
  imports: [
    RouterLink,
    RouterOutlet,
  ],
  providers: [
    routerProvidersTest,
    ClassProvider(ServiceThatThrows, ServiceThatThrows.new),
  ],
)
class AppComponent {
  // ngx_next: templates read instance members only (AngularDart's also
  // resolved the static members of the component class).
  final routes = [
    RouteDefinition(
      path: 'home',
      useAsDefault: true,
      component: const ComponentFactory<HomeComponent>(ng.HomeComponentNgDef),
    ),
    RouteDefinition(
      path: 'another',
      component: const ComponentFactory<AnotherComponent>(ng.AnotherComponentNgDef),
    ),
    RouteDefinition(
      path: 'throws',
      component: const ComponentFactory<ThrowingComponent>(ng.ThrowingComponentNgDef),
    ),
  ];

  final MockLocationStrategy _locationStrategy;
  final NgZone _ngZone;

  AppComponent(
    @Inject(LocationStrategy) this._locationStrategy,
    this._ngZone,
  );

  String get currentUrl => _locationStrategy.path();

  /// Returns a future that completes when the zone is stable (waiting
  /// outside of it, as `Testability.whenStable`).
  Future<void> get onStable => _ngZone.runOutsideAngular(() async {
        // Await an artificial amount of extra time.
        await Future.delayed(Duration.zero);

        // Then wait for an async completion.
        while (_ngZone.hasPendingMacrotasks || _ngZone.hasPendingMicrotasks) {
          await Future.delayed(Duration.zero);
        }
      });

  /// Updates the application [LocationStrategy] as-if the URL was changed.
  ///
  /// Can also be used as a poor-man's stability API.
  ///
  /// Returns a [Future] that completes (a) after changing and (b) after stable.
  Future<void> updateUrl(String newUrl) {
    // Enters the zone manually if needed.
    return _ngZone.run(() {
      _locationStrategy.simulatePopState(newUrl);
      return onStable;
    });
  }
}

@Component(
  selector: 'home',
  template: 'Home Page',
)
class HomeComponent {}

@Component(
  selector: 'another',
  template: 'Another Page',
)
class AnotherComponent {}

@Component(
  selector: 'throws',
  imports: [
    NgIf,
  ],
  template: r'''
    <ng-container *ngIf="service.getterThatThrows">
      Should not be shown.
    </ng-container>
  ''',
)
class ThrowingComponent {
  final ServiceThatThrows service;

  ThrowingComponent(this.service);
}

class IntentionalException implements Exception {}
