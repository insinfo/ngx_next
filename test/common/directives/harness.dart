// Hand-written views following the shape the ngx compiler emits for
// directives on elements / `<ng-template>`s, rendered with the server
// renderer (as test/core/view_runtime_test.dart does).
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/control_flow.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

/// Root test component: its template is supplied by the test.
class TestCmp {
  TestCmp(this.create, this.update);
  final void Function(TestView view) create;
  final void Function(TestView view)? update;
}

void Function(TestView view) _nextCreate = (_) {};
void Function(TestView view)? _nextUpdate;

final class TestView extends ComponentView<TestCmp> with ViewHelpers {
  TestView(super.ref);

  @override
  void createView() => ctx.create(this);

  @override
  void updateView() => ctx.update?.call(this);

  @override
  Injector get parentInjector => injector;
}

final testDef = ComponentDef<TestCmp>(
  type: TestCmp,
  selector: 'test-cmp',
  factory: () => TestCmp(_nextCreate, _nextUpdate),
  template: TestView.new,
);

/// Generic `<ng-template>` view with a typed context.
final class TplView<C> extends TemplateView<View, C> with ViewHelpers {
  TplView(super.declaration, super.context, this.build, [this.update, Injector? injector])
      : parentInjector = injector ?? Injector.nullInjector;

  final void Function(TplView<C> view) build;
  final void Function(TplView<C> view)? update;

  @override
  final Injector parentInjector;

  @override
  void createView() => build(this);

  @override
  void updateView() => update?.call(this);
}

/// A structural directive host: anchor comment, container, node injector,
/// TemplateRef and ViewContainerRef registered like generated code does.
class TemplateHost {
  TemplateHost(this.anchor, this.container, this.injector, this.templateRef, this.viewContainerRef);
  final Object anchor;
  final ViewContainer container;
  final NodeInjector injector;
  final TemplateRef<Object?> templateRef;
  final ViewContainerRef viewContainerRef;
}

mixin ViewHelpers on View {
  /// Injector used as parent of node injectors created in this view.
  Injector get parentInjector;

  final List<Object?> _bindings = <Object?>[];

  /// Nodes kept by the test's create callback for its update callback.
  final Map<String, Object> nodes = <String, Object>{};

  /// Calls [apply] when [value] changed since the last call with [slot].
  bool bind(int slot, Object? value, void Function(Object? previous) apply) {
    while (_bindings.length <= slot) {
      _bindings.add(unset);
    }
    final previous = _bindings[slot];
    if (!bindingUpdated(previous, value)) return false;
    _bindings[slot] = value;
    apply(previous);
    return true;
  }

  Object element(String name, Object? parent, {Map<String, String> attrs = const {}}) {
    final e = renderer.createElement(name);
    attrs.forEach((k, v) => renderer.setAttribute(e, k, v));
    _attach(parent, e);
    return e;
  }

  Object text(String value, Object? parent) {
    final t = renderer.createText(value);
    _attach(parent, t);
    return t;
  }

  void _attach(Object? parent, Object node) {
    if (parent == null) {
      (this as EmbeddedView<View>).root(node);
    } else {
      renderer.appendChild(parent, node);
    }
  }

  NodeInjector nodeInjector(Object element, [Injector? parent]) =>
      NodeInjector(parent ?? parentInjector, element, renderer: renderer, view: this);

  /// `<ng-template>` (with [factory] creating its views) at [parent].
  TemplateHost template<C>(Object? parent, TplView<C> Function(View declaration, C context) factory,
      {Injector? parentInjector, Map<String, String>? attributes}) {
    final anchor = renderer.createComment('');
    _attach(parent, anchor);
    final container = ViewContainer(this, anchor);
    addContainer(container);
    final injector = nodeInjector(anchor, parentInjector)..attributes = attributes;
    final templateRef = TemplateRef<C>(this, (C ctx) => factory(this, ctx), injector: injector);
    final vcr = ViewContainerRef(container, injector);
    injector
      ..registerDirective(TemplateRef, templateRef)
      ..registerDirective(ViewContainerRef, vcr);
    return TemplateHost(anchor, container, injector, templateRef, vcr);
  }

  /// A `ViewContainerRef` anchored after [element] (e.g. `<ng-container>`).
  TemplateHost containerAt(Object? parent, {Injector? parentInjector}) {
    final anchor = renderer.createComment('');
    _attach(parent, anchor);
    final container = ViewContainer(this, anchor);
    addContainer(container);
    final injector = nodeInjector(anchor, parentInjector);
    final vcr = ViewContainerRef(container, injector);
    injector.registerDirective(ViewContainerRef, vcr);
    return TemplateHost(anchor, container, injector, TemplateRef<Object?>(this, (_) => throw StateError('no template')), vcr);
  }

  /// Instantiates a directive in [injector] and registers it on this view.
  DirectiveRef<D> directive<D>(NodeInjector injector, D Function() factory, {Object? token}) {
    final instance = runInInjectionContext(injector, factory);
    injector.registerDirective(token ?? D, instance);
    final ref = DirectiveRef<D>(instance, injector.element, this);
    addDirective(ref);
    return ref;
  }

  /// Sets text of [node] when [value] changed.
  void bindText(int slot, Object node, String value) => bind(slot, value, (_) => renderer.setValue(node, value));
}

Future<(ApplicationRef, SDocument, ComponentRef<TestCmp>)> render(
  void Function(TestView view) create, [
  void Function(TestView view)? update,
  List<Object> providers = const [],
]) async {
  final doc = SDocument();
  doc.body.appendChild(SElement('test-cmp'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'server',
    document: doc,
    providers: providers,
  );
  _nextCreate = create;
  _nextUpdate = update;
  final ref = app.bootstrap(testDef);
  return (app, doc, ref);
}

/// Inner HTML of the test component host, without comment anchors.
String html(SDocument doc) {
  final host = doc.querySelector('test-cmp')!;
  final out = host.outerHtml;
  return out.substring('<test-cmp>'.length, out.length - '</test-cmp>'.length).replaceAll('<!---->', '');
}
