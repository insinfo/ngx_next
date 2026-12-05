// Port of angular/packages/router/src/components/empty_outlet.ts.
part of '../router_library.dart';

/// This component is used internally within the router to be a placeholder
/// when an empty router-outlet is needed. For example, with a config such
/// as:
///
/// `{path: 'parent', outlet: 'nav', children: [...]}`
///
/// In order to render, there needs to be a component on this config, which
/// will default to this `EmptyOutletComponent` (template
/// `<router-outlet />`).
class EmptyOutletComponent {
  EmptyOutletComponent();
}

/// The compiled definition of [EmptyOutletComponent], written by hand
/// because the router library is not processed by the ngx compiler.
final ComponentDef<Object?> emptyOutletComponentDef = ComponentDef<Object?>(
  type: EmptyOutletComponent,
  selector: 'ng-component',
  factory: EmptyOutletComponent.new,
  template: _EmptyOutletView.new,
  exportAs: const ['emptyRouterOutlet'],
);

/// View of `<router-outlet />`, in the shape the ngx compiler emits.
final class _EmptyOutletView extends ComponentView<Object?> {
  _EmptyOutletView(super.ref);

  late DirectiveRef<RouterOutlet> _outlet;

  @override
  void createView() {
    final element = renderer.createElement('router-outlet');
    renderer.appendChild(hostElement, element);
    final injector = NodeInjector(this.injector, element, renderer: renderer, view: this);
    final outlet = runInInjectionContext(injector, RouterOutlet.new);
    injector.registerDirective(RouterOutlet, outlet);
    _outlet = DirectiveRef<RouterOutlet>(outlet, element, this);
    addDirective(_outlet);
  }

  @override
  void updateView() {
    _outlet.ngDoCheckHooks();
  }
}
