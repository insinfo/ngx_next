// Helpers shared by the server annotation and the browser hydration of
// views in containers (Angular's views.ts and parts of annotate.ts).
import '../defer/defer.dart' show DeferBlock;
import '../view/boundary.dart' show BoundaryContainer;
import '../view/control_flow.dart';
import '../render/node_map.dart';
import '../view/view.dart';
import 'dom.dart';
import 'interfaces.dart';

/// The id identifying the template of [view] in [container] (Angular's
/// `TView.ssrId`): a server-rendered view is hydrated by a client view with
/// the same id. [templateId] gives the id of the `<ng-template>` a
/// `TemplateRef` was created for.
String? hydrationTemplateKey(ViewContainer container, View view, String? Function(TemplateRef<Object?> ref) templateId) {
  if (view is ComponentHostView) return '$componentTemplateIdPrefix${view.ref.def.id}';
  if (container is ConditionalContainer) return 'b${container.activeBranch}';
  if (container is BoundaryContainer) return 'b${container.activeBranch}';
  if (container is RepeaterContainer<Object?>) return 'f';
  if (container is DeferBlock) {
    final state = container.state;
    return state == null ? null : 'd${state.index}';
  }
  if (view is TemplateView<View, Object?>) {
    final ref = view.templateRef;
    return ref == null ? null : templateId(ref);
  }
  return null;
}

/// The component view whose template declares [view] (itself for a
/// component view).
ComponentView<Object?>? declaringComponentView(View view) {
  View? current = view;
  while (current != null) {
    if (current is ComponentView<Object?>) return current;
    if (current is EmbeddedView<View>) {
      current = current.declaration;
    } else {
      return null;
    }
  }
  return null;
}

/// The nodes projected into the component declaring [view]: the walk of
/// the view's DOM segment steps over them (they belong to another view).
/// [dehydratedViews] gives the server-rendered views of the projected
/// containers that were not hydrated yet.
NodeMap<bool>? projectedNodesOf(
    View view, HydrationDom dom, List<DehydratedView>? Function(ViewContainer container) dehydratedViews) {
  final slots = declaringComponentView(view)?.ref.projectableNodes;
  if (slots == null) return null;
  NodeMap<bool>? nodes;
  for (final slot in slots) {
    for (var item in slot) {
      final out = nodes ??= dom.createNodeMap();
      void add(Object node) => out[node] = true;
      final container = elementContainerOf(item);
      if (container != null) {
        add(item);
        item = container;
      }
      if (item is ProjectedBranch) item = item.container;
      if (item is ViewContainer) {
        collectNativeNodes(item).forEach(add);
        final dehydrated = dehydratedViews(item);
        if (dehydrated != null) {
          for (final v in dehydrated) {
            var node = v.firstChild;
            for (var i = 0; i < v.numRootNodes && node != null; i++) {
              add(node);
              node = dom.nextSibling(node);
            }
          }
        }
      } else {
        collectNativeNodes(item).forEach(add);
      }
    }
  }
  return nodes;
}

/// The native root nodes of [view], in DOM order.
List<Object> nativeRootNodes(View view) => viewNativeNodes(view).toList();
