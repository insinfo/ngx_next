// Port of angular/packages/core/primitives/event-dispatch/src/event_handler.ts
import 'package:web/web.dart' as web;

/// Information about a registered event handler, which can be used to
/// deregister the event handler.
///
/// The [handler] is the JS function that was passed to `addEventListener`
/// (the same function object must be used to remove it).
final class EventHandlerInfo {
  const EventHandlerInfo({
    required this.eventType,
    required this.handler,
    required this.capture,
    this.passive,
  });

  final String eventType;

  final web.EventListener handler;

  final bool capture;

  final bool? passive;
}
