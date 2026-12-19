// Port of angular/packages/core/test/acceptance/tracing_spec.ts (change
// detection and after-render hooks).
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
}
