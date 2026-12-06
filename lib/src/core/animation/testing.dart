// Test support of `animate.enter` / `animate.leave`: a deterministic
// [NativeAnimationPlatform] over the server DOM, standing in for the
// browser's animation frames, timers, computed animations and events.
import '../../platform/server/dom.dart';
import 'platform.dart';

/// A [NativeAnimationPlatform] for tests on the server DOM ([SElement]).
///
/// Provide it under the [NativeAnimationPlatform] token:
///
/// ```dart
/// final platform = MockNativeAnimationPlatform()
///   ..classAnimations['fade-in'] = const ElementAnimationTiming(duration: 300, animationName: 'fade');
/// ... providers: [ValueProvider(NativeAnimationPlatform, platform)]
/// ```
///
/// Animation frames and timers only run when the test calls
/// [flushAnimationFrames] / [elapse]; animation events are dispatched with
/// [dispatchAnimationEvent] (or [startAnimations] / [finishAnimations]).
class MockNativeAnimationPlatform extends NativeAnimationPlatform {
  MockNativeAnimationPlatform();

  /// The animations an element runs while it has a class (the CSS rules of
  /// the test): `getAnimations()` returns those of the element's classes.
  final Map<String, ElementAnimationTiming> classAnimations = {};

  /// Explicit `getAnimations()` results, by element (win over
  /// [classAnimations]).
  final Map<Object, List<ElementAnimationTiming>> elementAnimations = Map.identity();

  /// `getComputedStyle(element)` values, by element and property (e.g.
  /// `'transition-duration'`); '' when missing.
  final Map<Object, Map<String, String>> computedStyles = Map.identity();

  final List<void Function()> _frames = [];
  final List<_MockTimer> _timers = [];
  final Map<Object, Map<String, List<_MockListener>>> _listeners = Map.identity();
  final Expando<NativeElementAnimationState> _states = Expando('NativeElementAnimationState');
  num _now = 0;

  /// Number of forced reflows.
  int reflows = 0;

  @override
  bool get supported => true;

  @override
  void requestAnimationFrame(void Function() callback) => _frames.add(callback);

  /// Whether animation frames are pending.
  bool get hasPendingFrames => _frames.isNotEmpty;

  /// Runs the pending animation frame callbacks (and those they request).
  void flushAnimationFrames() {
    while (_frames.isNotEmpty) {
      final frames = List<void Function()>.of(_frames);
      _frames.clear();
      for (final f in frames) {
        f();
      }
    }
  }

  @override
  void Function() setTimeout(int ms, void Function() callback) {
    final timer = _MockTimer(_now + ms, callback);
    _timers.add(timer);
    return () => timer.cancelled = true;
  }

  /// Advances the fake clock by [ms], running the timers due.
  void elapse(num ms) {
    final end = _now + ms;
    while (true) {
      _MockTimer? next;
      for (final t in _timers) {
        if (!t.cancelled && t.due <= end && (next == null || t.due < next.due)) next = t;
      }
      if (next == null) break;
      _timers.remove(next);
      _now = next.due;
      next.callback();
    }
    _timers.removeWhere((t) => t.cancelled);
    _now = end;
  }

  /// Timers not run nor cancelled yet.
  int get pendingTimers => _timers.where((t) => !t.cancelled).length;

  @override
  void Function() listen(Object element, String eventName, void Function(NativeAnimationEvent event) callback,
      {bool once = false}) {
    final listener = _MockListener(callback, once);
    final list = (_listeners[element] ??= {})[eventName] ??= [];
    list.add(listener);
    return () => list.remove(listener);
  }

  /// Number of listeners of [eventName] on [element].
  int listenerCount(Object element, String eventName) => _listeners[element]?[eventName]?.length ?? 0;

  /// Dispatches [event] on its target, bubbling to the ancestors until a
  /// listener stops its propagation.
  void dispatchAnimationEvent(SimpleNativeAnimationEvent event) {
    Object? node = event.target;
    while (node != null) {
      final list = _listeners[node]?[event.type];
      if (list != null) {
        for (final l in List<_MockListener>.of(list)) {
          if (l.once) list.remove(l);
          l.callback(event);
        }
      }
      if (event.propagationStopped) return;
      node = parentNode(node);
    }
  }

  /// Dispatches the start event of each running animation of [element]
  /// (`animationstart` / `transitionstart`).
  void startAnimations(Object element) {
    for (final a in getAnimations(element)) {
      dispatchAnimationEvent(_eventFor(element, a, start: true));
    }
  }

  /// Dispatches the end event of each running animation of [element]
  /// (`animationend` / `transitionend`), longest last.
  void finishAnimations(Object element) {
    final animations = List<ElementAnimationTiming>.of(getAnimations(element))
      ..sort((a, b) => ((a.duration ?? 0) + a.delay).compareTo((b.duration ?? 0) + b.delay));
    for (final a in animations) {
      dispatchAnimationEvent(_eventFor(element, a, start: false));
    }
  }

  SimpleNativeAnimationEvent _eventFor(Object element, ElementAnimationTiming a, {required bool start}) {
    final css = a.animationName != null;
    final type = css ? (start ? 'animationstart' : 'animationend') : (start ? 'transitionstart' : 'transitionend');
    return SimpleNativeAnimationEvent(type,
        target: element, animationName: a.animationName, propertyName: a.transitionProperty, animation: a);
  }

  @override
  void dispatchCancel(Object element) =>
      dispatchAnimationEvent(SimpleNativeAnimationEvent('animationend', target: element, cancel: true));

  @override
  void forceReflow(Object element) => reflows++;

  @override
  bool hasClass(Object element, String className) =>
      element is SElement && element.classList.contains(className);

  @override
  List<ElementAnimationTiming> getAnimations(Object element) {
    final explicit = elementAnimations[element];
    if (explicit != null) return explicit;
    if (element is! SElement) return const [];
    return [
      for (final c in element.classList)
        if (classAnimations[c] != null) classAnimations[c]!,
    ];
  }

  @override
  String computedStyleProperty(Object element, String name) => computedStyles[element]?[name] ?? '';

  @override
  bool isElementNode(Object node) => node is SElement;

  @override
  Object? parentNode(Object node) => node is SNode ? node.parent : null;

  @override
  Object? previousSibling(Object node) {
    if (node is! SNode) return null;
    final p = node.parent;
    if (p == null) return null;
    final i = p.children.indexOf(node);
    return i > 0 ? p.children[i - 1] : null;
  }

  @override
  void removeNode(Object node) {
    if (node is SNode) node.remove();
  }

  @override
  NativeElementAnimationState? stateOf(Object element, {bool create = false}) {
    final state = _states[element];
    if (state != null || !create) return state;
    return _states[element] = NativeElementAnimationState();
  }
}

class _MockTimer {
  _MockTimer(this.due, this.callback);
  final num due;
  final void Function() callback;
  bool cancelled = false;
}

class _MockListener {
  _MockListener(this.callback, this.once);
  final void Function(NativeAnimationEvent event) callback;
  final bool once;
}
