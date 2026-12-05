import 'package:ngx_next/src/core/debug/debug.dart';
import 'package:ngx_next/src/core/render/renderer.dart' show DomEvent;
import 'package:test/test.dart';

import 'debug_test_support.dart';

String _describe(ProfilerEvent e, Object? instance, Object? fn) {
  final who = switch (instance) {
    null => '',
    HelloComponent() => '(Hello${fn is String ? '.$fn' : ''})',
    _ => '(${instance.runtimeType})',
  };
  return '${e.name}$who';
}

void main() {
  tearDown(() => setProfiler(null));

  test('setProfiler adds, removes and clears profilers', () {
    final a = <ProfilerEvent>[];
    final b = <ProfilerEvent>[];
    expect(profilerEnabled, isFalse);
    final removeA = setProfiler((e, _, __) => a.add(e));
    setProfiler((e, _, __) => b.add(e));
    expect(profilerEnabled, isTrue);
    profiler(ProfilerEvent.changeDetectionStart);
    removeA();
    profiler(ProfilerEvent.changeDetectionEnd);
    expect(a, [ProfilerEvent.changeDetectionStart]);
    expect(b, [ProfilerEvent.changeDetectionStart, ProfilerEvent.changeDetectionEnd]);
    setProfiler(null);
    expect(profilerEnabled, isFalse);
  });

  test('bootstrap and first change detection emit events in order', () async {
    final events = <String>[];
    setProfiler((e, i, fn) => events.add(_describe(e, i, fn)));
    final (app, _) = await bootHello();
    app.bootstrap(helloDef);
    await app.whenStable();

    expect(events.take(2), ['bootstrapApplicationStart', 'bootstrapApplicationEnd']);
    expect(
      events,
      containsAllInOrder([
        'bootstrapComponentStart',
        'templateCreateStart(Hello)',
        'templateCreateEnd(Hello)',
        'bootstrapComponentEnd(ComponentRef<HelloComponent>)',
      ]),
    );
    expect(
      events,
      containsAllInOrder([
        'changeDetectionStart',
        'changeDetectionSyncStart',
        'lifecycleHookStart(Hello.ngOnInit)',
        'lifecycleHookEnd(Hello.ngOnInit)',
        'lifecycleHookStart(Hello.ngDoCheck)',
        'lifecycleHookEnd(Hello.ngDoCheck)',
        'templateUpdateStart(Hello)',
        'templateUpdateEnd(Hello)',
        'changeDetectionSyncEnd',
        'changeDetectionEnd',
      ]),
    );
    // Start/end events are balanced.
    for (final kind in ['templateCreate', 'templateUpdate', 'lifecycleHook', 'changeDetection', 'changeDetectionSync']) {
      final starts = events.where((e) => e.startsWith('${kind}Start')).length;
      final ends = events.where((e) => e.startsWith('${kind}End')).length;
      expect(starts, ends, reason: kind);
    }
    // The @if embedded view is created inside the component's update pass.
    final updateStart = events.indexOf('templateUpdateStart(Hello)');
    final updateEnd = events.indexOf('templateUpdateEnd(Hello)');
    final embeddedCreate = events.indexWhere((e) => e.startsWith('templateCreateStart('), updateStart);
    expect(embeddedCreate, inInclusiveRange(updateStart, updateEnd));
  });

  test('listeners emit output events around the handler, then change detection', () async {
    final (app, doc) = await bootHello();
    app.bootstrap(helloDef);
    await app.whenStable();
    final events = <String>[];
    setProfiler((e, i, fn) => events.add(_describe(e, i, fn)));
    final click = getListeners(doc.querySelector('button')!).single;
    click.callback(_Event());
    await app.whenStable();
    expect(events.take(2), ['outputStart(Hello.click)', 'outputEnd(Hello.click)']);
    expect(events, containsAllInOrder(['changeDetectionStart', 'templateUpdateStart(Hello)', 'changeDetectionEnd']));
  });

  test('no events are emitted without a profiler', () async {
    final (app, _) = await bootHello();
    app.bootstrap(helloDef);
    await app.whenStable();
    expect(profilerEnabled, isFalse);
  });
}

class _Event implements DomEvent {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
