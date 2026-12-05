// Port of angular/packages/core/src/render3/profiler.ts and
// angular/packages/core/primitives/devtools/src/profiler_types.ts.
//
// Every call site in the runtime is guarded by `ngDevModeEnabled &&
// profilerEnabled`, so release builds (`-Dngx.prod=true`) tree-shake the
// whole profiler away; in dev mode an inactive profiler costs one boolean
// read per event.

/// Profiler events (Angular's `ProfilerEvent`, same order and meaning).
enum ProfilerEvent {
  /// Before a template function is executed in creation mode.
  templateCreateStart,

  /// After a template function is executed in creation mode.
  templateCreateEnd,

  /// Before a template function is executed in update mode.
  templateUpdateStart,

  /// After a template function is executed in update mode.
  templateUpdateEnd,

  /// Before a lifecycle hook is called.
  lifecycleHookStart,

  /// After a lifecycle hook was called.
  lifecycleHookEnd,

  /// Before an event listener / output callback is executed.
  outputStart,

  /// After an event listener / output callback was executed.
  outputEnd,

  /// When bootstrapping an application starts.
  bootstrapApplicationStart,

  /// When bootstrapping an application ends.
  bootstrapApplicationEnd,

  /// When bootstrapping a root component starts.
  bootstrapComponentStart,

  /// When bootstrapping a root component ends.
  bootstrapComponentEnd,

  /// When `ApplicationRef.tick` starts.
  changeDetectionStart,

  /// When `ApplicationRef.tick` ends.
  changeDetectionEnd,

  /// Start of one synchronization pass of `ApplicationRef.tick`.
  changeDetectionSyncStart,

  /// End of one synchronization pass of `ApplicationRef.tick`.
  changeDetectionSyncEnd,

  /// Before after-render hooks run.
  afterRenderHooksStart,

  /// After after-render hooks ran.
  afterRenderHooksEnd,

  /// Before a component view is checked.
  componentStart,

  /// After a component view was checked.
  componentEnd,

  /// Before a `@defer` block changes state.
  deferBlockStateStart,

  /// After a `@defer` block changed state.
  deferBlockStateEnd,

  /// Before a component is created dynamically.
  dynamicComponentStart,

  /// After a component was created dynamically.
  dynamicComponentEnd,

  /// Before host bindings are refreshed.
  hostBindingsUpdateStart,

  /// After host bindings were refreshed.
  hostBindingsUpdateEnd,
}

/// A profiler callback (Angular's `Profiler`).
///
/// [instance] is the component/directive (or template context) the event is
/// about, when there is one. [eventFn] identifies the executed function:
/// for lifecycle hooks the hook name (`'ngOnInit'`...), for outputs and
/// listeners the event name, for templates the view object. Angular passes the
/// JS function itself; Dart has no function names at runtime, so the runtime
/// passes the name instead.
typedef Profiler = void Function(ProfilerEvent event, Object? instance, Object? eventFn);

final List<Profiler> _profilerCallbacks = <Profiler>[];

bool _profilerEnabled = false;

/// Whether at least one profiler is installed. Runtime call sites read this
/// before calling [profiler] (after `ngDevModeEnabled`).
bool get profilerEnabled => _profilerEnabled;

void _remove(Profiler p) {
  _profilerCallbacks.remove(p);
  _profilerEnabled = _profilerCallbacks.isNotEmpty;
}

/// Adds a profiler callback, or removes all of them when [profiler] is null
/// (Angular's `setProfiler`). Returns a function that removes the callback.
void Function() setProfiler(Profiler? profiler) {
  if (profiler != null) {
    if (!_profilerCallbacks.contains(profiler)) _profilerCallbacks.add(profiler);
    _profilerEnabled = true;
    return () => _remove(profiler);
  }
  _profilerCallbacks.clear();
  _profilerEnabled = false;
  return _noop;
}

void _noop() {}

/// Dispatches [event] to the installed profilers (Angular's `profiler`).
void profiler(ProfilerEvent event, [Object? instance, Object? eventFn]) {
  final callbacks = _profilerCallbacks;
  for (var i = 0; i < callbacks.length; i++) {
    callbacks[i](event, instance, eventFn);
  }
}
