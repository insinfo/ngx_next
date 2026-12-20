// Port of angular/packages/forms/signals/src/directive/input_validity_monitor.ts.
import '../../../core/di/injector.dart';
import 'control_dom_vm.dart' if (dart.library.js_interop) 'control_dom_web.dart' as dom;

/// Service that monitors validity state changes on native form elements.
///
/// It works by dynamically installing a CSS animation on the `:valid` and
/// `:invalid` states of `input` and `textarea` elements. Each state uses a
/// differently named animation, so a validity change restarts the animation
/// and fires an `animationstart` event, even when no `input` event fires
/// (e.g. clearing a date input).
///
/// Outside of a browser it does nothing.
abstract class InputValidityMonitor {
  /// Calls [callback] when the validity state of [element] changes, until
  /// [destroyRef] is destroyed.
  void watchValidity(DestroyRef destroyRef, Object element, void Function() callback);

  /// Whether the user typed something in [element] that the browser cannot
  /// convert to a value (`ValidityState.badInput`).
  bool isBadInput(Object element);
}

/// Token of the [InputValidityMonitor].
// ignore: constant_identifier_names
const InjectionToken<InputValidityMonitor> INPUT_VALIDITY_MONITOR =
    InjectionToken<InputValidityMonitor>('InputValidityMonitor', factory: dom.createInputValidityMonitor);
