// AngularDart compatibility: `ComponentFactory` (ngdart
// `lib/src/core/linker/component_factory.dart`), the type of the
// `FooComponentNgFactory` getters of AngularDart's generated
// `foo.template.dart` libraries, used by `RouteDefinition(component: ...)`
// and `ComponentLoader`.
//
// In ngx_next a component compiles to a [ComponentDef]; a factory wraps it,
// so compat code (ngrouter's outlet, ComponentLoader) creates components
// through `ViewContainerRef.createComponent(factory.def)`.
library;

import '../../core/view/view.dart' show ComponentDef;

/// Creates instances of the component [T] (AngularDart's
/// `ComponentFactory<T>`): a handle on the compiled [ComponentDef].
class ComponentFactory<T extends Object> {
  const ComponentFactory(this.def);

  /// The compiled component.
  final ComponentDef<T> def;

  /// The `selector` of `@Component(selector: '...')`.
  String get selector => def.selector;

  @override
  String toString() => 'ComponentFactory<$T>($selector)';
}
