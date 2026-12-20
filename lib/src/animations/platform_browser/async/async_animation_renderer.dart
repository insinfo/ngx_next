// Port of
// angular/packages/platform-browser/animations/async/src/async_animation_renderer.ts:
// the renderer factory of `provideAnimationsAsync()`, which renders without
// animations until the animation code is loaded (on the first component
// with animations), then hands the renderers over to the animation
// renderer factory.
//
// ignore_for_file: constant_identifier_names
import 'dart:async';

import '../../../common/errors.dart' show RuntimeError;
import '../../../core/debug/debug_node.dart' show DebugNodeAdapter;
import '../../../core/di/injector.dart';
import '../../../core/hydration/dom.dart' show HydrationDom;
import '../../../core/hydration/hooks.dart' show HydrationHooks;
import '../../../core/render/renderer.dart';
import '../../../core/render/shared_styles_host.dart' show StyleDom;
import '../../../core/view/change_detection_scheduler.dart' show ChangeDetectionScheduler, NotificationSource;
import '../../../core/zone/ng_zone.dart' show NgZone;
import '../../browser/render/animation_renderer_type.dart';
import '../../players/animation_player.dart';
import 'animations_module.dart' deferred as animations_module;

/// Angular's `RuntimeErrorCode.ANIMATION_RENDERER_ASYNC_LOADING_FAILURE`.
const int animationRendererAsyncLoadingFailureErrorCode = 5300;

const String _animationPrefix = '@';

/// Creates the animation renderer factory once the animation code is
/// loaded: `(type, document, platformRenderer, zone)` → the factory and the
/// function flushing its engine.
typedef AnimationRendererFactoryLoader = ({Renderer factory, void Function() flush}) Function(
    String type, Object doc, Renderer delegate, NgZone zone);

/// Schedules the loading of the animation code: called with the function
/// loading it, returns its result (Angular's
/// `ɵASYNC_ANIMATION_LOADING_SCHEDULER_FN`, e.g. to load it on idle).
typedef AsyncAnimationLoadingScheduler = Future<AnimationRendererFactoryLoader> Function(
    Future<AnimationRendererFactoryLoader> Function() loadFn);

/// Angular's `ɵASYNC_ANIMATION_LOADING_SCHEDULER_FN`.
const InjectionToken<AsyncAnimationLoadingScheduler> ASYNC_ANIMATION_LOADING_SCHEDULER_FN =
    InjectionToken<AsyncAnimationLoadingScheduler>('async_animation_loading_scheduler_fn');

Future<AnimationRendererFactoryLoader> _loadAnimationsModule() async {
  await animations_module.loadLibrary();
  return animations_module.createAnimationRendererFactory;
}

/// The application renderer of `provideAnimationsAsync()` (Angular's
/// `AsyncAnimationRendererFactory`). Root DOM operations go to the platform
/// renderer; component renderers are created by the platform renderer until
/// the animation code is loaded, by the animation renderer factory after.
class AsyncAnimationRendererFactory extends Renderer implements OnDestroy {
  /// [moduleImpl] replaces the loading of the animation code (tests).
  AsyncAnimationRendererFactory(this._doc, this._platformRenderer, this._zone, this._animationType,
      {Future<AnimationRendererFactoryLoader>? moduleImpl})
      : _delegate = _platformRenderer,
        _moduleImpl = moduleImpl;

  final Object _doc;
  final Renderer _platformRenderer;
  final NgZone _zone;
  final String _animationType;
  final Future<AnimationRendererFactoryLoader>? _moduleImpl;

  /// The renderer factory: the platform renderer, then the animation
  /// renderer factory once loaded.
  Renderer _delegate;
  Future<Renderer>? _rendererFactoryFuture;
  ChangeDetectionScheduler? _scheduler;
  Injector? _injector;
  void Function()? _flushEngine;

  @override
  void ngOnDestroy() => _flushEngine?.call();

  Future<Renderer> _loadImpl() {
    Future<AnimationRendererFactoryLoader> loadFn() => _moduleImpl ?? _loadAnimationsModule();
    final schedulerFn =
        _injector?.get<AsyncAnimationLoadingScheduler?>(ASYNC_ANIMATION_LOADING_SCHEDULER_FN, optional: true);
    final moduleImplFuture = schedulerFn != null ? schedulerFn(loadFn) : loadFn();
    return moduleImplFuture.then((createFactory) {
      final created = createFactory(_animationType, _doc, _delegate, _zone);
      _flushEngine = created.flush;
      // The animation factory attaches its delegate (already attached).
      _delegate = created.factory;
      return created.factory;
    }, onError: (Object e) {
      throw RuntimeError(
          animationRendererAsyncLoadingFailureErrorCode,
          'Async loading for animations package was enabled, but loading failed. Angular falls back to using '
          "regular rendering. No animations will be displayed and their styles won't be applied.");
    });
  }

  /// Delegates the renderer creation to the factories: the platform
  /// renderer while the animation factory isn't loaded, the animation
  /// factory once it is. Creating the renderer of a component with
  /// animations starts loading the animation code.
  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) {
    final renderer = _delegate.createRenderer(hostElement, type);
    final Object typed = renderer;
    if (typed is TypedAnimationRenderer && typed.type == AnimationRendererType.regular) return renderer;
    final dynamicRenderer = DynamicDelegationRenderer(renderer, this);
    if (type?.animations != null && _rendererFactoryFuture == null) _rendererFactoryFuture = _loadImpl();
    _rendererFactoryFuture?.then((animationRendererFactory) {
      final animationRenderer = animationRendererFactory.createRenderer(hostElement, type);
      dynamicRenderer.use(animationRenderer);
      _scheduler ??= _injector?.get<ChangeDetectionScheduler?>(ChangeDetectionScheduler, optional: true);
      _scheduler?.notify(NotificationSource.asyncAnimationsLoaded);
    }, onError: (Object _) {
      dynamicRenderer.use(renderer);
    });
    return dynamicRenderer;
  }

  @override
  void begin() => _delegate.begin();

  @override
  void end() => _delegate.end();

  @override
  Future<void> whenRenderingDone() => _delegate.whenRenderingDone();

  @override
  void attachApplication(Injector injector) {
    _injector = injector;
    _platformRenderer.attachApplication(injector);
  }

  // ----- root renderer: the platform renderer -----

  @override
  Object get document => _platformRenderer.document;
  @override
  Object createElement(String name, [String? namespace]) => _platformRenderer.createElement(name, namespace);
  @override
  Object createComment(String value) => _platformRenderer.createComment(value);
  @override
  Object createText(String value) => _platformRenderer.createText(value);
  @override
  void appendChild(Object parent, Object newChild) => _platformRenderer.appendChild(parent, newChild);
  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) =>
      _platformRenderer.insertBefore(parent, newChild, refChild, isMove);
  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) =>
      _platformRenderer.removeChild(parent, oldChild, requireSynchronousElementRemoval);
  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) =>
      _platformRenderer.selectRootElement(selectorOrNode, preserveContent: preserveContent);
  @override
  Object? parentNode(Object node) => _platformRenderer.parentNode(node);
  @override
  String? childNamespace(Object parent) => _platformRenderer.childNamespace(parent);
  @override
  Object? nextSibling(Object node) => _platformRenderer.nextSibling(node);
  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) =>
      _platformRenderer.setAttribute(el, name, value, namespace);
  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) =>
      _platformRenderer.setTrustedAttribute(el, name, value, namespace);
  @override
  void removeAttribute(Object el, String name, [String? namespace]) =>
      _platformRenderer.removeAttribute(el, name, namespace);
  @override
  void addClass(Object el, String name) => _platformRenderer.addClass(el, name);
  @override
  void removeClass(Object el, String name) => _platformRenderer.removeClass(el, name);
  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) =>
      _platformRenderer.setStyle(el, style, value, flags);
  @override
  void removeStyle(Object el, String style, [int flags = 0]) => _platformRenderer.removeStyle(el, style, flags);
  @override
  void setProperty(Object el, String name, Object? value) => _platformRenderer.setProperty(el, name, value);
  @override
  void setValue(Object node, String value) => _platformRenderer.setValue(node, value);
  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      _platformRenderer.listen(target, eventName, callback, options);
  @override
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) =>
      _platformRenderer.listenAnimation(target, eventName, callback);
  @override
  void clearChildren(Object el) => _platformRenderer.clearChildren(el);
  @override
  void addStyleHost(Object hostElement) => _platformRenderer.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      _platformRenderer.componentReplaced(hostElement, componentId);
  @override
  HydrationDom? get hydrationDom => _platformRenderer.hydrationDom;
  @override
  HydrationHooks? get hydration => _platformRenderer.hydration;
  @override
  set hydration(HydrationHooks? value) => _platformRenderer.hydration = value;
  @override
  StyleDom? get styleDom => _platformRenderer.styleDom;
  @override
  ElementHandle elementHandle(Object element) => _platformRenderer.elementHandle(element);
  @override
  DebugNodeAdapter? get debugNodeAdapter => _platformRenderer.debugNodeAdapter;
}

/// A component renderer of `provideAnimationsAsync()`: renders with the
/// platform renderer, recording the `@` bindings and listeners, until the
/// animation renderer is available; then replays them on it and delegates
/// to it (Angular's `DynamicDelegationRenderer`).
class DynamicDelegationRenderer extends Renderer implements TypedAnimationRenderer {
  DynamicDelegationRenderer(this._delegate, this._factory);

  Renderer _delegate;
  final AsyncAnimationRendererFactory _factory;
  List<void Function(Renderer renderer)>? _replay = [];

  @override
  AnimationRendererType get type => AnimationRendererType.delegated;

  @override
  List<AnimationPlayer>? get enginePlayers {
    final Object delegate = _delegate;
    return delegate is TypedAnimationRenderer ? delegate.enginePlayers : null;
  }

  /// Switches to [impl], replaying the recorded `@` bindings.
  void use(Renderer impl) {
    _delegate = impl;
    final replay = _replay;
    if (replay != null) {
      for (final fn in replay) {
        fn(impl);
      }
      _replay = null;
    }
  }

  /// Whether `@` bindings can go to the delegate: the platform renderer
  /// rejects them (Angular disables its check, `disableThrowOnSyntheticProps`).
  bool get _delegateAnimates {
    final Object delegate = _delegate;
    return delegate is TypedAnimationRenderer;
  }

  bool _shouldReplay(String propOrEventName) => _replay != null && propOrEventName.startsWith(_animationPrefix);

  @override
  void destroy() {
    _replay = null;
    _delegate.destroy();
  }

  @override
  Object get document => _delegate.document;
  @override
  Object createElement(String name, [String? namespace]) => _delegate.createElement(name, namespace);
  @override
  Object createComment(String value) => _delegate.createComment(value);
  @override
  Object createText(String value) => _delegate.createText(value);
  @override
  void appendChild(Object parent, Object newChild) => _delegate.appendChild(parent, newChild);
  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) =>
      _delegate.insertBefore(parent, newChild, refChild, isMove);
  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) =>
      _delegate.removeChild(parent, oldChild, requireSynchronousElementRemoval);
  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) =>
      _delegate.selectRootElement(selectorOrNode, preserveContent: preserveContent);
  @override
  Object? parentNode(Object node) => _delegate.parentNode(node);
  @override
  String? childNamespace(Object parent) => _delegate.childNamespace(parent);
  @override
  Object? nextSibling(Object node) => _delegate.nextSibling(node);
  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) =>
      _delegate.setAttribute(el, name, value, namespace);
  @override
  void setTrustedAttribute(Object el, String name, Object value, [String? namespace]) =>
      _delegate.setTrustedAttribute(el, name, value, namespace);
  @override
  void removeAttribute(Object el, String name, [String? namespace]) => _delegate.removeAttribute(el, name, namespace);
  @override
  void addClass(Object el, String name) => _delegate.addClass(el, name);
  @override
  void removeClass(Object el, String name) => _delegate.removeClass(el, name);
  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) => _delegate.setStyle(el, style, value, flags);
  @override
  void removeStyle(Object el, String style, [int flags = 0]) => _delegate.removeStyle(el, style, flags);

  @override
  void setProperty(Object el, String name, Object? value) {
    if (_shouldReplay(name)) _replay!.add((renderer) => renderer.setProperty(el, name, value));
    if (name.startsWith(_animationPrefix) && !_delegateAnimates) return;
    _delegate.setProperty(el, name, value);
  }

  @override
  void setValue(Object node, String value) => _delegate.setValue(node, value);

  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) =>
      _delegate.listen(target, eventName, callback, options);

  @override
  void Function() listenAnimation(Object target, String eventName, void Function(Object event) callback) {
    if (_shouldReplay(eventName)) {
      // Angular drops the replayed listener's teardown as well.
      _replay!.add((renderer) => renderer.listenAnimation(target, eventName, callback));
    }
    if (!_delegateAnimates) return _noop;
    return _delegate.listenAnimation(target, eventName, callback);
  }

  @override
  void clearChildren(Object el) => _delegate.clearChildren(el);
  @override
  ElementHandle elementHandle(Object element) => _delegate.elementHandle(element);
  @override
  DebugNodeAdapter? get debugNodeAdapter => _delegate.debugNodeAdapter;
  @override
  StyleDom? get styleDom => _delegate.styleDom;
  @override
  void addStyleHost(Object hostElement) => _delegate.addStyleHost(hostElement);

  @override
  void componentReplaced(Object hostElement, String componentId) =>
      _delegate.componentReplaced(hostElement, componentId);
  @override
  HydrationDom? get hydrationDom => _delegate.hydrationDom;
  @override
  HydrationHooks? get hydration => _delegate.hydration;
  @override
  set hydration(HydrationHooks? value) => _delegate.hydration = value;

  // ----- factory members -----

  @override
  Renderer createRenderer(Object? hostElement, RendererType? type) => _factory.createRenderer(hostElement, type);
  @override
  void begin() => _factory.begin();
  @override
  void end() => _factory.end();
  @override
  Future<void> whenRenderingDone() => _factory.whenRenderingDone();
  @override
  void attachApplication(Injector injector) => _factory.attachApplication(injector);
}

void _noop() {}
