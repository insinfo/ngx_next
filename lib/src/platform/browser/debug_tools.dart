// Port of angular/packages/platform-browser/src/browser/tools/{tools,
// common_tools}.ts.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../core/application_ref.dart' show ApplicationRef;
import '../../core/debug/global_utils.dart' show globalPublishExpandoKey;
import '../../core/view/view.dart' show ComponentRef;

const String _profilerGlobalName = 'profiler';

/// The result of [AngularProfiler.timeChangeDetection].
class ChangeDetectionPerfRecord {
  const ChangeDetectionPerfRecord(this.msPerTick, this.numTicks);

  final double msPerTick;
  final int numTicks;
}

/// The object published as `ng.profiler` by [enableDebugTools].
class AngularProfiler {
  AngularProfiler(ComponentRef<Object?> ref) : appRef = ref.injector.get<ApplicationRef>(ApplicationRef);

  final ApplicationRef appRef;

  /// Runs change detection in a loop, for at least 5 rounds and 500
  /// milliseconds, and prints the average duration of a round for the current
  /// state of the UI. With [record], the browser records a CPU profile of it.
  ChangeDetectionPerfRecord timeChangeDetection({bool record = false}) {
    final console = globalContext.getProperty<JSObject>('console'.toJS);
    const profileName = 'Change Detection';
    void profile(String method) {
      if (record && (console[method]?.typeofEquals('function') ?? false)) {
        console.callMethod<JSAny?>(method.toJS, profileName.toJS);
      }
    }

    profile('profile');
    final start = web.window.performance.now();
    var numTicks = 0;
    while (numTicks < 5 || web.window.performance.now() - start < 500) {
      appRef.tick();
      numTicks++;
    }
    final end = web.window.performance.now();
    profile('profileEnd');
    final msPerTick = (end - start) / numTicks;
    web.console.log('ran $numTicks change detection cycles'.toJS);
    web.console.log('${msPerTick.toStringAsFixed(2)} ms per check'.toJS);
    return ChangeDetectionPerfRecord(msPerTick, numTicks);
  }
}

/// Publishes the debug tools of the application of [ref] in the console of the
/// browser (Angular's `enableDebugTools`): `ng.profiler.timeChangeDetection()`,
/// or `ng.profiler.timeChangeDetection({record: true})` to record a CPU
/// profile. Returns [ref].
ComponentRef<T> enableDebugTools<T>(ComponentRef<T> ref) {
  final profiler = AngularProfiler(ref);
  final api = JSObject();
  api['timeChangeDetection'] = (([JSObject? config]) {
    final record = config?['record'];
    final result = profiler.timeChangeDetection(record: record != null && (record.dartify() ?? false) == true);
    return JSObject()
      ..['msPerTick'] = result.msPerTick.toJS
      ..['numTicks'] = result.numTicks.toJS;
  }).toJS;
  _exportNgVar(_profilerGlobalName, api);
  return ref;
}

/// Disables the debug tools (Angular's `disableDebugTools`).
void disableDebugTools() => _exportNgVar(_profilerGlobalName, null);

/// Port of `exportNgVar`.
void _exportNgVar(String name, JSAny? value) {
  final existing = globalContext[globalPublishExpandoKey];
  final JSObject ng;
  if (existing != null && existing.typeofEquals('object')) {
    ng = existing as JSObject;
  } else {
    globalContext[globalPublishExpandoKey] = ng = JSObject();
  }
  ng[name] = value;
}
