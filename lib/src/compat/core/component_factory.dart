// AngularDart compatibility: `ComponentFactory` (ngdart 8.0.0-dev.4
// `lib/src/core/linker/component_factory.dart`), the type of the
// `FooComponentNgFactory` getters of the generated `foo.template.dart`
// libraries, used by `RouteDefinition(component: ...)`, `runApp` and
// `ComponentLoader`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see
// lib/src/compat/LICENSE.
//
// In ngx_next a component compiles to a [ComponentDef]; a factory wraps it,
// so compat code (ngrouter's outlet, ComponentLoader) creates components
// through `ViewContainerRef.createComponent(factory.def)`.
library;

import 'di.dart' show Injector, ngxInjector;
import '../../core/view/view.dart' show ComponentDef;
import 'linker.dart' show ComponentRef, createDetachedComponent;

/// Creates instances of the component [T] (AngularDart's
/// `ComponentFactory<T>`): a handle on the compiled [ComponentDef].
class ComponentFactory<T extends Object> {
  const ComponentFactory(ComponentDef<T> this.def);

  /// The factory of a generic component whose [def] creates instances with
  /// the type arguments of [T] (the generated `create<Name>Factory<T>()`).
  const ComponentFactory.instantiated(this.def);

  /// The compiled component. It creates instances of [T], but the one of a
  /// generic component is a definition of the class instantiated to bounds.
  final ComponentDef<Object> def;

  /// The `selector` of `@Component(selector: '...')`.
  String get selector => def.selector;

  /// The component class.
  Type get componentType => def.type;

  /// Creates the component with [injector] as parent injector, detached from
  /// any view: its host element (`ref.location`) is not in the document.
  /// Its view is attached to the application (checked by its ticks) until
  /// the component is destroyed.
  ComponentRef<T> create(Injector injector, [List<List<Object>>? projectableNodes]) =>
      createDetachedComponent<T>(this, ngxInjector(injector), projectableNodes);

  /// Factories of the same component are equal (the router caches
  /// components by factory).
  @override
  bool operator ==(Object other) => other is ComponentFactory && identical(other.def, def);

  @override
  int get hashCode => identityHashCode(def);

  @override
  String toString() => 'ComponentFactory<$T>($selector)';
}
