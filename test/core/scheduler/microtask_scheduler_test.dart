// The notifications received right after a tick are handled before the browser
// paints (`switchToMicrotaskScheduler`;
// angular/packages/core/test/change_detection_scheduler_spec.ts).
@TestOn('vm')
library;

import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/server.dart';
import 'package:ngx_next/src/common/errors.dart' show RuntimeError;
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:test/test.dart';

import 'microtask_scheduler_test.ngx.dart';

@Component(selector: 'app-root', template: '{{ thing }}')
class ChangesInMicrotask implements AfterViewInit {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  String thing = 'initial';

  @override
  void ngAfterViewInit() => scheduleMicrotask(() {
        thing = 'new';
        cdr.markForCheck();
      });
}

@Component(selector: 'app-root', template: '')
class NeverStable implements DoCheck {
  final ChangeDetectorRef cdr = inject<ChangeDetectorRef>(ChangeDetectorRef);
  int checks = 0;

  @override
  void ngDoCheck() {
    checks++;
    scheduleMicrotask(cdr.markForCheck);
  }
}

void main() {
  late List<void Function()> frames;
  setUp(() => frames = []);

  Future<ApplicationRef> createApp([List<Object> providers = const []]) {
    final document = parseDocument('<html><head></head><body><app-root></app-root></body></html>');
    return createApplicationRef(
      renderer: ServerRenderer(document),
      platformId: 'browser',
      document: document,
      frameScheduler: frames.add,
      providers: providers,
    );
  }

  String textOf(ComponentRef<Object?> ref) => (ref.hostElement as SElement).textContent;

  test('changes made in a microtask of a tick reach the same frame', () async {
    final app = await createApp();
    final ref = app.bootstrap(ChangesInMicrotaskNgDef);
    final frame = Completer<String>();
    // The microtasks of a frame run before the browser paints it.
    Timer.run(() => frame.complete(textOf(ref)));
    expect(await frame.future, 'new');
    await app.whenStable();
    expect(textOf(ref), 'new');

    // Only the microtasks: later changes wait for a frame.
    await Future<void>.delayed(Duration.zero);
    frames.clear();
    ref.instance.thing = 'later';
    ref.instance.cdr.markForCheck();
    await Future<void>.microtask(() {});
    expect(textOf(ref), 'new');
    expect(frames, hasLength(1));
    frames.single();
    expect(textOf(ref), 'later');
    await app.whenStable();
    app.destroy();
  });

  test('a manual tick also handles the changes of its microtasks', () async {
    final app = await createApp();
    final ref = app.bootstrap(ChangesInMicrotaskNgDef);
    await app.whenStable();
    await Future<void>.delayed(Duration.zero);
    frames.clear();
    scheduleMicrotask(() {
      ref.instance.thing = 'changed';
      ref.instance.cdr.markForCheck();
    });
    app.tick();
    await app.whenStable();
    expect(frames, isEmpty);
    expect(textOf(ref), 'changed');
    app.destroy();
  });

  test('endless notifications within the event loop are an error', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      final app = await createApp();
      final ref = app.bootstrap(NeverStableNgDef);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(ref.instance.checks, inInclusiveRange(100, 110));
      app.destroy();
    }, (e, st) => errors.add(e));
    final error = errors.single as RuntimeError;
    expect(error.code, 103);
    expect(error.message, allOf(contains('endless change notifications'), contains('markForCheck'), contains('notify')));
  });
}
