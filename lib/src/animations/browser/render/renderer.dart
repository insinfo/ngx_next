// Port of angular/packages/animations/browser/src/render/renderer.ts:
// `BaseAnimationRenderer` and `AnimationRenderer`.
//
// ngx renderers are also their renderer factory (see `Renderer`): every
// animation renderer forwards the factory members (`createRenderer`,
// `begin`/`end`, `whenRenderingDone`, `attachApplication`, ...) to the
// [AnimationRendererFactory] that created it, which holds the state shared
// by all the renderers of the application (Angular's factory fields).
import '../../../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../../../core/di/injector.dart' show Injector;
import '../../../core/hydration/dom.dart' show HydrationDom;
import '../../../core/hydration/hooks.dart' show HydrationHooks;
import '../../../core/render/renderer.dart';
import '../../../core/render/shared_styles_host.dart' show StyleDom;
import '../../animation_event.dart';
import '../../players/animation_player.dart';
import 'animation_engine_next.dart';
import 'animation_renderer.dart';
import 'animation_renderer_type.dart';

export 'animation_renderer_type.dart';

const String _animationPrefix = '@';
const String _disableAnimationsFlag = '@.disabled';

/// A renderer that informs the animation engine of insertions and removals
/// (to run `:enter` / `:leave` transitions) and handles `[@.disabled]`.
/// Used for components without animations (Angular's
/// `BaseAnimationRenderer`).
class BaseAnimationRenderer extends Renderer implements TypedAnimationRenderer {
  BaseAnimationRenderer(this.namespaceId, this.delegate, this.engine, [this._onDestroy]);

  @override
  AnimationRendererType get type => AnimationRendererType.regular;

  @override
  List<AnimationPlayer>? get enginePlayers => engine.players;

  /// The animation namespace of the component ('' for components without
  /// animations).
  final String namespaceId;

  /// The platform renderer the DOM operations go to.
  final Renderer delegate;

  final AnimationEngine engine;
  final void Function()? _onDestroy;

  /// The factory of this renderer. Set by [AnimationRendererFactory] when it
  /// creates the renderer.
  late AnimationRendererFactory factory;

  @override
  Object get document => delegate.document;

  @override
  void destroy() {
    engine.destroy(namespaceId, delegate);
    engine.afterFlushAnimationsDone(() {
      // The delegate is destroyed once the animations finished: its styles
      // would otherwise be removed too early, leaving an unstyled animation.
      Future<void>.microtask(delegate.destroy);
    });
    _onDestroy?.call();
  }

  @override
  Object createElement(String name, [String? namespace]) => delegate.createElement(name, namespace);

  @override
  Object createComment(String value) => delegate.createComment(value);

  @override
  Object createText(String value) => delegate.createText(value);

  @override
  void appendChild(Object parent, Object newChild) {
    delegate.appendChild(parent, newChild);
    engine.onInsert(namespaceId, newChild, parent, false);
  }

  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) {
    delegate.insertBefore(parent, newChild, refChild);
    // Moves (views inserted in containers) are animated.
    engine.onInsert(namespaceId, newChild, parent, isMove);
  }

  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) {
    // Nodes whose `animate.leave` animations ran are removed right away and
    // skip the legacy animations.
    if (requireSynchronousElementRemoval) {
      delegate.removeChild(parent, oldChild, true);
      return;
    }
    // Nodes without parent are not removed (the engine relies on it).
    if (parentNode(oldChild) != null) engine.onRemove(namespaceId, oldChild, delegate);
  }

  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) =>
      delegate.selectRootElement(selectorOrNode, preserveContent: preserveContent);

  @override
  Object? parentNode(Object node) => delegate.parentNode(node);
  @override
  String? childNamespace(Object parent) => delegate.childNamespace(parent);

  @override
  Object? nextSibling(Object node) => delegate.nextSibling(node);

  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) =>
      delegate.setAttribute(el, name, value, namespace);

  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) =>
      delegate.setTrustedAttribute(el, name, value, namespace);

  @override
  void removeAttribute(Object el, String name, [String? namespace]) => delegate.removeAttribute(el, name, namespace);

  @override
  void addClass(Object el, String name) => delegate.addClass(el, name);

  @override
  void removeClass(Object el, String name) => delegate.removeClass(el, name);

  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) => delegate.setStyle(el, style, value, flags);

  @override
  void removeStyle(Object el, String style, [int flags = 0]) => delegate.removeStyle(el, style, flags);

  @override
  void setProperty(Object el, String name, Object? value) {
    if (name == _disableAnimationsFlag) {
      disableAnimations(el, _truthy(value));
    } else {
      delegate.setProperty(el, name, value);
    }
  }

  @override
  void setValue(Object node, String value) => delegate.setValue(node, value);

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      delegate.listen(target, eventName, callback, options);

  @override
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) =>
      delegate.listenAnimation(target, eventName, callback);

  @override
  void clearChildren(Object el) => delegate.clearChildren(el);

  @override
  ElementHandle elementHandle(Object element) => delegate.elementHandle(element);

  @override
  DebugNodeAdapter? get debugNodeAdapter => delegate.debugNodeAdapter;

  @override
  StyleDom? get styleDom => delegate.styleDom;

  @override
  void addStyleHost(Object hostElement) => delegate.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      delegate.componentReplaced(hostElement, componentId);

  @override
  HydrationDom? get hydrationDom => delegate.hydrationDom;

  // The hydration runtime is installed on the platform renderer factory,
  // shared by the renderers it creates.
  @override
  HydrationHooks? get hydration => delegate.hydration;

  @override
  set hydration(HydrationHooks? value) => delegate.hydration = value;

  // ----- factory members, shared by the renderers of the factory -----

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) => factory.createRenderer(hostElement, type);

  @override
  void begin() => factory.begin();

  @override
  void end() => factory.end();

  @override
  Future<void> whenRenderingDone() => factory.whenRenderingDone();

  @override
  void attachApplication(Injector injector) => factory.attachApplication(injector);

  void disableAnimations(Object element, bool value) => engine.disableAnimations(element, value);
}

/// The renderer of a component with animations: `[@trigger]` properties and
/// `(@trigger.phase)` listeners go to the animation engine, in the
/// component's animation namespace (Angular's `AnimationRenderer`).
class AnimationRenderer extends BaseAnimationRenderer {
  AnimationRenderer(AnimationRendererFactory factory, String namespaceId, Renderer delegate, AnimationEngine engine,
      [void Function()? onDestroy])
      : super(namespaceId, delegate, engine, onDestroy) {
    this.factory = factory;
  }

  @override
  void setProperty(Object el, String name, Object? value) {
    if (name.startsWith(_animationPrefix)) {
      if (name == _disableAnimationsFlag) {
        // `[@.disabled]` without value (`@.disabled`) disables.
        disableAnimations(el, value == null ? true : _truthy(value));
      } else {
        engine.process(namespaceId, el, name.substring(1), value);
      }
    } else {
      delegate.setProperty(el, name, value);
    }
  }

  @override
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) {
    if (!eventName.startsWith(_animationPrefix)) return delegate.listenAnimation(target, eventName, callback);
    final element = _resolveElementFromTarget(target);
    var name = eventName.substring(1);
    var phase = '';
    // `@trigger.phase` is for trigger animation callbacks, `@@listener` for
    // animation builder callbacks.
    if (!name.startsWith(_animationPrefix)) {
      // Angular's `parseTriggerCallbackName` (JS `substring(0, -1)` is '').
      final dotIndex = name.indexOf('.');
      phase = name.substring(dotIndex + 1);
      name = dotIndex < 0 ? '' : name.substring(0, dotIndex);
    }
    return engine.listen(namespaceId, element, name, phase, (AnimationEvent? event) {
      if (event == null) return;
      final countId = event.internalData;
      factory.scheduleListenerCallback(countId is int ? countId : -1, callback, event);
    });
  }

  Object _resolveElementFromTarget(Object target) {
    switch (target) {
      case 'body':
        return engine.dom.bodyOf(delegate.document) ?? target;
      case 'document':
        return delegate.document;
      case 'window':
        // TODO(animations): `window` targets need a platform window object;
        // the engine only listens on elements.
        return delegate.document;
      default:
        return target;
    }
  }
}

/// JavaScript truthiness of a bound value (Angular's `!!value`).
bool _truthy(Object? value) {
  if (value == null || value == false) return false;
  if (value is num) return value != 0 && !value.isNaN;
  if (value is String) return value.isNotEmpty;
  return true;
}
