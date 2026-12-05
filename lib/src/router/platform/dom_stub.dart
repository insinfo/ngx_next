// Platform-neutral fallback of dom_event_web.dart (VM / server: DOM events
// are never dispatched there).
import '../../core/render/renderer.dart' show DomEvent;

/// `MouseEvent.button` of [event] (0 when not a mouse event).
// TODO(core): add `button` to DomEvent so this helper can go away.
int mouseButtonOf(DomEvent event) => 0;

/// Whether a custom element registered for [tagName] observes the `href`
/// attribute (`customElements.get(tagName)?.observedAttributes`).
bool customElementObservesHref(String tagName) => false;

/// `document.startViewTransition(update)`: returns the `ViewTransition`, or
/// null when the API is not available (always on the VM).
Object? startViewTransition(Object document, Future<void> Function() update, void Function(Object error) onError) =>
    null;

/// Completes after the next macrotask (`setTimeout`) or animation frame,
/// whichever comes first.
Future<void> nextTaskOrAnimationFrame() => Future<void>(() {});
