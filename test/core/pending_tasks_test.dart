// Port of angular/packages/core/test/acceptance/pending_tasks_spec.ts, with
// the cases of the destruction of the application (Angular's
// `PendingTasksInternal.ngOnDestroy`). `ApplicationRef.isStable` is a bool
// here, not an observable.
import 'dart:async';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/change_detection_scheduler.dart' show PendingTasksInternal;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

class _SpyErrorHandler extends ErrorHandler {
  final List<Object> errors = [];

  @override
  void handleError(Object error, [StackTrace? stackTrace]) => errors.add(error);
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  group('PendingTasks', () {
    test('should wait until all tasks are completed', () {
      final pendingTasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      final taskA = pendingTasks.add();
      final taskB = pendingTasks.add();
      final taskC = pendingTasks.add();
      pendingTasks
        ..remove(taskA)
        ..remove(taskB)
        ..remove(taskC);
      expect(pendingTasks.hasPendingTasks, isFalse);
    });

    test('should allow calls to remove the same task multiple times', () {
      final pendingTasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      expect(pendingTasks.hasPendingTasks, isFalse);
      final taskA = pendingTasks.add();
      expect(pendingTasks.hasPendingTasks, isTrue);
      pendingTasks
        ..remove(taskA)
        ..remove(taskA)
        ..remove(taskA);
      expect(pendingTasks.hasPendingTasks, isFalse);
    });

    test('should be tolerant to removal of non-existent ids', () {
      final pendingTasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      expect(pendingTasks.hasPendingTasks, isFalse);
      pendingTasks
        ..remove(123456)
        ..remove(-1)
        ..remove(987654);
      expect(pendingTasks.hasPendingTasks, isFalse);
    });

    test('contributes to applicationRef stableness', () {
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      final pendingTasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      final taskA = pendingTasks.add();
      expect(appRef.isStable, isFalse);
      pendingTasks.remove(taskA);
      expect(appRef.isStable, isTrue);
      final taskB = pendingTasks.add();
      expect(appRef.isStable, isFalse);
      pendingTasks.remove(taskB);
      expect(appRef.isStable, isTrue);
    });

    test('clears the tasks when the application is destroyed: whenStable completes', () async {
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      final pendingTasks = TestBed.inject<PendingTasksInternal>(PendingTasksInternal);
      pendingTasks.add();
      var stable = false;
      unawaited(appRef.whenStable().then((_) => stable = true));
      await Future<void>.delayed(Duration.zero);
      expect(stable, isFalse);
      appRef.destroy();
      await Future<void>.delayed(Duration.zero);
      expect(stable, isTrue);
      expect(pendingTasks.hasPendingTasks, isFalse);
      // A task added after the destruction does not block stability.
      pendingTasks.add();
      expect(pendingTasks.hasPendingTasks, isFalse);
      await expectLater(pendingTasks.whenStable(), completes);
    });
  });

  group('public PendingTasks', () {
    test('should allow adding and removing tasks influencing stability', () async {
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      final pendingTasks = TestBed.inject<PendingTasks>(PendingTasks);
      final removeTaskA = pendingTasks.add();
      expect(appRef.isStable, isFalse);
      removeTaskA();
      // In Angular, stability waits for a tick (the scheduler's notification
      // holds a task until then).
      appRef.tick();
      await Future<void>.value();
      await expectLater(appRef.whenStable(), completes);
      expect(appRef.isStable, isTrue);
    });

    test('should allow blocking stability with run', () async {
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      final pendingTasks = TestBed.inject<PendingTasks>(PendingTasks);
      final completer = Completer<void>();
      pendingTasks.run(() => completer.future);
      expect(appRef.isStable, isFalse);
      completer.complete();
      await expectLater(appRef.whenStable(), completes);
    });

    test('should stop blocking stability if run promise rejects', () async {
      final spy = _SpyErrorHandler();
      // ngx's TestBed rethrows the errors of the application handler unless
      // told otherwise.
      TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, spy)]);
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      final pendingTasks = TestBed.inject<PendingTasks>(PendingTasks);
      final completer = Completer<void>();
      pendingTasks.run(() => completer.future);
      expect(appRef.isStable, isFalse);
      completer.completeError(StateError('rejected'));
      await expectLater(appRef.whenStable(), completes);
      expect(spy.errors, isNotEmpty);
    });

    test('should stop blocking stability if run function throws synchronously', () async {
      final spy = _SpyErrorHandler();
      TestBed.configureTestingModule(rethrowApplicationErrors: false, providers: [ValueProvider(ErrorHandler, spy)]);
      final appRef = TestBed.inject<ApplicationRef>(ApplicationRef);
      final pendingTasks = TestBed.inject<PendingTasks>(PendingTasks);
      pendingTasks.run(() => throw StateError('Sync error'));
      await expectLater(appRef.whenStable(), completes);
      expect(spy.errors, isNotEmpty);
      expect('${spy.errors.last}', contains('Sync error'));
    });

    test('should not report errors if run promise rejects after application is destroyed', () async {
      final spy = _SpyErrorHandler();
      TestBed.configureTestingModule(providers: [ValueProvider(ErrorHandler, spy)]);
      final pendingTasks = TestBed.inject<PendingTasks>(PendingTasks);
      final completer = Completer<void>();
      pendingTasks.run(() => completer.future);
      TestBed.resetTestingModule();
      completer.completeError(StateError('late rejection'));
      await Future<void>.value();
      await Future<void>.value();
      expect(spy.errors, isEmpty);
    });
  });
}
