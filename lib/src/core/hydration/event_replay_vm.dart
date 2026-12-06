// Event replay outside the browser: there is no early event contract to
// replay events from; listeners are stashed in an Expando (used by tests
// hydrating a server DOM).
import '../di/injector.dart';
import '../render/renderer.dart';
import 'event_replay.dart';
import 'tokens.dart';

class PlatformListenerStash extends ListenerStash {
  PlatformListenerStash();

  final Expando<Map<String, List<void Function(DomEvent event)>>> _stash = Expando('ngx-jsaction-fns');

  @override
  void add(Object element, String eventType, void Function(DomEvent event) listener) =>
      ((_stash[element] ??= {})[eventType] ??= []).add(listener);

  @override
  List<void Function(DomEvent event)>? get(Object element, String eventType) => _stash[element]?[eventType];

  @override
  void clear(Object element) => _stash[element] = null;
}

/// Whether the page has the early event contract of [appId].
bool hasEarlyEventContract(String appId) => false;

/// Removes the early event contract of [appId].
void clearEarlyEventContract(String appId) {}

/// Starts replaying the events recorded by the early event contract.
bool initEventReplay(EventContractDetails details, Injector injector, String appId) => false;
