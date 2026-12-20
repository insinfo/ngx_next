// Port of angular/packages/router/testing/src/router_testing_harness.ts.
import 'dart:async';

import '../../../core.dart';
import '../../../router.dart';
import '../../../testing.dart';
import 'router_testing_harness.ngx.dart';

@Component(
  selector: 'ng-component',
  template: '<router-outlet [routerOutletData]="routerOutletData()"></router-outlet>',
  imports: [RouterOutlet],
  changeDetection: ChangeDetectionStrategy.eager,
)
class HarnessRoot {
  final outlet = viewChild<RouterOutlet>(RouterOutlet);
  final WritableSignal<Object?> routerOutletData = signal<Object?>(null);
}

final Expando<bool> _createdHarnesses = Expando<bool>('ngxRouterTestingHarness');

/// Tests routed components with a root component that only has a
/// `<router-outlet>`: navigates and gives the component that was activated.
class RouterTestingHarness {
  RouterTestingHarness._(this.fixture);

  /// Creates the harness of the test (one per test) and, with an
  /// [initialUrl], navigates to it.
  static Future<RouterTestingHarness> create([String? initialUrl]) async {
    final app = TestBed.inject<ApplicationRef>(ApplicationRef);
    if (_createdHarnesses[app] ?? false) throw StateError('Only one harness should be created per test.');
    _createdHarnesses[app] = true;
    final harness = RouterTestingHarness._(TestBed.createComponent(HarnessRootNgDef)..detectChanges());
    if (initialUrl != null) await harness.navigateByUrl<Object?>(initialUrl);
    return harness;
  }

  /// The fixture of the root component, whose `routerOutletData` is given to
  /// the outlet.
  final ComponentFixture<HarnessRoot> fixture;

  RouterOutlet? get _outlet => fixture.componentInstance.outlet();

  /// Runs change detection on the [fixture].
  void detectChanges() => fixture.detectChanges();

  /// The [DebugElement] of the routed component, or null when the outlet is
  /// empty.
  DebugElement? get routeDebugElement {
    final outlet = _outlet;
    if (outlet == null || !outlet.isActivated) return null;
    return fixture.debugElement.query((e) => identical(e.componentInstance, outlet.component));
  }

  /// The native element of the routed component, or null when the outlet is
  /// empty.
  Object? get routeNativeElement => routeDebugElement?.nativeElement;

  /// Navigates to [url] and returns the activated component, which must be a
  /// [T]: use a nullable type (or none) when there may be no component.
  Future<T> navigateByUrl<T>(String url) => _runNavigation<T>((router) => router.navigateByUrl(url));

  /// Navigates with [commands] (see [Router.navigate]) and returns the
  /// activated component, as [navigateByUrl] does.
  Future<T> navigate<T>(List<Object?> commands, [NavigationExtras extras = const NavigationExtras()]) =>
      _runNavigation<T>((router) => router.navigate(commands, extras));

  Future<T> _runNavigation<T>(Future<bool> Function(Router router) startNavigation) async {
    final router = TestBed.inject<Router>(Router);
    // Waits for the redirects of the navigation too.
    final navigated = Completer<void>();
    afterNextNavigation(router, navigated.complete);
    await startNavigation(router);
    await navigated.future;
    fixture.detectChanges();
    final outlet = _outlet;
    // The outlet is only empty if nothing was ever rendered: when a guard
    // cancels a later navigation, the previous component stays in place.
    if (outlet != null && outlet.isActivated && outlet.activatedRoute.component != null) {
      final component = outlet.component;
      if (component is T) return component;
      throw StateError('Unexpected routed component type. Expected $T but got ${component.runtimeType}');
    }
    if (null is T) return null as T;
    throw StateError(
        'Unexpected routed component type. Expected $T but the navigation did not activate any component.');
  }
}
