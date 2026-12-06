// Port of the dev-mode component id collision check of `getComponentId`
// (angular/packages/core/src/render3/definition.ts). The ids themselves are
// computed by the ngx compiler (see `computeComponentId` in
// compiler/ngx/component_id.dart).
import '../../common/util/console.dart' show consoleWarn;
import '../view/view.dart' show ComponentDef;

final Map<String, ComponentDef<Object?>> _generatedCompIds = {};

/// Warns (NG0912) when two component types share the id of [def]: their
/// encapsulated styles and SSR style reuse would clash. Dev mode only.
void checkComponentIdCollision(ComponentDef<Object?> def) {
  final id = def.id;
  if (id.isEmpty) return;
  final previous = _generatedCompIds[id];
  if (previous == null) {
    _generatedCompIds[id] = def;
  } else if (previous.type != def.type) {
    consoleWarn('NG0912: Component ID generation collision detected. Components '
        "'${previous.type}' and '${def.type}' with selector '${def.selector}' generated the same "
        'component ID. To fix this, you can change the selector of one of those components or add an '
        'extra host attribute to force a different ID.');
  }
}
