// Port of angular/packages/elements/src/element-strategy.ts.
import 'package:web/web.dart' as web;

import '../core/di/injector.dart';

/// An event of the component, dispatched as a custom event.
class NgElementStrategyEvent {
  const NgElementStrategyEvent(this.name, this.value);
  final String name;
  final Object? value;
}

/// Creates the [NgElementStrategy] of a new custom element.
abstract interface class NgElementStrategyFactory {
  NgElementStrategy create(Injector injector);
}

/// How a custom element is backed by a component.
abstract interface class NgElementStrategy {
  /// The events to dispatch on the element, emitted synchronously.
  Stream<NgElementStrategyEvent> get events;

  void connect(web.HTMLElement element);
  void disconnect();

  /// The value of the input of property [property] of the component.
  Object? getInputValue(String property);

  /// Sets the input of property [property] to a [value] which is not yet
  /// transformed by the [transform] function of its annotation, if any.
  void setInputValue(String property, Object? value, [Object? Function(Object? value)? transform]);
}
