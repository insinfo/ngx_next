// The subset of ngtest's `NgTestBed` / `NgTestFixture` used by the ngrouter
// tests, on ngx_next's TestBed. Like ngtest, the component is checked by an
// `NgZone` (AngularDart's change detection model): `create()` and `update()`
// complete once the zone is stable.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';

class NgTestBed<T> {
  NgTestBed(this._def, {List<Object> providers = const []}) : _providers = providers;

  final ComponentDef<T> _def;
  final List<Object> _providers;

  /// Adds root providers (ngtest's `addInjector` / `addProviders`).
  NgTestBed<T> addProviders(List<Object> providers) => NgTestBed<T>(_def, providers: [..._providers, ...providers]);

  /// Creates the component and waits until it is stable (the initial
  /// navigation of a root `RouterOutlet` included).
  ///
  /// [beforeComponentCreated] runs with the root injector before the
  /// component is created, [beforeChangeDetection] with the component before
  /// its first change detection.
  Future<NgTestFixture<T>> create({
    void Function(Injector injector)? beforeComponentCreated,
    void Function(T instance)? beforeChangeDetection,
  }) async {
    TestBed.configureTestingModule(providers: [provideZoneChangeDetection(), ..._providers]);
    if (beforeComponentCreated != null) {
      TestBed.runInInjectionContext(() => beforeComponentCreated(inject<Injector>(Injector)));
    }
    final fixture = TestBed.createComponent(_def);
    beforeChangeDetection?.call(fixture.componentInstance);
    fixture.autoDetectChanges();
    final testFixture = NgTestFixture<T>._(fixture);
    await testFixture._stabilize();
    return testFixture;
  }
}

class NgTestFixture<T> {
  NgTestFixture._(this.fixture);

  final ComponentFixture<T> fixture;

  /// The component instance.
  T get assertOnlyInstance => fixture.componentInstance;

  /// The host element of the component.
  Object get rootElement => fixture.nativeElement;

  /// The text content of the component.
  String get text => textContentOf(rootElement);

  /// Runs [run] in the zone, then waits until the component is stable.
  Future<void> update([void Function(T instance)? run]) async {
    final zone = fixture.ngZone;
    if (run != null) {
      if (zone != null) {
        zone.run(() => run(fixture.componentInstance));
      } else {
        run(fixture.componentInstance);
      }
    }
    await _stabilize();
  }

  /// Waits until the zone is stable (ngtest's `NgZoneStabilizer`): no
  /// pending microtasks or timers. Pending tasks of the application that are
  /// not zone tasks (a navigation awaiting a future completed by the test)
  /// do not delay it, as in AngularDart.
  Future<void> _stabilize() async {
    final zone = fixture.ngZone!;
    do {
      await Future<void>.delayed(Duration.zero);
    } while (zone.hasPendingMacrotasks || zone.hasPendingMicrotasks);
    fixture.detectChanges();
  }

  void dispose() => fixture.destroy();
}

/// Merges [streams] into one stream (`StreamGroup.merge` of package:async).
Stream<T> mergeStreams<T>(List<Stream<T>> streams) {
  late final StreamController<T> controller;
  final subscriptions = <StreamSubscription<T>>[];
  var open = streams.length;
  controller = StreamController<T>(
    onListen: () {
      for (final stream in streams) {
        subscriptions.add(stream.listen(controller.add, onError: controller.addError, onDone: () {
          if (--open == 0) controller.close();
        }));
      }
    },
    onCancel: () => Future.wait([for (final s in subscriptions) s.cancel()]),
  );
  return controller.stream;
}

/// The CSS classes of [element] (dart:html's `Element.classes`).
Set<String> classesOf(Object element) =>
    {for (final c in (attributeOf(element, 'class') ?? '').split(RegExp(r'\s+'))) if (c.isNotEmpty) c};
