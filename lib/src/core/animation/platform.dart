// The platform side of `animate.enter` / `animate.leave`.
//
// Angular's runtime (core/src/animation/*.ts and
// render3/instructions/animation.ts) calls browser APIs directly:
// `requestAnimationFrame`, `setTimeout`, `element.getAnimations()`,
// `getComputedStyle`, `offsetWidth` (reflow), `classList`, DOM events and
// `WeakMap`s keyed by elements. ngx nodes are opaque objects, so these go
// through a [NativeAnimationPlatform]; the browser implementation is
// selected by conditional import. Outside the browser animations are not
// supported (Angular's `areAnimationSupported` is false on the server), so
// the instructions are no-ops — unless a platform is provided through DI
// (tests use [MockNativeAnimationPlatform] from `testing.dart`).
import 'dart:async';

import 'interfaces.dart';
import 'platform_vm.dart' if (dart.library.js_interop) 'platform_web.dart' as impl;

/// Platform services of the `animate.enter` / `animate.leave` runtime.
///
/// Provide one under the [NativeAnimationPlatform] token to replace the
/// platform default (e.g. in tests).
abstract class NativeAnimationPlatform {
  const NativeAnimationPlatform();

  /// The default of the current platform: the browser DOM in the browser,
  /// an unsupported platform elsewhere.
  factory NativeAnimationPlatform.platform() = impl.PlatformNativeAnimations;

  /// Angular's `areAnimationSupported`: false on the server and where
  /// `element.getAnimations` does not exist. The instructions do nothing
  /// when false.
  bool get supported;

  /// `requestAnimationFrame(callback)`.
  void requestAnimationFrame(void Function() callback);

  /// `setTimeout(callback, ms)`; returns a function clearing it.
  void Function() setTimeout(int ms, void Function() callback) {
    final timer = Timer(Duration(milliseconds: ms), callback);
    return timer.cancel;
  }

  /// Listens to the DOM event [eventName] (`animationstart`,
  /// `animationend`, `transitionstart`, `transitionend`) of [element].
  /// Returns a function removing the listener.
  void Function() listen(Object element, String eventName, void Function(NativeAnimationEvent event) callback,
      {bool once = false});

  /// Dispatches `new CustomEvent('animationend', {detail: {cancel: true}})`
  /// on [element].
  void dispatchCancel(Object element);

  /// Forces a reflow of [element] (`element.offsetWidth`), so the browser
  /// registers class changes before the next frame.
  void forceReflow(Object element);

  /// `element.classList.contains(className)`.
  bool hasClass(Object element, String className);

  /// `element.getAnimations()`.
  List<ElementAnimationTiming> getAnimations(Object element);

  /// `getComputedStyle(element).getPropertyValue(name)`.
  String computedStyleProperty(Object element, String name);

  /// `node.nodeType === Node.ELEMENT_NODE`.
  bool isElementNode(Object node);

  /// `node.parentNode`.
  Object? parentNode(Object node);

  /// `node.previousSibling`.
  Object? previousSibling(Object node);

  /// `node.parentNode?.removeChild(node)`.
  void removeNode(Object node);

  /// The animation state Angular keeps in `WeakMap`s keyed by [element]
  /// (`enterClassMap`, `longestAnimations`, `reusedNodes`), created when
  /// [create] is true.
  NativeElementAnimationState? stateOf(Object element, {bool create = false});

  /// Whether [a] and [b] are the same node (the same DOM node may be
  /// reached through different Dart wrappers under dart2wasm).
  bool isSameNode(Object? a, Object? b) => identical(a, b) || a == b;
}

/// What the runtime keeps per element.
class NativeElementAnimationState {
  /// Classes added by `animate.enter` (Angular's `enterClassMap` entry),
  /// with the cleanup functions of their listeners. Null when none.
  List<String>? enterClassList;
  List<void Function()>? enterCleanupFns;

  /// Angular's `longestAnimations` entry.
  LongestAnimation? longest;

  /// Angular's `reusedNodes`: the node was re-inserted while a leave
  /// animation was pending, which must then not remove it.
  bool reused = false;
}

/// The timing of an `Animation` of `element.getAnimations()`
/// (`animation.effect.getTiming()`, `playbackRate`, and the name of a
/// `CSSAnimation` or the property of a `CSSTransition`).
class ElementAnimationTiming {
  const ElementAnimationTiming({
    this.duration,
    this.delay = 0,
    this.iterations = 1,
    this.playbackRate,
    this.animationName,
    this.transitionProperty,
  });

  /// The effect duration in ms, or null for `'auto'` (or no effect).
  final num? duration;
  final num delay;

  /// `double.infinity` for infinite animations.
  final num iterations;
  final num? playbackRate;
  final String? animationName;
  final String? transitionProperty;
}

/// An `AnimationEvent` / `TransitionEvent` / `CustomEvent` seen by the
/// runtime.
abstract class NativeAnimationEvent {
  /// `animationstart`, `animationend`, `transitionstart`, `transitionend`,
  /// or `animation-fallback` for the runtime's own fallback event.
  String get type;

  /// The event target, accounting for Shadow DOM (`composedPath()[0]`).
  Object? get target;

  /// `AnimationEvent.animationName` (null for other events).
  String? get animationName;

  /// `TransitionEvent.propertyName` (null for other events).
  String? get propertyName;

  /// The timing of `event.animation` when the browser exposes it.
  ElementAnimationTiming? get animation;

  /// `CustomEvent.detail.cancel`.
  bool get cancel;

  /// Whether this is an `AnimationEvent` (vs a `TransitionEvent`).
  bool get isAnimationEvent => type.startsWith('animation');

  void stopPropagation();
}

/// A [NativeAnimationEvent] built by the runtime or by tests.
class SimpleNativeAnimationEvent extends NativeAnimationEvent {
  SimpleNativeAnimationEvent(this.type,
      {this.target, this.animationName, this.propertyName, this.animation, this.cancel = false});

  @override
  final String type;
  @override
  final Object? target;
  @override
  final String? animationName;
  @override
  final String? propertyName;
  @override
  final ElementAnimationTiming? animation;
  @override
  final bool cancel;

  bool propagationStopped = false;

  @override
  void stopPropagation() => propagationStopped = true;
}

/// A platform without animation support (the server, the VM).
class UnsupportedNativeAnimationPlatform extends NativeAnimationPlatform {
  const UnsupportedNativeAnimationPlatform();

  @override
  bool get supported => false;

  @override
  void requestAnimationFrame(void Function() callback) => Timer.run(callback);

  @override
  void Function() listen(Object element, String eventName, void Function(NativeAnimationEvent event) callback,
          {bool once = false}) =>
      _noop;

  static void _noop() {}

  @override
  void dispatchCancel(Object element) {}

  @override
  void forceReflow(Object element) {}

  @override
  bool hasClass(Object element, String className) => false;

  @override
  List<ElementAnimationTiming> getAnimations(Object element) => const [];

  @override
  String computedStyleProperty(Object element, String name) => '';

  @override
  bool isElementNode(Object node) => false;

  @override
  Object? parentNode(Object node) => null;

  @override
  Object? previousSibling(Object node) => null;

  @override
  void removeNode(Object node) {}

  @override
  NativeElementAnimationState? stateOf(Object element, {bool create = false}) => null;
}
