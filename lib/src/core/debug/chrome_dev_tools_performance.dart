// Port of angular/packages/core/src/render3/debug/
// chrome_dev_tools_performance.ts.
//
// TODO(devtools): the `angular-devtools://component/<id>` links of the
// component entries need the DevTools backend to find a component by its
// profiler id.
import '../view/view.dart' show ngDevModeEnabled;
import 'chrome_dev_tools_performance_vm.dart'
    if (dart.library.js_interop) 'chrome_dev_tools_performance_web.dart' as platform;
import 'injector_profiler.dart';
import 'profiler.dart';

/// Writes an entry of the profile (see [debugTimeStampSink]).
typedef TimeStampSink = void Function(String label,
    {String? start, String? trackName, String? color, Map<String, String>? detail});

/// Where the entries go: `console.timeStamp`, replaced by tests.
TimeStampSink debugTimeStampSink = platform.timeStamp;

const String _trackName = 'ngx_next';

/// The kinds of measured events: those of [ProfilerEvent], identified by
/// their start event, and the creation of an instance by an injector.
const Object _createInstance = 'createInstance';

typedef _Entry = ({Object event, String mark});

class _Profile {
  final List<_Entry> _stack = [];
  int _counter = 0;
  int _changeDetectionRuns = 0;
  int _syncRuns = 0;

  void _start(Object event) {
    final mark = 'Event_${event is ProfilerEvent ? event.index : event}_${_counter++}';
    _stack.add((event: event, mark: mark));
    debugTimeStampSink(mark);
  }

  void _end(Object startEvent, String name, String color, [String? docPath]) {
    // The end event of a start event is missing when an error was thrown:
    // unroll the stack until the matching one.
    final i = _stack.lastIndexWhere((entry) => entry.event == startEvent);
    if (i < 0) return;
    final mark = _stack[i].mark;
    _stack.length = i;
    debugTimeStampSink(name,
        start: mark,
        trackName: _trackName,
        color: color,
        detail:
            docPath == null ? null : {'description': 'Documentation', 'url': 'https://v22.angular.dev/$docPath'});
  }

  void onInjectorEvent(InjectorProfilerEvent event) {
    if (event is InjectorToCreateInstanceEvent) {
      _start(_createInstance);
    } else if (event is InjectorCreatedInstanceEvent) {
      _end(_createInstance, '${event.context.token}', 'tertiary-dark');
    }
  }

  void onEvent(ProfilerEvent event, Object? instance, Object? eventFn) {
    switch (event) {
      case ProfilerEvent.bootstrapApplicationStart:
      case ProfilerEvent.bootstrapComponentStart:
      case ProfilerEvent.changeDetectionStart:
      case ProfilerEvent.changeDetectionSyncStart:
      case ProfilerEvent.afterRenderHooksStart:
      case ProfilerEvent.componentStart:
      case ProfilerEvent.deferBlockStateStart:
      case ProfilerEvent.dynamicComponentStart:
      case ProfilerEvent.templateCreateStart:
      case ProfilerEvent.lifecycleHookStart:
      case ProfilerEvent.templateUpdateStart:
      case ProfilerEvent.hostBindingsUpdateStart:
      case ProfilerEvent.outputStart:
        _start(event);
      case ProfilerEvent.bootstrapApplicationEnd:
        _end(ProfilerEvent.bootstrapApplicationStart, 'Bootstrap application', 'primary-dark');
      case ProfilerEvent.bootstrapComponentEnd:
        _end(ProfilerEvent.bootstrapComponentStart, 'Bootstrap component', 'primary-dark');
      case ProfilerEvent.changeDetectionEnd:
        _syncRuns = 0;
        _end(ProfilerEvent.changeDetectionStart, 'Change detection ${_changeDetectionRuns++}', 'primary-dark',
            'best-practices/runtime-performance');
      case ProfilerEvent.changeDetectionSyncEnd:
        _end(ProfilerEvent.changeDetectionSyncStart, 'Synchronization ${_syncRuns++}', 'primary',
            'best-practices/runtime-performance');
      case ProfilerEvent.afterRenderHooksEnd:
        _end(ProfilerEvent.afterRenderHooksStart, 'After render hooks', 'primary',
            'guide/components/lifecycle#aftereveryrender-and-afternextrender');
      case ProfilerEvent.componentEnd:
        _end(ProfilerEvent.componentStart, '${instance.runtimeType}', 'primary-light');
      case ProfilerEvent.deferBlockStateEnd:
        _end(ProfilerEvent.deferBlockStateStart, 'Defer block', 'primary-dark', 'guide/defer');
      case ProfilerEvent.dynamicComponentEnd:
        _end(ProfilerEvent.dynamicComponentStart, 'Dynamic component creation', 'primary-dark');
      case ProfilerEvent.templateUpdateEnd:
        _end(ProfilerEvent.templateUpdateStart, '${eventFn.runtimeType} (update)', 'secondary-dark');
      case ProfilerEvent.templateCreateEnd:
        _end(ProfilerEvent.templateCreateStart, '${eventFn.runtimeType} (create)', 'secondary');
      case ProfilerEvent.hostBindingsUpdateEnd:
        _end(ProfilerEvent.hostBindingsUpdateStart, 'HostBindings', 'secondary-dark');
      case ProfilerEvent.lifecycleHookEnd:
        _end(ProfilerEvent.lifecycleHookStart, '${instance.runtimeType}:$eventFn', 'tertiary',
            'guide/components/lifecycle#${'$eventFn'.toLowerCase()}');
      case ProfilerEvent.outputEnd:
        _end(ProfilerEvent.outputStart, '$eventFn', 'tertiary-light');
    }
  }
}

/// Sends the performance events of the framework (change detection,
/// templates, hooks, listeners, dependency injection) to the performance
/// panel of the Chrome DevTools, in a track of their own in the recorded
/// profiles. Call it before bootstrapping the application.
///
/// Returns a function that stops it. Does nothing in production mode.
void Function() enableProfiling() {
  if (!ngDevModeEnabled) return () {};
  final profile = _Profile();
  final removeInjectorProfiler = setInjectorProfiler(profile.onInjectorEvent);
  final removeProfiler = setProfiler(profile.onEvent);
  return () {
    removeInjectorProfiler();
    removeProfiler();
  };
}
