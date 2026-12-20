// Port of angular/packages/core/src/render3/util/global_utils.ts.
//
// The platform-neutral part: which utilities exist and the one-time setup
// (framework injector profiler). Publishing to `window.ng` with JS interop
// lives in platform/browser/debug_global_utils.dart; the browser bootstrap
// calls it in dev mode only.
import '../di/injector.dart';
import '../transfer_state.dart';
import 'framework_injector_profiler.dart';

/// Property of the global object the utilities are published on
/// (Angular's `GLOBAL_PUBLISH_EXPANDO_KEY`).
const String globalPublishExpandoKey = 'ng';

/// Names of the utilities published by `@angular/core` that ngx publishes
/// too (Angular's `ExternalCoreGlobalUtils` + `InternalCoreGlobalUtils`).
const List<String> coreGlobalUtilNames = [
  'ɵgetDependenciesFromInjectable',
  'ɵgetInjectorProviders',
  'ɵgetInjectorResolutionPath',
  'ɵgetInjectorMetadata',
  'ɵsetProfiler',
  'ɵgetSignalGraph',
  'ɵgetControlFlowBlocks',
  'ɵgetTransferState',
  'getDirectiveMetadata',
  'getComponent',
  'getContext',
  'getListeners',
  'getOwningComponent',
  'getHostElement',
  'getInjector',
  'getRootComponents',
  'getDirectives',
  'applyChanges',
  'isSignal',
  'toggleWatchSignal',
  'ɵgetSignalTransitiveDependencies',
  'enableProfiling',
];

/// Publishes one utility (implemented by the platform).
typedef GlobalUtilPublisher = void Function(String name, Function fn);

bool _published = false;
GlobalUtilPublisher? _publisher;
final Map<String, Function> _nonCoreUtils = {};

/// Whether [publishDefaultGlobalUtils] ran.
bool get globalUtilsPublished => _published;

/// Sets up the dev-mode debug data collection and publishes the core
/// utilities through [publishCore] (Angular's `publishDefaultGlobalUtils`).
/// Idempotent.
void publishDefaultGlobalUtils(void Function() publishCore, {GlobalUtilPublisher? publisher}) {
  if (_published) return;
  _published = true;
  setupFrameworkInjectorProfiler();
  _publisher = publisher;
  publishCore();
  if (publisher != null) _nonCoreUtils.forEach(publisher);
}

/// Publishes a utility from a package other than core, e.g. the router's
/// `ɵgetLoadedRoutes` (Angular's `publishNonCoreGlobalUtil`).
void publishNonCoreGlobalUtil(String name, Function fn) {
  _nonCoreUtils[name] = fn;
  _publisher?.call(name, fn);
}

/// Utilities registered with [publishNonCoreGlobalUtil].
Map<String, Function> get nonCoreGlobalUtils => Map.unmodifiable(_nonCoreUtils);

/// The transfer state of the application of [injector] (Angular's
/// `ɵgetTransferState`).
Map<String, Object?> getTransferState(Injector injector) {
  final ts = injector.get<TransferState?>(TransferState, optional: true);
  return ts == null ? const {} : Map<String, Object?>.of(ts.store);
}
