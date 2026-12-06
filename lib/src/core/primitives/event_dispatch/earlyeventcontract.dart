// Port of angular/packages/core/primitives/event-dispatch/src/earlyeventcontract.ts
//
// The `EarlyJsactionData` objects are plain JS objects with the stable
// property names of [EarlyJsactionDataProperty]; they are created either by
// [createEarlyJsactionData] or by the inline contract script
// (contract_binary.dart) before any Dart code runs.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'event_info.dart';
import 'event_info_properties.dart';
import 'js_util.dart';

/// An object that holds early contract data: `window` by default (Angular's
/// `EarlyJsactionDataContainer` interface, `_ejsa` / `_ejsas` properties).
extension type EarlyJsactionDataContainer(JSObject _container)
    implements JSObject {
  /// The global `window` as data container (Angular's default argument).
  factory EarlyJsactionDataContainer.window() =>
      EarlyJsactionDataContainer(globalContext);

  /// `_ejsa`: the global early contract data (bootstrap_global.ts).
  @JS(EarlyJsactionGlobal.globalData)
  external EarlyJsactionData? get ejsa;
  @JS(EarlyJsactionGlobal.globalData)
  external set ejsa(EarlyJsactionData? value);

  /// `_ejsas`: `{[appId: string]: EarlyJsactionData | undefined}`.
  @JS(EarlyJsactionGlobal.appScopedData)
  external JSObject? get ejsas;
  @JS(EarlyJsactionGlobal.appScopedData)
  external set ejsas(JSObject? value);

  /// `_ejsas?.[appId]`.
  EarlyJsactionData? appScoped(String appId) =>
      ejsas?.getProperty<EarlyJsactionData?>(appId.toJS);
}

/// Defines the early jsaction data types.
extension type EarlyJsactionData._(JSObject _) implements JSObject {
  /// List used to keep track of the early JSAction event types.
  @JS(EarlyJsactionDataProperty.eventTypes)
  external JSArray<JSString> get et;

  /// List used to keep track of the early JSAction capture event types.
  @JS(EarlyJsactionDataProperty.captureEventTypes)
  external JSArray<JSString> get etc;

  /// Early JSAction handler for all events.
  @JS(EarlyJsactionDataProperty.handler)
  external JSFunction get h;

  /// Dispatcher handler. Initializes to populating `q`.
  @JS(EarlyJsactionDataProperty.dispatcher)
  external JSFunction get d;
  @JS(EarlyJsactionDataProperty.dispatcher)
  external set d(JSFunction value);

  /// List used to push `EventInfo` objects if the dispatcher is not
  /// registered.
  @JS(EarlyJsactionDataProperty.queue)
  external JSArray<EventInfo> get q;

  /// Container for listening to events.
  @JS(EarlyJsactionDataProperty.container)
  external web.HTMLElement get c;

  /// [et] as a Dart list.
  List<String> get eventTypes => [for (final t in et.toDart) t.toDart];

  /// [etc] as a Dart list.
  List<String> get captureEventTypes => [for (final t in etc.toDart) t.toDart];
}

/// EarlyEventContract intercepts events in the bubbling phase at the
/// boundary of the document body. This mapping will be passed to the
/// late-loaded EventContract.
class EarlyEventContract {
  EarlyEventContract([
    EarlyJsactionDataContainer? dataContainer,
    web.HTMLElement? container,
  ]) : _dataContainer = dataContainer ?? EarlyJsactionDataContainer.window() {
    _dataContainer.ejsa = createEarlyJsactionData(
      container ?? web.document.documentElement! as web.HTMLElement,
    );
  }

  final EarlyJsactionDataContainer _dataContainer;

  /// Installs a list of event types for container .
  void addEvents(List<String> types, [bool? capture]) {
    _addEvents(_dataContainer.ejsa!, types, capture);
  }
}

/// Creates an `EarlyJsactionData` object.
EarlyJsactionData createEarlyJsactionData(web.HTMLElement container) {
  final q = JSArray<EventInfo>();
  void d(EventInfo eventInfo) {
    q.callMethod<JSAny?>('push'.toJS, eventInfo);
  }

  void h(web.Event event) {
    d(
      createEventInfoFromParameters(
        event.type,
        event,
        event.target as web.Element,
        container,
        dateNow(),
      ),
    );
  }

  return EarlyJsactionData._(
    JSObject()
      ..[EarlyJsactionDataProperty.container] = container
      ..[EarlyJsactionDataProperty.queue] = q
      ..[EarlyJsactionDataProperty.eventTypes] = JSArray<JSString>()
      ..[EarlyJsactionDataProperty.captureEventTypes] = JSArray<JSString>()
      ..[EarlyJsactionDataProperty.dispatcher] = d.toJS
      ..[EarlyJsactionDataProperty.handler] = h.toJS,
  );
}

/// Add all the events to the container stored in the `EarlyJsactionData`.
void addEvents(
  EarlyJsactionData earlyJsactionData,
  List<String> types, [
  bool? capture,
]) =>
    _addEvents(earlyJsactionData, types, capture);

void _addEvents(
  EarlyJsactionData earlyJsactionData,
  List<String> types,
  bool? capture,
) {
  final useCapture = capture ?? false;
  for (var i = 0; i < types.length; i++) {
    final eventType = types[i];
    final eventTypes =
        useCapture ? earlyJsactionData.etc : earlyJsactionData.et;
    eventTypes.callMethod<JSAny?>('push'.toJS, eventType.toJS);
    earlyJsactionData.c.addEventListener(
      eventType,
      earlyJsactionData.h,
      useCapture.toJS,
    );
  }
}

/// Get the queued `EventInfo` objects that were dispatched before a
/// dispatcher was registered.
List<EventInfo> getQueuedEventInfos(EarlyJsactionData? earlyJsactionData) =>
    earlyJsactionData?.q.toDart ?? <EventInfo>[];

/// Register a different dispatcher function on the `EarlyJsactionData`.
void registerDispatcher(
  EarlyJsactionData? earlyJsactionData,
  void Function(EventInfo eventInfo) dispatcher,
) {
  if (earlyJsactionData == null) {
    return;
  }
  earlyJsactionData.d = dispatcher.toJS;
}

/// Removes all event listener handlers.
void removeAllEventListeners(EarlyJsactionData? earlyJsactionData) {
  if (earlyJsactionData == null) {
    return;
  }
  _removeEventListeners(
    earlyJsactionData.c,
    earlyJsactionData.et,
    earlyJsactionData.h,
  );
  _removeEventListeners(
    earlyJsactionData.c,
    earlyJsactionData.etc,
    earlyJsactionData.h,
    true,
  );
}

void _removeEventListeners(
  web.HTMLElement container,
  JSArray<JSString> eventTypes,
  JSFunction earlyEventHandler, [
  bool? capture,
]) {
  for (var i = 0; i < eventTypes.length; i++) {
    container.removeEventListener(
      eventTypes[i].toDart,
      earlyEventHandler,
      /* useCapture */ (capture ?? false).toJS,
    );
  }
}
