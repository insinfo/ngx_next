import 'package:fixture/app.ngx.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/core/defer/defer.dart'
    show DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, DeferBlockDependencyInterceptor;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

/// Records the triggers so the test fires them.
class TestTriggers extends DeferTriggers {
  final idle = <void Function()>[];
  final dom = <(String, Object, void Function())>[];

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) {
    idle.add(callback);
    return () => idle.remove(callback);
  }

  void Function() _dom(String kind, Object element, void Function() callback) {
    final entry = (kind, element, callback);
    dom.add(entry);
    return () => dom.remove(entry);
  }

  @override
  void Function() onHover(Object element, void Function() callback, Renderer renderer) =>
      _dom('hover', element, callback);

  @override
  void Function() onInteraction(Object element, void Function() callback, Renderer renderer) =>
      _dom('interaction', element, callback);

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) =>
      _dom('viewport', element, callback);

  void fire(String kind) {
    for (final e in List.of(dom)) {
      if (e.$1 == kind) e.$3();
    }
  }

  String describe() => [
        'idle=${idle.length}',
        for (final e in dom) '${e.$1}:${(e.$2 as SElement).tagName}',
      ].join(' ');
}

/// Counts the calls of the dependency functions of the blocks with
/// deferred dependencies (the others have none).
class LoadCounter implements DeferBlockDependencyInterceptor {
  int loads = 0;

  @override
  DependencyResolverFn? intercept(DependencyResolverFn? dependencyFn) => dependencyFn == null
      ? null
      : () {
          loads++;
          return dependencyFn();
        };

  @override
  void setInterceptor(DependencyResolverFn? Function(DependencyResolverFn?) interceptorFn) {}
}

String body(SDocument doc) => doc.body.outerHtml
    .replaceAll('<!---->', '')
    .replaceAll(RegExp(r' _ng(host|content)-[\w-]+=""'), '');

Future<void> main() async {
  // Server: placeholders only, no trigger fires.
  final serverDoc = SDocument();
  serverDoc.body.appendChild(SElement('app-root'));
  final serverLoads = LoadCounter();
  final server = await bootstrapServerApplication(serverDoc,
      providers: [ValueProvider(DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, serverLoads)]);
  server.bootstrap(AppNgDef);
  await server.whenStable();
  print(body(serverDoc));
  print('loads=${serverLoads.loads}');
  print('---');

  // Browser semantics with recorded triggers.
  final triggers = TestTriggers();
  final loads = LoadCounter();
  final doc = SDocument();
  doc.body.appendChild(SElement('app-root'));
  final app = await createBrowserLikeApp(doc, triggers, loads);
  final ref = app.bootstrap(AppNgDef);
  await app.whenStable();
  print(body(doc));
  print(triggers.describe());
  print('loads=${loads.loads}');
  print('---');

  ref.instance.ready.set(true);
  triggers.fire('hover');
  triggers.fire('interaction');
  triggers.fire('viewport');
  for (final cb in List.of(triggers.idle)) {
    cb();
  }
  await app.whenStable();
  print(body(doc));
  print(triggers.describe());
  print('loads=${loads.loads}');
  print('---');

  await Future<void>.delayed(const Duration(milliseconds: 80));
  await app.whenStable();
  print(body(doc));
}

/// The browser platform over the server DOM.
Future<ApplicationRef> createBrowserLikeApp(SDocument doc, DeferTriggers triggers, LoadCounter loads) =>
    createApplicationRef(
      renderer: ServerRenderer(doc),
      platformId: 'browser',
      document: doc,
      providers: [ValueProvider(DeferTriggers, triggers), ValueProvider(DEFER_BLOCK_DEPENDENCY_INTERCEPTOR, loads)],
    );
