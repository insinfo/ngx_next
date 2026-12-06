// `animate.enter` / `animate.leave` in the browser (package:web): the browser
// APIs Angular's runtime calls directly.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'platform.dart';

class PlatformNativeAnimations extends NativeAnimationPlatform {
  const PlatformNativeAnimations();

  static bool? _supported;

  /// `typeof document?.documentElement?.getAnimations === 'function'`.
  @override
  bool get supported => _supported ??= () {
        final root = web.document.documentElement;
        return root != null && (root as JSObject).has('getAnimations');
      }();

  @override
  void requestAnimationFrame(void Function() callback) {
    web.window.requestAnimationFrame(((JSNumber _) => callback()).toJS);
  }

  @override
  void Function() setTimeout(int ms, void Function() callback) {
    final id = web.window.setTimeout(callback.toJS, ms.toJS);
    return () => web.window.clearTimeout(id);
  }

  @override
  void Function() listen(Object element, String eventName, void Function(NativeAnimationEvent event) callback,
      {bool once = false}) {
    final target = element as web.EventTarget;
    final listener = ((web.Event e) => callback(_BrowserAnimationEvent(e))).toJS;
    if (once) {
      target.addEventListener(eventName, listener, web.AddEventListenerOptions(once: true));
    } else {
      target.addEventListener(eventName, listener);
    }
    return () => target.removeEventListener(eventName, listener);
  }

  @override
  void dispatchCancel(Object element) {
    final detail = JSObject()..setProperty('cancel'.toJS, true.toJS);
    (element as web.EventTarget).dispatchEvent(web.CustomEvent('animationend', web.CustomEventInit(detail: detail)));
  }

  @override
  void forceReflow(Object element) {
    // Reading offsetWidth forces the browser to apply pending style changes.
    (element as JSObject).getProperty<JSAny?>('offsetWidth'.toJS);
  }

  @override
  bool hasClass(Object element, String className) =>
      (element as JSObject).getProperty<web.DOMTokenList?>('classList'.toJS)?.contains(className) ?? false;

  @override
  List<ElementAnimationTiming> getAnimations(Object element) {
    final list = (element as web.Element).getAnimations().toDart;
    return [for (final a in list) _timingOf(a)];
  }

  @override
  String computedStyleProperty(Object element, String name) =>
      web.window.getComputedStyle(element as web.Element).getPropertyValue(name);

  @override
  bool isElementNode(Object node) => (node as web.Node).nodeType == web.Node.ELEMENT_NODE;

  @override
  Object? parentNode(Object node) => (node as web.Node).parentNode;

  @override
  Object? previousSibling(Object node) => (node as web.Node).previousSibling;

  @override
  void removeNode(Object node) {
    final n = node as web.Node;
    n.parentNode?.removeChild(n);
  }

  // The state lives in a JS property of the node: package:web wrappers are
  // not identity-stable under dart2wasm, so an Expando would not work.
  static const String _stateKey = '__ngxAnimate';

  @override
  NativeElementAnimationState? stateOf(Object element, {bool create = false}) {
    final o = element as JSObject;
    final boxed = o.getProperty<JSAny?>(_stateKey.toJS);
    if (boxed != null) return (boxed as JSBoxedDartObject).toDart as NativeElementAnimationState;
    if (!create) return null;
    final state = NativeElementAnimationState();
    o.setProperty(_stateKey.toJS, state.toJSBox);
    return state;
  }

  @override
  bool isSameNode(Object? a, Object? b) =>
      identical(a, b) || (a is JSAny && b is JSAny && a.strictEquals(b).toDart);
}

ElementAnimationTiming _timingOf(web.Animation animation) {
  final effect = animation.effect;
  final timing = effect?.getTiming();
  final t = timing as JSObject?;
  final duration = t?.getProperty<JSAny?>('duration'.toJS);
  final delay = t?.getProperty<JSAny?>('delay'.toJS);
  final iterations = t?.getProperty<JSAny?>('iterations'.toJS);
  final o = animation as JSObject;
  final name = o.getProperty<JSAny?>('animationName'.toJS);
  final property = o.getProperty<JSAny?>('transitionProperty'.toJS);
  return ElementAnimationTiming(
    duration: effect == null ? null : _number(duration),
    delay: _number(delay) ?? 0,
    iterations: _number(iterations) ?? 1,
    playbackRate: animation.playbackRate,
    animationName: name != null && name.typeofEquals('string') ? (name as JSString).toDart : null,
    transitionProperty: property != null && property.typeofEquals('string') ? (property as JSString).toDart : null,
  );
}

num? _number(JSAny? v) => v != null && v.typeofEquals('number') ? (v as JSNumber).toDartDouble : null;

class _BrowserAnimationEvent extends NativeAnimationEvent {
  _BrowserAnimationEvent(this.event);
  final web.Event event;

  @override
  String get type => event.type;

  /// The target accounting for Shadow DOM: events bound outside a shadow
  /// root have the shadow root as target, so `composedPath()[0]` is used.
  @override
  Object? get target {
    final path = event.composedPath().toDart;
    return path.isNotEmpty ? path.first : event.target;
  }

  String? _string(String name) {
    final v = (event as JSObject).getProperty<JSAny?>(name.toJS);
    return v != null && v.typeofEquals('string') ? (v as JSString).toDart : null;
  }

  @override
  String? get animationName => _string('animationName');

  @override
  String? get propertyName => _string('propertyName');

  /// Chrome 151+ exposes the `Animation` of animation/transition events.
  @override
  ElementAnimationTiming? get animation {
    final a = (event as JSObject).getProperty<JSAny?>('animation'.toJS);
    if (a == null || !a.typeofEquals('object')) return null;
    return _timingOf(a as web.Animation);
  }

  @override
  bool get cancel {
    final detail = (event as JSObject).getProperty<JSAny?>('detail'.toJS);
    if (detail == null || !detail.typeofEquals('object')) return false;
    final c = (detail as JSObject).getProperty<JSAny?>('cancel'.toJS);
    return c != null && c.typeofEquals('boolean') && (c as JSBoolean).toDart;
  }

  @override
  bool get isAnimationEvent => event.type.startsWith('animation');

  @override
  void stopPropagation() => event.stopPropagation();
}
