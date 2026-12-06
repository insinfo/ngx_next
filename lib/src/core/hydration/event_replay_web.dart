// Browser side of event replay (Angular's `initEventReplay` and the
// `__jsaction_fns` stash of event_delegation_utils.ts).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import '../../common/errors.dart' show formatRuntimeError;
import '../../common/util/console.dart' show consoleWarn;
import '../../platform/browser/dom_renderer.dart' show BrowserDomEvent;
import '../di/injector.dart';
import '../primitives/event_dispatch/event_dispatch.dart';
import '../render/renderer.dart';
import 'event_replay.dart';
import 'tokens.dart';

/// Stashes listeners in a JS property of the element (package:web wrappers
/// are not identity-stable under dart2wasm, so an Expando cannot be used).
class PlatformListenerStash extends ListenerStash {
  PlatformListenerStash();

  static final JSString _key = '__jsaction_fns'.toJS;

  Map<String, List<void Function(DomEvent event)>>? _read(Object element) {
    final box = (element as JSObject).getProperty<JSAny?>(_key);
    if (box == null || !box.isA<JSBoxedDartObject>()) return null;
    final map = (box as JSBoxedDartObject).toDart;
    return map is Map<String, List<void Function(DomEvent event)>> ? map : null;
  }

  @override
  void add(Object element, String eventType, void Function(DomEvent event) listener) {
    var map = _read(element);
    if (map == null) {
      map = {};
      (element as JSObject).setProperty(_key, map.toJSBox);
    }
    (map[eventType] ??= []).add(listener);
  }

  @override
  List<void Function(DomEvent event)>? get(Object element, String eventType) => _read(element)?[eventType];

  @override
  void clear(Object element) => (element as JSObject).setProperty(_key, null);
}

/// `window._ejsas?.[appId]`: the early event contract the server inlined.
bool hasEarlyEventContract(String appId) => EarlyJsactionDataContainer.window().appScoped(appId) != null;

void clearEarlyEventContract(String appId) => clearAppScopedEarlyEventContract(appId);

/// Port of `initEventReplay`: replaces the early event contract with an
/// [EventContract] and replays the queued events.
bool initEventReplay(EventContractDetails details, Injector injector, String appId) {
  final early = EarlyJsactionDataContainer.window().appScoped(appId);
  if (early == null) {
    consoleWarn(formatRuntimeError(
        511,
        'Event replay was skipped for APP_ID "$appId". Another application on this page '
        'already consumed the early event contract for this APP_ID. APP_ID must be unique '
        'per application when multiple Angular applications share a page.'));
    return false;
  }
  final contract = EventContract(EventContractContainer(early.c));
  details
    ..instance = contract
    ..cleanUpContract = contract.cleanUp;
  for (final type in early.et.toDart) {
    contract.addEvent(type.toDart);
  }
  for (final type in early.etc.toDart) {
    contract.addEvent(type.toDart);
  }
  contract.replayEarlyEventInfos(getAppScopedQueuedEventInfos(appId));
  clearAppScopedEarlyEventContract(appId);
  final dispatcher = EventDispatcher((web.Event event, String _) {
    final currentTarget = event.currentTarget;
    invokeRegisteredReplayListeners(injector, event, event.type, currentTarget, event.eventPhase == EventPhase.replay,
        () => BrowserDomEvent(event));
  });
  registerDispatcher(contract, dispatcher);
  return true;
}
