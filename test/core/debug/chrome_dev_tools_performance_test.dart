// Port of angular/packages/core/test/acceptance/
// chrome_dev_tools_performance_spec.ts.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/debug/chrome_dev_tools_performance.dart' show debugTimeStampSink;
import 'package:ngx_next/src/core/debug/profiler.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import '../transplanted_views/components.ngx.dart';

typedef _Call = ({String label, String? start, String? track, Map<String, String>? detail});

void main() {
  registerTestBedHooks(setUp, tearDown);

  final calls = <_Call>[];
  late void Function() stop;

  setUp(() {
    final previous = debugTimeStampSink;
    addTearDown(() => debugTimeStampSink = previous);
    calls.clear();
    debugTimeStampSink = (label, {start, trackName, color, detail}) =>
        calls.add((label: label, start: start, track: trackName, detail: detail));
    stop = enableProfiling();
    addTearDown(() => stop());
  });

  _Call entry(String label) => calls.firstWhere((call) => call.start != null && call.label.startsWith(label));

  test('records the events of the framework until it is stopped', () {
    final fixture = TestBed.createComponent(ForwardAppNgDef);
    fixture.componentInstance.declare = 'onpush';
    fixture.detectChanges();

    // Every entry starts at a recorded mark.
    final marks = {
      for (final call in calls)
        if (call.start == null) call.label
    };
    for (final call in calls) {
      if (call.start != null) expect((marks.contains(call.start), call.track), (true, 'ngx_next'));
    }
    expect(entry('OnPushDeclare:ngDoCheck').detail,
        {'description': 'Documentation', 'url': endsWith('/guide/components/lifecycle#ngdocheck')});
    expect(entry('Change detection 0').detail!['url'], endsWith('/best-practices/runtime-performance'));
    for (final label in ['Synchronization 0', 'OnPushDeclare']) {
      entry(label);
    }
    expect(calls.map((call) => call.label), contains(allOf(contains('View'), endsWith(' (create)'))));
    expect(calls.map((call) => call.label), contains(allOf(contains('View'), endsWith(' (update)'))));

    stop();
    calls.clear();
    fixture.detectChanges();
    expect(calls, isEmpty);
  });

  test('a missing end event does not break the next ones', () {
    profiler(ProfilerEvent.changeDetectionSyncStart);
    profiler(ProfilerEvent.changeDetectionStart);
    profiler(ProfilerEvent.changeDetectionSyncEnd);
    profiler(ProfilerEvent.outputEnd);
    expect([for (final call in calls) call.label],
        [startsWith('Event_'), startsWith('Event_'), startsWith('Synchronization ')]);
    expect(calls.last.start, calls.first.label);
  });
}
