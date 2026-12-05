// Routing to a compiler-shaped `ComponentDef<SomeCmp>` (the ngx compiler
// emits `const XNgDef = ngx.ComponentDef<X>(...)`).
//
// Skipped until core can create a ComponentRef with the def's own type
// argument: `ComponentRef.create<Object?>(def)` reads the contravariant
// `template`/`setInput` fields of a `ComponentDef<SomeCmp>` through a
// `ComponentDef<Object?>` and throws a TypeError. See the TODO(core) in
// lib/src/router/directives/router_outlet.dart (activateComponent).
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/router/router_library.dart';
import 'package:test/test.dart';

import 'helpers.dart';

class TypedCmp {
  String? id;
}

final class _TypedCmpView extends ComponentView<TypedCmp> {
  _TypedCmpView(super.ref);

  @override
  void createView() {
    renderer.appendChild(hostElement, renderer.createText('typed'));
  }
}

void _setTypedInput(TypedCmp instance, String name, Object? value) {
  if (name == 'id') instance.id = value as String?;
}

const typedCmpNgDef = ComponentDef<TypedCmp>(
  type: TypedCmp,
  selector: 'typed-cmp',
  factory: TypedCmp.new,
  template: _TypedCmpView.new,
  inputs: {'id': 'id'},
  setInput: _setTypedInput,
);

void main() {
  test('routes to a typed ComponentDef and binds its inputs', () async {
    final t = await createTestApp([Route(path: 'a/:id', component: typedCmpNgDef)],
        features: [withComponentInputBinding()]);
    await t.navigateByUrl('/a/5');
    expect(t.text, 'typed');
    final instance = t.rootCmp.outlets.single.component! as TypedCmp;
    expect(instance.id, '5');
    t.destroy();
  }, skip: 'TODO(core): needs ComponentDef<C> to create its ComponentRef<C> (generic covariance)');
}
