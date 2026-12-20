// Port of angular/packages/core/testing/src/fixture.ts (ComponentFixture).
//
// Zoneless (the default): fixtures are synchronized by ApplicationRef ticks
// that include them. With `provideZoneChangeDetection()`: detectChanges runs
// in the NgZone, auto-detecting fixtures (off by default) are refreshed by
// the ticks the zone runs when its microtasks are drained
// (`onMicrotaskEmpty`), and stability includes the zone's pending timers
// (through the zone's pending task).
import 'dart:async';

import '../core/application_ref.dart' show ApplicationRef;
import '../core/defer/defer.dart' show DeferBlock;
import '../core/di/injector.dart';
import '../core/view/change_detection_scheduler.dart' show NotificationSource, PendingTasksInternal;
import '../core/view/view.dart';
import '../core/zone/ng_zone.dart' show NgZone;
import '../core/zone/ng_zone_scheduling.dart' show ZONELESS_ENABLED;
import 'debug_element.dart';
import 'defer_fixture.dart';
import 'test_bed_common.dart';

/// What the fixtures of components and of directives have in common: the
/// APIs to detect changes, wait for stability and inspect the host element
/// (Angular's `AbstractFixture`).
abstract class AbstractFixture<C> {
  AbstractFixture(this.hostRef)
      : _appRef = hostRef.injector.get<ApplicationRef>(ApplicationRef),
        _pendingTasks = hostRef.injector.get<PendingTasksInternal>(PendingTasksInternal),
        _appErrorHandler =
            hostRef.injector.get<TestBedApplicationErrorHandler>(TestBedApplicationErrorHandler),
        _ngZone = hostRef.injector.get<NgZone>(NgZone),
        _zonelessEnabled = hostRef.injector.get<bool>(ZONELESS_ENABLED),
        _noZoneOptionIsSet = hostRef.injector.get<bool?>(ComponentFixtureNoNgZone, optional: true) ?? false {
    _hostView = hostRef.hostView;
    _autoDetect = hostRef.injector.get<bool?>(ComponentFixtureAutoDetect, optional: true) ?? _zonelessEnabled;
    _appRef.allTestViews.add(_hostView);
    if (_autoDetect) {
      _appRef.autoDetectTestViews.add(_hostView);
      // A new component needs its first check (Angular's components are
      // created dirty; the targeted ticks of the zoneless scheduler reach
      // views flagged for refresh).
      markViewForRefresh(_hostView);
      _appRef.scheduler
        ..notify(NotificationSource.viewAttached)
        ..notify(NotificationSource.markAncestorsForTraversal);
    }
    _hostView.onDestroy(() {
      _appRef.allTestViews.remove(_hostView);
      _appRef.autoDetectTestViews.remove(_hostView);
    });
  }

  /// The component of the fixture: the tested one, or the host of the tested
  /// directive.
  final ComponentRef<C> hostRef;

  final ApplicationRef _appRef;
  final PendingTasksInternal _pendingTasks;
  final TestBedApplicationErrorHandler _appErrorHandler;
  late final View _hostView;
  late bool _autoDetect;
  bool _isDestroyed = false;
  final NgZone _ngZone;
  final bool _zonelessEnabled;
  final bool _noZoneOptionIsSet;

  /// The application's NgZone (a no-op zone when zoneless), or null with
  /// [ComponentFixtureNoNgZone].
  NgZone? get ngZone => _noZoneOptionIsSet ? null : _ngZone;

  /// The host element of the component (a `web.Element` in the browser, an
  /// `SElement` on the server).
  Object get nativeElement => hostRef.hostElement;

  /// The [DebugElement] of the host element.
  DebugElement get debugElement => DebugElement(hostRef.hostElement);

  /// The [ElementRef] of the host element.
  ElementRef<Object> get elementRef => hostRef.location;

  /// The change detector of the component's root view.
  ChangeDetectorRef get changeDetectorRef => hostRef.changeDetectorRef;

  /// Runs change detection: an application tick including this fixture
  /// (and the other fixtures), followed in dev mode by the check that
  /// bindings did not change, unless [checkNoChanges] is false.
  void detectChanges([bool checkNoChanges = true]) {
    if (!_zonelessEnabled) {
      // In the zone, so that the async work started by change detection is
      // tracked by the zone and awaited by [whenStable].
      _ngZone.run(() {
        // Root effects first, as in a tick.
        _appRef.rootEffectFlusher?.call();
        changeDetectorRef.detectChanges();
        if (checkNoChanges) this.checkNoChanges();
      });
      return;
    }
    final skip = _appRef.skipCheckNoChangesViews;
    if (!checkNoChanges) (_appRef.skipCheckNoChangesViews ??= <View>{}).add(_hostView);
    try {
      _appRef.includeAllTestViews = true;
      _appRef.tick();
    } finally {
      _appRef.includeAllTestViews = false;
      if (!checkNoChanges) {
        _appRef.skipCheckNoChangesViews?.remove(_hostView);
        if (skip == null && (_appRef.skipCheckNoChangesViews?.isEmpty ?? false)) {
          _appRef.skipCheckNoChangesViews = null;
        }
      }
    }
  }

  /// Checks that no binding changed since the last change detection
  /// (dev mode); throws `ExpressionChangedAfterItHasBeenCheckedError`.
  void checkNoChanges() => changeDetectorRef.checkNoChanges();

  /// Synchronizes the fixture automatically, as in an application, and runs
  /// change detection once. Zoneless fixtures do so by default (see
  /// [ComponentFixtureAutoDetect]) and cannot turn it off; with zone change
  /// detection it is off by default.
  void autoDetectChanges([bool autoDetect = true]) {
    if (!autoDetect && _zonelessEnabled) {
      throw StateError('Cannot set autoDetect to false with zoneless change detection.');
    }
    _autoDetect = autoDetect;
    if (autoDetect) {
      _appRef.autoDetectTestViews.add(_hostView);
    } else {
      _appRef.autoDetectTestViews.remove(_hostView);
    }
    detectChanges();
  }


  /// Whether the application has no pending work (scheduled change
  /// detection, `PendingTasks`, HTTP requests, `@defer` loading and, with
  /// zone change detection, the zone's pending microtasks and timers).
  bool isStable() => !_pendingTasks.hasPendingTasks;

  /// Completes when the application is stable: with false if it already
  /// was, true otherwise. Completes with an error if an application error
  /// happens meanwhile (unless `rethrowApplicationErrors` is false).
  Future<bool> whenStable() {
    if (isStable()) return Future<bool>.value(false);
    final completer = Completer<bool>();
    void reject(Object error, StackTrace stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    }

    _appErrorHandler.whenStableRejectFunctions.add(reject);
    _appRef.whenStable().then((_) {
      _appErrorHandler.whenStableRejectFunctions.remove(reject);
      if (!completer.isCompleted) completer.complete(true);
    });
    return completer.future;
  }

  /// Completes when the application is stable (see [whenStable]) and the
  /// renderer is done, with the players of `@trigger` animations finished.
  Future<bool> whenRenderingDone() async {
    final result = await whenStable();
    await hostRef.renderer.whenRenderingDone();
    return result;
  }

  /// Destroys the component.
  void destroy() {
    _appRef.autoDetectTestViews.remove(_hostView);
    _appRef.allTestViews.remove(_hostView);
    if (!_isDestroyed) {
      hostRef.destroy();
      _isDestroyed = true;
    }
  }

  /// Returns the injector of the component's host element.
  Injector get injector => hostRef.injector;
}

/// A component created by `TestBed.createComponent` (Angular's
/// `ComponentFixture`).
class ComponentFixture<C> extends AbstractFixture<C> {
  /// Created by `TestBed.createComponent`.
  ComponentFixture(super.hostRef);

  /// The component's ref (`componentRef.setInput(...)` sets inputs).
  ComponentRef<C> get componentRef => hostRef;

  /// The component instance.
  C get componentInstance => hostRef.instance;

  /// The `@defer` blocks of the component's template and of the components
  /// it renders, outside of other `@defer` blocks (Angular's
  /// `getDeferBlocks`).
  Future<List<DeferBlockFixture>> getDeferBlocks() {
    final blocks = <DeferBlock>[];
    collectDeferBlocks(componentRef.componentView, blocks);
    return Future.value([for (final b in blocks) DeferBlockFixture(b, this)]);
  }
}

/// A directive created by `TestBed.createDirective` on a host element of its
/// own (Angular's `DirectiveFixture`).
class DirectiveFixture<D> extends AbstractFixture<Object?> {
  /// Created by `TestBed.createDirective`.
  DirectiveFixture(super.hostRef, this.directiveInstance);

  /// The instance of the directive.
  final D directiveInstance;

  /// Registers a callback called when the fixture is destroyed.
  void onDestroy(void Function() callback) => hostRef.onDestroy(callback);
}
