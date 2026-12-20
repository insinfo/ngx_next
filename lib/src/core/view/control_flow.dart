// Runtime of the built-in control flow blocks.
// Ports angular/packages/core/src/render3/instructions/control_flow.ts
// (ɵɵconditional, ɵɵrepeater, LiveCollectionLContainerImpl, RepeaterContext)
// and the public TemplateRef / ViewContainerRef APIs
// (linker/template_ref.ts, linker/view_container_ref.ts).
import '../../common/errors.dart' show RuntimeError;
import '../../common/util/console.dart' show consoleWarn;
import '../debug/debug_registry.dart' show debugNodeAdapter;
import '../debug/profiler.dart' show ProfilerEvent, profiler, profilerEnabled;
import '../di/chained_injector.dart';
import '../di/injector.dart';
import '../sanitization/sanitization.dart' show SanitizationEnvironment;
import 'change_detection_scheduler.dart' show ChangeDetectionScheduler;
import 'dynamic_component.dart';
import 'list_reconciliation.dart';
import 'query.dart' show Query;
import 'view.dart';

// ---------------------------------------------------------------------------
// @if / @else if / @else and @switch
// ---------------------------------------------------------------------------

/// Creates the view of branch [branch] of a block declared in [host] (the
/// view of the container). Generated factories are static functions, so
/// creating a container allocates no closure.
typedef BranchFactory = View Function(View host, int branch);

/// Hosts the active branch of an `@if` / `@switch` block.
///
/// Generated code calls [update] with the index of the branch that should be
/// displayed (or -1 for none) and a factory creating that branch's view.
class ConditionalContainer extends ViewContainer {
  ConditionalContainer(super.hostView, super.anchor, [this.factory, this.branchAnchors]);

  /// Creates the view of a branch (generated per block).
  final BranchFactory? factory;

  @override
  final List<Object>? branchAnchors;

  @override
  Object get anchor {
    final anchors = branchAnchors;
    return anchors == null || _activeBranch < 0 ? super.anchor : anchors[_activeBranch];
  }

  /// Switches to [branch] using [factory].
  @pragma('vm:prefer-inline')
  void branch(int branch) => update(branch, factory!);

  int _activeBranch = -1;

  int get activeBranch => _activeBranch;

  /// Port of `ɵɵconditional`: switches to [branch], creating its view with
  /// [create] if it changed.
  void update(int branch, BranchFactory create) {
    if (branch == _activeBranch) return;
    if (ngDevModeEnabled && isInCheckNoChangesMode) {
      throw ExpressionChangedAfterItHasBeenCheckedError(_activeBranch, branch);
    }
    if (views.isNotEmpty) remove(0);
    _activeBranch = branch;
    if (branch >= 0) insert(create(hostView, branch), 0);
  }
}

// ---------------------------------------------------------------------------
// @for
// ---------------------------------------------------------------------------

/// Base class of generated `@for` body views. Exposes the implicit
/// variables `$index`, `$count`, `$first`, `$last`, `$even`, `$odd`
/// (Angular's `RepeaterContext`).
///
/// Generated subclasses usually use `T = Object?` and expose the loop
/// variable as a statically typed field inferred by the Dart compiler
/// (see `caster`), refreshed in [implicitChanged].
abstract class ForView<P extends View, T> extends EmbeddedView<P> implements _RepeaterItem {
  ForView(super.declaration, this.$implicit, this.index, this.count);

  /// The current item.
  T $implicit;
  @override
  int index;
  @override
  int count;

  @override
  Object? get _item => $implicit;

  @override
  @pragma('dart2js:as:trust')
  void _setItem(Object? value) {
    $implicit = value as T;
    implicitChanged();
  }

  /// Called after [$implicit] was replaced by reconciliation.
  void implicitChanged() {}

  bool get first => index == 0;
  bool get last => index == count - 1;
  bool get even => index.isEven;
  bool get odd => index.isOdd;
}

/// Creates a `@for` body view for [item] at [index].
/// Creates the view of an item of a [RepeaterContainer] hosted by [host]
/// (generated code passes a static function: no closure per container).
typedef ForViewFactory<T> = ForView<View, T> Function(View host, T item, int index, int count);

/// The track function of `@for (...; track item)`.
Object? trackByItem(int index, Object? item) => item;

/// The track function of `@for (...; track $index)`.
Object? trackByIndex(int index, Object? item) => index;

/// What [RepeaterContainer] reads and writes on its item views ([ForView]s),
/// without their type arguments: in dart2wasm a cast to `ForView<View, T>`
/// is a full subtype test (substituting the type arguments), and the
/// repeater makes one for each item of each update.
abstract interface class _RepeaterItem {
  abstract int index;
  abstract int count;

  Object? get _item;

  /// Replaces the item ([ForView.$implicit]).
  void _setItem(Object? value);
}

/// Hosts the views of a `@for` block, reconciled with Angular's algorithm.
class RepeaterContainer<T> extends ViewContainer {
  RepeaterContainer(super.hostView, super.anchor, this.trackBy, this.createItem, {this.emptyContainer, this.createEmpty});

  /// The track function (`track item.id` → `(i, item) => item.id`).
  final TrackByFunction<T> trackBy;
  final ForViewFactory<T> createItem;

  /// Optional `@empty` block.
  final ConditionalContainer? emptyContainer;
  final BranchFactory? createEmpty;

  late final _LiveCollection<T> _live = _LiveCollection<T>(this);

  Iterable<T>? _lastCollection;
  bool _needsIndexUpdate = false;

  /// Port of `ɵɵrepeater`: reconciles with [collection].
  // The views of the container are the [ForView]s [createItem] created.
  @pragma('dart2js:as:trust')
  void update(Iterable<T>? collection) {
    if (ngDevModeEnabled && isInCheckNoChangesMode) {
      // The collection identity may legitimately be the same; reconciliation
      // is skipped in the checkNoChanges pass (Angular does the same).
      return;
    }
    _lastCollection = collection;
    _needsIndexUpdate = false;
    if (ngDevModeEnabled) _live.created = _live.destroyed = 0;
    reconcile<ForView<View, T>, T>(_live, collection, trackBy);
    if (ngDevModeEnabled) _warnAboutReCreation();
    // Moves / inserts / removals shift indexes, so refresh all contexts.
    final count = views.length;
    for (var i = 0; i < count; i++) {
      final v = views[i] as _RepeaterItem;
      if (v.index != i || v.count != count) {
        v
          ..index = i
          ..count = count;
      }
    }
    final empty = emptyContainer;
    if (empty != null) {
      empty.update(count == 0 ? 0 : -1, createEmpty!);
    }
  }

  /// Warns about situations where the entire collection was re-created by
  /// the reconciliation. This might report cases where it is the intended
  /// behavior; most of the time it is undesired.
  void _warnAboutReCreation() {
    final size = views.length;
    final Function trackBy = this.trackBy;
    if (size == 0 || _live.created != size || _live.destroyed != size || !identical(trackBy, trackByItem)) return;
    // Anything more than a text node is considered expensive to create again.
    final nodes = views.first.rootItems;
    if (nodes.isEmpty || nodes.length == 1 && debugNodeAdapter.nodeType(nodes.single) == 3) return;
    consoleWarn('NG0956: The configured tracking expression (track by identity) caused re-creation of the entire '
        'collection of size $size. This is an expensive operation requiring destruction and subsequent creation of '
        'DOM nodes, directives, components etc. Please review the "track expression" and make sure that it uniquely '
        'identifies items in a collection.');
  }

  Iterable<T>? get lastCollection => _lastCollection;

  /// The rendered items (debug utilities).
  List<Object?> get debugItems => [for (final view in views) (view as _RepeaterItem)._item];

  /// Text of the track expression (Angular's `getTrackExpression`).
  String get debugTrackExpression {
    final Function trackBy = this.trackBy;
    if (identical(trackBy, trackByIndex)) return r'$index';
    return identical(trackBy, trackByItem) ? 'item' : 'function';
  }

  bool get needsIndexUpdate => _needsIndexUpdate;
}

/// Port of `LiveCollectionLContainerImpl`.
class _LiveCollection<T> extends LiveCollection<ForView<View, T>, T> {
  _LiveCollection(this.container);
  final RepeaterContainer<T> container;

  /// The operations of the last reconciliation, in dev mode.
  int created = 0;
  int destroyed = 0;

  @override
  int get length => container.views.length;

  @override
  @pragma('dart2js:as:trust')
  T at(int index) => (container.views[index] as _RepeaterItem)._item as T;

  @override
  void attach(int index, ForView<View, T> item) {
    container.insert(item, index);
    // Port of `clearDetachAnimationList`.
    viewNodeAnimations?.clearViewDetach(item);
  }

  @override
  @pragma('dart2js:as:trust')
  ForView<View, T> detach(int index) {
    // Port of `maybeInitDetachAnimationList`.
    viewNodeAnimations?.initViewDetach(container.views[index]);
    return container.detach(index) as ForView<View, T>;
  }

  @override
  ForView<View, T> create(int index, T value) {
    if (ngDevModeEnabled) created++;
    return container.createItem(container.hostView, value, index, container.views.length);
  }

  @override
  void destroy(ForView<View, T> item) {
    if (ngDevModeEnabled) destroyed++;
    item.destroyInternal();
  }

  @override
  @pragma('dart2js:as:trust')
  void updateValue(int index, T value) => (container.views[index] as _RepeaterItem)._setItem(value);

  @override
  void move(int prevIndex, int newIdx) {
    container.move(container.views[prevIndex], newIdx);
  }
}

// ---------------------------------------------------------------------------
// TemplateRef / ViewContainerRef (public API for structural directives)
// ---------------------------------------------------------------------------

/// Generated view created from an `<ng-template>` with a context object.
abstract class TemplateView<P extends View, C> extends EmbeddedView<P> implements EmbeddedViewRef<C> {
  TemplateView(super.declaration, this.context);

  @override
  C context;

  /// The template this view was created from (set by
  /// [TemplateRef.createEmbeddedView]; hydration matches server-rendered
  /// views by template).
  TemplateRef<Object?>? templateRef;
}

/// Marks a member of a template context type as non-null in the template a
/// structural directive renders with it (the `Exclude<T, null | ...>` of
/// Angular's `NgIf.ngTemplateContextGuard`): the member stores `T`, but
/// generated views read it with `!`, so a `T?` value is seen as `T` (and a
/// `dynamic` one stays `dynamic`).
///
/// ```dart
/// class NgIfContext<T> {
///   NonNullInTemplate<T>? ngIf;
/// }
/// ```
///
/// Only meaningful on the members of the type returned by a directive's
/// `static ngTemplateContextGuard(dir, ctx)`.
typedef NonNullInTemplate<T> = T;

/// A reference to an `<ng-template>` (Angular's `TemplateRef`).
class TemplateRef<C> {
  TemplateRef(this.declarationView, this._factory, {this.elementRef, this.injector}) {
    declarationView.renderer.hydration?.templateRefCreated(this);
  }

  final View declarationView;

  /// Id of the template in the hydration data (Angular's `TView.ssrId`).
  String? ssrId;
  final TemplateView<View, C> Function(C context) _factory;
  final ElementRef<Object>? elementRef;

  /// Injector of the `<ng-template>` element.
  final Injector? injector;

  /// The context members the template's variables read (`let-x="name"`,
  /// `$implicit` for `let-x`), when the compiler records them (templates of
  /// AngularDart-dialect components, for `EmbeddedViewRef.hasLocal`).
  List<String>? variableNames;

  /// The container anchored at the `<ng-template>` (set by generated code
  /// when the template has one): its views come first in query results.
  ViewContainer? declarationContainer;

  /// Live views created from this template, in insertion order.
  final List<View> _views = [];

  List<Query<Object?>>? _queries;

  /// Queries that may match nodes of this template's views (set by generated
  /// code). They are marked dirty whenever one of the views is inserted,
  /// moved or detached, in any container.
  List<Query<Object?>>? get queries => _queries;
  set queries(List<Query<Object?>>? value) {
    _queries = value;
    for (final v in _views) {
      v.declarationQueries = value;
    }
  }

  /// The attached views created from this template, in query order: those
  /// in [declarationContainer] by position, then the ones inserted in other
  /// containers in insertion order (Angular's declaration container views
  /// followed by its moved views).
  Iterable<View> get attachedViews sync* {
    final own = declarationContainer;
    if (own != null) {
      for (final v in own.views) {
        if (v is TemplateView<View, Object?> && identical(v.templateRef, this)) yield v;
      }
    }
    for (final v in _views) {
      final c = v.container;
      if (c != null && !identical(c, own)) yield v;
    }
  }

  /// Called when [view] is inserted in or moved within a container, to keep
  /// the order of the query results.
  void viewInserted(View view) {
    if (_queries == null || identical(_views.lastOrNull, view)) return;
    if (_views.remove(view)) _views.add(view);
  }

  /// Creates a view from this template, not yet attached to any container.
  ///
  /// With [injector], the view's directives resolve tokens from it after the
  /// element injectors and before the environment injector.
  ///
  /// [container] is the container the view is created for: the view
  /// hydrates a matching server-rendered view of it (Angular's
  /// `createEmbeddedViewImpl` with a dehydrated view).
  EmbeddedViewRef<C> createEmbeddedView(C context, [Injector? injector, ViewContainer? container]) {
    final view = _factory(context);
    view.templateRef = this;
    if (injector != null) view.embeddedInjector = injector;
    view.declarationQueries = _queries;
    _views.add(view);
    view.onDestroy(() => _views.remove(view));
    if (container != null) container.renderer.hydration?.prepareView(container, view);
    view.create();
    return view;
  }
}

/// Public view-container API (Angular's `ViewContainerRef`), backed by a
/// [ViewContainer] anchored at an element or `<ng-container>`.
class ViewContainerRef {
  ViewContainerRef(this.container, this.injector);

  final ViewContainer container;
  final Injector injector;

  /// The element of the container: its anchor for `<ng-template>` and
  /// `<ng-container>`.
  ElementRef<Object> get element {
    final i = injector;
    return ElementRef(i is NodeInjector ? i.element : container.anchor);
  }

  int get length => container.length;

  /// Injector of the host's parent element (Angular's
  /// `ViewContainerRef.parentInjector`).
  Injector get parentInjector {
    final i = injector;
    return i is NodeInjector ? i.parent : i;
  }

  ViewRef? get(int index) => index >= 0 && index < container.length ? container.get(index) : null;

  /// Creates a view from [templateRef] and inserts it at [index].
  ///
  /// [onError] intercepts the errors thrown while the view and its
  /// descendants are checked (the view acts as an error boundary).
  EmbeddedViewRef<C> createEmbeddedView<C>(TemplateRef<C> templateRef, C context,
      {int? index, Injector? injector, ViewErrorCallback? onError}) {
    final at = _adjustIndex(index);
    final view = templateRef.createEmbeddedView(context, injector, container);
    if (onError != null) (view as View).onError = onError;
    container.insert(view as View, at);
    return view;
  }

  /// Creates a component dynamically (Angular's `createComponent`).
  ///
  /// The component resolves tokens from [injector] (default:
  /// [parentInjector], since it is a sibling of this container), then from [environmentInjector] when given.
  ///
  /// [onError] intercepts the errors thrown while the component is checked
  /// (lifecycle hooks, template, effects); errors of its constructor and
  /// creation pass are thrown by this call.
  ///
  /// [directives] (definitions or [DirectiveWithBindings]) are applied to the
  /// component's host element, and [bindings] bind its inputs and outputs.
  ComponentRef<C> createComponent<C>(ComponentDef<C> def,
      {int? index,
      Injector? injector,
      EnvironmentInjector? environmentInjector,
      List<List<Object>>? projectableNodes,
      List<Object> directives = const [],
      List<Binding> bindings = const [],
      ViewErrorCallback? onError}) {
    if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.dynamicComponentStart);
    final at = _adjustIndex(index);
    final renderer = container.renderer;
    final host = renderer.hydration?.claimComponentHost(container, def) ?? createHostElement(renderer, def);
    // Like `ComponentFactory.create`: the style host of the new element.
    renderer.addStyleHost(host);
    final contextInjector = injector ?? parentInjector;
    final ref = createDynamicComponent(def,
        renderer: renderer,
        hostElement: host,
        parentInjector:
            environmentInjector == null ? contextInjector : ChainedInjector(contextInjector, environmentInjector),
        parentView: container.hostView,
        projectableNodes: projectableNodes,
        directives: directives,
        bindings: bindings);
    final hostView = ref.rootView!;
    if (onError != null) hostView.onError = onError;
    container.insert(hostView, at);
    if (ngDevModeEnabled && profilerEnabled) profiler(ProfilerEvent.dynamicComponentEnd, ref);
    return ref;
  }

  /// Inserts [viewRef] at [index], at the end by default, after detaching it
  /// from the container it is in.
  ViewRef insert(ViewRef viewRef, [int? index]) {
    if (ngDevModeEnabled && viewRef.destroyed) {
      throw RuntimeError(922, 'Cannot insert a destroyed View in a ViewContainer!');
    }
    final current = indexOf(viewRef);
    if (current == -1) {
      container.insert(viewRef as View, _adjustIndex(index));
    } else {
      container.move(container.views[current], _adjustIndex(index, -1));
    }
    return viewRef;
  }

  /// Moves [viewRef] to [newIndex]; a detached view is inserted.
  ViewRef move(ViewRef viewRef, int newIndex) {
    if (ngDevModeEnabled && viewRef.destroyed) {
      throw RuntimeError(923, 'Cannot move a destroyed View in a ViewContainer!');
    }
    return insert(viewRef, newIndex);
  }

  int _adjustIndex(int? index, [int shift = 0]) {
    if (index == null) return length + shift;
    if (ngDevModeEnabled) RangeError.checkValueInInterval(index, 0, length + shift, 'index');
    return index;
  }

  int indexOf(ViewRef viewRef) {
    for (var i = 0; i < container.views.length; i++) {
      final v = container.views[i];
      if (identical(v, viewRef) || (v is ComponentHostView && identical(v.ref.componentView, viewRef))) return i;
    }
    return -1;
  }

  /// Destroys the view at [index], the last one by default.
  void remove([int? index]) {
    if (index == null && container.views.isEmpty) return;
    container.remove(_adjustIndex(index, -1));
  }

  /// Detaches the view at [index], the last one by default, without
  /// destroying it.
  ViewRef? detach([int? index]) =>
      index == null && container.views.isEmpty ? null : container.detach(_adjustIndex(index, -1));

  void clear() => container.clear();
}

/// Host view of a component created outside a template: a bootstrapped
/// root component, or one created by [ViewContainerRef.createComponent]
/// (Angular's root LView holding the component's host node).
///
/// Its check runs the component's pre-order hooks (ngOnChanges, ngOnInit,
/// ngDoCheck), then, through [View.refreshView], the component's view, its
/// content/view hooks and its host bindings. Like the component, it is only
/// checked when dirty with the OnPush strategy.
class ComponentHostView extends View {
  ComponentHostView(this.ref, View? parent) : super(ref.renderer, parent, checkAlways: !ref.def.onPush) {
    addRootComponent(ref);
    // Dirty marking of the component's view reaches this view (targeted
    // change detection starts from the roots).
    ref.componentView.parentView = this;
    ref.rootView = this;
  }

  final ComponentRef<Object?> ref;

  @override
  Injector get injector => ref.injector;

  @override
  SanitizationEnvironment get sanitization => ref.sanitization;

  @override
  ErrorHandler? get errorHandler => ref.errorHandler ?? super.errorHandler;

  @override
  ChangeDetectionScheduler? resolveScheduler() => ref.scheduler ?? super.resolveScheduler();

  @override
  void createView() {}

  @override
  void updateView() => ref.ngDoCheckHooks();

  /// The host element, then the anchor of its `ViewContainerRef`, if any.
  @override
  late final List<Object> rootItems = [ref.hostElement];

  @override
  bool insertRootNodeAfter(Object reference, Object node) {
    rootItems.insert(rootItems.indexOf(reference) + 1, node);
    return true;
  }
}
