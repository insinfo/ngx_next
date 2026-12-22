// Compiled-view runtime.
//
// Change detection is a port of angular/packages/core/src/render3/instructions/
// change_detection.ts (detectChangesInView / refreshView, Global vs Targeted
// modes, RefreshView + HasChildViewsToRefresh flags, markAncestorsForTraversal,
// rerun loop, checkNoChanges) and of the lifecycle hook ordering in hooks.ts.
//
// Storage differs from Ivy on purpose: instead of LView/TView arrays indexed by
// slot (designed for JS engines and incremental code size), the ngx compiler
// emits one typed Dart class per template. Nodes and previous binding values
// are typed fields, so the Dart AOT/JS/Wasm compilers can inline and unbox
// them, with no array bounds checks or casts on the hot path.
import 'dart:async' show Zone;

import '../animation/interfaces.dart' show ViewAnimationData;
import '../authoring.dart' show OutputRef;
import '../sanitization/sanitization.dart' show SanitizationEnvironment;
import '../di/host_tokens.dart';
import '../di/injector.dart';
import '../di/node_providers.dart';
import '../metadata.dart';
import '../render/after_render.dart' show AfterRenderSequence;
import '../render/component_id.dart' show checkComponentIdCollision;
import '../render/dom_adapter.dart' show DomAdapter;
import '../render/renderer.dart';
import '../signals/signals.dart'
    show EffectCleanupRegisterFn, ReactiveNode, ReactiveViewConsumer, ViewEffectNode, setActiveConsumer;
import '../../common/errors.dart' show RuntimeError, RuntimeErrorCode;
import '../../common/util/console.dart' show consoleError;
import '../debug/class_debug_info.dart' show ClassDebugInfo;
import '../debug/debug_registry.dart' as debug;
import '../debug/injector_profiler.dart' as di_profiler;
import '../debug/profiler.dart' show ProfilerEvent, profiler, profilerEnabled;
import '../tracing.dart' show TRACING_SERVICE, TracingService;
import '../zone/ng_zone.dart' show NgZone;
import 'change_detection_scheduler.dart';
import 'control_flow.dart' show TemplateRef, ViewContainerRef, TemplateView;
import 'host_renderers.dart' show ContainerHostRenderer, ElementStyling, HostRenderer;
import 'query.dart' show Query, setQueriesDirty;
import 'view_errors.dart';

export 'view_errors.dart';

/// Bit flags kept on every view (Angular's `LViewFlags`).
abstract final class ViewFlags {
  static const int creationMode = 1 << 0;
  static const int firstPass = 1 << 1;
  static const int dirty = 1 << 2;
  static const int attached = 1 << 3;
  static const int checkAlways = 1 << 4;
  static const int refreshView = 1 << 5;
  static const int hasChildViewsToRefresh = 1 << 6;
  static const int destroyed = 1 << 7;

  /// The view is in the [_ViewData.transplantedViews] of its declaration
  /// view.
  static const int transplanted = 1 << 8;

  /// The class of the view overrides [View.refreshView] (see
  /// [View.overridesRefreshView]).
  static const int customRefresh = 1 << 9;
}

enum ChangeDetectionMode { global, targeted }

/// Sentinel for binding slots that were never written (Angular's `NO_CHANGE`
/// counterpart for initial values).
const Object unset = _Unset();

class _Unset {
  const _Unset();
  @override
  String toString() => '<unset>';
}

bool _checkNoChangesMode = false;

/// Whether the `checkNoChanges` pass also checks the views that are not
/// dirty: OnPush components (Angular's `CheckNoChangesMode.Exhaustive`).
bool _exhaustiveCheckNoChanges = false;

/// True while the dev-mode `checkNoChanges` pass runs.
bool get isInCheckNoChangesMode => _checkNoChangesMode;

class ExpressionChangedAfterItHasBeenCheckedError extends Error {
  ExpressionChangedAfterItHasBeenCheckedError(this.oldValue, this.newValue, {this.propertyName}) : creationMode = false;

  /// The error of a binding checked by checkNoChanges before change
  /// detection ever ran on its view (Angular's `throwErrorIfNoChangesMode`
  /// with `creationMode`).
  ExpressionChangedAfterItHasBeenCheckedError.creation(this.oldValue, this.newValue, {this.propertyName})
      : creationMode = true;

  final Object? oldValue;
  final Object? newValue;

  /// The name of the binding: `id`, `attr.id`, the name of a class or of a
  /// style; null for text and for `[class]` and `[style]`.
  final String? propertyName;

  /// The class of the component whose template declares the binding, set
  /// when the error leaves its view.
  String? location;
  final bool creationMode;
  @override
  String toString() => 'NG0100: ExpressionChangedAfterItHasBeenCheckedError: Expression has changed '
      "after it was checked. Previous value${propertyName == null ? '' : " for '$propertyName'"}: "
      "'${_formatValue(oldValue)}'. Current value: '${_formatValue(newValue)}'."
      '${location == null ? '' : ' Expression location: $location component.'}'
      '${creationMode ? ' It seems like the view has been created after its parent and its children have been '
          'dirty checked. Has it been created in a change detection hook?' : ''}';

  static String _formatValue(Object? value) {
    const limit = 200;
    final s = '$value';
    return s.length > limit ? '${s.substring(0, limit)}…' : s;
  }
}

/// Angular's `Object.is`-based binding comparison, with value semantics for
/// strings and numbers (which are primitives in JS), and for what Dart reads
/// as another, equal object every time: records, the tear-offs of methods and
/// the streams of controllers.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool looseIdentical(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String && b is String) return a == b;
  if (a is num && b is num) return a == b || (a.isNaN && b.isNaN);
  if (a is Function || a is Stream || a is Record) return a == b;
  return false;
}

/// Returns true when [newValue] differs from [oldValue] (the generated code
/// then stores it and updates the DOM). In the dev-mode checkNoChanges pass
/// it returns false, after throwing if the values differ for
/// [devModeEqual] (Angular's `bindingUpdated`). [name] is the name of the
/// binding in that error.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
bool bindingUpdated(Object? oldValue, Object? newValue, [String? name]) {
  if (looseIdentical(oldValue, newValue)) return false;
  if (ngDevModeEnabled && _checkNoChangesMode) {
    checkNoChangesBinding(oldValue, newValue, name);
    // A change exempted by devModeEqual: reported as no change, so that the
    // new value is not stored (it is then seen as a change by the next
    // change detection).
    return false;
  }
  return true;
}

/// The dev-mode check of a binding whose value is not identical to the one
/// of the last change detection: throws NG0100 unless the values are
/// [devModeEqual]. A binding never updated ([unset]) compares as null (JS
/// `undefined`).
@pragma('dart2js:noInline')
@pragma('vm:never-inline')
void checkNoChangesBinding(Object? oldValue, Object? newValue, [String? name]) {
  final creationMode = identical(oldValue, unset);
  final oldValueToCompare = creationMode ? null : oldValue;
  if (!devModeEqual(oldValueToCompare, newValue)) {
    throw creationMode
        ? ExpressionChangedAfterItHasBeenCheckedError.creation(oldValueToCompare, newValue, propertyName: name)
        : ExpressionChangedAfterItHasBeenCheckedError(oldValueToCompare, newValue, propertyName: name);
  }
}

/// Port of Angular's `devModeEqual` (util/comparison.ts): iterables are
/// equal when their items are, two other objects are always equal, and
/// primitives (null, booleans, numbers, strings) compare like
/// [looseIdentical]. Dev mode only.
bool devModeEqual(Object? a, Object? b) {
  final isListLikeIterableA = a is Iterable;
  final isListLikeIterableB = b is Iterable;
  if (isListLikeIterableA && isListLikeIterableB) {
    // `areIterablesEqual`.
    final iterator1 = a.iterator;
    final iterator2 = b.iterator;
    while (true) {
      final done1 = !iterator1.moveNext();
      final done2 = !iterator2.moveNext();
      if (done1 && done2) return true;
      if (done1 || done2) return false;
      if (!devModeEqual(iterator1.current, iterator2.current)) return false;
    }
  }
  if (!isListLikeIterableA && _isJsObject(a) && !isListLikeIterableB && _isJsObject(b)) return true;
  return looseIdentical(a, b);
}

/// Whether [v] is a JS object or function (`v && (typeof v === 'object' ||
/// typeof v === 'function')`): not null nor a primitive.
bool _isJsObject(Object? v) => v != null && v is! bool && v is! num && v is! String;

/// Set to false in production builds: `dart compile js -Dngx.prod=true`.
const bool ngDevModeEnabled = !bool.fromEnvironment('ngx.prod');

/// Whether the application runs in development mode: false in production
/// builds (`ngx build -c production`, `-Dngx.prod=true`).
bool isDevMode() => ngDevModeEnabled;

/// Angular's `renderStringify`: null → '', otherwise `toString()`.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
String str(Object? v) => v == null ? '' : (v is String ? v : v.toString());

/// Handler invoked for errors thrown by templates/listeners (Angular's
/// `ErrorHandler`). Replaced through DI by the application.
class ErrorHandler {
  const ErrorHandler();

  /// Angular's `console.error('ERROR', error)`: the browser console, stderr
  /// on the VM (see [consoleError]).
  void handleError(Object error, [StackTrace? stackTrace]) {
    consoleError('ERROR $error${stackTrace == null ? '' : '\n$stackTrace'}');
  }

  /// Handles an error thrown while rendering a view and caught by an error
  /// boundary (`@boundary`), with [details] about where it happened and
  /// which boundary caught it.
  ///
  /// Angular's optional `ErrorHandler.onViewError`: handlers that do not
  /// override it get the error through [handleError].
  void onViewError(Object error, ErrorDetails details) => handleError(error, details.stackTrace);
}

/// Anything with a destroy hook that a view owns (pipes, directives, listeners).
typedef Teardown = void Function();

// ---------------------------------------------------------------------------
// Public view refs (Angular's ChangeDetectorRef / ViewRef / EmbeddedViewRef)
// ---------------------------------------------------------------------------

abstract class ChangeDetectorRef {
  void markForCheck();
  void detach();
  void reattach();
  void detectChanges();
  void checkNoChanges();
}

abstract class ViewRef extends ChangeDetectorRef {
  bool get destroyed;
  void destroy();
  void onDestroy(void Function() callback);
}

abstract class EmbeddedViewRef<C> extends ViewRef {
  C get context;

  /// Replaces the context of the view.
  @Deprecated('Modify the context instead of replacing it')
  set context(C value);

  /// The native root nodes of the view, in DOM order.
  List<Object> get rootNodes;
}

/// Wrapper around a native element (Angular's `ElementRef`).
class ElementRef<T extends Object> {
  const ElementRef(this.nativeElement);
  final T nativeElement;
}

// ---------------------------------------------------------------------------
// View
// ---------------------------------------------------------------------------

/// Base class of every compiled view.
abstract class View implements ViewRef, DestroyRef {
  View(this.renderer, View? parentView, {required bool checkAlways})
      : _d = _ViewData(
            parentView,
            ViewFlags.creationMode |
                ViewFlags.firstPass |
                ViewFlags.attached |
                ViewFlags.dirty |
                ViewFlags.refreshView |
                (checkAlways ? ViewFlags.checkAlways : 0)) {
    _d.view = this;
  }

  final Renderer renderer;

  /// The state of this view (see [_ViewData]).
  final _ViewData _d;

  /// The view this view is attached to: for component views the view that
  /// hosts the component element, for embedded views the view that owns the
  /// container. Used to propagate dirtiness to ancestors.
  @pragma('dart2js:prefer-inline')
  View? get parentView => _d.parentView;
  @pragma('dart2js:prefer-inline')
  set parentView(View? value) => _d.parentView = value;

  @pragma('dart2js:prefer-inline')
  int get _flags => _d.flags;
  @pragma('dart2js:prefer-inline')
  set _flags(int value) => _d.flags = value;

  @pragma('dart2js:prefer-inline')
  _ViewConsumer? get _consumer => _d.consumer;
  @pragma('dart2js:prefer-inline')
  set _consumer(_ViewConsumer? value) => _d.consumer = value;

  @pragma('dart2js:prefer-inline')
  List<ViewContainer>? get _containers => _d.containers;
  @pragma('dart2js:prefer-inline')
  set _containers(List<ViewContainer>? value) => _d.containers = value;

  @pragma('dart2js:prefer-inline')
  List<ComponentRef<Object?>>? get _components => _d.components;
  @pragma('dart2js:prefer-inline')
  set _components(List<ComponentRef<Object?>>? value) => _d.components = value;

  @pragma('dart2js:prefer-inline')
  List<DirectiveRef<Object?>>? get _directives => _d.directives;
  @pragma('dart2js:prefer-inline')
  set _directives(List<DirectiveRef<Object?>>? value) => _d.directives = value;

  @pragma('dart2js:prefer-inline')
  List<Teardown>? get _cleanup => _d.cleanup;
  @pragma('dart2js:prefer-inline')
  set _cleanup(List<Teardown>? value) => _d.cleanup = value;

  /// `animate.enter` / `animate.leave` animations of the nodes of this view
  /// (Angular's `LView[ANIMATIONS]`), created by the animate instructions.
  @pragma('dart2js:prefer-inline')
  ViewAnimationData? get animationData => _d.animationData;
  @pragma('dart2js:prefer-inline')
  set animationData(ViewAnimationData? value) => _d.animationData = value;

  // ----- generated hooks -----

  /// Creation pass: builds nodes, listeners, child components and containers.
  void createView();

  /// Update pass: re-evaluates bindings. Runs inside the view's reactive
  /// consumer so signal reads are tracked.
  void updateView() {}

  /// Generated teardown of pipes etc. Listeners are released automatically.
  void destroyView() {}

  /// Generated: refreshes the decorator-based content queries
  /// (`@ContentChild` / `@ContentChildren`) of directives declared in this
  /// view and assigns their results.
  void refreshContentQueries() {}

  /// Generated (component views): refreshes the component's decorator-based
  /// view queries (`@ViewChild` / `@ViewChildren`) and assigns their results.
  void refreshViewQueries() {}

  /// Queries of the template this view was created from that may match its
  /// nodes, marked dirty whenever the view is inserted, moved or detached,
  /// wherever that happens (views of an `<ng-template>` can be rendered in
  /// any container).
  @pragma('dart2js:prefer-inline')
  List<Query<Object?>>? get declarationQueries => _d.declarationQueries;
  @pragma('dart2js:prefer-inline')
  set declarationQueries(List<Query<Object?>>? value) => _d.declarationQueries = value;

  /// Injector of the view's declaration point: the component's node
  /// injector for component views, the injector of the element declaring
  /// the template for embedded views.
  Injector get injector;

  /// Sanitizers of the application this view belongs to, shared by all the
  /// views of a root component (Angular's `LView[ENVIRONMENT].sanitizer`).
  /// Generated bindings pass it to `sanitizeHtml` & co.
  SanitizationEnvironment get sanitization =>
      parentView?.sanitization ?? SanitizationEnvironment.fromInjector(injector);

  /// The tracing service of the application this view belongs to, if any
  /// (Angular's `LView[ENVIRONMENT].tracingService`).
  TracingService? get tracing => parentView?.tracing;

  /// Lazily creates a view container anchored right after [element] (an
  /// element of this view), for `ViewContainerRef` injection on elements
  /// (Angular creates an LContainer on demand in `createContainerRef`).
  ViewContainer createElementContainer(Object element) {
    final hydration = renderer.hydration;
    if (hydration != null) {
      // The server-rendered anchor and views (Angular's
      // `locateOrCreateAnchorNode`).
      final located = hydration.locateElementContainer(this, element);
      if (located != null) {
        if (!insertRootNodeAfter(element, located.anchor)) _addElementContainer(element, located);
        addContainer(located);
        return located;
      }
    }
    final anchor = renderer.createComment('');
    final parent = renderer.parentNode(element);
    if (parent != null) {
      renderer.insertBefore(parent, anchor, renderer.nextSibling(element));
    }
    final container = ViewContainer(this, anchor);
    if (!insertRootNodeAfter(element, anchor)) _addElementContainer(element, container);
    addContainer(container);
    return container;
  }

  /// Inserts [node] in the root nodes after [reference] if [reference] is a
  /// root node of this view. Returns whether it is one.
  bool insertRootNodeAfter(Object reference, Object node) => false;

  /// Effects created in the injection context of an element of this view
  /// (Angular's `LView[EFFECTS]`), run by change detection after the
  /// template update (see [createViewEffect]).
  @pragma('dart2js:prefer-inline')
  Set<ViewEffectNode>? get _effects => _d.effects;
  @pragma('dart2js:prefer-inline')
  set _effects(Set<ViewEffectNode>? value) => _d.effects = value;

  // ----- registration API used by generated code -----

  void addContainer(ViewContainer c) {
    c._childOrder = _d.childCount++;
    (_containers ??= []).add(c);
  }

  void addComponent(ComponentRef<Object?> c) {
    addRootComponent(c);
    _addPostOrderHooks(c);
  }

  /// [addComponent] for a component whose instance does not exist yet: its
  /// hooks are added once it is created.
  void addRootComponent(ComponentRef<Object?> c) {
    c._childOrder = _d.childCount++;
    (_components ??= []).add(c);
  }

  void addDirective(DirectiveRef<Object?> d) {
    (_directives ??= []).add(d);
    _addPostOrderHooks(d);
  }

  void _addPostOrderHooks(PostOrderHooks ref) {
    if (ref._hooks != 0) (_d.postOrderHooks ??= []).add(ref);
  }

  /// Runs the `ngOnDestroy` of the providers of [injector] with the destroy
  /// hooks, after those already added (Angular registers them at the start of
  /// the element): called before the hooks of its content, component and
  /// directives are added.
  void addProviderHooks(NodeInjector injector) {
    final providers = injector._providers;
    if (providers == null) return;
    if (providers.hasDestroyHooks || ngDevModeEnabled && debugProviderOverrides != null) {
      (_d.postOrderHooks ??= []).add(_ProviderHooks(injector));
    }
  }

  /// Runs the content, view and destroy hooks of [ref] after those already added:
  /// called at the end of an element whose content has directives.
  void moveHooksToEnd(PostOrderHooks ref) {
    if (ref._hooks == 0) return;
    _d.postOrderHooks!
      ..remove(ref)
      ..add(ref);
  }

  void addCleanup(Teardown t) => (_cleanup ??= []).add(t);

  /// Registers a DOM listener whose handler marks this view dirty (as
  /// Angular's `ɵɵlistener` + `wrapListener`).
  ///
  /// When [handler] returns `false` the event's default action is prevented
  /// (generated handlers of a single expression return its value).
  void listen(Object target, String eventName, dynamic Function(DomEvent event) handler) {
    final listener = _wrapDomListener(handler, eventName);
    if (ngDevModeEnabled) debug.debugRecordListener(this, target, eventName, listener, type: 'dom');
    // Event replay stashes the listeners of hydrated elements.
    renderer.hydration?.listen(this, target, eventName, listener);
    addCleanup(renderer.listen(target, eventName, listener));
  }

  /// Wraps the handler of a directive output bound on [element] (`(changed)`
  /// on a component). Same as [wrapListener], plus dev-mode bookkeeping for
  /// `getListeners` and the profiler.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  void Function(E) outputListener<E>(Object element, String outputName, void Function(E event) handler) {
    final listener = wrapListener<E>(handler, outputName);
    if (ngDevModeEnabled) debug.debugRecordListener(this, element, outputName, listener, type: 'output');
    return listener;
  }

  /// Wraps an event handler: marks the view (and ancestors) dirty, schedules
  /// change detection and routes errors to the [ErrorHandler].
  ///
  /// [debugName] (the event/output name) is reported to the dev-mode
  /// profiler (`ProfilerEvent.outputStart/End`).
  void Function(E) wrapListener<E>(void Function(E event) handler, [String? debugName]) {
    if (ngDevModeEnabled) return _debugWrapListener(handler, debugName);
    return (E event) {
      markViewDirty(this, NotificationSource.listener);
      try {
        handler(event);
      } catch (e, st) {
        handleUncaughtError(e, st);
      }
    };
  }

  /// [wrapListener] for a DOM event [handler] whose `false` result prevents
  /// the default action (Angular's `wrapListenerIn_markDirtyAndPreventDefault`).
  void Function(DomEvent) _wrapDomListener(dynamic Function(DomEvent event) handler, String eventName) {
    if (ngDevModeEnabled) {
      return _debugWrapListener<DomEvent>((event) {
        if (identical(handler(event), false)) event.preventDefault();
      }, eventName);
    }
    return (DomEvent event) {
      markViewDirty(this, NotificationSource.listener);
      try {
        if (identical(handler(event), false)) event.preventDefault();
      } catch (e, st) {
        handleUncaughtError(e, st);
      }
    };
  }

  void Function(E) _debugWrapListener<E>(void Function(E event) handler, String? debugName) {
    return (E event) {
      markViewDirty(this, NotificationSource.listener);
      final profiling = profilerEnabled;
      final context = profiling ? debug.debugComponentOfView(this)?.instance : null;
      if (profiling) profiler(ProfilerEvent.outputStart, context, debugName ?? 'listener');
      try {
        handler(event);
      } catch (e, st) {
        handleUncaughtError(e, st);
      } finally {
        if (profiling) profiler(ProfilerEvent.outputEnd, context, debugName ?? 'listener');
      }
    };
  }

  /// Dev-mode introspection of the view tree (used by `core/debug`).
  List<ViewContainer> get debugContainers => _containers ?? const [];

  /// Dev-mode introspection: components hosted by elements of this view.
  List<ComponentRef<Object?>> get debugComponents => _components ?? const [];

  /// The containers and components of this view, in the order they were
  /// created.
  List<Object> get debugChildren {
    final containers = debugContainers;
    final components = debugComponents;
    final children = <Object>[];
    var j = 0;
    for (final c in containers) {
      while (j < components.length && components[j]._childOrder < c._childOrder) {
        children.add(components[j++]);
      }
      children.add(c);
    }
    return children..addAll(components.skip(j));
  }

  /// Dev-mode introspection: directives with lifecycle/host bindings
  /// instantiated on elements of this view.
  List<DirectiveRef<Object?>> get debugDirectives => [...?_d.componentHostDirectives, ...?_directives];

  /// Dev-mode introspection: the reactive consumer of the template.
  ReactiveViewConsumer? get debugReactiveConsumer => _consumer;

  /// Reports an error that no view intercepts to the application's
  /// [ErrorHandler] (Angular's `handleUncaughtError`); rethrows it when the
  /// view tree has none. Event listeners report their errors this way:
  /// error boundaries only intercept rendering errors.
  void handleUncaughtError(Object e, StackTrace st) {
    final handler = errorHandler;
    if (handler == null) Error.throwWithStackTrace(e, st);
    handler.handleError(e, st);
  }

  /// Intercepts the errors thrown while rendering this view and its
  /// descendants (Angular's `LView[ON_ERROR]`), see [handleViewError].
  @pragma('dart2js:prefer-inline')
  ViewErrorCallback? get onError => _d.onError;
  @pragma('dart2js:prefer-inline')
  set onError(ViewErrorCallback? value) => _d.onError = value;

  /// The instance of the component whose template declares this view
  /// (Angular's `LView[DECLARATION_COMPONENT_VIEW][CONTEXT]`), for
  /// [ErrorDetails].
  Object? get declarationComponent => null;

  /// The error handler for this view tree.
  ErrorHandler? get errorHandler => parentView?.errorHandler;

  /// The change detection scheduler of the application this view belongs
  /// to (Angular's `LView[ENVIRONMENT].changeDetectionScheduler`), resolved
  /// once through [resolveScheduler]: dirty marking and view insertion
  /// notify it, and walking the view tree for it each time costs
  /// O(depth).
  ChangeDetectionScheduler? get scheduler => _d.scheduler ??= resolveScheduler();

  /// Looks the scheduler up in the view tree (see [scheduler]).
  ChangeDetectionScheduler? resolveScheduler() => parentView?.scheduler;

  // ----- flags -----

  bool get creationMode => _flags & ViewFlags.creationMode != 0;
  bool get firstPass => _flags & ViewFlags.firstPass != 0;
  @override
  bool get destroyed => _flags & ViewFlags.destroyed != 0;
  bool get attached => _flags & ViewFlags.attached != 0;
  int get flags => _flags;

  /// The renderer generated [createView] creates and attaches template nodes
  /// with: the view's renderer, or the hydration runtime's while the view
  /// claims server-rendered nodes (a creation-mode switch, Angular's
  /// `_locateOrCreateElementNode` & co.).
  Renderer get nodeRenderer {
    final hydration = renderer.hydration;
    return hydration == null ? renderer : hydration.nodeRenderer(this);
  }

  // ----- creation instructions of generated views ---------------------------
  //
  // Shared by every generated `createView` instead of inlined call sequences
  // (Angular's `ɵɵelementStart`, `ɵɵtext`, `ɵɵcontainer` instructions):
  // [nr] is the [nodeRenderer] of the pass.

  /// Creates element [name] and appends it to [parent] unless null.
  Object appendElement(Renderer nr, Object? parent, String name) {
    final el = nr.createElement(name);
    if (parent != null) nr.appendChild(parent, el);
    return el;
  }

  /// Creates element [name], sets its static attributes [attrs] (name/value
  /// pairs, set with [renderer] before the element is attached) and appends
  /// it to [parent] unless null.
  Object appendElementWithAttributes(Renderer nr, Object? parent, String name, List<String> attrs) {
    final el = nr.createElement(name);
    final r = renderer;
    for (var i = 0; i + 1 < attrs.length; i += 2) {
      r.setAttribute(el, attrs[i], attrs[i + 1]);
    }
    if (parent != null) nr.appendChild(parent, el);
    return el;
  }

  /// Creates a text node of [value] and appends it to [parent] unless null.
  Object appendText(Renderer nr, Object? parent, String value) {
    final node = nr.createText(value);
    if (parent != null) nr.appendChild(parent, node);
    return node;
  }

  /// Creates an empty comment (a container anchor) and appends it to
  /// [parent] unless null.
  Object appendAnchor(Renderer nr, Object? parent) {
    final node = nr.createComment('');
    if (parent != null) nr.appendChild(parent, node);
    return node;
  }

  /// Creates the component of [def] on [hostElement], an element of this
  /// view, without its view yet (see [ComponentRef.create]'s `deferView`),
  /// and adds it to the components of this view.
  ComponentRef<C> createChildComponent<C>(
    ComponentDef<C> def,
    Object hostElement,
    Injector parentInjector, {
    Map<String, String>? attributes,
    NodeProviders? nodeProviders,
    C Function()? factory,
    ComponentView<C> Function(ComponentRef<C> ref)? template,
    void Function(NodeInjector injector)? registerDirectives,
    ElementStyling? styling,
  }) {
    final ref = ComponentRef.create(def,
        renderer: renderer,
        hostElement: hostElement,
        parentInjector: parentInjector,
        parentView: this,
        deferView: true,
        attributes: attributes,
        nodeProviders: nodeProviders,
        factory: factory,
        template: template,
        registerDirectives: registerDirectives,
          styling: styling);
    addProviderHooks(ref.injector);
    addComponent(ref);
    return ref;
  }

  static HostBindings<D>? _hostBindings<D>(
      HostBindings<D> Function()? create, ElementStyling? styling, Renderer renderer) {
    final bindings = create?.call();
    if (styling != null) bindings?.hostRenderer = styling.addHost(renderer);
    return bindings;
  }

  /// Adds the [DirectiveRef] of [instance], a directive of [def] on
  /// [hostElement] (an element of this view), with its host bindings.
  /// They write to a layer of [styling], if the element has one.
  DirectiveRef<D> addDirectiveRef<D>(D instance, Object hostElement, DirectiveDef<D> def, [ElementStyling? styling]) {
    if (ngDevModeEnabled) def = debugOverriddenDef(def);
    final ref = DirectiveRef<D>(instance, hostElement, this, _hostBindings(def.hostBindings, styling, renderer));
    addDirective(ref);
    return ref;
  }

  /// [addDirectiveRef] for a directive with host bindings on a [tagName]
  /// `ng-container` or `ng-template`, whose [anchor] is a comment node.
  DirectiveRef<D> addContainerDirectiveRef<D>(D instance, Object anchor, DirectiveDef<D> def, String tagName) {
    if (ngDevModeEnabled) def = debugOverriddenDef(def);
    final ref = DirectiveRef<D>(
        instance, anchor, this, def.hostBindings?.call()?..hostRenderer = ContainerHostRenderer(renderer, tagName));
    addDirective(ref);
    return ref;
  }

  /// [addDirectiveRef] for a directive applied by the component of
  /// [hostElement] (its `hostDirectives`): its host bindings and hooks run
  /// before the component's.
  DirectiveRef<D> addHostDirectiveRef<D>(D instance, Object hostElement, DirectiveDef<D> def,
      [ElementStyling? styling]) {
    if (ngDevModeEnabled) def = debugOverriddenDef(def);
    final ref = DirectiveRef<D>(instance, hostElement, this, _hostBindings(def.hostBindings, styling, renderer));
    (_d.componentHostDirectives ??= []).add(ref);
    _addPostOrderHooks(ref);
    return ref;
  }

  /// Subscribes [handler] to [output] of a directive on [element] for the
  /// lifetime of this view (Angular's `listenToOutput`; see
  /// [outputListener]).
  void listenOutput<E>(OutputRef<E> output, Object element, String outputName, void Function(E event) handler) {
    addCleanup(output.subscribe(outputListener<E>(element, outputName, handler)).unsubscribe);
  }

  /// Listens to the DOM event [eventName] of [element], which has the name of
  /// [output], with the handler of the output, unless its events cannot be
  /// DOM events.
  void listenAsOutput<E>(OutputRef<E> output, Object element, String eventName, dynamic Function(E event) handler) =>
      _listenAs<E>(element, eventName, handler);

  /// As [listenAsOutput], for an output that is a stream.
  void listenAsStream<E>(Stream<E> output, Object element, String eventName, dynamic Function(E event) handler) =>
      _listenAs<E>(element, eventName, handler);

  void _listenAs<E>(Object element, String eventName, dynamic Function(E event) handler) {
    if (handler is dynamic Function(DomEvent event)) listen(element, eventName, handler as dynamic Function(DomEvent));
  }

  /// Runs the creation pass once.
  void create() {
    // Creation never tracks signals: embedded views are often created during
    // a parent's update pass (Angular's renderView asserts it is not
    // reactive; createAndRenderEmbeddedLView clears the active consumer).
    final prev = setActiveConsumer(null);
    final profiling = ngDevModeEnabled && profilerEnabled;
    final context = profiling ? debug.debugViewContext(this) : null;
    try {
      if (profiling) {
        if (this is ComponentView<Object?>) profiler(ProfilerEvent.componentStart);
        profiler(ProfilerEvent.templateCreateStart, context, this);
      }
      final hydration = renderer.hydration;
      if (hydration == null) {
        createView();
      } else {
        hydration.createView(this);
      }
    } finally {
      _flags &= ~ViewFlags.creationMode;
      setActiveConsumer(prev);
      if (profiling) {
        profiler(ProfilerEvent.templateCreateEnd, context, this);
        if (this is ComponentView<Object?>) profiler(ProfilerEvent.componentEnd, context);
      }
    }
  }

  // ----- change detection (port of change_detection.ts) -----

  // The view is only refreshed if a producer of its consumer really changed.
  void _onConsumerDirty() {
    markAncestorsForTraversal(this);
    scheduler?.notify(NotificationSource.signal);
  }

  /// See [_ViewData.detectChangesInViewIfAttached].
  @pragma('vm:prefer-inline')
  void detectChangesInViewIfAttached(ChangeDetectionMode mode) => _d.detectChangesInViewIfAttached(mode);

  /// See [_ViewData.detectChangesInView].
  void detectChangesInView(ChangeDetectionMode mode) => _d.detectChangesInView(mode);

  /// See [_ViewData.refreshView]. A subclass that overrides it calls
  /// [overridesRefreshView].
  void refreshView() => _d.refreshView();

  /// Makes change detection refresh this view through [refreshView], which a
  /// subclass overrides.
  void overridesRefreshView() => _flags |= ViewFlags.customRefresh;

  /// Whether [updateView] runs a template, for the profiler: false for the
  /// views that only host a root component.
  bool get hasTemplate => true;

  void _profiledUpdateView() {
    final context = debug.debugViewContext(this);
    profiler(ProfilerEvent.templateUpdateStart, context, this);
    try {
      updateView();
    } finally {
      profiler(ProfilerEvent.templateUpdateEnd, context, this);
    }
  }

  /// Port of `runEffectsInView`: runs the dirty effects of this view, in a
  /// loop while running them dirties other effects of the view.
  void _runViewEffects() {
    if (_effects == null) return;
    var tryFlushEffects = true;
    while (tryFlushEffects) {
      var foundDirtyEffect = false;
      final effects = _effects;
      if (effects == null) return;
      for (final effect in List<ViewEffectNode>.of(effects)) {
        if (!effect.dirty || effect.destroyed) continue;
        foundDirtyEffect = true;
        // Errors propagate to change detection, which routes them to the
        // view tree's error interceptors (Angular's `runEffectsInView`).
        // In the zone the effect was created in (`runEffectsInView`).
        final zone = effect.zone;
        if (identical(zone, Zone.current)) {
          effect.run();
        } else {
          zone.run(effect.run);
        }
        // Stop immediately if the view was destroyed by the effect.
        if (_effects == null) return;
      }
      // An effect may have dirtied another one (which flagged this view for
      // traversal again).
      tryFlushEffects = foundDirtyEffect && _flags & ViewFlags.hasChildViewsToRefresh != 0;
    }
  }

  /// Creates an effect attached to this view (Angular's `createViewEffect`):
  /// it runs during change detection of this view, after the template
  /// update, and is destroyed with the view. `effect()` creates one when
  /// called in the injection context of an element of this view.
  ViewEffectNode createViewEffect(void Function(EffectCleanupRegisterFn onCleanup) fn) {
    final node = ViewEffectNode(fn, onDirty: _onViewEffectDirty, onDestroy: _onViewEffectDestroyed);
    (_effects ??= <ViewEffectNode>{}).add(node);
    node.consumerMarkedDirty();
    return node;
  }

  void _onViewEffectDirty(ViewEffectNode node) {
    _flags |= ViewFlags.hasChildViewsToRefresh;
    markAncestorsForTraversal(this);
    scheduler?.notify(NotificationSource.viewEffect);
  }

  void _onViewEffectDestroyed(ViewEffectNode node) => _effects?.remove(node);

  /// Registers [sequence] once this view has been refreshed (Angular's
  /// `LView[AFTER_RENDER_SEQUENCES_TO_ADD]`), and makes sure change
  /// detection reaches it.
  void scheduleAfterRenderSequence(AfterRenderSequence sequence) {
    (_d.afterRenderSequences ??= []).add(sequence);
    markAncestorsForTraversal(this);
    _flags |= ViewFlags.hasChildViewsToRefresh;
  }

  /// Forgets [sequence] if it is still waiting for this view.
  void unscheduleAfterRenderSequence(AfterRenderSequence sequence) => _d.afterRenderSequences?.remove(sequence);

  // Port of the profiler calls of `detectChangesInComponent`.
  static void _profiledDetectChangesInComponent(ComponentRef<Object?> ref, ChangeDetectionMode mode) {
    profiler(ProfilerEvent.componentStart);
    try {
      ref.componentView.detectChangesInViewIfAttached(mode);
    } finally {
      profiler(ProfilerEvent.componentEnd, ref.instance);
    }
  }

  // ----- ChangeDetectorRef -----

  @override
  void markForCheck() => markViewDirty(this, NotificationSource.markForCheck);

  @override
  void detach() {
    if (ngDevModeEnabled && _replacedViews != null) return _currentView(this)._detach();
    _detach();
  }

  void _detach() => _flags &= ~ViewFlags.attached;

  @override
  void reattach() {
    if (ngDevModeEnabled && _replacedViews != null) return _currentView(this)._reattach();
    _reattach();
  }

  void _reattach() {
    _flags |= ViewFlags.attached;
    // Port of `updateAncestorTraversalFlagsOnAttach`: a reattached view may
    // have pending work.
    scheduler?.notify(NotificationSource.viewAttached);
    if (_flags & ViewFlags.dirty != 0) _flags |= ViewFlags.refreshView;
    if (requiresRefreshOrTraversal(this)) markAncestorsForTraversal(this);
  }

  /// Makes the next tick reach this root view if it has pending work (the
  /// part of Angular's `updateAncestorTraversalFlagsOnAttach` about the
  /// view): a view that was never checked, or marked for check while it was
  /// not attached.
  ///
  /// [detach] detaches it from the application, when the view is destroyed
  /// while attached.
  void attachedToApplication(void Function(View view) detach) {
    _d.detachFromApplication = detach;
    if (this case final EmbeddedView<View> view) _trackTransplantedView(view);
    if (_flags & ViewFlags.dirty != 0) _flags |= ViewFlags.refreshView;
    if (requiresRefreshOrTraversal(this)) markAncestorsForTraversal(this);
  }

  /// Called when the view is detached from the `ApplicationRef`.
  void detachedFromApplication() {
    _d.detachFromApplication = null;
    if (_flags & ViewFlags.transplanted != 0) _untrackTransplantedView(this as EmbeddedView<View>);
    // Those of a destroyed view are removed by its destruction.
    if (!destroyed) _detachFromDom(this);
  }

  /// Synchronously checks this view and its children (Angular's
  /// `ChangeDetectorRef.detectChanges`), even if it is detached or not dirty.
  @override
  void detectChanges() {
    if (ngDevModeEnabled && _replacedViews != null) return _currentView(this)._detectChanges();
    _detectChanges();
  }

  void _detectChanges() {
    // `refreshView` rather than `dirty`: it is cleared before the refresh.
    _flags |= ViewFlags.refreshView;
    detectChangesInternal(this, ChangeDetectionMode.global);
  }

  @override
  void checkNoChanges() => checkNoChangesInternal(exhaustive: false);

  /// Port of `checkNoChangesInternal`. [exhaustive]: OnPush views are
  /// checked even when they are not dirty.
  void checkNoChangesInternal({required bool exhaustive}) {
    if (!ngDevModeEnabled) return;
    final prev = _checkNoChangesMode;
    final prevExhaustive = _exhaustiveCheckNoChanges;
    _checkNoChangesMode = true;
    _exhaustiveCheckNoChanges = exhaustive;
    try {
      detectChangesInternal(this, ChangeDetectionMode.global);
    } finally {
      _checkNoChangesMode = prev;
      _exhaustiveCheckNoChanges = prevExhaustive;
    }
  }

  // ----- destroy -----

  @pragma('dart2js:prefer-inline')
  List<void Function()>? get _onDestroyCallbacks => _d.onDestroyCallbacks;
  @pragma('dart2js:prefer-inline')
  set _onDestroyCallbacks(List<void Function()>? value) => _d.onDestroyCallbacks = value;

  @override
  void Function() onDestroy(void Function() callback) {
    if (destroyed) throw StateError('NG0911: View has already been destroyed.');
    (_onDestroyCallbacks ??= []).add(callback);
    return () => _onDestroyCallbacks?.remove(callback);
  }

  /// Root DOM nodes of this view, to insert/remove it as a unit.
  List<Object> get rootItems;

  @override
  void destroy() {
    if (destroyed) return;
    final detach = _d.detachFromApplication;
    final container = this.container;
    if (detach != null) {
      detach(this);
    } else if (container != null) {
      container.removeView(this);
      return; // removeView calls destroyInternal()
    }
    destroyInternal();
  }

  /// The container this view is attached to, if any.
  @pragma('dart2js:prefer-inline')
  ViewContainer? get container => _d.container;
  @pragma('dart2js:prefer-inline')
  set container(ViewContainer? value) => _d.container = value;

  /// Destroys the views of the containers and components of this view, in
  /// the order they were created (Angular's `destroyViewTree`).
  void _destroyChildViews() {
    final containers = _containers;
    final components = _components;
    final containerCount = containers == null ? 0 : containers.length;
    final componentCount = components == null ? 0 : components.length;
    var i = 0;
    var j = 0;
    while (i < containerCount || j < componentCount) {
      if (j == componentCount || i < containerCount && containers![i]._childOrder < components![j]._childOrder) {
        containers![i++].destroyAll();
      } else {
        components![j++].componentView.destroyInternal();
      }
    }
  }

  /// Destroys the views of the containers of this view (called by the views
  /// of AngularDart components).
  void destroyContainers() {
    final containers = _containers;
    if (containers == null) return;
    for (final c in containers) {
      c.destroyAll();
    }
  }

  /// Destroys the views of the containers and components of this view, then
  /// runs the `ngOnDestroy` of its components and directives, in the order of
  /// the content and view hooks: those of the providers of an element first,
  /// then those of its content, its component and its directives
  /// (part of [destroyInternal]). The views of AngularDart components
  /// override it to destroy in AngularDart's order.
  void destroyComponentsAndDirectives() {
    _destroyChildViews();
    final comps = _components;
    // Every component and directive with an `ngOnDestroy`.
    final hooks = _d.postOrderHooks;
    if (hooks != null) {
      for (final h in hooks) {
        h.destroy();
      }
    }
    // The renderers and the injectors of the other components.
    if (comps != null) {
      for (final c in comps) {
        c.destroy();
      }
    }
  }

  void destroyInternal() {
    if (destroyed) return;
    _flags |= ViewFlags.destroyed;
    _flags &= ~ViewFlags.attached;
    if (_flags & ViewFlags.transplanted != 0) _untrackTransplantedView(this as EmbeddedView<View>);
    destroyComponentsAndDirectives();
    final cleanup = _cleanup;
    if (cleanup != null) {
      for (final t in cleanup) {
        t();
      }
    }
    try {
      destroyView();
    } finally {
      _consumer?.destroy();
      _consumer = null;
      final cbs = _onDestroyCallbacks;
      _onDestroyCallbacks = null;
      if (cbs != null) {
        for (final cb in cbs) {
          cb();
        }
      }
      // Effects registered to the view; many were destroyed by the destroy
      // callbacks above.
      final effects = _effects;
      _effects = null;
      if (effects != null) {
        for (final e in effects) {
          e.destroy();
        }
      }
      _cleanup = null;
      _containers = null;
      _components = null;
      _directives = null;
      _d.componentHostDirectives = null;
      _d.postOrderHooks = null;
    }
  }
}

/// The mutable state of a [View], outside the view object (as ngdart's
/// `ViewData`).
///
/// Every generated view is its own class, so the base-class code that
/// change detection, insertion and destruction run for every view sees
/// many object shapes: each access to a field of the view itself is
/// megamorphic in JS engines. Keeping the state in one class with a single
/// shape makes those accesses monomorphic after a single (megamorphic) load
/// of [View._d], and keeps the field initializers out of the constructor
/// of each generated view (smaller code).
final class _ViewData {
  @pragma('dart2js:noInline')
  _ViewData(this.parentView, this.flags);

  /// The view of this state.
  @pragma('dart2js:late:trust')
  late final View view;

  View? parentView;
  int flags;

  /// The reactive consumer of the template, once a refresh read a signal
  /// (see [_borrowConsumer]).
  _ViewConsumer? consumer;

  /// Child containers (anchors of @if/@for/@switch/@defer/ng-template/
  /// ViewContainerRef), in template order.
  List<ViewContainer>? containers;

  /// Components hosted by elements of this view, in template order.
  List<ComponentRef<Object?>>? components;

  /// Directives (non-component) instantiated on elements of this view.
  List<DirectiveRef<Object?>>? directives;

  /// The views created from the templates of this view that are inserted in
  /// another component or attached to the application (Angular's
  /// `LContainer[MOVED_VIEWS]` of containers with transplanted views).
  List<View>? transplantedViews;

  /// The host directives of [components].
  List<DirectiveRef<Object?>>? componentHostDirectives;

  /// The components and directives of this view with `ngAfter*` hooks, in the
  /// order these run: those of the content of an element before its own
  /// (Angular's `registerPostOrderHooks`).
  List<PostOrderHooks>? postOrderHooks;

  /// Number of containers and components added to the view.
  int childCount = 0;

  /// Listener teardowns, pipe/destroy callbacks.
  List<Teardown>? cleanup;

  /// Effects created in the injection context of an element of this view
  /// (see [View.createViewEffect]).
  Set<ViewEffectNode>? effects;

  /// After-render sequences waiting for the refresh of this view (see
  /// [View.scheduleAfterRenderSequence]).
  List<AfterRenderSequence>? afterRenderSequences;

  List<void Function()>? onDestroyCallbacks;

  /// Only a found scheduler is cached (see [View.scheduler]): a view
  /// created outside an application may get one when it is attached.
  ChangeDetectionScheduler? scheduler;

  ViewContainer? container;

  /// Set while the view is attached to an `ApplicationRef`.
  void Function(View view)? detachFromApplication;
  ViewAnimationData? animationData;
  List<Query<Object?>>? declarationQueries;
  ViewErrorCallback? onError;

  /// Port of `addAfterRenderSequencesForView`.
  void addAfterRenderSequences() {
    final sequences = afterRenderSequences!;
    afterRenderSequences = null;
    for (final sequence in sequences) {
      sequence.impl.addSequence(sequence);
    }
  }

  // ----- change detection -----
  //
  // The traversal runs on this class and not on [View]: a read of a field of
  // a [View] is megamorphic (each template has its own class).

  /// Port of `detectChangesInViewIfAttached`: the visit of a view by the
  /// traversal of its parent.
  @pragma('vm:prefer-inline')
  void detectChangesInViewIfAttached(ChangeDetectionMode mode) {
    if (flags & ViewFlags.attached != 0) detectChangesInView(mode);
  }

  /// Port of `detectChangesInView`. The root of a change detection is
  /// checked even if it is detached.
  void detectChangesInView(ChangeDetectionMode mode) {
    final isInCheckNoChangesPass = ngDevModeEnabled && _checkNoChangesMode;
    final flags = this.flags;
    if (flags & ViewFlags.destroyed != 0) return;
    final consumer = this.consumer;

    var shouldRefreshView = mode == ChangeDetectionMode.global && flags & ViewFlags.checkAlways != 0;
    shouldRefreshView = shouldRefreshView ||
        (flags & ViewFlags.dirty != 0 && mode == ChangeDetectionMode.global && !isInCheckNoChangesPass);
    shouldRefreshView = shouldRefreshView || flags & ViewFlags.refreshView != 0;
    shouldRefreshView = shouldRefreshView || (consumer != null && consumer.dirty && consumer.pollProducersForChange());
    if (isInCheckNoChangesPass && _exhaustiveCheckNoChanges) shouldRefreshView = true;

    consumer?.dirty = false;
    this.flags &= ~(ViewFlags.hasChildViewsToRefresh | ViewFlags.refreshView);

    if (shouldRefreshView) {
      if (flags & ViewFlags.customRefresh != 0) {
        view.refreshView();
      } else {
        refreshView();
      }
    } else if (flags & ViewFlags.hasChildViewsToRefresh != 0) {
      if (!isInCheckNoChangesPass) {
        // Avoid inheriting an improper reactive context.
        final prev = setActiveConsumer(null);
        try {
          view._runViewEffects();
        } catch (e, st) {
          // A caught error does not stop the traversal of the other dirty
          // children (Angular's targeted `runEffectsInView` error path).
          handleViewError(view, e, st, shouldMarkAncestorsForTraversal: true);
        } finally {
          setActiveConsumer(prev);
        }
      }
      detectChangesInEmbeddedViews(ChangeDetectionMode.targeted);
      detectChangesInChildComponents(ChangeDetectionMode.targeted);
      if (!isInCheckNoChangesPass && afterRenderSequences != null) addAfterRenderSequences();
    }
  }

  /// Port of `refreshView`.
  void refreshView() {
    final view = this.view;
    if (flags & ViewFlags.destroyed != 0) return;
    final isInCheckNoChangesPass = ngDevModeEnabled && _checkNoChangesMode;
    final prevRefreshing = _isRefreshingViews;
    _isRefreshingViews = true;
    _ViewConsumer? consumer;
    ReactiveNode? prevConsumer;
    try {
      // The view's reactive consumer tracks the template and host bindings
      // (Angular's consumerBeforeComputation/AfterComputation around the
      // body of refreshView). Hooks and input writes run untracked.
      // checkNoChanges does not track: it skips the control updates, whose
      // signals the consumer would lose.
      if (!isInCheckNoChangesPass) {
        consumer = this.consumer ?? _borrowConsumer(view);
        prevConsumer = consumer.enter();
      }
      if (ngDevModeEnabled && profilerEnabled && view.hasTemplate) {
        view._profiledUpdateView();
      } else {
        view.updateView();
      }

      // Pre-order hooks (OnChanges/OnInit/DoCheck) of directives and
      // components are invoked by the generated update code in template
      // order, through DirectiveRef.ngDoCheckHooks().

      // Port of `markTransplantedViewsForRefresh`: the views declared in this
      // view and inserted in other components need a refresh at their
      // insertion points. The exhaustive checks reach all the views anyway.
      final transplanted = transplantedViews;
      if (transplanted != null && !(isInCheckNoChangesPass && _exhaustiveCheckNoChanges)) {
        for (var i = 0; i < transplanted.length; i++) {
          markViewForRefresh(transplanted[i]);
        }
      }

      // View effects run after the template update and the pre-order hooks,
      // so they see the inputs of this pass (Angular's `runEffectsInView`).
      // Untracked: effects are their own reactive consumers.
      if (!isInCheckNoChangesPass && effects != null) {
        final prev = setActiveConsumer(null);
        try {
          view._runViewEffects();
        } finally {
          setActiveConsumer(prev);
        }
      }

      detectChangesInEmbeddedViews(ChangeDetectionMode.global);

      // Port of refreshContentQueries: decorator content queries of the
      // directives declared in this view (before their content hooks).
      view.refreshContentQueries();

      if (!isInCheckNoChangesPass) runContentHooks();

      processHostBindings();

      detectChangesInChildComponents(ChangeDetectionMode.global);

      // Port of executeViewQueryFn(Update): the component's decorator view
      // queries, after its children and before the view hooks.
      view.refreshViewQueries();

      if (!isInCheckNoChangesPass) runViewHooks();
      // Only a successful refresh clears the flags (a failed one is retried
      // by the next change detection reaching the view).
      if (!isInCheckNoChangesPass) {
        if (afterRenderSequences != null) addAfterRenderSequences();
        flags &= ~(ViewFlags.dirty | ViewFlags.firstPass);
      }
    } catch (e, st) {
      if (ngDevModeEnabled && e is ExpressionChangedAfterItHasBeenCheckedError) {
        e.location ??= view.declarationComponent?.runtimeType.toString();
      }
      // Route the error to the nearest error interceptor (`@boundary`,
      // `onError`) of the view tree; rethrown when there is none.
      handleViewError(view, e, st, shouldMarkAncestorsForTraversal: !isInCheckNoChangesPass);
    } finally {
      if (consumer != null) {
        consumer.leave(prevConsumer);
        _maybeReturnConsumer(consumer);
      }
      _isRefreshingViews = prevRefreshing;
    }
  }

  // ----- change detection of the children (see View.refreshView) -----

  void detectChangesInEmbeddedViews(ChangeDetectionMode mode) {
    final containers = this.containers;
    if (containers == null) return;
    for (var i = 0; i < containers.length; i++) {
      final views = containers[i]._viewData;
      if (views == null) continue;
      for (var j = 0; j < views.length; j++) {
        views[j].detectChangesInViewIfAttached(mode);
      }
    }
  }

  void detectChangesInChildComponents(ChangeDetectionMode mode) {
    final components = this.components;
    if (components == null) return;
    for (var i = 0; i < components.length; i++) {
      if (ngDevModeEnabled && profilerEnabled) {
        View._profiledDetectChangesInComponent(components[i], mode);
      } else {
        components[i].componentView._d.detectChangesInViewIfAttached(mode);
      }
    }
  }

  void runContentHooks() {
    final hooks = postOrderHooks;
    if (hooks == null) return;
    for (var i = 0; i < hooks.length; i++) {
      hooks[i].afterContentHooks();
    }
  }

  void runViewHooks() {
    final hooks = postOrderHooks;
    if (hooks == null) return;
    for (var i = 0; i < hooks.length; i++) {
      hooks[i].afterViewHooks();
    }
  }

  // On an element, the component overrides its host directives and the other
  // directives override the component (Angular's directive order).
  void processHostBindings() {
    final hostDirs = componentHostDirectives;
    if (hostDirs != null) {
      for (var i = 0; i < hostDirs.length; i++) {
        hostDirs[i].updateHostBindings();
      }
    }
    final comps = components;
    if (comps != null) {
      for (var i = 0; i < comps.length; i++) {
        comps[i].updateHostBindings();
      }
    }
    final dirs = directives;
    if (dirs != null) {
      for (var i = 0; i < dirs.length; i++) {
        dirs[i].updateHostBindings();
      }
    }
  }
}

/// The reactive consumer a view refreshes in (Angular's
/// `REACTIVE_LVIEW_CONSUMER_NODE`). Views get one from a pool for each
/// refresh and keep it only when a signal is read
/// ([consumerOnSignalRead]): most views read none, and allocating and
/// tracking a consumer for each of them (each row of a list...) is costly.
final class _ViewConsumer extends ReactiveViewConsumer {
  _ViewConsumer() : super(_noDirtyCallback);

  /// The view refreshing in this consumer, or the view that owns it.
  View? view;

  static void _noDirtyCallback() {}

  @override
  void consumerMarkedDirty() => view?._onConsumerDirty();

  @override
  void consumerOnSignalRead(ReactiveNode producer) => view!._consumer = this;
}

/// Free consumers (Angular's `freeConsumers`).
final List<_ViewConsumer> _freeConsumers = [];

/// Port of `getOrBorrowReactiveLViewConsumer`'s borrowing.
_ViewConsumer _borrowConsumer(View view) {
  final consumer = _freeConsumers.isEmpty ? _ViewConsumer() : _freeConsumers.removeLast();
  consumer.view = view;
  return consumer;
}

/// Port of `maybeReturnReactiveLViewConsumer`: [consumer] goes back to the
/// pool unless a signal read committed it to its view. A consumer that read
/// nothing has no producers. A committed consumer destroyed with its view
/// during the refresh is dropped.
void _maybeReturnConsumer(_ViewConsumer consumer) {
  final view = consumer.view!;
  if (identical(view._consumer, consumer) || consumer.isDestroyed) return;
  consumer.view = null;
  _freeConsumers.add(consumer);
}

/// Port of `markAncestorsForTraversal`: flags all ancestors so a targeted
/// change-detection pass can reach [view].
void markAncestorsForTraversal(View view) {
  view.scheduler?.notify(NotificationSource.markAncestorsForTraversal);
  var parent = view.parentView;
  while (parent != null) {
    if (parent._flags & ViewFlags.hasChildViewsToRefresh != 0) break;
    parent._flags |= ViewFlags.hasChildViewsToRefresh;
    if (parent._flags & ViewFlags.attached == 0) break;
    parent = parent.parentView;
  }
}

/// Port of `handleViewError` (change_detection.ts): routes an error thrown
/// while rendering [view] to the nearest error interceptor ([View.onError])
/// of [view] and its ancestors. An interceptor that throws passes its own
/// error on to the next one. Rethrows the error when nothing handles it,
/// after flagging the ancestors for traversal when
/// [shouldMarkAncestorsForTraversal] (the failed pass may have left dirty
/// views unreachable).
void handleViewError(View view, Object error, StackTrace stackTrace, {bool shouldMarkAncestorsForTraversal = false}) {
  var handled = false;
  var errorToHandle = error;
  var stack = stackTrace;
  final prevConsumer = setActiveConsumer(null);
  try {
    View? current = view;
    while (current != null) {
      final onError = current.onError;
      if (onError != null) {
        try {
          final declarationInstance = view.declarationComponent;
          onError(
              encapsulateBoundaryError(errorToHandle),
              ErrorDetails(
                declarationType: declarationInstance?.runtimeType,
                declarationInstance: declarationInstance,
                caughtBy: onError,
                stackTrace: stack,
              ));
          handled = true;
          break;
        } catch (e, st) {
          // The interceptor failed: its error continues up the tree.
          errorToHandle = e;
          stack = st;
        }
      }
      current = current.parentView;
    }
  } finally {
    setActiveConsumer(prevConsumer);
  }
  if (!handled) {
    if (shouldMarkAncestorsForTraversal) markAncestorsForTraversal(view);
    Error.throwWithStackTrace(errorToHandle, stack);
  }
}

/// Port of `markViewForRefresh`: [view] is refreshed by the next change
/// detection pass reaching it.
void markViewForRefresh(View view) {
  if (view._flags & ViewFlags.refreshView != 0) return;
  view._flags |= ViewFlags.refreshView;
  // Port of `viewAttachedToChangeDetector`.
  if (view._flags & ViewFlags.attached != 0) markAncestorsForTraversal(view);
}

bool _isRefreshingViews = false;

/// True while views are being refreshed (Angular's `isRefreshingViews`).
bool get isRefreshingViews => _isRefreshingViews;

/// Port of `markViewDirty`: marks [view] and its ancestors for check and
/// notifies the scheduler. Outside of change detection `RefreshView` is set
/// too, so a synchronous targeted rerun picks the views up.
void markViewDirty(View view, NotificationSource source) {
  if (ngDevModeEnabled && _replacedViews != null) view = _currentView(view);
  final dirtyBitsToUse = _isRefreshingViews ? ViewFlags.dirty : ViewFlags.refreshView | ViewFlags.dirty;
  view.scheduler?.notify(source);
  View? v = view;
  while (v != null) {
    v._flags |= dirtyBitsToUse;
    v = v.parentView;
  }
}

/// Maximum number of reruns of a view while signals keep re-dirtying it
/// (Angular's `MAXIMUM_REFRESH_RERUNS`).
const int maximumRefreshReruns = 100;

/// Port of `detectChangesInternal`: checks [view] (a root of the check)
/// between the `begin` and `end` calls of its renderer, which animation
/// renderers flush their animations at (Angular calls them on the
/// environment's renderer factory, once per checked root, not per view).
void detectChangesInternal(View view, ChangeDetectionMode mode) {
  final checkNoChangesMode = ngDevModeEnabled && _checkNoChangesMode;
  final renderer = view.renderer;
  if (!checkNoChangesMode) renderer.begin();
  try {
    detectChangesInViewWhileDirty(view, mode);
  } finally {
    if (!checkNoChangesMode) renderer.end();
  }
}

/// Port of `detectChangesInViewWhileDirty`.
void detectChangesInViewWhileDirty(View view, ChangeDetectionMode mode) {
  view.detectChangesInView(mode);
  // The exhaustive checks already traverse all the views.
  if (ngDevModeEnabled && _checkNoChangesMode && _exhaustiveCheckNoChanges) return;
  var retries = 0;
  while (view._flags & (ViewFlags.refreshView | ViewFlags.hasChildViewsToRefresh) != 0 ||
      (view._consumer?.dirty ?? false)) {
    if (retries == maximumRefreshReruns) {
      throw StateError('NG0103: Infinite change detection while trying to refresh views. '
          'Components may be calling `markForCheck` or writing signals read by their templates '
          'during change detection.');
    }
    retries++;
    // Even if this view is detached, we still detect changes in targeted mode
    // because this was the root of the change detection run.
    view.detectChangesInView(ChangeDetectionMode.targeted);
  }
}

// ---------------------------------------------------------------------------
// Directive & component refs (instances + lifecycle hooks)
// ---------------------------------------------------------------------------

/// Calls a lifecycle hook between `lifecycleHookStart/End` profiler events
/// (dev mode with an active profiler only; see hooks.ts `callHookInternal`).
void _profileHook(Object? instance, String hook, void Function() fn) {
  profiler(ProfilerEvent.lifecycleHookStart, instance, hook);
  try {
    fn();
  } finally {
    profiler(ProfilerEvent.lifecycleHookEnd, instance, hook);
  }
}

void _profileHostBindings(Object? instance, void Function() fn) {
  profiler(ProfilerEvent.hostBindingsUpdateStart, instance);
  try {
    fn();
  } finally {
    profiler(ProfilerEvent.hostBindingsUpdateEnd, instance);
  }
}

/// Bits of the content, view and destroy lifecycle hooks of a directive
/// instance.
abstract final class _Hook {
  static const int afterContentInit = 1;
  static const int afterContentChecked = 2;
  static const int afterViewInit = 4;
  static const int afterViewChecked = 8;
  static const int onDestroy = 16;
  static const int afterContent = afterContentInit | afterContentChecked;
  static const int afterView = afterViewInit | afterViewChecked;
}

int _postOrderHooksOf(Object? i) =>
    (i is AfterContentInit ? _Hook.afterContentInit : 0) |
    (i is AfterContentChecked ? _Hook.afterContentChecked : 0) |
    (i is AfterViewInit ? _Hook.afterViewInit : 0) |
    (i is AfterViewChecked ? _Hook.afterViewChecked : 0) |
    (i is OnDestroy ? _Hook.onDestroy : 0);

/// The content, view and destroy hooks of a component or directive instance.
mixin PostOrderHooks {
  Object? get instance;

  /// The `ngAfter*` and `ngOnDestroy` hooks left to call ([_Hook] bits): the
  /// instance is tested once, since most are called on every refresh. An
  /// `ngAfter*Init` hook is removed right before its only call, which may
  /// check the view again or throw (Angular's `IndexWithinInitPhase`).
  late int _hooks = _postOrderHooksOf(instance);

  /// Runs the `ngOnDestroy` of the instance, once.
  void destroy();

  void afterContentHooks() {
    if (_hooks & _Hook.afterContent == 0) return;
    final i = instance;
    final prev = setActiveConsumer(null);
    try {
      if (_hooks & _Hook.afterContentInit != 0 && i is AfterContentInit) {
        _hooks &= ~_Hook.afterContentInit;
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngAfterContentInit', i.ngAfterContentInit);
        } else {
          i.ngAfterContentInit();
        }
      }
      if (i is AfterContentChecked) {
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngAfterContentChecked', i.ngAfterContentChecked);
        } else {
          i.ngAfterContentChecked();
        }
      }
    } finally {
      setActiveConsumer(prev);
    }
  }

  void afterViewHooks() {
    if (_hooks & _Hook.afterView == 0) return;
    final i = instance;
    final prev = setActiveConsumer(null);
    try {
      if (_hooks & _Hook.afterViewInit != 0 && i is AfterViewInit) {
        _hooks &= ~_Hook.afterViewInit;
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngAfterViewInit', i.ngAfterViewInit);
        } else {
          i.ngAfterViewInit();
        }
      }
      if (i is AfterViewChecked) {
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngAfterViewChecked', i.ngAfterViewChecked);
        } else {
          i.ngAfterViewChecked();
        }
      }
    } finally {
      setActiveConsumer(prev);
    }
  }
}

/// The destroy hooks of the providers of an element (see
/// [View.addProviderHooks]).
final class _ProviderHooks with PostOrderHooks {
  _ProviderHooks(this._injector);

  final NodeInjector _injector;

  @override
  Object? get instance => null;

  @override
  void destroy() => _injector.destroy();
}

/// Generated per directive: applies host bindings to the host element.
/// `create` runs once (static host attributes, listeners); `update` runs on
/// every refresh of the declaring view.
abstract class HostBindings<D> {
  /// The renderer to use instead of the view's, if any.
  HostRenderer? hostRenderer;

  void create(D instance, Object hostElement, View view) {}
  void update(D instance, Object hostElement, View view) {}

  void _create(D instance, Object hostElement, View view) {
    create(instance, hostElement, view);
    hostRenderer?.created = true;
  }
}

/// A directive instance living on an element of a [View].
class DirectiveRef<D> with PostOrderHooks {
  DirectiveRef(this.instance, this.hostElement, this.declarationView, [this.hostBindings]) {
    hostBindings?._create(instance, hostElement, declarationView);
  }

  final D instance;
  final Object hostElement;
  final View declarationView;
  final HostBindings<D>? hostBindings;

  Map<String, SimpleChange>? _pendingChanges;

  /// Whether `ngOnChanges` was called: its first call has the first changes,
  /// even when it comes after the initialization.
  bool _changesDelivered = false;

  /// Whether an input changed since `ngAfterChanges` (AngularDart).
  bool _afterChanges = false;
  bool _initialized = false;
  bool _destroyed = false;

  /// Records an input change for `ngOnChanges`, keyed by the input's
  /// declared property name (not its public alias). Called by generated code
  /// when an input binding changes.
  void recordChange(String propertyName, Object? previous, Object? current) {
    final i = instance;
    if (i is AfterChangesHook) _afterChanges = true;
    if (i is! OnChanges) return;
    final changes = _pendingChanges ??= {};
    final existing = changes[propertyName];
    changes[propertyName] = SimpleChange(
      existing != null ? existing.previousValue : (identical(previous, unset) ? null : previous),
      current,
      !_changesDelivered,
    );
  }

  /// Runs pre-order hooks in Angular's order: ngOnChanges, ngOnInit (first
  /// pass), ngDoCheck. Called by generated code right after the directive's
  /// inputs were set in the update pass.
  void ngDoCheckHooks() {
    if (ngDevModeEnabled && _checkNoChangesMode) return;
    final i = instance;
    final changes = _pendingChanges;
    if ((changes == null || i is! OnChanges) && !_afterChanges && _initialized && i is! DoCheck) return;
    // Lifecycle hooks never track signals (Angular's callHookInternal).
    final prev = setActiveConsumer(null);
    try {
      if (changes != null && i is OnChanges) {
        _pendingChanges = null;
        _changesDelivered = true;
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngOnChanges', () => i.ngOnChanges(changes));
        } else {
          i.ngOnChanges(changes);
        }
      }
      if (_afterChanges) {
        _afterChanges = false;
        if (i is AfterChangesHook) {
          if (ngDevModeEnabled && profilerEnabled) {
            _profileHook(i, 'ngAfterChanges', i.ngAfterChanges);
          } else {
            i.ngAfterChanges();
          }
        }
      }
      if (!_initialized) {
        _initialized = true;
        if (i is OnInit) {
          if (ngDevModeEnabled && profilerEnabled) {
            _profileHook(i, 'ngOnInit', i.ngOnInit);
          } else {
            i.ngOnInit();
          }
        }
      }
      if (i is DoCheck) {
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngDoCheck', i.ngDoCheck);
        } else {
          i.ngDoCheck();
        }
      }
    } finally {
      setActiveConsumer(prev);
    }
  }

  void updateHostBindings() {
    final hb = hostBindings;
    if (hb == null) return;
    if (ngDevModeEnabled && profilerEnabled) {
      _profileHostBindings(instance, () => hb.update(instance, hostElement, declarationView));
    } else {
      hb.update(instance, hostElement, declarationView);
    }
  }

  @override
  void destroy() {
    if (_destroyed) return;
    _destroyed = true;
    final i = instance;
    if (i is OnDestroy) {
      if (ngDevModeEnabled && profilerEnabled) {
        _profileHook(i, 'ngOnDestroy', i.ngOnDestroy);
      } else {
        i.ngOnDestroy();
      }
    }
  }
}

/// Compiled definition of a component (Angular's `ɵcmp`), emitted as a
/// `const` by the ngx compiler.
class ComponentDef<C> implements RendererType {
  const ComponentDef({
    required this.type,
    required this.selector,
    required this.factory,
    required this.template,
    this.id = '',
    this.inputs = const {},
    this.outputs = const {},
    this.setInput,
    this.hostBindings,
    this.inputTransforms = const {},
    this.readInput,
    this.readOutput,
    this.hostDirectives = const [],
    this.createContentQuery,
    this.refreshContentQuery,
    this.ngContentSelectors = const [],
    this.styles = const [],
    this.externalStyles = const [],
    this.encapsulation = ViewEncapsulation.emulated,
    this.onPush = false,
    this.exportAs = const [],
    this.providers,
    this.viewProviders,
    this.localVisibility = false,
    this.hostAttrs = const [],
    this.ngxInit,
    this.debugInfo,
    List<Object>? animations,
    this.animatedSuperclass,
  }) : _animations = animations;

  final Type type;
  final String selector;

  /// Whether the component is injectable only locally (AngularDart's
  /// `Visibility.local`), also when it is created outside a template: see
  /// [NodeInjector.localDirectiveTokens].
  final bool localVisibility;

  /// Whether [other] creates a subtype of the component (see TestBed's
  /// `overrideComponent`).
  bool canBeReplacedBy(ComponentDef<Object?> other) => other is ComponentDef<C>;

  /// Creates a component from this definition (Angular's
  /// `ComponentFactory.create`), with the definition's own type argument:
  /// callers holding a `ComponentDef<Object?>` (routing, dynamic creation)
  /// cannot call `ComponentRef.create<Object?>`, which reads the function
  /// fields of the definition through `ComponentDef<Object?>`.
  ComponentRef<C> create({
    required Renderer renderer,
    required Object hostElement,
    required Injector parentInjector,
    View? parentView,
    List<List<Object>>? projectableNodes,
    ErrorHandler? errorHandler,
    ChangeDetectionScheduler? scheduler,
    bool deferView = false,
    Map<String, String>? attributes,
    NodeProviders? nodeProviders,
    void Function(ComponentRef<C> ref)? createRootView,
    void Function(NodeInjector injector)? registerDirectives,
    ElementStyling? styling,
  }) =>
      ComponentRef.create<C>(this,
          renderer: renderer,
          hostElement: hostElement,
          parentInjector: parentInjector,
          parentView: parentView,
          projectableNodes: projectableNodes,
          errorHandler: errorHandler,
          scheduler: scheduler,
          deferView: deferView,
          attributes: attributes,
          nodeProviders: nodeProviders,
          createRootView: createRootView,
          registerDirectives: registerDirectives,
          styling: styling);

  /// Registers the injectables reachable from this component's library
  /// (generated `ngxInit`). Called before the component is first created.
  final void Function()? ngxInit;

  /// Creates the instance. Runs in the component's injection context, so
  /// `inject()` works in field initializers and constructors.
  final C Function() factory;

  /// Creates the component's view.
  final ComponentView<C> Function(ComponentRef<C> ref) template;

  /// Unique component id (`c<hash>`, computed by the compiler like
  /// Angular's `getComponentId`), used for style scoping
  /// (`_ngcontent-<appId>-<id>`).
  @override
  final String id;

  /// Public input name → class property name.
  final Map<String, String> inputs;

  /// Public output name → class property name.
  final Map<String, String> outputs;

  /// Sets an input by public name (used by `ComponentRef.setInput`, routing
  /// and dynamic creation; templates set inputs directly with typed code).
  final void Function(C instance, String name, Object? value)? setInput;

  /// The `transform:` functions of `@Input` annotations, by public name: to
  /// apply to the values given to [setInput] (signal inputs apply their own).
  final Map<String, Object? Function(Object? value)> inputTransforms;

  /// Reads an input by public name (the value of a signal input).
  final Object? Function(C instance, String name)? readInput;
  final HostBindings<C> Function()? hostBindings;

  /// Reads an output by public name: an `OutputRef` or a `Stream`.
  final Object? Function(C instance, String name)? readOutput;

  /// The directives applied to the host element of the directive. Read when
  /// it is created outside a template: templates apply them statically.
  final List<HostDirectiveDef> hostDirectives;

  /// Creates content query [index] of an instance with the [collect]
  /// function generated by the declaring template, binding query signals to
  /// the declaring view (generated in the component's library, where its
  /// member types resolve).
  final Query<Object?> Function(int index, C instance, void Function(List<Object?> out) collect, View view)?
      createContentQuery;

  /// Refreshes decorator content query [index] and assigns its results.
  final void Function(int index, C instance, Query<Object?> query)? refreshContentQuery;
  final List<String> ngContentSelectors;

  /// The component styles, compiled for [encapsulation] (see
  /// [RendererType.styles]).
  @override
  final List<String> styles;

  /// URLs of the external runtime stylesheets of the component (compiled
  /// with `externalRuntimeStyles`, Angular's `ɵɵExternalStylesFeature`).
  final List<String> externalStyles;

  @override
  final ViewEncapsulation encapsulation;
  final bool onPush;
  final List<String> exportAs;
  final List<Object> Function()? providers;
  final List<Object> Function()? viewProviders;

  /// Static host attributes as name/value pairs.
  final List<String> hostAttrs;

  /// Legacy animation triggers (`@Component.animations`), or null when the
  /// component declares none.
  @override
  List<Object>? get animations => switch (animatedSuperclass?.animations) {
        null => _animations,
        final inherited => [...?_animations, ...inherited],
      };
  final List<Object>? _animations;

  /// The nearest superclass declaring animations, which the component
  /// inherits after its own (Angular's `ɵɵInheritDefinitionFeature`).
  final ComponentDef<Object?>? animatedSuperclass;

  /// This definition of a generic component creating instances with other
  /// type arguments: those of [factory] and [template] (from the type
  /// constructor generated for the component). An override of the definition
  /// (`TestBed.overrideComponent`) stays in place.
  ComponentDef<C> instantiated({
    required C Function() factory,
    required ComponentView<C> Function(ComponentRef<C> ref) template,
  }) {
    if (ngDevModeEnabled && debugDefinitionOverrides != null) {
      final override = debugOverriddenDef(this);
      if (!identical(override, this)) return override;
    }
    final definition = ComponentDef<C>(
      type: type,
      selector: selector,
      factory: factory,
      template: template,
      id: id,
      inputs: inputs,
      outputs: outputs,
      setInput: setInput,
      hostBindings: hostBindings,
      inputTransforms: inputTransforms,
      readInput: readInput,
      readOutput: readOutput,
      hostDirectives: hostDirectives,
      createContentQuery: createContentQuery,
      refreshContentQuery: refreshContentQuery,
      ngContentSelectors: ngContentSelectors,
      styles: styles,
      externalStyles: externalStyles,
      encapsulation: encapsulation,
      onPush: onPush,
      exportAs: exportAs,
      providers: providers,
      viewProviders: viewProviders,
      hostAttrs: hostAttrs,
      ngxInit: ngxInit,
      debugInfo: debugInfo,
      animations: _animations,
      animatedSuperclass: animatedSuperclass,
    );
    if (ngDevModeEnabled) _instantiatedFrom[definition] = this;
    return definition;
  }

  /// Port of `mergeWithExistingDefinition` (hot module replacement): the
  /// live instances keep their class, so a [replacement] for another class
  /// only brings what its view needs.
  ComponentDef<C> _replacedBy(ComponentDef<Object?> replacement) {
    final merged = _mergedWith(replacement);
    _updateOf[merged] = _updateOf[replacement];
    return merged;
  }

  ComponentDef<C> _mergedWith(ComponentDef<Object?> replacement) => replacement is ComponentDef<C>
      ? replacement
      : ComponentDef<C>(
          type: type,
          selector: selector,
          factory: factory,
          template: template,
          id: replacement.id,
          inputs: inputs,
          outputs: outputs,
          setInput: setInput,
          hostBindings: hostBindings,
          inputTransforms: inputTransforms,
          readInput: readInput,
          readOutput: readOutput,
          hostDirectives: hostDirectives,
          createContentQuery: createContentQuery,
          refreshContentQuery: refreshContentQuery,
          ngContentSelectors: replacement.ngContentSelectors,
          styles: replacement.styles,
          externalStyles: replacement.externalStyles,
          encapsulation: replacement.encapsulation,
          onPush: replacement.onPush,
          exportAs: exportAs,
          providers: providers,
          viewProviders: viewProviders,
          hostAttrs: hostAttrs,
          ngxInit: replacement.ngxInit,
          debugInfo: debugInfo,
          animations: replacement.animations,
        );

  /// Creates the view of [ref], whose class may be a subtype of [C].
  ComponentView<C> _createView(ComponentRef<Object?> ref) => template(ref as ComponentRef<C>);

  /// Dev-mode debug metadata (class name, source location, member
  /// accessors for DevTools). Only read by dev-mode code.
  final ClassDebugInfo? debugInfo;

  /// Port of `ɵɵExternalStylesFeature`'s `getExternalStyles`: the
  /// [externalStyles] URLs with the `ngcomp` search parameter (the
  /// encapsulation id) and the encapsulation mode, which servers use to
  /// encapsulate the stylesheets and track their usage.
  @override
  List<String>? getExternalStyles([String? encapsulationId]) {
    if (externalStyles.isEmpty) return null;
    final ngcomp = encapsulationId == null || encapsulationId.isEmpty ? '' : '=${Uri.encodeComponent(encapsulationId)}';
    return [for (final url in externalStyles) '$url?ngcomp$ngcomp&e=${encapsulation.code}'];
  }
}

/// Compiled definition of a directive (Angular's `ɵdir`).
class DirectiveDef<D> {
  const DirectiveDef({
    required this.type,
    required this.selector,
    required this.factory,
    this.inputs = const {},
    this.outputs = const {},
    this.setInput,
    this.hostBindings,
    this.inputTransforms = const {},
    this.readOutput,
    this.hostDirectives = const [],
    this.createContentQuery,
    this.refreshContentQuery,
    this.exportAs = const [],
    this.providers,
    this.debugInfo,
  });

  final Type type;
  final String selector;
  final D Function() factory;

  /// Whether [other] creates a subtype of the directive (see TestBed's
  /// `overrideDirective`).
  bool canBeReplacedBy(DirectiveDef<Object?> other) => other is DirectiveDef<D>;
  final Map<String, String> inputs;
  final Map<String, String> outputs;
  final void Function(D instance, String name, Object? value)? setInput;

  /// See [ComponentDef.inputTransforms].
  final Map<String, Object? Function(Object? value)> inputTransforms;
  final HostBindings<D> Function()? hostBindings;

  /// Reads an output by public name: an `OutputRef` or a `Stream`.
  final Object? Function(D instance, String name)? readOutput;

  /// The directives applied to the host element of the directive. Read when
  /// it is created outside a template: templates apply them statically.
  final List<HostDirectiveDef> hostDirectives;

  // [setInput] and [readOutput] called with the definition's own type
  // argument: callers hold a `DirectiveDef<Object?>`, through which these
  // functions cannot be read.
  void writeInput(Object? instance, String name, Object? value) => setInput!(instance as D, name, value);
  Object? outputOf(Object? instance, String name) => readOutput?.call(instance as D, name);
  DirectiveRef<D> addTo(View view, Object? instance, Object element, ElementStyling? styling,
          {required bool ofComponent}) =>
      ofComponent
          ? view.addHostDirectiveRef(instance as D, element, this, styling)
          : view.addDirectiveRef(instance as D, element, this, styling);

  /// See [ComponentDef.createContentQuery].
  final Query<Object?> Function(int index, D instance, void Function(List<Object?> out) collect, View view)?
      createContentQuery;

  /// See [ComponentDef.refreshContentQuery].
  final void Function(int index, D instance, Query<Object?> query)? refreshContentQuery;
  final List<String> exportAs;
  final List<Object> Function()? providers;

  /// Dev-mode debug metadata; see [ComponentDef.debugInfo].
  final ClassDebugInfo? debugInfo;
}

/// A directive applied by another one (Angular's `HostDirectiveDef`).
class HostDirectiveDef {
  const HostDirectiveDef(this.directive, {this.inputs = const {}, this.outputs = const {}});

  final DirectiveDef<Object?> directive;

  /// The exposed inputs: public name → exposed name.
  final Map<String, String> inputs;

  /// The exposed outputs: public name → exposed name.
  final Map<String, String> outputs;
}

/// A directive applied to a component created outside a template: one of its
/// host directives, or a directive given to `createComponent`.
final class DynamicDirective {
  /// [exposedInputs] and [exposedOutputs] map exposed names to public ones.
  /// They are null for a directive exposing everything.
  DynamicDirective(this.def, this.exposedInputs, this.exposedOutputs);

  final DirectiveDef<Object?> def;
  final Map<String, List<String>>? exposedInputs;
  final Map<String, List<String>>? exposedOutputs;
  late final DirectiveRef<Object?> ref;

  List<String> _names(String name, Map<String, List<String>>? exposed, Map<String, String> all) =>
      exposed == null ? [if (all.containsKey(name)) name] : exposed[name] ?? const [];

  bool hasInput(String name) => _names(name, exposedInputs, def.inputs).isNotEmpty;

  bool hasOutput(String name) => _names(name, exposedOutputs, def.outputs).isNotEmpty;

  /// Writes the input exposed as [name], if any, recording the change for
  /// `ngOnChanges`. Called untracked.
  bool writeInput(String name, Object? previous, Object? value) {
    final names = _names(name, exposedInputs, def.inputs);
    for (final public in names) {
      final transform = def.inputTransforms[public];
      final v = transform == null ? value : transform(value);
      def.writeInput(ref.instance, public, v);
      ref.recordChange(
          def.inputs[public]!, transform == null || identical(previous, unset) ? previous : transform(previous), v);
    }
    return names.isNotEmpty;
  }

  /// The outputs exposed as [name].
  Iterable<Object?> outputs(String name) =>
      _names(name, exposedOutputs, def.outputs).map((public) => def.outputOf(ref.instance, public));
}

/// Compiled definition of a pipe (Angular's `ɵpipe`).
class PipeDef<P> {
  const PipeDef({required this.type, required this.name, required this.factory, this.pure = true});
  final Type type;
  final String name;
  final P Function() factory;
  final bool pure;

  /// Whether [other] creates a subtype of the pipe (see TestBed's
  /// `overridePipe`).
  bool canBeReplacedBy(PipeDef<Object?> other) => other is PipeDef<P>;
}

/// Definitions replaced by others wherever they are used, in dev mode
/// (installed by TestBed's `overrideComponent`, `overrideDirective` and
/// `overridePipe`; Angular patches the definitions instead).
Map<Object, Object>? debugDefinitionOverrides;

/// The definition to use for [def]: its override, if any.
D debugOverriddenDef<D extends Object>(D def) {
  final overrides = debugDefinitionOverrides;
  return overrides == null ? def : (overrides[def] as D?) ?? def;
}

/// The definition that [def] overrides, if any.
Object? _debugOriginalDef(Object def) {
  final overrides = debugDefinitionOverrides;
  if (overrides == null) return null;
  for (final MapEntry(:key, :value) in overrides.entries) {
    if (identical(value, def)) return key;
  }
  return null;
}

/// The slots of [def] for the content projected into the component it
/// overrides, which templates distribute with the selectors of the latter.
List<List<Object>> _debugOverriddenSlots(ComponentDef<Object?> def, List<List<Object>> projectableNodes) {
  final original = _debugOriginalDef(def);
  if (original is! ComponentDef<Object?>) return projectableNodes;
  return _redistributedSlots(original.ngContentSelectors, def.ngContentSelectors, projectableNodes);
}

/// The content distributed into [projectableNodes] with [selectors], for a
/// template whose slots have the selectors [slots].
List<List<Object>> _redistributedSlots(
    List<String> selectors, List<String> slots, List<List<Object>> projectableNodes) {
  List<Object> nodesOf(int slot) {
    final selector = slots[slot];
    if (selector == '*' && slot != slots.lastIndexOf('*')) return const [];
    final index = selector == '*' ? selectors.lastIndexOf('*') : selectors.indexOf(selector);
    return index == -1 || index >= projectableNodes.length ? const [] : projectableNodes[index];
  }

  return [for (var i = 0; i < slots.length; i++) nodesOf(i)];
}

/// Base class of generated component views.
abstract class ComponentView<C> extends View {
  ComponentView(this.ref) : super(ref.componentRenderer, ref.parentView, checkAlways: !ref.def.onPush);

  final ComponentRef<C> ref;

  C get ctx => ref.instance;
  Object get hostElement => ref.hostElement;

  @override
  Object? get declarationComponent => ref.instance;
  Injector get injector => ref.injector;

  @override
  SanitizationEnvironment get sanitization => ref.sanitization;

  @override
  TracingService? get tracing => ref.tracing;

  @override
  ErrorHandler? get errorHandler => ref.errorHandler ?? super.errorHandler;

  @override
  ChangeDetectionScheduler? resolveScheduler() => ref.scheduler ?? super.resolveScheduler();

  @override
  List<Object> get rootItems => [hostElement];

  /// The items projected into slot [index] (native nodes or containers), or
  /// null when the slot is empty. Used for `<ng-content>` at the root of
  /// embedded views, where the projected nodes become root nodes.
  List<Object>? projectedNodes(int index) {
    final slots = ref.projectableNodes;
    if (slots == null || index >= slots.length) return null;
    final nodes = slots[index];
    if (nodes.isEmpty) return null;
    // The anchor of a container of the declaring view (a template or a
    // block of the projected content) stands for the container, whose views
    // move with it (Angular's `applyProjectionRecursive` walks projected
    // LContainers): views created while the slot was not projected yet are
    // attached when it is.
    final declaration = ref.parentView;
    if (declaration == null || declaration._containers == null) return nodes;
    return [for (final n in nodes) _projectedItem(declaration, n)];
  }

  /// Appends the nodes projected into slot [index] to [parent]
  /// (Angular's `ɵɵprojection`). Returns false if the slot is empty, so
  /// generated code can render `<ng-content>` fallback content.
  bool project(Object parent, int index, [Object? before]) {
    final nodes = projectedNodes(index);
    if (nodes == null) return false;
    // Hydration: the projected nodes are already in place.
    final hydration = renderer.hydration;
    if (hydration != null && hydration.projectNodes(this, nodes)) return true;
    for (final n in nodes) {
      insertProjectable(renderer, parent, n, before);
    }
    return true;
  }
}

/// The containers of the elements that are not root nodes of the view
/// declaring them, created by the first one.
Expando<ViewContainer>? _elementContainers;

void _addElementContainer(Object element, ViewContainer container) =>
    (_elementContainers ??= Expando('ngx-element-container'))[element] = container;

/// The container anchored after [item] when it is an element with a
/// `ViewContainerRef`: where the element is projected, or placed by the
/// translation of an i18n block, the container and its views go along.
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
ViewContainer? elementContainerOf(Object item) => _elementContainers?[item];

/// Inserts the native nodes of a projectable [item] into [parent], at the
/// end by default, with the container of the element.
void insertProjectable(Renderer renderer, Object parent, Object item, [Object? before]) {
  for (final native in collectNativeNodes(item)) {
    if (before == null) {
      // The renderer of views being hydrated keeps the appended nodes in place.
      renderer.appendChild(parent, native);
    } else {
      renderer.insertBefore(parent, native, before);
    }
  }
  final container = elementContainerOf(item);
  if (container != null) insertProjectable(renderer, parent, container, before);
}

/// Port of `collectNativeNodes`: expands a projectable item (a native node,
/// a [ViewContainer] or a [DynamicNodeGroup]) into native nodes in DOM order.
Iterable<Object> collectNativeNodes(Object item) sync* {
  if (item is ProjectedBranch) item = item.current;
  if (item is ViewContainer) {
    for (final v in item.views) {
      yield* viewNativeNodes(v);
    }
    yield item.anchor;
  } else if (item is DynamicNodeGroup) {
    yield* item.nativeNodes;
  } else {
    yield item;
  }
}

/// The native nodes of [view] in DOM order: its root nodes, where the
/// anchor of a container of the view (a block or a `ViewContainerRef` at
/// the root of an embedded view) brings the nodes of the container's views,
/// which precede it (Angular's `collectNativeNodes` walks root container
/// TNodes as LContainers).
Iterable<Object> viewNativeNodes(View view) sync* {
  for (final n in view.rootItems) {
    yield* collectNativeNodes(viewRootItem(view, n));
  }
}

// Allocation-free walks of the native nodes of a view, in the order of
// [viewNativeNodes], for the hot paths of view insertion and removal (the
// generators above allocate an iterator per level).

/// Inserts the native nodes of [view] into [parent] before [before], with
/// [renderer] (the `isMove` insertion of Angular's `addViewToDOM`).
void _insertViewNativeNodes(View view, Renderer renderer, Object parent, Object? before) {
  final roots = view.rootItems;
  final containers = view._containers;
  for (var i = 0; i < roots.length; i++) {
    final item = containers == null ? roots[i] : viewRootItem(view, roots[i]);
    _insertItemNativeNodes(item, renderer, parent, before);
  }
}

void _insertItemNativeNodes(Object item, Renderer renderer, Object parent, Object? before) {
  if (item is ProjectedBranch) item = item.current;
  if (item is ViewContainer) {
    final views = item.views;
    for (var i = 0; i < views.length; i++) {
      _insertViewNativeNodes(views[i], renderer, parent, before);
    }
    renderer.insertBefore(parent, item.anchor, before, true);
  } else if (item is DynamicNodeGroup) {
    for (final native in item.nativeNodes) {
      renderer.insertBefore(parent, native, before, true);
    }
  } else {
    renderer.insertBefore(parent, item, before, true);
  }
}

/// Removes the native nodes of [view] from the DOM (Angular's
/// `detachViewFromDOM`), once their leave animations are done.
void _detachFromDom(View view) {
  // The `afterRender` hooks run again: they may read the DOM.
  view.scheduler?.notify(NotificationSource.viewDetachedFromDom);
  final animations = viewNodeAnimations;
  if (animations != null) return animations.removeViewNodes(view);
  _removeViewNativeNodes(view, view.renderer);
}

/// Removes the native nodes of [view] from the DOM with [renderer].
void _removeViewNativeNodes(View view, Renderer renderer) {
  final roots = view.rootItems;
  final containers = view._containers;
  for (var i = 0; i < roots.length; i++) {
    final item = containers == null ? roots[i] : viewRootItem(view, roots[i]);
    _removeItemNativeNodes(item, renderer);
  }
}

void _removeItemNativeNodes(Object item, Renderer renderer) {
  if (item is ProjectedBranch) item = item.current;
  if (item is ViewContainer) {
    final views = item.views;
    for (var i = 0; i < views.length; i++) {
      _removeViewNativeNodes(views[i], renderer);
    }
    _removeNativeNode(item.anchor, renderer);
  } else if (item is DynamicNodeGroup) {
    for (final native in item.nativeNodes) {
      _removeNativeNode(native, renderer);
    }
  } else {
    _removeNativeNode(item, renderer);
  }
}

@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
// Angular's `nativeRemoveNode` passes no parent either.
void _removeNativeNode(Object native, Renderer renderer) => renderer.removeChild(null, native);

/// The first native node of [view] (in DOM order), or null when it has none.
Object? _firstViewNativeNode(View view) {
  final roots = view.rootItems;
  final containers = view._containers;
  for (var i = 0; i < roots.length; i++) {
    final item = containers == null ? roots[i] : viewRootItem(view, roots[i]);
    final first = _firstItemNativeNode(item);
    if (first != null) return first;
  }
  return null;
}

Object? _firstItemNativeNode(Object item) {
  if (item is ProjectedBranch) item = item.current;
  if (item is ViewContainer) {
    final views = item.views;
    for (var i = 0; i < views.length; i++) {
      final first = _firstViewNativeNode(views[i]);
      if (first != null) return first;
    }
    return item.anchor;
  }
  if (item is DynamicNodeGroup) return item.nativeNodes.firstOrNull;
  return item;
}

/// The root item [node] of [view] as a projectable item: the container of
/// [view] anchored at [node], if any, else [node].
Object viewRootItem(View view, Object node) {
  if (node is ProjectedBranch) return node.current;
  final containers = view._containers;
  if (containers == null || node is ViewContainer) return node;
  for (final c in containers) {
    if (identical(c.anchor, node)) return c;
  }
  return node;
}

/// The projectable item for [node], a node of the content declared by [view].
Object _projectedItem(View view, Object node) {
  final containers = view._containers;
  if (containers == null || node is ViewContainer) return node;
  for (final c in containers) {
    final anchors = c.branchAnchors;
    if (anchors == null) {
      if (identical(c.anchor, node)) return c;
    } else {
      for (final anchor in anchors) {
        if (identical(anchor, node)) return ProjectedBranch(c, node);
      }
    }
  }
  return node;
}

/// The [anchor] of a branch of [container] as a projectable item: the
/// branches may be projected into different slots, so the views go along
/// with it while its branch is the active one.
final class ProjectedBranch {
  ProjectedBranch(this.container, this.anchor);
  final ViewContainer container;
  final Object anchor;

  Object get current => identical(container.anchor, anchor) ? container : anchor;
}

/// The view whose template declares [item], a root item of [view]: another
/// one for projected content (Angular's `applyProjectionRecursive` goes on in
/// the parent of the component's LView).
View viewOfRootItem(View view, Object item) {
  if (view is! EmbeddedView || !view._hasRootProjection) return view;
  var owner = view as View;
  while (true) {
    View? cur = owner;
    while (cur is EmbeddedView) {
      cur = cur.declaration;
    }
    if (cur is! ComponentView<Object?>) return owner;
    final slots = cur.ref.projectableNodes;
    final declaration = cur.ref.parentView;
    if (slots == null || declaration == null) return owner;
    // A container of the declaring view is projected by its anchor.
    final node = item is ViewContainer ? item.anchor : item;
    if (!slots.any((slot) => slot.any((n) => identical(n, item) || identical(n, node)))) return owner;
    owner = declaration;
  }
}

/// A root or projected item whose native nodes change over time, such as an
/// i18n ICU expression (its active case followed by its anchor). Angular
/// collects them through `TNodeType.Icu` (`icuContainerIterate`).
abstract interface class DynamicNodeGroup {
  /// The current native nodes, in DOM order.
  Iterable<Object> get nativeNodes;
}

/// Port of Angular's `ComponentRef`.
class ComponentRef<C> with PostOrderHooks {
  ComponentRef._(this.def, this.renderer, this.componentRenderer, this.hostElement, this.parentView, this.injector,
      this.projectableNodes);

  /// Creates a component on [hostElement]. Runs [ComponentDef.factory] in the
  /// component's node injector.
  ///
  /// With [deferView] the component view is not created yet: generated
  /// parent views instantiate components at element start (so content
  /// children can inject them) and call [renderView] at element end, once
  /// the projectable nodes exist (Ivy creates component views after the
  /// parent's creation pass too).
  ///
  /// [createRootView] creates the [rootView] of a component created outside
  /// a template before its instance, so that effects created by the
  /// constructor belong to it (Angular's root LView exists before the
  /// component is instantiated).
  ///
  /// [factory] and [template] replace [ComponentDef.factory] and
  /// [ComponentDef.template]: generated views create a generic component,
  /// and its view, with the type arguments inferred from its bound inputs
  /// (its type constructor's result).
  static ComponentRef<C> create<C>(
    ComponentDef<C> def, {
    required Renderer renderer,
    required Object hostElement,
    required Injector parentInjector,
    View? parentView,
    List<List<Object>>? projectableNodes,
    ErrorHandler? errorHandler,
    ChangeDetectionScheduler? scheduler,
    bool deferView = false,
    Map<String, String>? attributes,
    NodeProviders? nodeProviders,
    void Function(ComponentRef<C> ref)? createRootView,
    C Function()? factory,
    ComponentView<C> Function(ComponentRef<C> ref)? template,
    void Function(NodeInjector injector)? registerDirectives,
    ElementStyling? styling,
  }) {
    if (ngDevModeEnabled && debugDefinitionOverrides != null) {
      final override = debugOverriddenDef(def);
      if (!identical(override, def)) {
        return override.create(
            renderer: renderer,
            hostElement: hostElement,
            parentInjector: parentInjector,
            parentView: parentView,
            projectableNodes: projectableNodes,
            errorHandler: errorHandler,
            scheduler: scheduler,
            deferView: deferView,
            attributes: attributes,
            nodeProviders: nodeProviders?.debugWithComponent(
                viewProviders: override.viewProviders?.call(), providers: override.providers?.call()),
            createRootView: createRootView,
            registerDirectives: registerDirectives,
          styling: styling);
      }
    }
    final tracing =
        parentView == null ? parentInjector.get<TracingService?>(TRACING_SERVICE, optional: true) : parentView.tracing;
    if (tracing != null) {
      return _createTraced(def,
          tracing: tracing,
          renderer: renderer,
          hostElement: hostElement,
          parentInjector: parentInjector,
          parentView: parentView,
          projectableNodes: projectableNodes,
          errorHandler: errorHandler,
          scheduler: scheduler,
          deferView: deferView,
          attributes: attributes,
          nodeProviders: nodeProviders,
          createRootView: createRootView,
          factory: factory,
          template: template,
          registerDirectives: registerDirectives,
          styling: styling);
    }
    return _create(def,
        tracing: null,
        renderer: renderer,
        hostElement: hostElement,
        parentInjector: parentInjector,
        parentView: parentView,
        projectableNodes: projectableNodes,
        errorHandler: errorHandler,
        scheduler: scheduler,
        deferView: deferView,
        attributes: attributes,
        nodeProviders: nodeProviders,
        createRootView: createRootView,
        factory: factory,
        template: template,
        registerDirectives: registerDirectives,
          styling: styling);
  }

  /// [_create] within [TracingService.componentCreate]. Apart from [create]
  /// so that components created without tracing allocate no closure context.
  static ComponentRef<C> _createTraced<C>(
    ComponentDef<C> def, {
    required TracingService tracing,
    required Renderer renderer,
    required Object hostElement,
    required Injector parentInjector,
    required View? parentView,
    required List<List<Object>>? projectableNodes,
    required ErrorHandler? errorHandler,
    required ChangeDetectionScheduler? scheduler,
    required bool deferView,
    required Map<String, String>? attributes,
    required NodeProviders? nodeProviders,
    required void Function(ComponentRef<C> ref)? createRootView,
    required C Function()? factory,
    required ComponentView<C> Function(ComponentRef<C> ref)? template,
    required void Function(NodeInjector injector)? registerDirectives,
    required ElementStyling? styling,
  }) =>
      tracing.componentCreate(
          '${def.type}',
          () => _create(def,
              tracing: tracing,
              renderer: renderer,
              hostElement: hostElement,
              parentInjector: parentInjector,
              parentView: parentView,
              projectableNodes: projectableNodes,
              errorHandler: errorHandler,
              scheduler: scheduler,
              deferView: deferView,
              attributes: attributes,
              nodeProviders: nodeProviders,
              createRootView: createRootView,
              factory: factory,
              template: template,
              registerDirectives: registerDirectives,
          styling: styling));

  static ComponentRef<C> _create<C>(
    ComponentDef<C> def, {
    required TracingService? tracing,
    required Renderer renderer,
    required Object hostElement,
    required Injector parentInjector,
    required View? parentView,
    required List<List<Object>>? projectableNodes,
    required ErrorHandler? errorHandler,
    required ChangeDetectionScheduler? scheduler,
    required bool deferView,
    required Map<String, String>? attributes,
    required NodeProviders? nodeProviders,
    required void Function(ComponentRef<C> ref)? createRootView,
    required C Function()? factory,
    required ComponentView<C> Function(ComponentRef<C> ref)? template,
    required void Function(NodeInjector injector)? registerDirectives,
    required ElementStyling? styling,
  }) {
    ComponentDef<Object?> original = def;
    ComponentDef<Object?>? replacement;
    if (ngDevModeEnabled && _replacedDefinitions != null) {
      original = _instantiatedFrom[def] ?? def;
      replacement = _replacedDefinitions![original]?.last.definition;
      if (replacement != null) def = def._replacedBy(replacement);
    }
    def.ngxInit?.call();
    if (ngDevModeEnabled) checkComponentIdCollision(def);
    for (var i = 0; i + 1 < def.hostAttrs.length; i += 2) {
      renderer.setAttribute(hostElement, def.hostAttrs[i], def.hostAttrs[i + 1]);
    }
    // Components created outside a template (Angular's
    // `ComponentFactory.create`) register the style host of their element.
    if (parentView == null) renderer.addStyleHost(hostElement);
    // The renderer of the component's view applies its encapsulation (host
    // attribute, styles usage, shadow root).
    final componentRenderer = renderer.createRenderer(hostElement, def);
    // [nodeProviders] (generated for hosts with directives declaring
    // providers) includes the component's own providers: the component and
    // the directives of the host element share the element's injector.
    final injector = NodeInjector(parentInjector, hostElement,
        providers: nodeProviders ?? componentNodeProviders(def), renderer: componentRenderer, view: parentView)
      ..attributes = attributes;
    final ref = ComponentRef<C>._(def, renderer, componentRenderer, hostElement, parentView, injector, projectableNodes)
      ..errorHandler = errorHandler
      ..scheduler = scheduler
      // Resolved once per root component from the parent injector (Angular:
      // `rootViewInjector.get(Sanitizer)` in ComponentFactory.create).
      ..sanitization = parentView?.sanitization ?? SanitizationEnvironment.fromInjector(parentInjector)
      ..tracing = tracing;
    ref._factory = factory ?? def.factory;
    injector.componentRef = ref;
    // The view exists before the instance (Ivy creates the component's LView
    // first), so constructors can inject ChangeDetectorRef / DestroyRef.
    if (replacement == null) {
      ref.componentView = (template ?? def.template)(ref);
    } else {
      _declaredSlots[ref] = (_selectorsSeenBy(parentView, original), null);
      ref.componentView = replacement._createView(ref);
    }
    createRootView?.call(ref);
    renderer.hydration?.componentCreated(ref);
    // The other directives of the host element can be injected by the
    // component: they are created on demand (Angular's `getNodeInjectable`).
    // The component's host directives are created here, before it, and can
    // inject it the same way.
    registerDirectives?.call(injector);
    if (def.localVisibility) injector.localDirectiveTokens ??= {def.type};
    ref._ensureInstance();
    ref.rootView
      ?..addProviderHooks(injector)
      .._addPostOrderHooks(ref);
    if (ngDevModeEnabled) debug.debugRegisterComponent(ref);
    final hb = def.hostBindings;
    if (hb != null) {
      ref._hostBindings = View._hostBindings(hb, styling, ref.componentView.renderer)!
        .._create(ref.instance, hostElement, ref.componentView);
      if (ngDevModeEnabled) {
        final cleanups = ref.componentView._cleanup?.length ?? 0;
        if (cleanups > 0) _hostCleanups[ref] = cleanups;
      }
    }
    if (!deferView) ref.renderView(projectableNodes);
    return ref;
  }

  /// Creates [instance], unless a directive of the host element injecting it
  /// already did.
  C _ensureInstance() {
    final factory = _factory;
    if (factory == null) {
      if (_creatingInstance) throw CyclicDependencyError(def.type);
      return instance;
    }
    _factory = null;
    _creatingInstance = true;
    // The component sees its own view providers.
    final previousInclude = _includeViewProviders;
    _includeViewProviders = true;
    try {
      if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) {
        instance = di_profiler.debugCreateInstance(
            injector, def.type, () => runInInjectionContext(injector, factory));
      } else {
        instance = runInInjectionContext(injector, factory);
      }
    } on CyclicDependencyError catch (e) {
      throw _cyclicDependencyOf(def.type, e);
    } finally {
      _includeViewProviders = previousInclude;
    }
    _creatingInstance = false;
    return instance;
  }

  /// The factory of [instance] until it is called.
  C Function()? _factory;
  bool _creatingInstance = false;

  /// Runs the creation pass of the component view.
  void renderView([List<List<Object>>? projectableNodes]) {
    if (projectableNodes != null) this.projectableNodes = projectableNodes;
    if (ngDevModeEnabled && debugDefinitionOverrides != null) {
      final nodes = this.projectableNodes;
      if (nodes != null) this.projectableNodes = _debugOverriddenSlots(def, nodes);
    }
    if (ngDevModeEnabled && _replacedDefinitions != null) {
      final declared = _declaredSlots[this];
      final nodes = declared?.$2 ?? this.projectableNodes;
      if (declared != null && nodes != null) {
        _declaredSlots[this] = (declared.$1, nodes);
        this.projectableNodes = _redistributedSlots(declared.$1, def.ngContentSelectors, nodes);
      }
    }
    // `runInInjectionContext(injector, componentView.create)`, without the
    // tear-off.
    final previous = setCurrentInjector(injector);
    try {
      componentView.create();
    } finally {
      setCurrentInjector(previous);
    }
  }

  /// The definition of the component. Like [componentRenderer] and
  /// [componentView], only hot module replacement changes it.
  ComponentDef<C> def;

  /// The renderer of the view hosting the component's element.
  final Renderer renderer;

  /// The renderer of the component's view (`renderer.createRenderer`).
  Renderer componentRenderer;
  final Object hostElement;
  final View? parentView;
  final NodeInjector injector;
  List<List<Object>>? projectableNodes;
  ErrorHandler? errorHandler;
  ChangeDetectionScheduler? scheduler;
  late final SanitizationEnvironment sanitization;

  /// The tracing service of the application, if any.
  TracingService? tracing;

  /// Position among the containers and components of the view it belongs to.
  int _childOrder = 0;

  // Both are assigned by [create] before generated code can read them (the
  // `ctx` of every binding and listener): dart2js omits their late checks.
  @pragma('dart2js:late:trust')
  late final C instance;
  @pragma('dart2js:late:trust')
  late ComponentView<Object?> componentView;

  /// The view to attach to an `ApplicationRef` or to insert in a container
  /// (Angular's `ComponentRef.hostView`): the [rootView] of a component
  /// created outside a template, which runs its bindings.
  View get hostView => rootView ?? componentView;

  /// The view hosting the component's host element when the component was
  /// created outside a template (bootstrap, `createComponent`): Angular's
  /// root LView. Checking it runs the component's lifecycle hooks and host
  /// bindings around the check of [componentView].
  View? rootView;
  HostBindings<C>? _hostBindings;

  Map<String, SimpleChange>? _pendingChanges;

  /// Whether `ngOnChanges` was called: its first call has the first changes,
  /// even when it comes after the initialization.
  bool _changesDelivered = false;

  /// Whether an input changed since `ngAfterChanges` (AngularDart).
  bool _afterChanges = false;
  bool _initialized = false;

  ElementRef<Object> get location => ElementRef(hostElement);
  ChangeDetectorRef get changeDetectorRef => hostView;
  Type get componentType => def.type;

  /// Sets an input by its public name and marks the view for check.
  ///
  /// Port of `ComponentRef.setInput`: setting the same value again
  /// (`Object.is`) does nothing; an unknown input is reported in dev mode
  /// (NG0303) and ignored.
  void setInput(String name, Object? value) => setInputIfChanged(name, value);

  /// [setInput], telling whether the input was set.
  bool setInputIfChanged(String name, Object? value) {
    final previous = _previousInputValues;
    if (previous != null && previous.containsKey(name) && looseIdentical(previous[name], value)) return false;
    final dynamicDirectives = this.dynamicDirectives;
    if (ngDevModeEnabled && hasInputBindings) {
      throw StateError('NG0317: Cannot call `setInput` on a component that is using the `inputBinding` or '
          '`twoWayBinding` functions.');
    }
    final isInput = def.inputs.containsKey(name);
    if (!isInput && !(dynamicDirectives?.any((d) => d.hasInput(name)) ?? false)) {
      if (ngDevModeEnabled) {
        consoleError("NG0303: Can't set value of the '$name' input on the '${def.type}' component. "
            "Make sure that the '$name' property is declared as an input using the input() or model() "
            'function or the @Input() decorator.');
      }
      return false;
    }
    final values = _previousInputValues ??= {};
    final prev = values.containsKey(name) ? values[name] : unset;
    values[name] = value;
    final prevConsumer = setActiveConsumer(null);
    try {
      if (dynamicDirectives != null) {
        for (final d in dynamicDirectives) {
          d.writeInput(name, prev, value);
        }
      }
      if (isInput) writeBoundInput(name, prev, value);
    } finally {
      setActiveConsumer(prevConsumer);
    }
    markViewDirty(componentView, NotificationSource.setInput);
    return true;
  }

  /// Writes input [name] if the component has it, for [setInput] or a
  /// binding created by `createComponent`. Called untracked.
  void writeBoundInput(String name, Object? previous, Object? value) {
    final property = def.inputs[name];
    if (property == null) return;
    final transform = def.inputTransforms[name];
    if (transform != null) {
      if (!identical(previous, unset)) previous = transform(previous);
      value = transform(value);
    }
    def.setInput!(instance, name, value);
    // Like the NgOnChangesFeature input setters: a SimpleChange for the next
    // ngOnChanges, keyed by the declared property name.
    recordChange(property, previous, value);
  }

  /// The value of the input with the public name [name]; null for an unknown
  /// input and one that only has a setter.
  Object? readInput(String name) => def.readInput?.call(instance, name);

  /// The output with the public name [name], or null.
  Object? readOutput(String name) => def.readOutput?.call(instance, name);

  Map<String, Object?>? _previousInputValues;

  /// The directives applied to the host element of a component created
  /// outside a template, in application order (see `dynamic_component.dart`).
  List<DynamicDirective>? dynamicDirectives;

  /// Whether inputs of the component are bound by `createComponent` bindings
  /// (they cannot be set with [setInput] then).
  bool hasInputBindings = false;

  /// Called by generated code after a template input binding of this
  /// component changed (Angular's `markDirtyIfOnPush`): the parent is being
  /// refreshed, so only the child view is flagged.
  @pragma('vm:prefer-inline')
  void markInputChanged() {
    componentView._flags |= ViewFlags.dirty;
  }

  void recordChange(String propertyName, Object? previous, Object? current) {
    final i = instance;
    if (i is AfterChangesHook) _afterChanges = true;
    if (i is! OnChanges) return;
    final changes = _pendingChanges ??= {};
    final existing = changes[propertyName];
    changes[propertyName] = SimpleChange(
      existing != null ? existing.previousValue : (identical(previous, unset) ? null : previous),
      current,
      !_changesDelivered,
    );
  }

  /// Pre-order hooks; see [DirectiveRef.ngDoCheckHooks].
  void ngDoCheckHooks() {
    if (ngDevModeEnabled && _checkNoChangesMode) return;
    final i = instance;
    final changes = _pendingChanges;
    if ((changes == null || i is! OnChanges) && !_afterChanges && _initialized && i is! DoCheck) return;
    // Lifecycle hooks never track signals (Angular's callHookInternal).
    final prev = setActiveConsumer(null);
    try {
      if (changes != null && i is OnChanges) {
        _pendingChanges = null;
        _changesDelivered = true;
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngOnChanges', () => i.ngOnChanges(changes));
        } else {
          i.ngOnChanges(changes);
        }
      }
      if (_afterChanges) {
        _afterChanges = false;
        if (i is AfterChangesHook) {
          if (ngDevModeEnabled && profilerEnabled) {
            _profileHook(i, 'ngAfterChanges', i.ngAfterChanges);
          } else {
            i.ngAfterChanges();
          }
        }
      }
      if (!_initialized) {
        _initialized = true;
        if (i is OnInit) {
          if (ngDevModeEnabled && profilerEnabled) {
            _profileHook(i, 'ngOnInit', i.ngOnInit);
          } else {
            i.ngOnInit();
          }
        }
      }
      if (i is DoCheck) {
        if (ngDevModeEnabled && profilerEnabled) {
          _profileHook(i, 'ngDoCheck', i.ngDoCheck);
        } else {
          i.ngDoCheck();
        }
      }
    } finally {
      setActiveConsumer(prev);
    }
  }

  void updateHostBindings() {
    final hb = _hostBindings;
    if (hb == null) return;
    if (ngDevModeEnabled && profilerEnabled) {
      _profileHostBindings(instance, () => hb.update(instance, hostElement, componentView));
    } else {
      hb.update(instance, hostElement, componentView);
    }
  }

  /// Port of `ComponentRef.onDestroy`.
  void onDestroy(void Function() callback) => hostView.onDestroy(callback);

  /// Port of `recreateLView`: replaces the component's view by one created
  /// from [replacement].
  void _recreateView(ComponentDef<Object?> replacement) {
    final previousConsumer = setActiveConsumer(null);
    try {
      final old = componentView;
      _declaredSlots[this] ??= (def.ngContentSelectors, projectableNodes);
      // The listeners of the host bindings are kept.
      final hostCleanups = _hostCleanups[this] ?? 0;
      final kept = hostCleanups == 0 ? null : old._cleanup!.sublist(0, hostCleanups);
      if (kept != null) old._cleanup!.removeRange(0, hostCleanups);
      old.destroyInternal();
      componentRenderer.destroy();
      // The nodes of the view; those projected into it belong to the
      // declaring view, and are inserted again by the new one.
      renderer.clearChildren(hostElement);
      renderer.componentReplaced(hostElement, def.id);

      def = def._replacedBy(replacement);
      def.ngxInit?.call();
      componentRenderer = renderer.createRenderer(hostElement, def);
      injector.renderer = componentRenderer;
      final view = componentView = replacement._createView(this);
      _replacedViews![old] = view;
      view
        ..parentView = old.parentView
        .._cleanup = kept
        ..onError = old.onError
        ..animationData = old.animationData;
      renderView();
      view.detectChanges();
    } finally {
      setActiveConsumer(previousConsumer);
    }
  }

  bool _destroyed = false;

  @override
  void destroy() {
    if (_destroyed) return;
    // Like Angular's RootViewRef.destroy: the root view leaves its
    // container (or the application) with the component. It destroys the
    // component before running the destroy callbacks.
    final root = rootView;
    if (root != null && !root.destroyed) {
      root.destroy();
      if (_destroyed) return;
    }
    _destroyed = true;
    componentView.destroyInternal();
    final i = instance;
    if (i is OnDestroy) {
      if (ngDevModeEnabled && profilerEnabled) {
        _profileHook(i, 'ngOnDestroy', i.ngOnDestroy);
      } else {
        i.ngOnDestroy();
      }
    }
    // Component views destroy their renderer (Angular's `cleanUpView`):
    // releases the component's styles.
    componentRenderer.destroy();
    injector.destroy();
  }
}

// ---------------------------------------------------------------------------
// Hot module replacement
// ---------------------------------------------------------------------------

/// The definitions replaced by [replaceMetadata], in dev mode, with all their
/// replacements: the components created from now on use the last one.
Map<ComponentDef<Object?>, List<({int update, ComponentDef<Object?> definition})>>? _replacedDefinitions;

/// The definitions that those made by [ComponentDef.instantiated] come from:
/// the ones that an update replaces.
final Expando<ComponentDef<Object?>> _instantiatedFrom = Expando('ngx-instantiated-from');

/// The number of calls of [replaceAllMetadata], and the one that brought each
/// replacement: the templates of an update are compiled with the definitions
/// of the same one.
int _updates = 0;
final Expando<int> _updateOf = Expando('ngx-update');

/// The `<ng-content>` selectors of the component [declared] that the template
/// [view] belongs to was compiled with: those of its definition when that
/// template was.
List<String> _selectorsSeenBy(View? view, ComponentDef<Object?> declared) {
  while (view != null && view is! ComponentView) {
    view = view.parentView;
  }
  final update = view is ComponentView ? _updateOf[view.ref.def] ?? 0 : 0;
  var selectors = declared.ngContentSelectors;
  for (final replacement in _replacedDefinitions![declared]!) {
    if (replacement.update <= update) selectors = replacement.definition.ngContentSelectors;
  }
  return selectors;
}

/// The views that took the place of those destroyed by [replaceMetadata]:
/// the `ChangeDetectorRef` a component injected and its host listeners hold
/// on to the first one.
Expando<View>? _replacedViews;

View _currentView(View view) {
  final replaced = _replacedViews!;
  while (true) {
    final next = replaced[view];
    if (next == null) return view;
    view = next;
  }
}

/// The selectors with which the content of a component with a replaced
/// definition was distributed, and the result.
final Expando<(List<String>, List<List<Object>>?)> _declaredSlots = Expando('ngx-declared-slots');

/// How many of the first cleanups of a component's view belong to its host
/// bindings, which outlive the view.
final Expando<int> _hostCleanups = Expando('ngx-host-cleanups');

/// Forgets the replaced definitions (TestBed).
void resetReplacedMetadata() {
  _replacedDefinitions = null;
  _replacedViews = null;
}

/// Port of `ɵɵreplaceMetadata` (hot module replacement, dev mode only):
/// replaces the definition [current] of a component by [replacement] and
/// recreates the views of its live instances in place. The instances, their
/// host elements, host bindings and directives, and everything outside of
/// their views are kept.
///
/// [replacement] is usually the definition of the same class after its code
/// was reloaded.
///
/// The content projected into the component is distributed by the templates
/// using it, compiled with the `<ng-content>` selectors of [current]: those
/// templates have to be replaced too, in the same update
/// ([replaceAllMetadata]), when the selectors change.
///
/// Returns false, having changed nothing, when an instance cannot be
/// updated in place, because its shadow root cannot be removed from its
/// host element: the page has to be reloaded. (Angular replaces the host
/// element, which the view declaring it refers to here.)
bool replaceMetadata(ComponentDef<Object?> current, ComponentDef<Object?> replacement) =>
    replaceAllMetadata([(current, replacement)]);

/// [replaceMetadata] of several components at once, each with its
/// replacement: an update of the application, whose templates were compiled
/// together.
bool replaceAllMetadata(List<(ComponentDef<Object?> current, ComponentDef<Object?> replacement)> replacements) {
  if (!ngDevModeEnabled) return false;
  final byType = {for (final (current, replacement) in replacements) current.type: replacement};
  // Parents come before the components in their views.
  final refs = [
    for (final ref in debug.debugLiveComponents)
      if (byType.containsKey(ref.def.type)) ref,
  ];
  for (final ref in refs) {
    if (_usesShadowDom(ref.def) && !_usesShadowDom(byType[ref.def.type]!)) return false;
  }
  _updates++;
  final replaced = _replacedDefinitions ??= Map.identity();
  for (final (current, replacement) in replacements) {
    _updateOf[replacement] = _updates;
    (replaced[current] ??= []).add((update: _updates, definition: replacement));
  }
  _replacedViews ??= Expando('ngx-replaced-views');
  for (final ref in refs) {
    // The instances in the view of another one are gone with it.
    if (ref._destroyed || ref.componentView.destroyed) continue;
    final replacement = byType[ref.def.type]!;
    final zone = ref.injector.get<NgZone?>(NgZone, optional: true);
    if (zone == null) {
      ref._recreateView(replacement);
    } else {
      zone.run(() => ref._recreateView(replacement));
    }
  }
  return true;
}

bool _usesShadowDom(ComponentDef<Object?> def) =>
    def.encapsulation == ViewEncapsulation.shadowDom ||
    def.encapsulation == ViewEncapsulation.experimentalIsolatedShadowDom;

// ---------------------------------------------------------------------------
// Node injector
// ---------------------------------------------------------------------------

/// Element-level injector (Angular's `NodeInjector`): resolves framework
/// tokens of the element, the providers declared by its component and
/// directives ([NodeProviders]), its directive instances, then delegates to
/// its parent.
///
/// Port of the element-injector lookup of render3/di.ts
/// (`lookupTokenUsingNodeInjector`, `searchTokensOnInjector`,
/// `locateDirectiveOrProvider`, `getNodeInjectable`) with Angular's
/// visibility rules:
///  * `viewProviders` of a component are visible to the component itself, to
///    its view providers and to lookups coming from the component's view; not
///    to the other directives of the host element nor to content children;
///  * `host: true` lookups stop at the host element of the component view the
///    lookup starts in, where only the view providers and the component are
///    visible, and never reach the environment injector;
///  * providers of the element are resolved in the element's injection
///    context, so `ExistingProvider(NG_VALUE_ACCESSOR, DefaultValueAccessor,
///    multi: true)` resolves the directive instance of the same element.
class NodeInjector extends Injector {
  NodeInjector(this.parent, this.element, {NodeProviders? providers, required this.renderer, this.view})
      : _providers = providers == null || providers.isEmpty ? null : providers {
    if (ngDevModeEnabled) {
      debug.debugRegisterNodeInjector(this);
      final p = _providers;
      if (p != null && di_profiler.injectorProfilerEnabled) _debugProvidersConfigured(p);
    }
  }

  final Injector parent;
  final Object element;

  /// The renderer of the component of the element, or else of its view.
  Renderer renderer;

  /// The view declaring the element (provides the DestroyRef of its
  /// component and directives, and the ChangeDetectorRef of the latter:
  /// components get their own view).
  final View? view;
  ComponentRef<Object?>? componentRef;

  /// The providers of the element's component and directives.
  final NodeProviders? _providers;

  /// The tokens of the providers and view providers declared by the
  /// directives of the element (for `DebugNode.providerTokens`).
  List<Object> get debugProviderTokens => _providers?.tokens ?? const [];

  /// Instances of [_providers], created on first injection (Angular keeps
  /// `NodeInjectorFactory`s in the LView until then).
  List<Object?>? _providerValues;

  /// Provider instances whose `ngOnDestroy` runs on [destroy], in the order
  /// of their slots in [_providers].
  List<(int, OnDestroy)>? _providerDestroyables;

  void _addDestroyable(int index, OnDestroy instance) {
    final destroyables = _providerDestroyables ??= [];
    var at = destroyables.length;
    while (at > 0 && destroyables[at - 1].$1 > index) {
      at--;
    }
    destroyables.insert(at, (index, instance));
  }

  /// Directive instances on this element, by type (filled by generated code).
  Map<Object, Object?>? _directives;

  /// The classes of the directives (and component) of this element that are
  /// injectable only "locally" (AngularDart's `Visibility.local`, set by the
  /// code generated for AngularDart directives): by the directives of the
  /// template declaring the element, not by lookups coming from other
  /// templates (a component view, a dynamically created component) nor by
  /// lookups through an `Injector` object (see [dynamicInjectorLookup]).
  Set<Object>? localDirectiveTokens;

  /// The template of an `<ng-template>` (or structural directive host).
  TemplateRef<Object?>? templateRef;

  /// Container anchored at this node: set by generated code for templates,
  /// created on demand for elements (see [View.createElementContainer]).
  ViewContainer? viewContainer;
  ViewContainerRef? _viewContainerRef;

  /// The node injector of the host element of the component view declaring
  /// this element (Angular's `lView[DECLARATION_COMPONENT_VIEW][T_HOST]`),
  /// or null for elements outside any component view.
  late final NodeInjector? _declarationHost = _computeDeclarationHost();

  NodeInjector? _computeDeclarationHost() {
    var v = view;
    while (v is EmbeddedView<View>) {
      v = v.declaration;
    }
    return v is ComponentView<Object?> ? v.ref.injector : null;
  }

  ViewContainerRef? _containerRef() {
    final existing = _viewContainerRef;
    if (existing != null) return existing;
    var c = viewContainer;
    if (c == null) {
      // The host element of a component created outside a template belongs
      // to the component's root view.
      final v = componentRef?.rootView ?? view;
      if (v == null) return null;
      c = viewContainer = v.createElementContainer(element);
    }
    return _viewContainerRef = ViewContainerRef(c, this);
  }

  void registerDirective(Object token, Object? instance) {
    (_directives ??= {})[token] = instance;
    if (ngDevModeEnabled) debug.debugRegisterDirectiveInstance(this, token, instance);
  }

  /// Dev-mode introspection: the directive instances created on this element
  /// (the component, if any, is [componentRef]).
  Iterable<Object?> get debugDirectiveInstances => _directives?.values ?? const [];

  /// Dev-mode introspection: the providers declared by the component and
  /// directives of this element.
  NodeProviders? get debugProviders => _providers;

  /// Directive factories not instantiated yet. Directives of an element are
  /// created on first request, so they can inject each other regardless of
  /// matching order (Angular's `getNodeInjectable`).
  Map<Object, Object? Function()>? _factories;
  Set<Object>? _resolving;

  /// [def] is used in dev mode only: by the debug utilities
  /// (`getDirectiveMetadata`) and for TestBed's `overrideDirective`.
  void registerDirectiveFactory(Object token, Object? Function() factory, [DirectiveDef<Object?>? def]) {
    if (ngDevModeEnabled && def != null && debugDefinitionOverrides != null) {
      final override = debugOverriddenDef(def);
      if (!identical(override, def)) {
        def = override;
        factory = override.factory;
      }
    }
    (_factories ??= {})[token] = factory;
    if (ngDevModeEnabled && def != null) debug.debugRegisterDirectiveDef(token, def);
  }

  /// Registers the factory of [def] for [token] (its type) and creates the
  /// directive: [registerDirectiveFactory] then [directive], for the only
  /// directive of an element.
  D createDirective<D>(Object token, DirectiveDef<D> def) {
    registerDirectiveFactory(token, def.factory, def);
    return directive<D>(token);
  }

  /// [directive] typed by [factory], the factory registered for [token]
  /// (a generic directive's type constructor result): generated views keep
  /// the instance with its inferred type arguments.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  T typedDirective<T>(Object token, T Function() factory) => directive<T>(token);

  /// Returns the directive registered for [token], instantiating it in this
  /// injector's context if needed.
  T directive<T>(Object token) {
    final dirs = _directives;
    if (dirs != null && dirs.containsKey(token)) return dirs[token] as T;
    final v = _instantiate(token, _sentinel);
    if (identical(v, _sentinel)) {
      throw StateError('NG0201: No directive for $token on this element.');
    }
    return v as T;
  }

  Object? _instantiate(Object token, Object? notFound) {
    final factory = _factories?[token];
    if (factory == null) return notFound;
    final resolving = _resolving ??= {};
    if (!resolving.add(token)) {
      throw CyclicDependencyError(token);
    }
    // Directives do not see the view providers of their host component
    // (`NodeInjectorFactory.canSeeViewProviders` is false for directives).
    final previousInclude = _includeViewProviders;
    _includeViewProviders = false;
    try {
      final Object? instance;
      if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) {
        instance = di_profiler.debugCreateInstance(this, token, () => runInInjectionContext(this, factory));
      } else {
        instance = runInInjectionContext(this, factory);
      }
      _factories!.remove(token);
      (_directives ??= {})[token] = instance;
      if (ngDevModeEnabled) debug.debugRegisterDirectiveInstance(this, token, instance);
      return instance;
    } on CyclicDependencyError catch (e) {
      throw _cyclicDependencyOf(token, e);
    } finally {
      _includeViewProviders = previousInclude;
      resolving.remove(token);
    }
  }

  /// Port of `getNodeInjectable` for the provider slot [index]: returns the
  /// instance, creating it in this element's injection context on first use.
  Object? _provider(int index) {
    final values = _providerValues ??= List<Object?>.filled(_providers!.length, _notCreated);
    final existing = values[index];
    if (!identical(existing, _notCreated)) {
      if (identical(existing, _creating)) {
        throw CyclicDependencyError(_providers!.tokens[index]);
      }
      return existing;
    }
    values[index] = _creating;
    final record = _providers!.records[index];
    final previousInclude = _includeViewProviders;
    _includeViewProviders = record.isViewProvider;
    // Factories never run in a reactive context (`getNodeInjectable`).
    final previousConsumer = setActiveConsumer(null);
    final previousInjector = setCurrentInjector(this);
    try {
      final Object? value;
      if (ngDevModeEnabled && di_profiler.injectorProfilerEnabled) {
        value = di_profiler.debugCreateInstance(
            this, _providers.tokens[index], () => _createProvider(record, index));
      } else {
        value = _createProvider(record, index);
      }
      values[index] = value;
      return value;
    } catch (e) {
      values[index] = _notCreated;
      if (e is CyclicDependencyError) throw _cyclicDependencyOf(_providers.tokens[index], e);
      rethrow;
    } finally {
      setCurrentInjector(previousInjector);
      setActiveConsumer(previousConsumer);
      _includeViewProviders = previousInclude;
    }
  }

  Object? _createProvider(NodeProviderRecord record, int index) {
    if (ngDevModeEnabled) {
      // TestBed's `overrideProvider` (Angular patches the provider lists of
      // the definitions; the provider tables here are shared by every
      // instance of a template, so the override applies on creation).
      final override = debugProviderOverrides?[_providers!.tokens[index]];
      if (override != null) {
        final value = providerFactory(override)();
        if (override is ClassProvider && value is OnDestroy) _addDestroyable(index, value);
        return override.multi ? <Object?>[value] : value;
      }
    }
    final multi = record.multi;
    if (multi == null) {
      final value = record.factory!();
      if (record.destroyHook && value is OnDestroy) _addDestroyable(index, value);
      return value;
    }
    final result = <Object?>[];
    final linked = record.providerIndex;
    if (record.isViewProvider && linked >= 0) {
      // Port of `multiViewProvidersFactoryResolver`: the component's
      // providers, the view providers, then the other directives' providers.
      final providers = _provider(linked) as List<Object?>;
      final componentCount = _providers!.records[linked].componentProviders;
      result.addAll(providers.take(componentCount));
      _createMulti(record, index, result);
      result.addAll(providers.skip(componentCount));
    } else {
      _createMulti(record, index, result);
    }
    return result;
  }

  void _createMulti(NodeProviderRecord record, int index, List<Object?> result) {
    final factories = record.multi!;
    final hooks = record.multiDestroyHooks!;
    for (var i = 0; i < factories.length; i++) {
      final value = factories[i]();
      if (hooks[i] && value is OnDestroy) _addDestroyable(index, value);
      result.add(value);
    }
  }

  void _debugProvidersConfigured(NodeProviders providers) {
    for (final (provider, isViewProvider) in providers.declared) {
      di_profiler.runInInjectorProfilerContext<void>(
          this, null, () => di_profiler.emitProviderConfiguredEvent(provider, isViewProvider: isViewProvider));
    }
  }

  @override
  Object? getOrNotFound(Object token, Object? notFound,
          {bool self = false, bool skipSelf = false, bool host = false}) =>
      token is HostElementToken
          ? _hostElementValue(token) ?? notFound
          : _lookupFromElement(this, token, notFound, self: self, skipSelf: skipSelf, host: host);

  @override
  Error notFoundError(Object token, {bool self = false, bool host = false}) =>
      _elementNotFoundError(this, token, self: self, host: host);

  @override
  String? get debugSource => parent.debugSource;

  /// The value of [token], which is about this element, whatever the options
  /// of the lookup are. Null when it has none.
  String? _hostElementValue(HostElementToken token) {
    if (token is HostAttributeToken) return attributes?[token.attributeName];
    final name = get<DomAdapter>(DomAdapter).nodeName(element);
    if (name.startsWith('#')) return null;
    // HTML elements have upper case names in browsers.
    return name == name.toUpperCase() ? name.toLowerCase() : name;
  }

  /// Resolves [token] on this element only (Angular's
  /// `searchTokensOnInjector` for one TNode).
  ///
  /// [canSeeViewProviders]: whether the component's `viewProviders` are
  /// visible. [hostOnly]: the `@Host` special case, on the host element of
  /// the component view where the lookup started: only the view providers
  /// and the component are visible.
  ///
  /// [hideLocal]: the [localDirectiveTokens] are not visible.
  Object? _resolveLocal(Object token, Object? notFound,
      {required bool canSeeViewProviders, bool hostOnly = false, bool hideLocal = false}) {
    final cmp = componentRef;
    if (!hostOnly) {
      if (token == ElementRef) return ElementRef<Object>(element);
      if (token == Injector) return this;
      if (token == Renderer) return renderer;
      if (token == ViewContainerRef) {
        final c = _containerRef();
        if (c != null) return c;
      }
      if (token == ChangeDetectorRef) {
        final forPipe = identical(this, _pipeInjector);
        if (cmp != null && !forPipe) return cmp.componentView;
        final v = forPipe ? _pipeView : view;
        if (v != null) return v is EmbeddedView<View> ? _HostViewRef(_componentViewOf(v), v) : v;
      }
      if (token == DestroyRef) {
        // The view declaring the element, also for a component: its
        // callbacks run after its `ngOnDestroy`.
        final v = identical(this, _pipeInjector) ? _pipeView : cmp?.rootView ?? view ?? cmp?.componentView;
        if (v != null) return v;
      }
    }
    final providers = _providers;
    if (providers != null) {
      final view = providers.viewProvidersCount;
      var i = providers.indexOf(token, canSeeViewProviders ? 0 : view, hostOnly ? view : providers.length);
      if (i < 0 && hostOnly && (providers.hostTokens?.contains(token) ?? false)) {
        i = providers.indexOf(token, view, providers.length);
      }
      if (i >= 0) return _provider(i);
    }
    if (hideLocal && localDirectiveTokens!.contains(token)) return notFound;
    if (cmp != null && token == cmp.def.type) return cmp._ensureInstance();
    if (ngDevModeEnabled && cmp != null && debugDefinitionOverrides != null) {
      // The component is also injected as the one it overrides.
      final original = _debugOriginalDef(cmp.def);
      if (original is ComponentDef<Object?> && token == original.type) return cmp._ensureInstance();
    }
    if (hostOnly) return notFound;
    final dirs = _directives;
    if (dirs != null && dirs.containsKey(token)) return dirs[token];
    if (_factories != null) {
      final created = _instantiate(token, _sentinel);
      if (!identical(created, _sentinel)) return created;
    }
    return notFound;
  }

  /// Runs the `ngOnDestroy` of the provider instances created by this
  /// element (class and type providers).
  void destroy() {
    final destroyables = _providerDestroyables;
    if (destroyables == null) return;
    _providerDestroyables = null;
    for (final (_, instance) in destroyables) {
      if (ngDevModeEnabled && profilerEnabled) {
        _profileHook(instance, 'ngOnDestroy', instance.ngOnDestroy);
      } else {
        instance.ngOnDestroy();
      }
    }
  }

  /// Static attribute values of the element, for `@Attribute()` injection
  /// (set by generated code).
  Map<String, String>? attributes;
}

/// Whether a lookup starting on a component host can see the component's
/// `viewProviders` (Angular's `includeViewProviders`): true while the
/// component or one of its view providers is created, false while a
/// directive or a provider is created.
bool _includeViewProviders = true;

/// Whether the next element-injector lookup is made through an `Injector`
/// object rather than by the creation of a directive (see
/// [dynamicInjectorLookup]).
bool _dynamicLookup = false;

/// Runs [lookup], an element-injector lookup made through an `Injector`
/// object (AngularDart's `ElementInjector.get`): the
/// [NodeInjector.localDirectiveTokens] are not visible to it. The lookups
/// it triggers (the dependencies of the directives it creates) see them as
/// usual.
T dynamicInjectorLookup<T>(T Function() lookup) {
  final previous = _dynamicLookup;
  _dynamicLookup = true;
  try {
    return lookup();
  } finally {
    _dynamicLookup = previous;
  }
}

/// Walks the element injectors from [start] (a [NodeInjector] or an
/// [EmbeddedViewInjector]), with the injectors of the embedded views on the
/// way, then the environment injector (Angular's `getOrCreateInjectable`).
Object? _lookupFromElement(Injector start, Object token, Object? notFound,
    {required bool self, required bool skipSelf, required bool host}) {
  final dynamicLookup = _dynamicLookup;
  _dynamicLookup = false;
  // The template declaring the first element of the lookup (see
  // [NodeInjector.localDirectiveTokens]), computed when needed.
  NodeInjector? first;
  NodeInjector? previous;
  NodeInjector? hostBoundary;
  var boundaryKnown = false;
  var current = start;
  var skip = skipSelf;
  // TODO(di): `skipSelf` lookups of these tokens start at the parent node in
  // Angular (`enterDI`), even when it is an element without directives. Such
  // elements have no injector here: the next parent with one is used.
  final ofNode = skipSelf && _nodeTokens.contains(token);
  while (true) {
    if (current is NodeInjector) {
      first ??= current;
      if (ofNode && !skip) {
        if (host && !identical(current.view, first.view)) return notFound;
        // The nodes of a view are not children of its `<ng-template>`.
        if (current.templateRef != null) {
          previous = current;
          current = current.parent;
          continue;
        }
      }
      if (host && !boundaryKnown) {
        boundaryKnown = true;
        hostBoundary = current._declarationHost;
      }
      if (!skip) {
        // Of this element only, not of the templates around it.
        if (token == TemplateRef) return current.templateRef ?? notFound;
        // View providers are visible when the lookup starts on a component
        // host that may see them, or when it comes from the component's view.
        final canSeeViewProviders = previous == null
            ? current.componentRef != null && _includeViewProviders
            : identical(previous._declarationHost, current);
        final hostOnly = host && identical(current, hostBoundary);
        final hideLocal = current.localDirectiveTokens != null &&
            (dynamicLookup || !identical(current._declarationHost, first._declarationHost));
        final v = current._resolveLocal(token, _sentinel,
            canSeeViewProviders: canSeeViewProviders, hostOnly: hostOnly, hideLocal: hideLocal);
        if (!identical(v, _sentinel)) return v;
        if (self || hostOnly) return notFound;
      } else if (self) {
        return notFound;
      }
      skip = false;
      previous = current;
      current = current.parent;
    } else if (current is EmbeddedViewInjector) {
      // The injector of the view comes after the elements of the view and
      // before those around its template (`lookupTokenUsingEmbeddedInjector`).
      if (!self) {
        final v = current.embeddedInjector.getOrNotFound(token, _sentinel, host: host);
        if (!identical(v, _sentinel)) return v;
      }
      current = current.declarationInjector;
    } else {
      break;
    }
  }
  // `self` and `host` lookups never reach the environment (Angular's
  // `lookupTokenUsingModuleInjector`).
  if (self || host) return notFound;
  return current.getOrNotFound(token, notFound);
}

/// The tokens about the node where a lookup starts (Angular's
/// `__NG_ELEMENT_ID__` functions).
const Set<Object> _nodeTokens = {
  ElementRef, ViewContainerRef, TemplateRef, ChangeDetectorRef, Injector, Renderer, DestroyRef, //
};

/// Injector of an embedded view created with an explicit injector (Angular's
/// `EmbeddedViewInjector` and `lookupTokenUsingEmbeddedInjector`).
///
/// Tokens resolve, in order, from the elements of the view, from
/// [embeddedInjector], from the elements around the template of the view
/// ([declarationInjector]), and so on up to the environment injector.
final class EmbeddedViewInjector extends Injector {
  EmbeddedViewInjector(this.declarationInjector, this.embeddedInjector);

  final Injector declarationInjector;
  final Injector embeddedInjector;

  @override
  Object? getOrNotFound(Object token, Object? notFound,
          {bool self = false, bool skipSelf = false, bool host = false}) =>
      _lookupFromElement(this, token, notFound, self: self, skipSelf: skipSelf, host: host);

  @override
  Error notFoundError(Object token, {bool self = false, bool host = false}) =>
      _elementNotFoundError(this, token, self: self, host: host);

  @override
  String? get debugSource => declarationInjector.debugSource;
}

/// The error of a lookup starting in an element: `self` and `host` lookups,
/// and those of what belongs to the element, do not reach the environment.
Error _elementNotFoundError(Injector injector, Object token, {required bool self, required bool host}) {
  if (token is HostTagNameToken) {
    final node = injector is NodeInjector && injector.templateRef != null ? '<ng-template>' : '<ng-container>';
    return RuntimeError(
        RuntimeErrorCode.invalidInjectionToken,
        "HOST_TAG_NAME was used on an $node which doesn't have an underlying element in the DOM. "
        'This is invalid, and so the dependency should be marked as optional.');
  }
  if (token == TemplateRef || token is HostElementToken) return NullInjectorError.inElements(token);
  if (self || host) return NullInjectorError.inElements(token, 'NodeInjector');
  return NullInjectorError(token, source: injector.debugSource);
}

/// [error], thrown by the creation of [token] in an element injector. The
/// path of a cycle of an environment injector, which has a source, starts
/// there.
CyclicDependencyError _cyclicDependencyOf(Object token, CyclicDependencyError error) =>
    error.source != null ? error : CyclicDependencyError(error.token, path: [token, ...error.path]);

/// The view an [injector] belongs to (Angular's `injector.get(ViewContext)`):
/// the view declaring the element of a node injector, also through the
/// environment injectors created under it. The node injector of a component
/// created outside a template belongs to the component's root view.
View? viewOfInjector(Injector injector) {
  Injector? current = injector;
  while (current is EnvironmentInjector) {
    current = current.parent;
  }
  if (current is! NodeInjector) return null;
  return current.componentRef?.rootView ?? current.view;
}

/// Port of `ɵɵinjectAttribute`: the value of a static attribute on the host
/// element of the directive/component being created.
String? injectAttribute(String name) {
  final injector = getCurrentInjector();
  if (injector is NodeInjector) return injector.attributes?[name];
  return null;
}

final Expando<NodeProviders> _componentProviders = Expando<NodeProviders>('ngxComponentProviders');

/// The resolved `viewProviders` and `providers` of [def] alone (a component
/// host without directives declaring providers), computed once per
/// definition. Null when the component declares none.
NodeProviders? componentNodeProviders(ComponentDef<Object?> def) {
  if (def.providers == null && def.viewProviders == null) return null;
  return _componentProviders[def] ??=
      NodeProviders.resolve(viewProviders: def.viewProviders?.call(), componentProviders: def.providers?.call());
}

/// Flattens nested provider lists, turning bare `@Injectable` defs into
/// providers (Angular accepts `providers: [Service]`).
List<Object> flattenProviders(List<Object?> providers) {
  final out = <Object>[];
  void add(Object? p) {
    if (p == null) return;
    if (p is List) {
      p.forEach(add);
    } else {
      out.add(p);
    }
  }

  add(providers);
  return out;
}

const Object _sentinel = Object();

const Object _notCreated = _ProviderMarker('NOT_CREATED');
const Object _creating = _ProviderMarker('CREATING');

class _ProviderMarker {
  const _ProviderMarker(this.name);
  final String name;
  @override
  String toString() => name;
}

// ---------------------------------------------------------------------------
// Embedded views & containers
// ---------------------------------------------------------------------------

/// Base class of generated embedded views (@if/@for/@switch/@defer bodies,
/// `<ng-template>`). [P] is the declaring view type, giving typed access to
/// the component context and to enclosing template variables.
abstract class EmbeddedView<P extends View> extends View {
  EmbeddedView(this.declaration) : super(declaration.renderer, declaration, checkAlways: true);

  /// The view that declared the template.
  final P declaration;

  final List<Object> _rootNodes = [];

  /// Whether some root nodes are projected content.
  bool _hasRootProjection = false;

  @override
  List<Object> get rootItems =>
      _hasRootProjection && _elementContainers != null ? _rootNodesWithContainers() : _rootNodes;

  /// The native root nodes of this view in DOM order, with those of the
  /// views of its containers (Angular's `ViewRef.rootNodes`).
  List<Object> get rootNodes => viewNativeNodes(this).toList();

  /// The projected elements followed by their containers, which may be
  /// created after the projection.
  List<Object> _rootNodesWithContainers() {
    List<Object>? nodes;
    for (var i = 0; i < _rootNodes.length; i++) {
      final node = _rootNodes[i];
      final container = elementContainerOf(node);
      if (container != null) nodes ??= _rootNodes.sublist(0, i);
      if (nodes == null) continue;
      nodes.add(node);
      if (container != null) nodes.add(container);
    }
    return nodes ?? _rootNodes;
  }

  /// Adds a root node (called by generated createView for top-level nodes).
  @pragma('vm:prefer-inline')
  void root(Object node) => _rootNodes.add(node);

  /// Adds the items projected into slot [index] of the declaring component
  /// as root nodes (`<ng-content>` at the root of an embedded view).
  /// Returns false when the slot is empty.
  bool rootProjection(ComponentView<Object?> component, int index) {
    final nodes = component.projectedNodes(index);
    if (nodes == null) return false;
    renderer.hydration?.projectNodes(this, nodes);
    _rootNodes.addAll(nodes);
    _hasRootProjection = true;
    return true;
  }

  /// Adds an item of an i18n block at the root of this view.
  void i18nRoot(Object item) {
    _rootNodes.add(item);
    final container = elementContainerOf(item);
    if (container == null) return;
    if (identical(container.hostView, this)) {
      _rootNodes.add(container.anchor);
      _elementContainers![item] = null;
    } else {
      _hasRootProjection = true;
    }
  }

  @override
  bool insertRootNodeAfter(Object reference, Object node) {
    final i = _rootNodes.indexOf(reference);
    if (i < 0) return false;
    _rootNodes.insert(i + 1, node);
    return true;
  }

  /// Injector of the template's declaration point. Generated views override
  /// it with the node injector of their `<ng-template>` / block.
  Injector get declarationInjector => declaration.injector;

  /// Injector passed to `TemplateRef.createEmbeddedView`, set before
  /// [create]. Consulted after the element injectors and before the
  /// environment injector (Angular's `EmbeddedViewInjector`).
  Injector? embeddedInjector;

  @override
  late final Injector injector = switch (embeddedInjector) {
    null => declarationInjector,
    final embedded => EmbeddedViewInjector(declarationInjector, embedded),
  };

  @override
  late final SanitizationEnvironment sanitization = declaration.sanitization;

  @override
  TracingService? get tracing => declaration.tracing;

  @override
  ErrorHandler? get errorHandler => declaration.errorHandler;

  @override
  ChangeDetectionScheduler? resolveScheduler() => declaration.scheduler;

  @override
  Object? get declarationComponent => declaration.declarationComponent;
}

/// The `ChangeDetectorRef` of the directives and pipes of an embedded view:
/// the view of the component whose template declares them, except that
/// [markForCheck] starts from the embedded view, which may be inserted in
/// another component (Angular's `new ViewRef(hostComponentView, lView)`).
final class _HostViewRef implements ViewRef {
  _HostViewRef(this._componentView, this._injectingView);

  final View _componentView;
  final View _injectingView;

  @override
  void markForCheck() => _injectingView.markForCheck();
  @override
  void detach() => _componentView.detach();
  @override
  void reattach() => _componentView.reattach();
  @override
  void detectChanges() => _componentView.detectChanges();
  @override
  void checkNoChanges() => _componentView.checkNoChanges();
  @override
  bool get destroyed => _componentView.destroyed;
  @override
  void destroy() => _componentView.destroy();
  @override
  void onDestroy(void Function() callback) => _componentView.onDestroy(callback);
}

/// The injector of the element a pipe is being created on: the pipe gets
/// the `ChangeDetectorRef` of the template, not the one of the component of
/// the element (Angular's `InternalInjectFlags.ForPipe`).
Injector? _pipeInjector;

/// The view using the pipe created on [_pipeInjector].
View? _pipeView;

/// Runs [create], which creates a pipe used by the template of [view] on the
/// element of [injector] (Angular's `ɵɵpipe`). Pipes do not see the view
/// providers of the element.
P createPipeOn<P>(Injector injector, View view, P Function() create) {
  final previousInjector = _pipeInjector;
  final previousView = _pipeView;
  final previousInclude = _includeViewProviders;
  _pipeInjector = injector;
  _pipeView = view;
  _includeViewProviders = false;
  try {
    return runInInjectionContext(injector, create);
  } finally {
    _pipeInjector = previousInjector;
    _pipeView = previousView;
    _includeViewProviders = previousInclude;
  }
}

/// The component (or root) view whose template declares [view] (Angular's
/// `LView[DECLARATION_COMPONENT_VIEW]`).
View _componentViewOf(View view) {
  var v = view;
  while (v is EmbeddedView<View>) {
    v = v.declaration;
  }
  return v;
}

/// Port of `trackMovedView`, for the views of other components only.
void _trackTransplantedView(EmbeddedView<View> view) {
  if (view._flags & ViewFlags.transplanted != 0) return;
  view._flags |= ViewFlags.transplanted;
  (view.declaration._d.transplantedViews ??= []).add(view);
}

/// Port of `detachMovedView`.
void _untrackTransplantedView(EmbeddedView<View> view) {
  view._flags &= ~ViewFlags.transplanted;
  view.declaration._d.transplantedViews?.remove(view);
}

/// An embedded view whose template only creates static nodes (elements
/// with static attributes, text): generated code gives it a creation
/// function instead of a view class of its own (Angular's template
/// functions).
final class StaticEmbeddedView extends EmbeddedView<View> {
  StaticEmbeddedView(super.declaration, this._create, [this._declarationInjector]);

  final void Function(StaticEmbeddedView view, Renderer nr) _create;
  final Injector? _declarationInjector;

  @override
  Injector get declarationInjector => _declarationInjector ?? super.declarationInjector;

  @override
  void createView() => _create(this, nodeRenderer);
}

/// An anchor (comment node) after which views are inserted. Port of the
/// LContainer + ViewContainerRef behaviour.
class ViewContainer {
  ViewContainer(this.hostView, this.anchor) {
    hostView.renderer.hydration?.containerCreated(this);
  }

  /// View that contains the anchor.
  final View hostView;
  final Object anchor;
  final List<View> views = [];

  /// The states of [views], for change detection (see [_ViewData]).
  /// Null until the first view is inserted: many containers stay empty.
  List<_ViewData>? _viewData;

  /// One anchor per branch, when the branches of a control flow block are
  /// rendered at different places: placed by the translation of an i18n
  /// message, or projected into different slots (Angular renders each
  /// branch in the container of its own template). [anchor] is then the one
  /// of the active branch.
  List<Object>? get branchAnchors => null;

  /// Position among the containers and components of [hostView].
  int _childOrder = 0;

  /// Queries whose results may include nodes of this container's views
  /// (set by generated code), marked dirty when the views change (Angular's
  /// `LQueries.insertView` / `detachView`).
  List<Query<Object?>>? queries;

  void _queriesChanged(View view) {
    final own = queries;
    if (own != null) setQueriesDirty(own);
    final declared = view.declarationQueries;
    if (declared != null) setQueriesDirty(declared);
  }

  Renderer get renderer => hostView.renderer;

  int get length => views.length;

  View get(int index) => views[index];

  int indexOf(View view) => views.indexOf(view);

  /// Inserts [view] at [index] (default: end), creating it on first use.
  View insert(View view, [int? index]) {
    view.container?.detachView(view);
    final i = index == null || index > views.length ? views.length : index;
    final hydration = renderer.hydration;
    if (view.creationMode) {
      hydration?.prepareView(this, view);
      view.create();
    }
    // Hydration: a view created from server-rendered nodes is in place.
    final hydrated = hydration != null && hydration.takeHydrated(view);
    view.parentView = hostView;
    view.container = this;
    // The views of control flow blocks are inserted in their declaration view.
    if (view is EmbeddedView<View> && !identical(view.declaration, hostView)) {
      if (!identical(_componentViewOf(view), _componentViewOf(hostView))) _trackTransplantedView(view);
    }
    if (i == views.length) {
      views.add(view);
      final viewData = _viewData;
      if (viewData == null) {
        // Not an empty list and an `add`, for which V8 reserves many
        // elements: most containers have one view.
        _viewData = [view._d];
      } else {
        viewData.add(view._d);
      }
    } else {
      views.insert(i, view);
      _viewData!.insert(i, view._d);
    }
    if (!hydrated) _insertNodes(view, i);
    if (view is TemplateView<View, Object?>) view.templateRef?.viewInserted(view);
    _queriesChanged(view);
    if (!_isRefreshingViews) {
      // Inserted outside of change detection (e.g. by ViewContainerRef from a
      // timer): make sure the next tick reaches and renders it.
      view._flags |= ViewFlags.refreshView;
    }
    // Port of `updateAncestorTraversalFlagsOnAttach`.
    if (requiresRefreshOrTraversal(view)) markAncestorsForTraversal(view);
    hostView.scheduler?.notify(NotificationSource.viewAttached);
    return view;
  }

  void _insertNodes(View view, int index) {
    final parent = renderer.parentNode(anchor);
    if (parent == null) return; // not rendered (e.g. unprojected content)
    final before = index + 1 < views.length ? _firstViewNativeNode(views[index + 1]) ?? anchor : anchor;
    // The view's own renderer (Angular's `lView[RENDERER]` in
    // `addViewToDOM`), which is the one its animations are registered with.
    _insertViewNativeNodes(view, view.renderer, parent, before);
    viewNodeAnimations?.viewInserted(view);
  }

  // Leave animations defer the removal (Angular's `runLeaveAnimations
  // WithCallback` in `applyToElementOrContainer`).
  void _removeNodes(View view) => _detachFromDom(view);

  void move(View view, int newIndex) {
    final cur = views.indexOf(view);
    if (cur < 0 || cur == newIndex) return;
    views.removeAt(cur);
    _viewData!.removeAt(cur);
    // A move is a detach followed by an attach: leave animations queued by
    // the detach are dropped by the attach.
    final animations = viewNodeAnimations;
    animations?.initViewDetach(view);
    _removeNodes(view);
    final i = newIndex > views.length ? views.length : newIndex;
    views.insert(i, view);
    _viewData!.insert(i, view._d);
    _insertNodes(view, i);
    animations?.clearViewDetach(view);
    if (view is TemplateView<View, Object?>) view.templateRef?.viewInserted(view);
    _queriesChanged(view);
  }

  /// Detaches [view] without destroying it.
  View? detachView(View view) {
    final i = views.indexOf(view);
    if (i < 0) return null;
    return detach(i);
  }

  View detach(int index) {
    final view = views.removeAt(index);
    _viewData!.removeAt(index);
    _removeNodes(view);
    view.container = null;
    if (view._flags & ViewFlags.transplanted != 0) _untrackTransplantedView(view as EmbeddedView<View>);
    _queriesChanged(view);
    return view;
  }

  void removeView(View view) {
    final i = views.indexOf(view);
    if (i >= 0) remove(i);
  }

  void remove([int? index]) {
    if (views.isEmpty) return;
    final view = detach(index ?? views.length - 1);
    view.destroyInternal();
  }

  void clear() {
    while (views.isNotEmpty) {
      remove();
    }
  }

  void destroyAll() {
    for (final v in views) {
      v.container = null;
      final declared = v.declarationQueries;
      if (declared != null) setQueriesDirty(declared);
      v.destroyInternal();
    }
    if (views.isNotEmpty) {
      views.clear();
      _viewData!.clear();
    }
    final own = queries;
    if (own != null) setQueriesDirty(own);
  }
}

/// Hooks of the `animate.enter` / `animate.leave` runtime into view
/// insertion and removal (Angular's `NodeAnimationRuntime` and
/// `ViewDetachAnimationRuntime` of render3/node_animations.ts).
abstract class ViewNodeAnimations {
  /// The root nodes of [view] were inserted into the DOM: re-queues their
  /// enter animations and cancels leave animations of re-inserted nodes.
  void viewInserted(View view);

  /// Removes the root nodes of [view] from the DOM once the leave
  /// animations of the nodes being removed completed.
  void removeViewNodes(View view);

  /// [view] is detached to be attached again (a move): starts tracking the
  /// leave animations its detach queues.
  void initViewDetach(View view);

  /// [view] was attached again: drops the leave animations queued by its
  /// detach.
  void clearViewDetach(View view);
}

/// Installed by the first `animate.enter` / `animate.leave` instruction
/// (Angular's `enableAnimationRuntimeSupport`); null until then, so
/// applications without these bindings pay nothing.
ViewNodeAnimations? viewNodeAnimations;

/// Port of `requiresRefreshOrTraversal`.
bool requiresRefreshOrTraversal(View view) =>
    view._flags & (ViewFlags.refreshView | ViewFlags.hasChildViewsToRefresh) != 0 || (view._consumer?.dirty ?? false);
