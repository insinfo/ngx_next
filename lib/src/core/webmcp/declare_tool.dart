// Port of angular/packages/core/src/webmcp/declare_tool.ts.
import '../di/injector.dart';
import '../resource/resource.dart' show ResourceAbortController;
import '../view/view.dart' show ngDevModeEnabled;
import 'platform_vm.dart' if (dart.library.js_interop) 'platform_web.dart' as platform;
import 'types.dart';

/// Declares a WebMCP tool (experimental).
///
/// The tool is registered immediately, and unregistered when the associated
/// injection context is destroyed. Nothing happens on the server and in
/// browsers without WebMCP.
///
/// [WebMcpToolDescriptor.execute] runs in the injection context of
/// [injector], which defaults to the current one. Without any, the returned
/// future completes with NG0203.
Future<void> declareExperimentalWebMcpTool(WebMcpToolDescriptor tool, [Injector? injector]) async {
  final modelContext = platform.findModelContext();
  if (modelContext == null) return;

  if (ngDevModeEnabled && injector == null) assertInInjectionContext(declareExperimentalWebMcpTool);

  // Resolved first: a failure aborts before any side effect.
  final currentInjector = injector ?? inject<Injector>(Injector);
  final destroyRef = currentInjector.get<DestroyRef>(DestroyRef);

  final registration = ResourceAbortController();
  destroyRef.onDestroy(registration.abort);

  await platform.registerTool(modelContext, tool, registration.signal, (args, client) {
    return runInInjectionContext(currentInjector, () => tool.execute(args, client));
  });
}
