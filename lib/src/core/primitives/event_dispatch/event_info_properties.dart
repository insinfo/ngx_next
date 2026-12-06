// Stable JS property names shared by the inline early event contract script
// (contract_binary.dart), the web-only `EventInfo` / `EarlyJsactionData`
// extension types (event_info.dart, earlyeventcontract.dart) and the server.
//
// Angular keeps these names stable with `declare interface` externs in
// angular/packages/core/primitives/event-dispatch/src/event_info.ts and
// src/earlyeventcontract.ts, because the objects are shared between the
// inlined contract binary and the late-loaded dispatcher. This file is the
// single Dart source of truth for them.
//
// VM-safe: no package:web / dart:js_interop imports.

/// Property names of an `EventInfo` object (see event_info.ts).
abstract final class EventInfoProperty {
  /// `eventType: string`
  static const String eventType = 'eventType';

  /// `event: Event`
  static const String event = 'event';

  /// `targetElement: Element`
  static const String targetElement = 'targetElement';

  /// `eic: Element` - the element that is the container for this Event.
  static const String container = 'eic';

  /// `timeStamp: number`
  static const String timeStamp = 'timeStamp';

  /// `eia?: [name, element]` - the action parsed from the JSAction element.
  static const String action = 'eia';

  /// `eirp?: boolean` - whether this `Event` is a replay event.
  static const String isReplay = 'eirp';

  /// `eiack?: boolean` - whether this `Event` is an a11y click key event.
  static const String a11yClickKey = 'eiack';

  /// `eir?: boolean` - whether action resolution has already run.
  static const String resolved = 'eir';

  /// The properties set by `createEventInfoFromParameters` (and therefore by
  /// the early event contract script), in Angular's order.
  static const List<String> fromParameters = [
    eventType,
    event,
    targetElement,
    container,
    timeStamp,
    action,
    isReplay,
    a11yClickKey,
  ];

  /// Every property of an `EventInfo` (as copied by `cloneEventInfo`).
  static const List<String> all = [
    eventType,
    event,
    targetElement,
    container,
    action,
    timeStamp,
    isReplay,
    a11yClickKey,
    resolved,
  ];
}

/// Property names of an `EarlyJsactionData` object (see earlyeventcontract.ts).
abstract final class EarlyJsactionDataProperty {
  /// `c: HTMLElement` - container for listening to events.
  static const String container = 'c';

  /// `q: EventInfo[]` - queued `EventInfo` objects.
  static const String queue = 'q';

  /// `et: string[]` - early bubble event types.
  static const String eventTypes = 'et';

  /// `etc: string[]` - early capture event types.
  static const String captureEventTypes = 'etc';

  /// `d: (eventInfo) => void` - dispatcher handler (initially queues to `q`).
  static const String dispatcher = 'd';

  /// `h: (event) => void` - early JSAction handler for all events.
  static const String handler = 'h';

  /// All properties, in Angular's object literal order.
  static const List<String> all = [
    container,
    queue,
    eventTypes,
    captureEventTypes,
    dispatcher,
    handler,
  ];
}

/// Global (window) property names used by the early event contract.
abstract final class EarlyJsactionGlobal {
  /// `window._ejsa`: the global early contract data (bootstrap_global.ts).
  static const String globalData = '_ejsa';

  /// `window._ejsas`: app id -> early contract data (bootstrap_app_scoped.ts).
  static const String appScopedData = '_ejsas';

  /// `window.__jsaction_bootstrap`: the function installed by the inline
  /// contract script (contract_binary.ts).
  static const String bootstrapFunction = '__jsaction_bootstrap';
}
