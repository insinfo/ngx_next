// Port of angular/packages/core/test/acceptance/environment_injector_spec.ts
// (`runInContext` is `runInInjectionContext`, see di_test.dart) and
// pending_tasks_spec.ts.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

class Service {}

const InjectionToken<bool> environmentScoped =
    InjectionToken<bool>('env-scoped token', providedIn: 'environment', factory: _true);
bool _true() => true;

class RecordingErrorHandler extends ErrorHandler {
  final List<Object> errors = [];
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  EnvironmentInjector create(List<Object> providers, [EnvironmentInjector? parent]) => createEnvironmentInjector(
      providers, parent ?? TestBed.inject<EnvironmentInjector>(EnvironmentInjector));

  group('EnvironmentInjector', () {
    test('is destroyed once, with its services', () {
      final injector = create([const ClassProvider(Service, Service.new)]);
      var destroyed = 0;
      injector.onDestroy(() => destroyed++);
      expect(injector.get<Service>(Service), isA<Service>());
      injector.destroy();
      expect(destroyed, 1);
      expect(() => injector.get<Service>(Service), throwsA(predicate((e) => '$e'.contains('NG0205'))));
    });

    test('a destroy callback may unregister itself', () {
      final log = <String>[];
      final injector = create(const []);
      final ref = injector.get<DestroyRef>(DestroyRef);
      late final void Function() unregister;
      unregister = ref.onDestroy(() {
        log.add('first');
        unregister();
      });
      ref.onDestroy(() => log.add('second'));
      injector.destroy();
      expect(log, ['first', 'second']);
    });

    test('sees the providers of its parent, and hides them with its own', () {
      final parent = create([const ClassProvider(Service, Service.new), const ValueProvider('token', 'parent')]);
      final child = create([const ValueProvider('token', 'child')], parent);
      expect(child.get<Service>(Service), same(parent.get<Service>(Service)));
      expect(child.get<String>('token'), 'child');
    });

    test('provides itself', () {
      final injector = create(const []);
      expect(injector.get<Injector>(Injector), same(injector));
      expect(injector.get<EnvironmentInjector>(EnvironmentInjector), same(injector));
    });

    test('adopts the services provided in an environment', () {
      expect(create(const []).get<bool>(environmentScoped), isTrue);
    });

    test('runs its initializers, which may inject', () {
      String? injected;
      final provider = provideEnvironmentInitializer(() => injected = inject<String>('token'));
      expect(injected, isNull);
      create([const ValueProvider('token', 'test'), provider]);
      expect(injected, 'test');
    });
  });

  group('PendingTasksInternal', () {
    test('tolerates the removal of removed and unknown tasks', () {
      final tasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      expect(tasks.hasPendingTasks, isFalse);
      final ids = [tasks.add(), tasks.add(), tasks.add()];
      for (final id in [ids[0], ids[0], 1234, ids[1]]) {
        tasks.remove(id);
        expect(tasks.hasPendingTasks, isTrue);
      }
      tasks.remove(ids[2]);
      expect(tasks.hasPendingTasks, isFalse);
    });

    test('makes the application unstable', () {
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final tasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      for (var i = 0; i < 2; i++) {
        final id = tasks.add();
        expect(app.isStable, isFalse);
        tasks.remove(id);
        expect(app.isStable, isTrue);
      }
    });
  });

  group('PendingTasks', () {
    late RecordingErrorHandler handler;
    void configure() {
      handler = RecordingErrorHandler();
      TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, handler)]);
    }

    test('a removed task keeps the application unstable until the next tick', () async {
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final remove = TestBed.inject<PendingTasks>(PendingTasks).add();
      expect(app.isStable, isFalse);
      remove();
      expect(app.isStable, isFalse);
      app.tick();
      await Future<void>.value();
      expect(app.isStable, isTrue);
    });

    test('run blocks the stability until the future completes, or fails', () async {
      configure();
      final app = TestBed.inject<ApplicationRef>(ApplicationRef);
      final tasks = TestBed.inject<PendingTasks>(PendingTasks);
      for (final fails in [false, true]) {
        final completer = Completer<void>();
        tasks.run(() => completer.future);
        expect(app.isStable, isFalse);
        fails ? completer.completeError('rejected') : completer.complete();
        await app.whenStable();
        expect(handler.errors, fails ? ['rejected'] : isEmpty);
      }
      tasks.run(() => throw StateError('Sync error'));
      await app.whenStable();
      expect('${handler.errors.last}', contains('Sync error'));
    });

    test('errors are not reported after the application is destroyed', () async {
      configure();
      final completer = Completer<void>();
      TestBed.inject<PendingTasks>(PendingTasks).run(() => completer.future);
      TestBed.resetTestingModule();
      completer.completeError('late rejection');
      await Future<void>.delayed(Duration.zero);
      expect(handler.errors, isEmpty);
    });
  });
}
