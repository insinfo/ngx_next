// Port of angular/packages/service-worker/worker/test/idle_spec.ts.
import 'dart:io';

import 'package:ngx_next/src/service_worker/worker/api.dart';
import 'package:ngx_next/src/service_worker/worker/idle.dart';
import 'package:ngx_next/src/service_worker/worker/testing/scope.dart';
import 'package:test/test.dart';

/// `{log: (v, context) => console.error(v, context)}`.
class _ConsoleErrorLogger implements DebugLogger {
  @override
  void log(Object value, [String context = '']) => stderr.writeln('$value $context');
}

void main() {
  group('IdleScheduler', () {
    late SwTestHarness scope;
    late IdleScheduler idle;

    setUp(() {
      scope = SwTestHarnessBuilder().build();
      idle = IdleScheduler(scope, 1000, 3000, _ConsoleErrorLogger());
    });

    // Validate that a single idle task executes when trigger()
    // is called and the idle timeout passes.
    test('executes scheduled work on time', () async {
      // Set up a single idle task to set the completed flag to true when it runs.
      var completed = false;
      idle.schedule('work', () async {
        completed = true;
      });

      // Simply scheduling the task should not cause it to execute.
      expect(completed, false);

      // Trigger the idle mechanism. This returns a Future that should complete
      // once the idle timeout has passed.
      final trigger = idle.trigger();

      // Advance the clock beyond the idle timeout, causing the idle tasks to run.
      scope.advance(1100);

      // It should now be possible to wait for the trigger, and for the idle queue
      // to be empty.
      await trigger;
      await idle.empty;

      // The task should now have run.
      expect(completed, true);
    });

    test('waits for multiple tasks to complete serially', () async {
      // Schedule several tasks that will increase a counter according to its
      // current value. If these tasks execute in parallel, the writes to the counter
      // will race, and the test will fail.
      var counter = 2;
      idle.schedule('double counter', () async {
        var local = counter;
        await Future<void>.value();
        local *= 2;
        await Future<void>.value();
        counter = local * 2;
      });
      idle.schedule('triple counter', () async {
        // If this expect fails, it is logged by the scheduler and the final
        // `expect` below fails.
        expect(counter, 8);

        // Multiply the counter by 3 twice.
        var local = counter;
        await Future<void>.value();
        local *= 3;
        await Future<void>.value();
        counter = local * 3;
      });

      // Trigger the idle mechanism once.
      final trigger = idle.trigger();

      // Advance the clock beyond the idle timeout, causing the idle tasks to run, and
      // wait for them to complete.
      scope.advance(1100);
      await trigger;
      await idle.empty;

      // Assert that both tasks executed in the correct serial sequence by validating
      // that the counter reached the correct value.
      expect(counter, 2 * 2 * 2 * 3 * 3);
    });

    // Validate that a single idle task does not execute until trigger() has been called
    // and sufficient time passes without it being called again.
    test('does not execute work until timeout passes with no triggers', () async {
      // Set up a single idle task to set the completed flag to true when it runs.
      var completed = false;
      idle.schedule('work', () async {
        completed = true;
      });

      // Trigger the queue once. This trigger will start a timer for the idle timeout,
      // but another trigger() will be called before that timeout passes.
      final firstTrigger = idle.trigger();

      // Advance the clock a little, but not enough to actually cause tasks to execute.
      scope.advance(500);

      // Assert that the task has not yet run.
      expect(completed, false);

      // Next, trigger the queue again.
      final secondTrigger = idle.trigger();

      // Advance the clock beyond the timeout for the first trigger, but not the second.
      // This should cause the first trigger to resolve, but without running the task.
      scope.advance(600);
      await firstTrigger;
      expect(completed, false);

      // Schedule a third trigger. This is the one that will eventually resolve the task.
      final thirdTrigger = idle.trigger();

      // Again, advance beyond the second trigger and verify it didn't resolve the task.
      scope.advance(500);
      await secondTrigger;
      expect(completed, false);

      // Finally, advance beyond the third trigger, which should cause the task to be
      // executed finally.
      scope.advance(600);
      await thirdTrigger;
      await idle.empty;

      // The task should have executed.
      expect(completed, true);
    });

    test('executes tasks after max delay even with newer triggers', () async {
      // Set up a single idle task to set the completed flag to true when it runs.
      var completed = false;
      idle.schedule('work', () async {
        completed = true;
      });

      // Trigger the queue once. This trigger will start a timer for the idle timeout,
      // but another `trigger()` will be called before that timeout passes.
      final firstTrigger = idle.trigger();

      // Advance the clock a little, but not enough to actually cause tasks to execute.
      scope.advance(999);
      expect(completed, false);

      // Next, trigger the queue again.
      final secondTrigger = idle.trigger();

      // Advance the clock beyond the timeout for the first trigger, but not the second.
      // This should cause the first trigger to resolve, but without running the task.
      scope.advance(999);
      await firstTrigger;
      expect(completed, false);

      // Next, trigger the queue again.
      final thirdTrigger = idle.trigger();

      // Advance the clock beyond the timeout for the second trigger, but not the third.
      // This should cause the second trigger to resolve, but without running the task.
      scope.advance(999);
      await secondTrigger;
      expect(completed, false);

      // Next, trigger the queue again.
      final forthTrigger = idle.trigger();

      // Finally, advance the clock beyond `maxDelay` (3000) from the first trigger, but not beyond
      // the timeout for the forth. This should cause the task to be executed nonetheless.
      scope.advance(3);
      await Future.wait([thirdTrigger, forthTrigger]);

      // The task should have executed.
      expect(completed, true);
    });
  });
}
