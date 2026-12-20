// Port of angular/packages/core/src/zone/async-stack-tagging.ts: the
// debugger of the browser shows, below the frames of a callback, those of the
// code that scheduled it ("linked stack traces").
//
// As in `long_stack_trace.dart`, the callbacks are followed from their
// registration with the zone, which covers the timers, the microtasks, the
// listeners of futures and streams and those of the renderer. Zone.js names a
// task after the patched API (`Zone - setTimeout`); a registration does not
// know what the callback is for.
import 'dart:async';

import 'async_stack_tagging_vm.dart' if (dart.library.js_interop) 'async_stack_tagging_web.dart' as platform;

/// Runs a function as a continuation of the code that created the task
/// (`ConsoleTask.run`).
typedef ConsoleTaskRunner = void Function(void Function() f);

/// Links the callbacks of a zone to the code that registered them.
class AsyncStackTagging {
  AsyncStackTagging(this.createTask);

  /// With `console.createTask`, or null where it does not exist.
  static AsyncStackTagging? ofConsole() {
    final createTask = platform.consoleCreateTask();
    return createTask == null ? null : AsyncStackTagging(createTask);
  }

  static const String taskName = 'Zone - callback';

  /// `console.createTask`.
  final ConsoleTaskRunner Function(String name) createTask;

  /// Forks [zone] to link the callbacks registered in the new zone and its
  /// descendants.
  Zone fork(Zone zone) => zone.fork(
        specification: ZoneSpecification(
          registerCallback: <R>(Zone self, ZoneDelegate parent, Zone zone, R Function() f) {
            final task = createTask(taskName);
            return parent.registerCallback(zone, () => _run(task, f));
          },
          registerUnaryCallback: <R, T>(Zone self, ZoneDelegate parent, Zone zone, R Function(T) f) {
            final task = createTask(taskName);
            return parent.registerUnaryCallback(zone, (T a) => _run(task, () => f(a)));
          },
          registerBinaryCallback: <R, T1, T2>(Zone self, ZoneDelegate parent, Zone zone, R Function(T1, T2) f) {
            final task = createTask(taskName);
            return parent.registerBinaryCallback(zone, (T1 a, T2 b) => _run(task, () => f(a, b)));
          },
        ),
      );

  /// The errors of [f] do not go through the browser's function: Dart errors
  /// keep their identity and stack trace.
  static R _run<R>(ConsoleTaskRunner task, R Function() f) {
    late final R result;
    (Object, StackTrace)? failure;
    task(() {
      try {
        result = f();
      } catch (error, stackTrace) {
        failure = (error, stackTrace);
      }
    });
    if (failure case (final error, final stackTrace)?) Error.throwWithStackTrace(error, stackTrace);
    return result;
  }
}
