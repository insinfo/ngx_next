import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/view/control_flow.dart' show ComponentHostView;
import 'package:ngx_next/testing.dart';

/// After-render hooks only run in browsers; the DOM is the server DOM.
const browser = ValueProvider(PLATFORM_ID, 'browser');

/// Creates a component and attaches it to the test application, without a
/// fixture.
ComponentRef<C> createAndAttach<C>(ComponentDef<C> def) {
  final app = TestBed.inject<ApplicationRef>(ApplicationRef);
  final ref = def.create(
    renderer: app.renderer,
    hostElement: app.renderer.createElement('div'),
    parentInjector: app.injector,
    errorHandler: app.errorHandler,
    scheduler: app.scheduler,
    createRootView: (ref) => ComponentHostView(ref, null),
  );
  app.attachView(ref.rootView!);
  return ref;
}

void tick() => TestBed.inject<ApplicationRef>(ApplicationRef).tick();

class CollectingErrorHandler extends ErrorHandler {
  CollectingErrorHandler(this.onError);
  final void Function(Object error) onError;
  @override
  void handleError(Object error, [StackTrace? stackTrace]) => onError(error);
}
