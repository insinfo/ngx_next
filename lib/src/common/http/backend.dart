// Port of angular/packages/common/http/src/backend.ts.
import '../../core/di/injector.dart';
import '../../core/signals/primitives/untracked.dart';
import '../../core/view/change_detection_scheduler.dart';
import 'interceptor.dart';
import 'request.dart';
import 'response.dart';
import 'util.dart';

/// Transforms an [HttpRequest] into a stream of [HttpEvent]s, one of which
/// will likely be an [HttpResponse].
///
/// When injected, [HttpHandler] dispatches requests to the first
/// interceptor in the chain, which dispatches to the second, etc.,
/// eventually reaching the [HttpBackend]. In an [HttpInterceptor], the
/// [HttpHandler] parameter is the next interceptor in the chain.
///
/// Returned streams are cold: the request starts when the stream is
/// listened to, and cancelling the subscription aborts it.
abstract interface class HttpHandler {
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> req);
}

/// A final [HttpHandler] which dispatches the request via platform HTTP
/// APIs (fetch/XHR in the browser, `dart:io` on the server).
///
/// Interceptors sit between `HttpClient` and the [HttpBackend]. When
/// injected, [HttpBackend] dispatches requests directly, without going
/// through the interceptor chain.
abstract interface class HttpBackend implements HttpHandler {}

/// The [HttpHandler] provided by `provideHttpClient`: runs the interceptor
/// chain (functional and class-based interceptors) and finally the
/// [HttpBackend], keeping the application unstable (a `PendingTasks` task)
/// while a request is in flight.
class HttpInterceptorHandler implements HttpHandler {
  HttpInterceptorHandler()
      : _backend = inject<HttpHandler>(HttpBackend),
        _injector = inject<EnvironmentInjector>(EnvironmentInjector),
        _pendingTasks = inject<PendingTasksInternal?>(PendingTasksInternal, optional: true),
        _contributeToStability = inject<bool>(REQUESTS_CONTRIBUTE_TO_STABILITY),
        _destroyRef = inject<DestroyRef>(DestroyRef);

  /// The [HttpBackend], or the parent's [HttpHandler] with
  /// `withRequestsMadeViaParent()`.
  final HttpHandler _backend;
  final EnvironmentInjector _injector;

  /// Null when the injector has no `PendingTasks` (a bare injector outside
  /// of an application); requests then do not contribute to stability.
  final PendingTasksInternal? _pendingTasks;
  final bool _contributeToStability;
  final DestroyRef _destroyRef;
  ChainedInterceptorFn? _chain;

  // Note: Angular warns (NG02801) when SSR does not use the fetch backend.
  // ngx_next's server always uses the dart:io backend (its fetch
  // counterpart), so there is nothing to warn about.

  ChainedInterceptorFn _buildChain() {
    final parentHandler = _injector.get<Object?>(HttpHandler, optional: true, skipSelf: true);
    final isDelegating = parentHandler != null && identical(_backend, parentHandler);
    final rootInterceptorFns =
        _injector.get<List<Object?>?>(HTTP_ROOT_INTERCEPTOR_FNS, optional: true, self: isDelegating) ??
            const <Object?>[];
    final deduped = <Object?>{
      ..._injector.get<List<Object?>>(HTTP_INTERCEPTOR_FNS),
      ...rootInterceptorFns,
    }.toList(growable: false);
    // Interceptors are wrapped right-to-left so that the final execution
    // order is left-to-right: [a, b, c] becomes c(b(a(end))).
    ChainedInterceptorFn chain = interceptorChainEndFn;
    for (var i = deduped.length - 1; i >= 0; i--) {
      chain = chainedInterceptorFn(chain, deduped[i]! as HttpInterceptorFn, _injector);
    }
    return chain;
  }

  @override
  Stream<HttpEvent<Object?>> handle(HttpRequest<Object?> initialRequest) {
    final chain = _chain ??= _buildChain();
    final tasks = _pendingTasks;
    if (_contributeToStability && tasks != null && !_destroyRef.destroyed) {
      final taskId = tasks.add();
      var removed = false;
      void removeTask() {
        if (removed) return;
        removed = true;
        tasks.remove(taskId);
      }

      final unregisterDestroy = _destroyRef.onDestroy(removeTask);
      void cleanup() {
        // While the injector is being destroyed its callbacks are iterated:
        // unregistering then would mutate the list being iterated.
        if (!_destroyRef.destroyed) unregisterDestroy();
        removeTask();
      }

      final Stream<HttpEvent<Object?>> events;
      try {
        events = untracked(() => chain(initialRequest, _backend.handle));
      } catch (_) {
        cleanup();
        rethrow;
      }
      return finalizeStream(events, cleanup);
    }
    return untracked(() => chain(initialRequest, _backend.handle));
  }
}
