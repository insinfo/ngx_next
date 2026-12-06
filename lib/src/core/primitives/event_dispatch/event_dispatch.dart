// Port of angular/packages/core/primitives/event-dispatch/index.ts
//
// Web-only barrel (package:web + dart:js_interop) of the event-dispatch
// (JSAction) primitives. VM code must import event_dispatch_shared.dart
// instead, which this barrel re-exports.

export 'bootstrap_app_scoped.dart'
    show
        bootstrapAppScopedEarlyEventContract,
        clearAppScopedEarlyEventContract,
        getAppScopedQueuedEventInfos,
        registerAppScopedDispatcher,
        removeAllAppScopedEventListeners;
export 'cache.dart' show ActionMap, getActionCache;
export 'earlyeventcontract.dart'
    show EarlyJsactionData, EarlyJsactionDataContainer;
export 'event_contract_container.dart'
    show
        EventContractContainer,
        EventContractContainerManager,
        EventHandlerFactory;
export 'event_dispatch_shared.dart';
export 'event_dispatcher.dart'
    show EventDispatchDelegate, EventDispatcher, EventPhase, registerDispatcher;
export 'event_info.dart' show ActionInfo, EventInfo, EventInfoWrapper;
export 'eventcontract.dart'
    show
        EventContract,
        EventContractDispatcher,
        EventHandler,
        UnrenamedEventContract;
