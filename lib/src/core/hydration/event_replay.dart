// Port of angular/packages/core/src/hydration/event_replay.ts and the
// listener stash of event_delegation_utils.ts: events the user triggers
// before the application is hydrated are recorded by the early event
// contract the server inlined in the page, then replayed on the hydrated
// listeners. The browser side (event contract, dispatcher) lives in
// event_replay_web.dart.
import '../application_ref.dart';
import '../di/injector.dart';
import '../render/renderer.dart';
import '../view/view.dart' show ComponentRef;
import 'client.dart';
import 'incremental.dart' show triggerHydrationFromBlockName;
import 'interfaces.dart';
import 'tokens.dart';
import 'event_replay_vm.dart' if (dart.library.js_interop) 'event_replay_web.dart' as platform;

/// The listeners stashed on elements with `jsaction` attributes, replayed
/// once the application is hydrated (Angular's `Element.__jsaction_fns`).
abstract class ListenerStash {
  const ListenerStash();

  /// The stash of the current platform.
  factory ListenerStash.platform() = platform.PlatformListenerStash;

  void add(Object element, String eventType, void Function(DomEvent event) listener);

  List<void Function(DomEvent event)>? get(Object element, String eventType);

  void clear(Object element);
}

final Expando<bool> _appsWithEventReplay = Expando('ngx-event-replay');

/// Port of `withEventReplay()` (core): the providers of event replay.
List<Object> withEventReplayProviders() => [
      FactoryProvider(IS_EVENT_REPLAY_ENABLED, () {
        if (isPlatformServer(inject<String>(PLATFORM_ID))) return true;
        return platform.hasEarlyEventContract(inject<String>(APP_ID));
      }),
      FactoryProvider(ListenerStash, ListenerStash.platform),
      EnvironmentInitializer(_stashListeners),
      FactoryProvider(APP_BOOTSTRAP_LISTENER, _replayWhenStable, multi: true),
    ];

/// Stashes the listeners of elements with `jsaction` attributes while the
/// application is created (Angular's `setStashFn` initializer).
void _stashListeners() {
  if (isPlatformServer(inject<String>(PLATFORM_ID))) return;
  if (!inject<bool>(IS_EVENT_REPLAY_ENABLED)) return;
  final hydration = inject<Renderer>(Renderer).hydration;
  if (hydration is! ClientHydration) return;
  final stash = inject<ListenerStash>(ListenerStash);
  final jsActionMap = inject<Map<String, Set<Object>>>(JSACTION_BLOCK_ELEMENT_MAP);
  final dom = hydration.dom;
  hydration.stashListener = (element, eventName, listener) {
    stash.add(element, eventName, listener);
    // Port of `sharedMapFunction`.
    final blockName = dom.getAttribute(element, deferBlockSsrIdAttribute) ?? '';
    (jsActionMap[blockName] ??= Set<Object>.identity()).add(element);
  };
  inject<ApplicationRef>(ApplicationRef).onDestroy(() => hydration.stashListener = null);
}

Object? _replayWhenStable() {
  final injector = inject<Injector>(Injector);
  return (ComponentRef<Object?> _) {
    if (isPlatformServer(injector.get<String>(PLATFORM_ID))) return;
    final appRef = injector.get<ApplicationRef>(ApplicationRef);
    if (!injector.get<bool>(IS_EVENT_REPLAY_ENABLED) || _appsWithEventReplay[appRef] == true) return;
    _appsWithEventReplay[appRef] = true;
    final appId = injector.get<String>(APP_ID);
    appRef.onDestroy(() {
      _appsWithEventReplay[appRef] = null;
      platform.clearEarlyEventContract(appId);
    });
    appRef.whenStable().then((_) {
      if (appRef.destroyed) return;
      final details = injector.get<EventContractDetails>(JSACTION_EVENT_CONTRACT);
      if (!platform.initEventReplay(details, injector, appId)) return;
      // The eagerly hydrated content is hydrated: its listeners are
      // attached, the stash is not needed anymore.
      final jsActionMap = injector.get<Map<String, Set<Object>>>(JSACTION_BLOCK_ELEMENT_MAP);
      final eager = jsActionMap.remove('');
      if (eager != null) eager.forEach((e) => removeListeners(injector, e));
      if (injector.get<bool?>(IS_INCREMENTAL_HYDRATION_ENABLED, optional: true) ?? false) {
        // Blocks hydrated later still need the contract.
        appRef.onDestroy(details.cleanUp);
      } else {
        details.cleanUp();
      }
    });
  };
}

/// Port of `removeListeners`: removes the `jsaction` attributes and the
/// stashed listeners of [element].
void removeListeners(Injector injector, Object element) {
  final renderer = injector.get<Renderer>(Renderer);
  renderer.removeAttribute(element, 'jsaction');
  renderer.removeAttribute(element, deferBlockSsrIdAttribute);
  injector.get<ListenerStash>(ListenerStash).clear(element);
}

/// Port of `invokeRegisteredReplayListeners`: dispatches a replayed event,
/// or the event triggering the hydration of a `@defer` block.
void invokeRegisteredReplayListeners(
    Injector injector, Object event, String eventType, Object? currentTarget, bool isReplay, DomEvent Function() wrap) {
  final hydration = injector.get<Renderer>(Renderer).hydration;
  final dom = hydration is ClientHydration ? hydration.dom : null;
  final blockName = currentTarget == null || dom == null
      ? ''
      : dom.getAttribute(currentTarget, deferBlockSsrIdAttribute) ?? '';
  if (RegExp(r'd\d+').hasMatch(blockName)) {
    _hydrateAndInvokeBlockListeners(blockName, injector, event, currentTarget!, eventType, wrap);
  } else if (isReplay) {
    invokeListeners(injector, eventType, currentTarget, wrap);
  }
}

void _hydrateAndInvokeBlockListeners(
    String blockName, Injector injector, Object event, Object currentTarget, String eventType, DomEvent Function() wrap) {
  final queue = injector.get<List<(Object, Object)>>(EVENT_REPLAY_QUEUE);
  queue.add((_QueuedEvent(eventType, wrap), currentTarget));
  triggerHydrationFromBlockName(injector, blockName, (hydratedBlocks) {
    // Port of `createReplayQueuedBlockEventsFn`.
    final hydrated = hydratedBlocks.toSet();
    final hydration = injector.get<Renderer>(Renderer).hydration;
    final dom = hydration is ClientHydration ? hydration.dom : null;
    final remaining = <(Object, Object)>[];
    for (final entry in queue) {
      final (queued, target) = entry;
      final name = dom?.getAttribute(target, deferBlockSsrIdAttribute);
      if (queued is _QueuedEvent && (name == null || hydrated.contains(name))) {
        invokeListeners(injector, queued.type, target, queued.wrap);
      } else {
        remaining.add(entry);
      }
    }
    queue
      ..clear()
      ..addAll(remaining);
  });
}

class _QueuedEvent {
  _QueuedEvent(this.type, this.wrap);
  final String type;
  final DomEvent Function() wrap;
}

/// Port of `invokeListeners`: calls the listeners stashed on
/// [currentTarget] for [eventType].
void invokeListeners(Injector injector, String eventType, Object? currentTarget, DomEvent Function() wrap) {
  if (currentTarget == null) return;
  final handlers = injector.get<ListenerStash>(ListenerStash).get(currentTarget, eventType);
  final hydration = injector.get<Renderer>(Renderer).hydration;
  if (handlers == null || hydration is! ClientHydration || !hydration.dom.isConnected(currentTarget)) return;
  final event = wrap();
  for (final handler in List<void Function(DomEvent event)>.of(handlers)) {
    handler(event);
  }
}
