// Port of angular/packages/core/src/application/{stability_debug,
// stability_debug_impl}.ts.
import 'dart:async';

import 'application_init.dart' show provideAppInitializer;
import 'application_ref.dart' show ApplicationRef;
import 'di/injector.dart';
import 'view/change_detection_scheduler.dart' show DEBUG_TASK_TRACKER, DebugTaskTracker;
import 'zone/ng_zone.dart' show NgZone;

/// How long an application may take to stabilize before
/// [provideStabilityDebugging] reports it: a second less than the hydration
/// warning of Angular.
const Duration stabilityWarningThreshold = Duration(seconds: 9);

class _TaskTracker implements DebugTaskTracker {
  final Map<int, StackTrace> openTasks = {};

  @override
  void add(int taskId) => openTasks[taskId] = StackTrace.current;

  @override
  void remove(int taskId) => openTasks.remove(taskId);
}

/// Prints the stack traces of the pending tasks (HTTP requests, navigations,
/// `PendingTasks`...) that keep the application unstable, when it is not
/// stable after 9 seconds. Debugging only: it records a stack trace per task.
EnvironmentProviders provideStabilityDebugging() {
  final tracker = _TaskTracker();
  return EnvironmentProviders([
    ValueProvider(DEBUG_TASK_TRACKER, tracker),
    provideAppInitializer(() {
      final app = inject<ApplicationRef>(ApplicationRef);
      final zone = inject<NgZone>(NgZone);
      zone.runOutsideAngular(() {
        final timer = Timer(stabilityWarningThreshold, () {
          final tasks = [for (final stack in tracker.openTasks.values) '$stack'];
          // ignore: avoid_print
          print('---- Application did not stabilize within ${stabilityWarningThreshold.inSeconds} seconds ----\n'
              'PendingTasks keeping application unstable:\n${tasks.join('\n')}');
        });
        app.onDestroy(timer.cancel);
        app.whenStable().then((_) => timer.cancel());
      });
    }),
  ]);
}
