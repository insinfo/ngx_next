// Port of angular/packages/core/primitives/event-dispatch/src/bootstrap_app_scoped.ts
//
// The optional `dataContainer` arguments default to `window` (as in Angular).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'earlyeventcontract.dart';
import 'event_info.dart';

/// Creates an `EarlyJsactionData`, adds events to it, and populates it on a
/// nested object on the window.
///
/// The inline contract script (contract_binary.dart) installs the JS
/// equivalent of this function as `window.__jsaction_bootstrap`.
void bootstrapAppScopedEarlyEventContract(
  web.HTMLElement container,
  String appId,
  List<String> bubbleEventTypes,
  List<String> captureEventTypes, [
  EarlyJsactionDataContainer? dataContainer,
]) {
  final data = dataContainer ?? EarlyJsactionDataContainer.window();
  final earlyJsactionData = createEarlyJsactionData(container);
  if (data.ejsas == null) {
    data.ejsas = JSObject();
  }
  data.ejsas!.setProperty(appId.toJS, earlyJsactionData);
  addEvents(earlyJsactionData, bubbleEventTypes);
  addEvents(earlyJsactionData, captureEventTypes, /* capture= */ true);
}

/// Get the queued `EventInfo` objects that were dispatched before a
/// dispatcher was registered.
List<EventInfo> getAppScopedQueuedEventInfos(
  String appId, [
  EarlyJsactionDataContainer? dataContainer,
]) {
  final data = dataContainer ?? EarlyJsactionDataContainer.window();
  return getQueuedEventInfos(data.appScoped(appId));
}

/// Registers a dispatcher function on the `EarlyJsactionData` present on the
/// nested object on the window.
void registerAppScopedDispatcher(
  String appId,
  void Function(EventInfo eventInfo) dispatcher, [
  EarlyJsactionDataContainer? dataContainer,
]) {
  final data = dataContainer ?? EarlyJsactionDataContainer.window();
  registerDispatcher(data.appScoped(appId), dispatcher);
}

/// Removes all event listener handlers.
void removeAllAppScopedEventListeners(
  String appId, [
  EarlyJsactionDataContainer? dataContainer,
]) {
  final data = dataContainer ?? EarlyJsactionDataContainer.window();
  removeAllEventListeners(data.appScoped(appId));
}

/// Removes the early event listeners and clears the early event contract.
void clearAppScopedEarlyEventContract(
  String appId, [
  EarlyJsactionDataContainer? dataContainer,
]) {
  final data = dataContainer ?? EarlyJsactionDataContainer.window();
  final ejsas = data.ejsas;
  if (ejsas == null) {
    return;
  }
  // This must run first because listeners can only be reached through the
  // contract
  removeAllEventListeners(data.appScoped(appId));
  // Angular assigns `undefined`; Dart can only assign `null` here, which every
  // reader (`!!window._ejsas?.[appId]`) treats the same way.
  ejsas.setProperty(appId.toJS, null);
}
