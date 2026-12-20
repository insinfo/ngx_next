// AngularDart linker API (ngdart 8.0.0-dev.4 lib/src/core/linker/:
// view_container_ref.dart, template_ref.dart, view_ref.dart,
// component_factory.dart, component_loader.dart) on top of the ngx_next view
// layer.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// The AngularDart types are extension types over the ngx_next ones: an
// extension type is its representation type at run time, so as DI tokens,
// query predicates and in `is` checks they are the ngx_next classes, and
// values flow between AngularDart and Angular-dialect code without wrapping.
// They redeclare the members whose AngularDart signature differs.
//
// DOM values (`ComponentRef.location`, `EmbeddedViewRef.rootNodes`) are
// typed `dynamic`: they are the renderer's nodes, the same JavaScript objects
// whether the application uses `dart:html` (ngdart) or `package:web`
// (ngx_dart) types.
library;

import '../../core/application_ref.dart' show ApplicationRef;
import '../../core/di/chained_injector.dart' show ChainedInjector;
import '../../core/di/injector.dart' as core;
import '../../core/render/renderer.dart' show Renderer;
import '../../core/view/control_flow.dart' as core show TemplateRef, TemplateView, ViewContainerRef;
import '../../core/view/dynamic_component.dart' show createDynamicComponent, createHostElement;
import '../../core/view/view.dart' as core;
import '../../core/zone/ng_zone.dart' show NgZone;
import 'component_factory.dart';
import 'di.dart';
import 'metadata.dart' show AfterChanges;

export 'component_factory.dart';

/// A reference to a DOM element (ngdart `ElementRef`): [nativeElement] is
/// `dynamic`, the element of `dart:html` and `package:web` code alike.
extension type ElementRef(core.ElementRef<Object> _ref) implements core.ElementRef<Object> {
  /// The DOM element.
  dynamic get nativeElement => _ref.nativeElement;
}

/// A view (ngdart `ViewRef`).
extension type ViewRef(core.ViewRef _view) implements core.ViewRef {}

/// A view created from a template (ngdart `EmbeddedViewRef`). Views created
/// by the AngularDart APIs ([ViewContainerRef.createEmbeddedView],
/// [TemplateRef.createEmbeddedView]) have a map context holding their
/// locals.
extension type EmbeddedViewRef(core.EmbeddedViewRef<Object?> _view) implements core.EmbeddedViewRef<Object?>, ViewRef {
  /// Sets the value of the template variable(s) reading [name]
  /// (`let-x="name"`, `$implicit` for `let-x`).
  void setLocal(String name, Object? value) {
    final context = _view.context;
    if (context is! Map<String, Object?>) {
      throw StateError('setLocal($name): the view was not created by an AngularDart API '
          '(ViewContainerRef.createEmbeddedView / TemplateRef.createEmbeddedView), its context is $context');
    }
    context[name] = value;
  }

  /// Whether the template declares a variable reading [name].
  bool hasLocal(String name) {
    final view = _view;
    final names = view is core.TemplateView<core.View, Object?> ? view.templateRef?.variableNames : null;
    if (names != null) return names.contains(name);
    final context = _view.context;
    return context is Map<String, Object?> && context.containsKey(name);
  }

  /// The top-level nodes of the view.
  List<dynamic> get rootNodes => _view.rootNodes;
}

/// A reference to an `<ng-content>` (ngdart `NgContentRef`): that of the
/// template, or the result of a view query.
///
/// ```html
/// <ng-content #content></ng-content>
/// <p *ngIf="!content.hasContent">Nothing was projected.</p>
/// ```
class NgContentRef {
  /// Called by the generated code.
  NgContentRef(this._view, this._slot);

  final core.ComponentView<Object?> _view;
  final int _slot;

  /// Whether there are projected nodes: a template counts once a directive
  /// (such as `*ngIf`) has rendered it.
  bool get hasContent {
    final nodes = _view.projectedNodes(_slot);
    if (nodes == null) return false;
    for (final node in nodes) {
      final branch = node is core.ProjectedBranch;
      final item = branch ? node.current : node;
      // The current item of a branch that is not rendered is its anchor.
      if (item is core.ViewContainer ? item.views.isNotEmpty : !branch) return true;
    }
    return false;
  }
}

/// A reference to a `<template>` (ngdart `TemplateRef`).
extension type TemplateRef(core.TemplateRef<dynamic> _template) implements core.TemplateRef<dynamic> {
  /// Creates a detached view of the template, with an empty locals map (see
  /// [EmbeddedViewRef.setLocal]).
  EmbeddedViewRef createEmbeddedView() => EmbeddedViewRef(_template.createEmbeddedView(<String, Object?>{}));
}

int? _index(int index) => index < 0 ? null : index;

/// A container of views anchored at an element (ngdart `ViewContainerRef`).
extension type ViewContainerRef(core.ViewContainerRef _container) implements core.ViewContainerRef {
  // ngdart's ViewContainerRef implements ComponentLoader; an extension type
  // cannot implement a class its representation does not, so the loader
  // methods are declared here.
  /// The view at [index].
  ViewRef get(int index) => ViewRef(_container.get(index)!);

  Injector get injector => compatInjector(_container.injector);

  /// The anchor element of the container.
  ElementRef get element => ElementRef(_container.element);

  Injector get parentInjector => compatInjector(_container.parentInjector);

  /// Creates a view of [templateRef] and inserts it at [index] (the end
  /// when negative).
  EmbeddedViewRef insertEmbeddedView(TemplateRef templateRef, [int index = -1]) =>
      EmbeddedViewRef(_container.createEmbeddedView<dynamic>(templateRef, <String, Object?>{}, index: _index(index)));

  /// Creates a view of [templateRef] and appends it.
  EmbeddedViewRef createEmbeddedView(TemplateRef templateRef) =>
      EmbeddedViewRef(_container.createEmbeddedView<dynamic>(templateRef, <String, Object?>{}));

  /// Creates the component of [componentFactory] and inserts its view at
  /// [index] (the end when negative).
  ComponentRef<T> createComponent<T extends Object>(
    ComponentFactory<T> componentFactory, [
    int index = -1,
    Injector? injector,
    List<List<Object>>? projectableNodes,
  ]) =>
      ComponentRef<T>(_container.createComponent(componentFactory.def,
          index: _index(index),
          injector: injector == null ? null : ngxInjector(injector),
          projectableNodes: projectableNodes));

  ViewRef insert(core.ViewRef viewRef, [int index = -1]) => ViewRef(_container.insert(viewRef, _index(index)));

  void move(core.ViewRef viewRef, [int index = -1]) =>
      _container.move(viewRef, index < 0 ? _container.length - 1 : index);

  void remove([int index = -1]) => _container.remove(_index(index));

  ViewRef detach([int index = -1]) => ViewRef(_container.detach(_index(index))!);

  ComponentRef<T> loadNextTo<T extends Object>(ComponentFactory<T> component, {Injector? injector}) =>
      createComponent(component, length, injector ?? this.injector);

  ComponentRef<T> loadNextToLocation<T extends Object>(ComponentFactory<T> component, ViewContainerRef location,
          {Injector? injector}) =>
      location.createComponent(component, location.length, injector ?? location.injector);

  ComponentRef<T> loadDetached<T extends Object>(ComponentFactory<T> component, {Injector? injector}) =>
      component.create(injector ?? this.injector);
}

/// Loads components imperatively (ngdart `ComponentLoader`). Directives and
/// components injecting it get one loading next to their element; services
/// get the application's.
class ComponentLoader {
  /// The application's loader (no [loadNextTo]).
  const ComponentLoader() : _container = null;

  /// The loader of a directive or component: [loadNextTo] inserts next to
  /// [container]'s element (generated code creates it for constructor
  /// parameters typed `ComponentLoader`).
  const ComponentLoader.forContainer(core.ViewContainerRef container) : _container = container;

  final core.ViewContainerRef? _container;

  /// Creates [component] detached from any view: append
  /// `ref.location` to the document yourself.
  ///
  /// Without an [injector], it is given the services of the framework only.
  ComponentRef<T> loadDetached<T extends Object>(ComponentFactory<T> component, {Injector? injector}) {
    final app = injector == null ? _container?.injector.get<ApplicationRef?>(ApplicationRef, optional: true) : null;
    return component.create(injector ?? (app == null ? const Injector.empty() : compatInjector(app.injector)));
  }

  /// Creates [component] next to the element of the injecting directive.
  ComponentRef<T> loadNextTo<T extends Object>(ComponentFactory<T> component, {Injector? injector}) {
    final container = _container;
    if (container == null) {
      throw UnsupportedError('loadNextTo: this ComponentLoader was not injected by a directive or component');
    }
    return ViewContainerRef(container).loadNextTo(component, injector: injector);
  }

  /// Creates [component] at the end of [location].
  ComponentRef<T> loadNextToLocation<T extends Object>(ComponentFactory<T> component, ViewContainerRef location,
          {Injector? injector}) =>
      location.createComponent(component, location.length, injector ?? location.injector);
}

/// A created component (ngdart `ComponentRef`).
///
/// The component of a factory made for type arguments (`create<Name>Factory`)
/// is held by a reference to the class instantiated to bounds.
extension type ComponentRef<C extends Object>(core.ComponentRef<Object> _ref) implements core.ComponentRef<Object> {
  /// The component.
  C get instance => _ref.instance as C;

  /// The host element.
  dynamic get location => _ref.hostElement;

  Injector get injector => compatInjector(_ref.injector);

  /// Runs [run] on the instance in the application zone, then calls
  /// `ngAfterChanges` and marks the component for check (ngdart
  /// `ComponentRef.update`).
  void update(void Function(C instance) run) => updateComponent<Object>(_ref, (instance) => run(instance as C));
}

/// ngdart's `ComponentRef.update` on any component: runs [run] on the
/// instance of [ref] in the application zone (guarded: errors go to the
/// zone), then calls `ngAfterChanges` and marks the component for check.
void updateComponent<C>(core.ComponentRef<C> ref, void Function(C instance) run) {
  void body() {
    final component = ref.instance;
    run(component);
    if (component is AfterChanges) component.ngAfterChanges();
    ref.componentView.markForCheck();
  }

  final zone = ref.injector.get<NgZone?>(NgZone, optional: true);
  if (zone == null) {
    body();
  } else {
    zone.runGuarded(body);
  }
}

/// The injector of the framework's services of the last AngularDart
/// application started, for the components created with an injector that has
/// no parent (`Injector.empty()`, `Injector.map({...})`): in ngdart, views
/// do not get those services from their injector.
core.Injector? applicationInjector;

/// Creates the component of [factory] detached from any view, with
/// [injector] as parent injector (ngdart `ComponentFactory.create`). The
/// component's view is attached to the application, so application ticks
/// check it, until it is destroyed.
///
/// TODO(compat): ngdart left its change detection to the caller.
ComponentRef<T> createDetachedComponent<T extends Object>(
    ComponentFactory<T> factory, core.Injector injector, List<List<Object>>? projectableNodes) {
  injector = _withFrameworkServices(injector);
  final (ref, rootView) = createUnattachedComponent(factory, injector, projectableNodes);
  final app = injector.get<ApplicationRef?>(ApplicationRef, optional: true);
  if (app != null) {
    app.attachView(rootView);
    ref.onDestroy(() => app.detachView(rootView));
  }
  return ref;
}

core.Injector _withFrameworkServices(core.Injector injector) {
  final app = applicationInjector;
  return app == null || injector.get<Renderer?>(Renderer, optional: true) != null
      ? injector
      : ChainedInjector(injector, app);
}

/// Creates the component of [factory] like [createDetachedComponent], without
/// attaching its root view (which runs its lifecycle hooks and host
/// bindings) to the application: the caller attaches it.
(ComponentRef<T>, core.View rootView) createUnattachedComponent<T extends Object>(
    ComponentFactory<T> factory, core.Injector injector, List<List<Object>>? projectableNodes) {
  final renderer = injector.get<Renderer>(Renderer);
  final app = injector.get<ApplicationRef?>(ApplicationRef, optional: true);
  final def = factory.def;
  final host = createHostElement(renderer, def);
  final ref = createDynamicComponent(def,
      renderer: renderer,
      hostElement: host,
      parentInjector: injector,
      projectableNodes: projectableNodes,
      errorHandler: app?.errorHandler,
      scheduler: app?.scheduler);
  return (ComponentRef<T>(ref), ref.rootView!);
}
