// Port of angular/packages/core/primitives/event-dispatch/src/event_contract_container.ts
import 'package:web/web.dart' as web;

import 'event.dart' as event_lib;
import 'event_handler.dart';

/// Returns the DOM event handler to install on a container element.
typedef EventHandlerFactory = void Function(web.Event event) Function(
  web.Element element,
);

/// An `EventContractContainerManager` provides the common interface for
/// managing containers.
abstract interface class EventContractContainerManager {
  void addEventListener(
    String eventType,
    EventHandlerFactory getHandler, [
    bool? passive,
  ]);

  void cleanUp();
}

/// A class representing a container node and all the event handlers
/// installed on it. Used so that handlers can be cleaned up if the
/// container is removed from the contract.
class EventContractContainer implements EventContractContainerManager {
  /// [element] is the container Element.
  EventContractContainer(this.element);

  /// The container Element.
  final web.Element element;

  /// Array of event handlers and their corresponding event types that are
  /// installed on this container.
  List<EventHandlerInfo> _handlerInfos = <EventHandlerInfo>[];

  /// Installs the provided installer on the element owned by this container,
  /// and maintains a reference to resulting handler in order to remove it
  /// later if desired.
  @override
  void addEventListener(
    String eventType,
    EventHandlerFactory getHandler, [
    bool? passive,
  ]) {
    _handlerInfos.add(
      event_lib.addEventListener(
        element,
        eventType,
        getHandler(element),
        passive,
      ),
    );
  }

  /// Removes all the handlers installed on this container.
  @override
  void cleanUp() {
    for (var i = 0; i < _handlerInfos.length; i++) {
      event_lib.removeEventListener(element, _handlerInfos[i]);
    }

    _handlerInfos = <EventHandlerInfo>[];
  }
}
