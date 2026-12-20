// Port of angular/packages/core/test/acceptance/tracing_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';
import 'util.dart';

class _Snapshot implements TracingSnapshot {
  _Snapshot(this.actions);
  final List<TracingAction> actions;
  @override
  T run<T>(TracingAction action, T Function() fn) {
    actions.add(action);
    return fn();
  }

  @override
  void dispose() {}
}

class _Tracing extends TracingService {
  final actions = <TracingAction>[];
  int snapshots = 0;
  @override
  TracingSnapshot snapshot(TracingSnapshot? linkedSnapshot) {
    snapshots++;
    return _Snapshot(actions);
  }

  final listeners = <String>[];
  int clicks = 0;
  @override
  void Function(DomEvent) wrapEventListener(Object element, String eventName, void Function(DomEvent event) handler) {
    listeners.add(eventName);
    if (eventName != 'click') return handler;
    return (event) {
      clicks++;
      handler(event);
    };
  }

  final created = <String?>[];
  @override
  T componentCreate<T>(String? className, T Function() fn) {
    created.add(className);
    return fn();
  }
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('runs change detection and the first run of a hook in their snapshots', () {
    final tracing = _Tracing();
    TestBed.configureTestingModule(
        providers: [browser, provideZoneChangeDetection(), ValueProvider(TRACING_SERVICE, tracing)]);
    onConstruct = () => afterEveryRender(() {});
    addTearDown(() => onConstruct = () {});

    final fixture = TestBed.createComponent(HookCmpNgDef);
    fixture.changeDetectorRef.markForCheck();
    fixture.detectChanges();
    expect(tracing.actions, contains(TracingAction.changeDetection));
    expect(tracing.actions.where((a) => a == TracingAction.afterNextRender), hasLength(1));
    expect(tracing.snapshots, greaterThan(0));

    tracing.actions.clear();
    fixture.changeDetectorRef.markForCheck();
    fixture.detectChanges();
    // Later runs of the hook are not attributed to its registration.
    expect(tracing.actions, [TracingAction.changeDetection]);
  });

  test('wraps the event listeners', () {
    final tracing = _Tracing();
    TestBed.configureTestingModule(providers: [browser, ValueProvider(TRACING_SERVICE, tracing)]);
    final fixture = TestBed.createComponent(TracedListenersCmpNgDef)..detectChanges();
    expect(tracing.listeners, ['click', 'mousedown']);
    expect(tracing.clicks, 0);
    dispatchEvent(fixture.debugElement.query(By.css('button'))!.nativeElement, 'click');
    expect(tracing.clicks, 1);
  });

  test('traces component creations', () {
    final tracing = _Tracing();
    TestBed.configureTestingModule(providers: [browser, ValueProvider(TRACING_SERVICE, tracing)]);
    final fixture = TestBed.createComponent(TracedAppNgDef)..detectChanges();
    // A component's view is created with the component, where Ivy renders the
    // child views after the parent's creation pass: each grandchild follows
    // its parent here.
    const initial = ['TracedApp', 'TracedChild', 'TracedGrandChild', 'TracedChild', 'TracedGrandChild'];
    expect(tracing.created, initial);

    fixture.componentInstance.showExtra.set(true);
    fixture.detectChanges();
    expect(tracing.created, [...initial, 'TracedExtra']);
  });
}
