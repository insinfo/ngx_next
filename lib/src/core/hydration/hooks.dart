// The hydration runtime as seen by the view runtime.
//
// Angular swaps instruction implementations when hydration is enabled
// (`enableLocateOrCreateElementNodeImpl()` & co.) so applications without
// hydration pay nothing. ngx does the same per application: the view runtime
// consults `Renderer.hydration`, which is null unless `provideClientHydration()`
// installed a [HydrationHooks] (claiming server-rendered nodes in the
// browser, recording them for annotation on the server). Generated
// `createView()` methods create template nodes through `View.nodeRenderer`,
// which is the application renderer itself when no hydration is going on.
import '../render/renderer.dart';
import '../view/control_flow.dart' show TemplateRef;
import '../view/view.dart';
import 'interfaces.dart' show DehydratedView;

abstract class HydrationHooks {
  /// Runs the creation pass of [view] (`View.createView`), hydrating it when
  /// it has server-rendered DOM.
  void createView(View view);

  /// The renderer generated `createView()` creates template nodes with.
  Renderer nodeRenderer(View view);

  /// The items of a content projection slot (native nodes and containers)
  /// are projected into [view] (`<ng-content>`, at the root of an embedded
  /// view or not). Returns true when they are already in place: [view] is
  /// claiming server-rendered nodes.
  bool projectNodes(View view, List<Object> items);

  /// The bootstrap of a root component into [hostElement] starts.
  void prepareRoot(Object hostElement);

  /// A component was created (before its view is rendered).
  void componentCreated(ComponentRef<Object?> ref);

  /// A container was created.
  void containerCreated(ViewContainer container);

  /// Called before [view] is created for [container]: the view hydrates a
  /// matching server-rendered view of the container, if any (Angular's
  /// `findMatchingDehydratedView`).
  void prepareView(ViewContainer container, View view);

  /// Whether [view], about to be inserted into a container, was created
  /// from server-rendered nodes (they are already in place). Consumes the
  /// information.
  bool takeHydrated(View view);

  /// The server-rendered host element of a component created by
  /// `ViewContainerRef.createComponent` in [container], or null.
  Object? claimComponentHost(ViewContainer container, ComponentDef<Object?> def);

  /// The server-rendered container of the `ViewContainerRef` injected on
  /// [element], an element of [view], or null.
  ViewContainer? locateElementContainer(View view, Object element);

  /// A `TemplateRef` was created.
  void templateRefCreated(TemplateRef<Object?> templateRef);

  /// The server-rendered views of [container] not claimed yet, or null.
  List<DehydratedView>? dehydratedViews(ViewContainer container);

  /// Removes the server-rendered views of [container] that were not claimed
  /// (Angular's `removeDehydratedViews`). Views of `@defer` blocks with
  /// hydrate triggers are kept unless [all].
  void removeDehydratedViews(ViewContainer container, {bool all = false});

  /// A template listener was registered (event replay).
  void listen(View view, Object target, String eventName, void Function(DomEvent event) listener);

  /// [view] started an i18n block (`ɵɵi18nStart`). Without i18n hydration
  /// support, the components using i18n blocks are rendered from scratch
  /// in the browser.
  void i18nBlockCreated(View view);
}
