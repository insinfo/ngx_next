// Zone-based change detection (`provideZoneChangeDetection`): the
// "Angular with scheduler and ZoneJS" cases of
// angular/packages/core/test/change_detection_scheduler_spec.ts, plus the
// application integration (bootstrap in the zone, NgZone ticks, stability,
// error forwarding, SSR), with hand-written views shaped like the compiler's
// output.
import 'dart:async';

import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart';
import 'package:ngx_next/src/core/render/after_render.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/core/zone/ng_zone.dart';
import 'package:ngx_next/src/core/zone/ng_zone_scheduling.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:ngx_next/testing.dart' show TestBed;
import 'package:test/test.dart';

import '../after_render/components.ngx.dart';

/// What the component does in `ngOnInit` (inside the zone at bootstrap).
enum _Init { nothing, timer, future, stream, throwInTimer }

_Init _init = _Init.nothing;

class ZoneComponent implements OnInit, DoCheck {
  final bool constructedInZone = NgZone.isInAngularZone();
  String text = 'initial';
  final count = signal(0);
  int clicks = 0;
  ChangeDetectorRef? markOnCheck;
  late void Function(Object?) outputHandler;

  @override
  void ngOnInit() {
    switch (_init) {
      case _Init.nothing:
        break;
      case _Init.timer:
        Timer(const Duration(milliseconds: 5), () => text = 'timer');
      case _Init.future:
        Future<void>.delayed(const Duration(milliseconds: 5)).then((_) => text = 'future');
      case _Init.stream:
        final c = StreamController<String>();
        c.stream.listen((v) => text = v);
        Timer(const Duration(milliseconds: 5), () => c.add('stream'));
      case _Init.throwInTimer:
        Timer(const Duration(milliseconds: 5), () => throw StateError('timer error'));
    }
  }

  @override
  void ngDoCheck() => markOnCheck?.markForCheck();

  void onClick() {
    clicks++;
    text = 'clicked';
  }
}

// <p>{{ text }}</p><span>{{ count() }}</span><button (click)="onClick()">
final class _ZoneView extends ComponentView<ZoneComponent> {
  _ZoneView(super.ref);

  late Object _t0;
  late Object _t1;
  Object? _b0 = unset;
  Object? _b1 = unset;

  @override
  void createView() {
    final r = renderer;
    final host = hostElement;
    final p = r.createElement('p');
    r.appendChild(host, p);
    _t0 = r.createText('');
    r.appendChild(p, _t0);
    final span = r.createElement('span');
    r.appendChild(host, span);
    _t1 = r.createText('');
    r.appendChild(span, _t1);
    final button = r.createElement('button');
    r.appendChild(host, button);
    listen(button, 'click', (_) => ctx.onClick());
    // A directive output's handler (not a DOM listener: it runs in the zone
    // of whoever emits).
    ctx.outputHandler = wrapListener<Object?>((_) => ctx.onClick());
  }

  @override
  void updateView() {
    final v0 = str(ctx.text);
    if (bindingUpdated(_b0, v0)) {
      _b0 = v0;
      renderer.setValue(_t0, v0);
    }
    final v1 = str(ctx.count());
    if (bindingUpdated(_b1, v1)) {
      _b1 = v1;
      renderer.setValue(_t1, v1);
    }
  }
}

final zoneDef = ComponentDef<ZoneComponent>(
  type: ZoneComponent,
  selector: 'app-zone',
  factory: ZoneComponent.new,
  template: _ZoneView.new,
);

/// A server renderer that keeps the DOM listeners, bound to the zone like
/// the browser renderer does, so tests can click.
class _ClickRenderer extends ServerRenderer {
  _ClickRenderer(super.document);

  final listeners = <void Function(DomEvent)>[];

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) {
    final bound = bindEventListenerToZone(callback);
    listeners.add(bound);
    return () => listeners.remove(bound);
  }

  /// Dispatches a click from outside any Angular zone, like the browser.
  void click() => Zone.root.run(() => listeners.first(_ClickEvent()));
}

class _ClickEvent implements DomEvent {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _CollectingErrorHandler extends ErrorHandler {
  final errors = <Object>[];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

class _App {
  _App(this.app, this.doc, this.renderer, this.ref);
  final ApplicationRef app;
  final SDocument doc;
  final _ClickRenderer renderer;
  final ComponentRef<ZoneComponent> ref;

  String get text => doc.querySelector('p')!.textContent;
  String get count => doc.querySelector('span')!.textContent;
  NgZone get ngZone => app.injector.get<NgZone>(NgZone);
  ZonelessScheduler get scheduler => app.scheduler;
}

Future<_App> boot({List<Object> providers = const [], _Init init = _Init.nothing}) async {
  _init = init;
  final doc = SDocument();
  doc.body.appendChild(SElement('app-zone'));
  final renderer = _ClickRenderer(doc);
  final app = await createApplicationRef(
    renderer: renderer,
    platformId: 'browser',
    document: doc,
    providers: providers,
  );
  final ref = app.bootstrap(zoneDef);
  addTearDown(app.destroy);
  return _App(app, doc, renderer, ref);
}

Future<void> settle([int ms = 30]) => Future<void>.delayed(Duration(milliseconds: ms));

int countRenders(ApplicationRef app) {
  var renders = 0;
  afterEveryRender(() => renders++, injector: app.injector);
  return renders;
}

void main() {
  group('provideZoneChangeDetection', () {
    test('provides an NgZone, zoneless stays the default', () async {
      final zoneless = await boot();
      expect(zoneless.ngZone, isA<NoopNgZone>());
      expect(zoneless.app.injector.get<bool>(ZONELESS_ENABLED), isTrue);
      expect(zoneless.app.injector.get<bool>(PROVIDED_NG_ZONE), isFalse);
      expect(zoneless.ref.instance.constructedInZone, isFalse);

      final zoned = await boot(providers: [provideZoneChangeDetection()]);
      expect(zoned.ngZone, isNot(isA<NoopNgZone>()));
      expect(zoned.app.injector.get<bool>(ZONELESS_ENABLED), isFalse);
      expect(zoned.app.injector.get<bool>(PROVIDED_NG_ZONE), isTrue);
      expect(zoned.app.injector.get<bool>(SCHEDULE_IN_ROOT_ZONE), isFalse);
    });

    test('passes the coalescing options to the NgZone', () async {
      final a = await boot(providers: [provideZoneChangeDetection(eventCoalescing: true)]);
      expect(a.ngZone.shouldCoalesceEventChangeDetection, isTrue);
      expect(a.ngZone.shouldCoalesceRunChangeDetection, isFalse);
      final b = await boot(providers: [provideZoneChangeDetection(runCoalescing: true, scheduleInRootZone: true)]);
      expect(b.ngZone.shouldCoalesceRunChangeDetection, isTrue);
      expect(b.app.injector.get<bool>(SCHEDULE_IN_ROOT_ZONE), isTrue);
    });

    test('bootstraps the root component inside the Angular zone', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      expect(a.ref.instance.constructedInZone, isTrue);
      expect(a.text, 'initial');
    });

    test('runs environment and application initializers inside the Angular zone', () async {
      bool? envInZone;
      bool? appInZone;
      await boot(providers: [
        provideZoneChangeDetection(),
        EnvironmentInitializer(() => envInZone = NgZone.isInAngularZone()),
        provideAppInitializer(() => appInZone = NgZone.isInAngularZone()),
      ]);
      expect(envInZone, isTrue);
      expect(appInZone, isTrue);
    });

    test('environment initializers can inject the ApplicationRef', () async {
      ApplicationRef? injected;
      final a = await boot(providers: [EnvironmentInitializer(() => injected = inject<ApplicationRef>(ApplicationRef))]);
      expect(injected, same(a.app));
    });
  });

  group('plain fields mutated in async callbacks', () {
    for (final (init, expected) in [
      (_Init.timer, 'timer'),
      (_Init.future, 'future'),
      (_Init.stream, 'stream'),
    ]) {
      test('update the view with zones (${init.name})', () async {
        final a = await boot(providers: [provideZoneChangeDetection()], init: init);
        expect(a.text, 'initial');
        // The pending timer keeps the application unstable.
        expect(a.app.isStable, isFalse);
        await a.app.whenStable();
        expect(a.text, expected);
      });

      test('do not update the view without zones (${init.name})', () async {
        final a = await boot(init: init);
        await a.app.whenStable();
        await settle();
        expect(a.ref.instance.text, expected);
        expect(a.text, 'initial');
      });
    }

    test('a click handler updates the view with zones (the zone ticks)', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      a.renderer.click();
      // The listener ran in the zone: it ticked synchronously when it left.
      expect(a.text, 'clicked');
    });

    test('a click handler updates the view without zones (the listener notifies)', () async {
      final a = await boot();
      a.renderer.click();
      await a.app.whenStable();
      expect(a.text, 'clicked');
    });

    test('event coalescing ticks once, in the next frame', () async {
      final a = await boot(providers: [provideZoneChangeDetection(eventCoalescing: true)]);
      await a.app.whenStable();
      var renders = 0;
      afterEveryRender(() => renders++, injector: a.app.injector);
      a.renderer.click();
      a.renderer.click();
      expect(a.text, 'initial');
      await a.app.whenStable();
      expect(a.text, 'clicked');
      expect(renders, 1);
    });
  });

  group('Angular with scheduler and zones', () {
    test('will not schedule change detection if listener callback is outside the zone', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      var renders = 0;
      afterEveryRender(() => renders++, injector: a.app.injector);
      await a.app.whenStable();
      await settle();
      expect(renders, 1);
      a.ngZone.runOutsideAngular(() => a.ref.instance.outputHandler(null));
      expect(a.app.isStable, isTrue);
      await a.app.whenStable();
      await settle();
      expect(a.ref.instance.clicks, 1);
      expect(renders, 1);
    });

    test('updating signal outside of zone still schedules update when in hybrid mode', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      a.ngZone.runOutsideAngular(() => a.ref.instance.count.set(1));
      expect(a.app.isStable, isFalse);
      await a.app.whenStable();
      expect(a.count, '1');
    });

    test('updating signal in another "Angular" zone schedules update when in hybrid mode', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      final differentAngularZone = Zone.root.run(() => NgZone());
      differentAngularZone.run(() => a.ref.instance.count.set(2));
      expect(a.app.isStable, isFalse);
      await a.app.whenStable();
      expect(a.count, '2');
    });

    test('updating signal in a child zone of Angular does not schedule extra CD', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      final childZone = a.ngZone.run(() => Zone.current.fork());
      final scheduled = childZone.run(() {
        a.ref.instance.count.set(3);
        return a.scheduler.hasScheduledTick;
      });
      expect(scheduled, isFalse);
      // The zone ticked when the child zone's run left it.
      expect(a.count, '3');
    });

    test('updating signal in a child Angular zone of Angular does not schedule extra CD', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      final childAngularZone = a.ngZone.run(() => NgZone());
      final scheduled = childAngularZone.run(() {
        a.ref.instance.count.set(4);
        return a.scheduler.hasScheduledTick;
      });
      expect(scheduled, isFalse);
    });

    test('should not run change detection twice if notified during AppRef.tick', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      // Notify the scheduler every time the component is checked.
      a.ref.instance.markOnCheck = a.ref.changeDetectorRef;
      var changeDetectionRuns = 0;
      afterEveryRender(() => changeDetectionRuns++, injector: a.app.injector);
      // The render hook does not notify the scheduler (see above): this tick
      // stands for the first render.
      a.app.tick();
      await a.app.whenStable();
      await settle();
      expect(changeDetectionRuns, 1);

      // Call tick manually.
      a.app.tick();
      await a.app.whenStable();
      await settle();
      // Only one more render rather than one for tick and one for the
      // scheduled run.
      expect(changeDetectionRuns, 2);
    });

    test('does not cause double change detection with run coalescing', () async {
      final a = await boot(providers: [provideZoneChangeDetection(runCoalescing: true)]);
      await a.app.whenStable();
      await settle();
      var ticks = 0;
      afterEveryRender(() => ticks++, injector: a.app.injector);
      await a.app.whenStable();
      await settle();
      ticks = 0;
      a.ref.instance.count.set(5);
      await a.app.whenStable();
      await settle();
      expect(ticks, 1);
      expect(a.count, '5');
    });

    test('does not cause double change detection with run coalescing when both schedulers are notified', () async {
      final a = await boot(providers: [provideZoneChangeDetection(runCoalescing: true)]);
      afterEveryRender(() {}, injector: a.app.injector);
      await a.app.whenStable();
      await settle();
      var ticks = 0;
      afterEveryRender(() => ticks++, injector: a.app.injector);
      await a.app.whenStable();
      await settle();
      ticks = 0;
      // Notifies the zoneless scheduler.
      a.ref.instance.count.set(6);
      // Notifies the zone scheduler.
      a.ngZone.run(() {});
      await a.app.whenStable();
      await settle();
      expect(ticks, 1);
      expect(a.count, '6');
    });

    test('markForCheck schedules change detection (fakeAsync-free variant of "can run inside fakeAsync zone")',
        () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      a.ref.instance.text = 'marked';
      a.ref.changeDetectorRef.markForCheck();
      expect(a.text, 'initial');
      await a.app.whenStable();
      expect(a.text, 'marked');
    });

    test('root effects run in the zone they were created in', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      final trigger = signal(0);
      final log = <String>[];
      void createEffect(String name) => a.app.injector.runInContext(() => effect((_) {
            log.add('$name ${trigger()} ${NgZone.isInAngularZone()}');
          }));
      a.ngZone.run(() => createEffect('in'));
      a.ngZone.runOutsideAngular(() {
        createEffect('out');
        createEffect('out2');
      });
      a.ngZone.run(() => createEffect('in2'));
      await a.app.whenStable();
      expect(log, ['in 0 true', 'out 0 false', 'out2 0 false', 'in2 0 true']);

      // Whatever the zone of the tick.
      log.clear();
      a.ngZone.runOutsideAngular(() {
        trigger.set(1);
        a.app.tick();
      });
      expect(log, ['in 1 true', 'out 1 false', 'out2 1 false', 'in2 1 true']);
    });

    test('view effects run in the zone they were created in', () async {
      TestBed.configureTestingModule(providers: [provideZoneChangeDetection()]);
      final trigger = signal(0);
      final log = <String>[];
      onConstruct = () {
        effect((_) => log.add('in ${trigger()} ${NgZone.isInAngularZone()}'));
        inject<NgZone>(NgZone).runOutsideAngular(() {
          effect((_) => log.add('out ${trigger()} ${NgZone.isInAngularZone()}'));
        });
      };
      addTearDown(() {
        onConstruct = () {};
        TestBed.resetTestingModule();
      });
      final fixture = TestBed.createComponent(HookCmpNgDef)..detectChanges();
      expect(log, ['in 0 true', 'out 0 false']);
      log.clear();
      trigger.set(1);
      fixture.detectChanges();
      expect(log, ['in 1 true', 'out 1 false']);
    });

    test('explicit ApplicationRef.tick from outside the Angular zone does not report errors', () async {
      final handler = _CollectingErrorHandler();
      final a = await boot(providers: [provideZoneChangeDetection(), ValueProvider(ErrorHandler, handler)]);
      await a.app.whenStable();
      a.ref.instance.count.set(7);
      a.ngZone.runOutsideAngular(a.app.tick);
      expect(handler.errors, isEmpty);
      expect(a.count, '7');
    });
  });

  group('stability and errors', () {
    test('the application is unstable while the zone has pending timers', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      await a.app.whenStable();
      expect(a.app.isStable, isTrue);
      final timer = a.ngZone.run(() => Timer(const Duration(hours: 1), () {}));
      // Stability is updated in a microtask after `onStable`.
      await Future<void>.value();
      expect(a.app.isStable, isFalse);
      var stable = false;
      unawaited(a.app.whenStable().then((_) => stable = true));
      await settle();
      expect(stable, isFalse);
      // Cancelling the timer outside a zone turn does not re-check
      // stability (as with Zone.js, where only `onStable` does); the next
      // turn does.
      timer.cancel();
      a.ngZone.run(() {});
      await settle();
      expect(stable, isTrue);
    });

    test('periodic timers created outside the Angular zone do not keep it unstable', () async {
      final a = await boot(providers: [provideZoneChangeDetection()]);
      final timer = a.ngZone.runOutsideAngular(() => Timer.periodic(const Duration(milliseconds: 1), (_) {}));
      await a.app.whenStable();
      timer.cancel();
    });

    test('errors in the zone reach the ErrorHandler', () async {
      final handler = _CollectingErrorHandler();
      final a = await boot(
          providers: [provideZoneChangeDetection(), ValueProvider(ErrorHandler, handler)], init: _Init.throwInTimer);
      await a.app.whenStable();
      expect(handler.errors, [isA<StateError>()]);
    });

    test('destroying the application stops the zone scheduling', () async {
      final a = await boot(providers: [provideZoneChangeDetection()], init: _Init.timer);
      final zone = a.ngZone;
      a.app.destroy();
      await settle();
      // The timer still fired in the zone; nothing ticked the destroyed app.
      expect(a.ref.instance.text, 'timer');
      expect(zone.isStable, isTrue);
    });

    test('warns in dev mode when both zone and zoneless are provided', () async {
      final printed = <String>[];
      await runZoned(
        () => boot(providers: [provideZonelessChangeDetection(), provideZoneChangeDetection()]),
        zoneSpecification: ZoneSpecification(print: (self, parent, zone, line) => printed.add(line)),
      );
      expect(printed, [startsWith('NG0408')]);
    });
  });

  group('server rendering', () {
    const shell = '<html><head></head><body><app-zone></app-zone></body></html>';

    test('waits for the zone to be stable with provideZoneChangeDetection', () async {
      _init = _Init.timer;
      final html = await renderApplication(zoneDef, document: shell, providers: [provideZoneChangeDetection()]);
      expect(html, contains('<p>timer</p>'));
    });

    test('does not wait for timers without zones', () async {
      _init = _Init.timer;
      final html = await renderApplication(zoneDef, document: shell);
      expect(html, contains('<p>initial</p>'));
    });
  });

  group('PendingTasksInternal', () {
    test('whenStable completes when ZoneStablePendingTask removes its task', () async {
      final tasks = PendingTasksInternal();
      final zone = NgZone();
      final stable = ZoneStablePendingTask(zone, tasks);
      zone.run(stable.initialize);
      final timer = zone.run(() => Timer(const Duration(milliseconds: 5), () {}));
      await Future<void>.value();
      expect(tasks.hasPendingTasks, isTrue);
      await tasks.whenStable();
      expect(timer.isActive, isFalse);
      stable.ngOnDestroy();
    });
  });
}
