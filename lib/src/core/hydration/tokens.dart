// Port of angular/packages/core/src/hydration/tokens.ts and the event
// replay tokens of event_delegation_utils.ts.
// ignore_for_file: constant_identifier_names
import '../di/injector.dart';

/// Whether non-destructive hydration is enabled: on the server, when
/// `provideClientHydration()` is used; in the browser, when the server
/// response also has hydration data (Angular's
/// `IS_HYDRATION_DOM_REUSE_ENABLED`).
const InjectionToken<bool> IS_HYDRATION_DOM_REUSE_ENABLED = InjectionToken<bool>('IS_HYDRATION_DOM_REUSE_ENABLED');

/// Whether incremental hydration (`hydrate` triggers of `@defer` blocks) is
/// enabled (Angular's `IS_INCREMENTAL_HYDRATION_ENABLED`).
const InjectionToken<bool> IS_INCREMENTAL_HYDRATION_ENABLED = InjectionToken<bool>('IS_INCREMENTAL_HYDRATION_ENABLED');

/// Whether the components using i18n blocks are hydrated (Angular's
/// `IS_I18N_HYDRATION_ENABLED`).
const InjectionToken<bool> IS_I18N_HYDRATION_ENABLED = InjectionToken<bool>('IS_I18N_HYDRATION_ENABLED');

/// Whether event replay is enabled (Angular's `IS_EVENT_REPLAY_ENABLED`).
const InjectionToken<bool> IS_EVENT_REPLAY_ENABLED = InjectionToken<bool>('IS_EVENT_REPLAY_ENABLED');

/// Whether the initial navigation of the router is blocking, which hydration
/// does not support (Angular's `IS_ENABLED_BLOCKING_INITIAL_NAVIGATION`).
const InjectionToken<bool> IS_ENABLED_BLOCKING_INITIAL_NAVIGATION =
    InjectionToken<bool>('IS_ENABLED_BLOCKING_INITIAL_NAVIGATION');

/// The elements with `jsaction` attributes, by `@defer` block id (the
/// empty id for the eagerly hydrated content) (Angular's
/// `JSACTION_BLOCK_ELEMENT_MAP`).
const InjectionToken<Map<String, Set<Object>>> JSACTION_BLOCK_ELEMENT_MAP =
    InjectionToken<Map<String, Set<Object>>>('JSACTION_BLOCK_ELEMENT_MAP', factory: _newJsActionMap);

Map<String, Set<Object>> _newJsActionMap() => {};

/// The event contract replaying events (Angular's `JSACTION_EVENT_CONTRACT`).
const InjectionToken<EventContractDetails> JSACTION_EVENT_CONTRACT =
    InjectionToken<EventContractDetails>('EVENT_CONTRACT_DETAILS', factory: EventContractDetails.new);

/// Holds the event contract of an application (Angular's
/// `EventContractDetails`).
class EventContractDetails {
  /// The contract (a browser `EventContract`), once event replay started.
  Object? instance;

  /// Removes the contract's listeners (`EventContract.cleanUp`).
  void Function()? cleanUpContract;

  void cleanUp() => cleanUpContract?.call();
}

/// Events waiting for the hydration of their `@defer` block (Angular's
/// `EVENT_REPLAY_QUEUE`): `(event, currentTarget)` pairs.
const InjectionToken<List<(Object, Object)>> EVENT_REPLAY_QUEUE =
    InjectionToken<List<(Object, Object)>>('EVENT_REPLAY_QUEUE', factory: _newReplayQueue);

List<(Object, Object)> _newReplayQueue() => [];
