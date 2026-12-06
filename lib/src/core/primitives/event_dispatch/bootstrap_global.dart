// Port of angular/packages/core/primitives/event-dispatch/src/bootstrap_global.ts
import 'package:web/web.dart' as web;

import 'earlyeventcontract.dart';
import 'event_info.dart';

/// Creates an `EarlyJsactionData`, adds events to it, and populates it on the
/// window.
void bootstrapGlobalEarlyEventContract(
  List<String> bubbleEventTypes,
  List<String> captureEventTypes,
) {
  final earlyJsactionData = createEarlyJsactionData(
    web.window.document.documentElement! as web.HTMLElement,
  );
  addEvents(earlyJsactionData, bubbleEventTypes);
  addEvents(earlyJsactionData, captureEventTypes, /* capture= */ true);
  EarlyJsactionDataContainer.window().ejsa = earlyJsactionData;
}

/// Get the queued `EventInfo` objects that were dispatched before a
/// dispatcher was registered.
List<EventInfo> getGlobalQueuedEventInfos() =>
    getQueuedEventInfos(EarlyJsactionDataContainer.window().ejsa);

/// Registers a dispatcher function on the `EarlyJsactionData` present on the
/// window.
void registerGlobalDispatcher(void Function(EventInfo eventInfo) dispatcher) {
  registerDispatcher(EarlyJsactionDataContainer.window().ejsa, dispatcher);
}

/// Removes all event listener handlers.
void removeAllGlobalEventListeners() {
  removeAllEventListeners(EarlyJsactionDataContainer.window().ejsa);
}

/// Removes the early event listeners and the global early event contract.
void clearGlobalEarlyEventContract() {
  final window = EarlyJsactionDataContainer.window();
  removeAllEventListeners(window.ejsa);
  // Angular assigns `undefined`; Dart assigns `null` (read back as `null`).
  window.ejsa = null;
}
