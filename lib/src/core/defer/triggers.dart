// Port of packages/core/primitives/defer/src/triggers.ts and
// onViewportWrapper (dom_triggers.ts).
//
// The platform-specific parts (requestIdleCallback, IntersectionObserver,
// capture/passive DOM listeners) live behind [DeferTriggers]; the browser
// implementation is selected by conditional import. Applications batch the
// idle and timer triggers (see application_triggers.dart).
import 'dart:async';

import '../render/renderer.dart';
import 'triggers_vm.dart' if (dart.library.js_interop) 'triggers_web.dart' as platform;

/// Registers the platform side of `@defer` triggers. Every method returns a
/// function removing what it registered.
///
/// Provide a [DeferTriggers] in an injector to replace the platform default
/// (e.g. in tests).
abstract class DeferTriggers {
  const DeferTriggers();

  /// The default for the current platform: browser APIs in the browser, the
  /// [Renderer] and timers elsewhere. Its idle and timer callbacks are not
  /// batched.
  factory DeferTriggers.platform() = platform.PlatformDeferTriggers;

  /// `on idle` / `on idle(timeout)`.
  void Function() onIdle(void Function() callback, {int? timeout});

  /// `on timer(delay)`.
  void Function() onTimer(int delay, void Function() callback) {
    final timer = Timer(Duration(milliseconds: delay), callback);
    return timer.cancel;
  }

  /// `on hover(target)`: `mouseenter`, `mouseover` and `focusin`.
  void Function() onHover(Object element, void Function() callback, Renderer renderer) =>
      _listenAll(element, const ['mouseenter', 'mouseover', 'focusin'], callback, renderer);

  /// `on interaction(target)`: `click` and `keydown`.
  void Function() onInteraction(Object element, void Function() callback, Renderer renderer) =>
      _listenAll(element, const ['click', 'keydown'], callback, renderer);

  /// `on viewport(target, options)`: the element intersects the viewport (or
  /// the configured root).
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options);

  static void Function() _listenAll(
      Object element, List<String> events, void Function() callback, Renderer renderer) {
    final removers = [for (final e in events) renderer.listen(element, e, (_) => callback())];
    return () {
      for (final r in removers) {
        r();
      }
    };
  }
}

/// Forwards to another [DeferTriggers]; override what changes.
class ForwardingDeferTriggers implements DeferTriggers {
  const ForwardingDeferTriggers(this._delegate);
  final DeferTriggers _delegate;

  @override
  void Function() onIdle(void Function() callback, {int? timeout}) => _delegate.onIdle(callback, timeout: timeout);

  @override
  void Function() onTimer(int delay, void Function() callback) => _delegate.onTimer(delay, callback);

  @override
  void Function() onHover(Object element, void Function() callback, Renderer renderer) =>
      _delegate.onHover(element, callback, renderer);

  @override
  void Function() onInteraction(Object element, void Function() callback, Renderer renderer) =>
      _delegate.onInteraction(element, callback, renderer);

  @override
  void Function() onViewport(Object element, void Function() callback, Map<String, Object?>? options) =>
      _delegate.onViewport(element, callback, options);
}
