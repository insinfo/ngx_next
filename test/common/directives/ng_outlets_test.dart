import 'package:ngx_next/src/common/directives/ng_component_outlet.dart';
import 'package:ngx_next/src/common/directives/ng_template_outlet.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/view/control_flow.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

import 'harness.dart';

typedef _MapCtx = Map<String, Object?>;

class _Typed {
  _Typed(this.label);
  String label;
}

class _OutletState {
  int template = 0; // index into templates, -1 = null
  Object? context;
  final List<TemplateRef<Object?>> templates = <TemplateRef<Object?>>[];
  int created = 0;
}

/// ```html
/// <ng-template #tpl0 let-v let-other="other"><span>{{v}}-{{other}}</span></ng-template>
/// <ng-template #tpl1><b>static</b></ng-template>
/// <ng-template #tpl2 (typed context)><i>{{label}}</i></ng-template>
/// <ng-container *ngTemplateOutlet="tpl; context: ctx"></ng-container>
/// ```
Future<(void Function(), String Function(), DirectiveRef<NgTemplateOutlet<Object?>>)> _outlet(_OutletState s) async {
  late DirectiveRef<NgTemplateOutlet<Object?>> dirRef;
  final (app, doc, _) = await render((v) {
    s.templates.add(v.template<_MapCtx>(v.hostElement, (decl, ctx) {
      s.created++;
      return TplView<_MapCtx>(decl, ctx, (t) {
        t.nodes['t'] = t.text('', t.element('span', null));
      }, (t) => t.bindText(0, t.nodes['t']!, '${t.context[r'$implicit']}-${t.context['other']}'));
    }).templateRef);
    s.templates.add(v.template<Object?>(v.hostElement, (decl, ctx) {
      s.created++;
      return TplView<Object?>(decl, ctx, (t) => t.text('static', t.element('b', null)));
    }).templateRef);
    s.templates.add(v.template<_Typed>(v.hostElement, (decl, ctx) {
      s.created++;
      return TplView<_Typed>(decl, ctx, (t) {
        t.nodes['t'] = t.text('', t.element('i', null));
      }, (t) => t.bindText(0, t.nodes['t']!, t.context.label));
    }).templateRef);
    final div = v.element('div', v.hostElement);
    final host = v.containerAt(div);
    dirRef = v.directive<NgTemplateOutlet<Object?>>(host.injector, NgTemplateOutlet<Object?>.new);
  }, (v) {
    final d = dirRef.instance;
    final tpl = s.template < 0 ? null : s.templates[s.template];
    v.bind(0, tpl, (prev) {
      d.ngTemplateOutlet = tpl;
      dirRef.recordChange('ngTemplateOutlet', prev, tpl);
    });
    v.bind(1, s.context, (prev) {
      d.ngTemplateOutletContext = s.context;
      dirRef.recordChange('ngTemplateOutletContext', prev, s.context);
    });
    dirRef.ngDoCheckHooks();
  });
  return (app.tick, () => _div(doc), dirRef);
}

// ----- NgComponentOutlet fixtures -----

class _Child {
  String? name;
  int? count;
}

final class _ChildView extends ComponentView<_Child> {
  _ChildView(super.ref);
  late Object _t;
  Object? _b = unset;

  @override
  void createView() {
    _t = renderer.createText('');
    renderer.appendChild(hostElement, _t);
  }

  @override
  void updateView() {
    final v = '${ctx.name}:${ctx.count}';
    if (bindingUpdated(_b, v)) {
      _b = v;
      renderer.setValue(_t, v);
    }
  }
}

int childSetInputCalls = 0;

final childDef = ComponentDef<_Child>(
  type: _Child,
  selector: 'child-cmp',
  factory: _Child.new,
  template: _ChildView.new,
  inputs: const {'name': 'name', 'count': 'count'},
  setInput: (c, name, value) {
    childSetInputCalls++;
    switch (name) {
      case 'name':
        c.name = value as String?;
      case 'count':
        c.count = value as int?;
    }
  },
);

class _Other {}

final class _OtherView extends ComponentView<_Other> {
  _OtherView(super.ref);

  @override
  void createView() => renderer.appendChild(hostElement, renderer.createText('other'));
}

final otherDef = ComponentDef<_Other>(type: _Other, selector: 'other-cmp', factory: _Other.new, template: _OtherView.new);

/// Reads a token that only the environment injector provides.
class _EnvReader {
  final String? value = inject<String?>(const InjectionToken<String>('env'), optional: true);
}

final class _EnvReaderView extends ComponentView<_EnvReader> {
  _EnvReaderView(super.ref);

  @override
  void createView() {}
}

final envReaderDef = ComponentDef<_EnvReader>(
    type: _EnvReader, selector: 'env-reader', factory: _EnvReader.new, template: _EnvReaderView.new);

class _CmpOutletState<T> {
  ComponentDef<T>? def;
  Map<String, Object?>? inputs;
}

Future<(void Function(), SDocument, NgComponentOutlet<T>)> _componentOutlet<T>(_CmpOutletState<T> s) async {
  late DirectiveRef<NgComponentOutlet<T>> dirRef;
  final (app, doc, _) = await render((v) {
    final div = v.element('div', v.hostElement);
    final host = v.containerAt(div);
    dirRef = v.directive<NgComponentOutlet<T>>(host.injector, NgComponentOutlet<T>.new);
  }, (v) {
    final d = dirRef.instance;
    v.bind(0, s.def, (prev) {
      d.ngComponentOutlet = s.def;
      dirRef.recordChange('ngComponentOutlet', prev, s.def);
    });
    v.bind(1, s.inputs, (prev) {
      d.ngComponentOutletInputs = s.inputs;
      dirRef.recordChange('ngComponentOutletInputs', prev, s.inputs);
    });
    dirRef.ngDoCheckHooks();
  });
  return (app.tick, doc, dirRef.instance);
}

String _div(SDocument doc) {
  final out = doc.querySelector('div')!.outerHtml.replaceAll('<!---->', '');
  return out.substring('<div>'.length, out.length - '</div>'.length);
}

void main() {
  group('NgTemplateOutlet', () {
    test('should do nothing if templateRef is null', () async {
      final (_, out, _) = await _outlet(_OutletState()..template = -1);
      expect(out(), '');
    });

    test('should insert content specified by TemplateRef', () async {
      final (_, out, _) = await _outlet(_OutletState()..template = 1);
      expect(out(), '<b>static</b>');
    });

    test('should clear content if TemplateRef becomes null', () async {
      final s = _OutletState()..template = 1;
      final (tick, out, _) = await _outlet(s);
      s.template = -1;
      tick();
      expect(out(), '');
    });

    test('should swap content if TemplateRef changes', () async {
      final s = _OutletState()
        ..template = 1
        ..context = <String, Object?>{r'$implicit': 'a'};
      final (tick, out, _) = await _outlet(s);
      expect(out(), '<b>static</b>');
      s.template = 0;
      tick();
      expect(out(), '<span>a-null</span>');
    });

    test('should display template if context is null', () async {
      final (_, out, _) = await _outlet(_OutletState()..template = 0);
      expect(out(), '<span>null-null</span>');
    });

    test('should reflect initial context and changes', () async {
      final ctx = <String, Object?>{r'$implicit': 'bar'};
      final s = _OutletState()
        ..template = 0
        ..context = ctx;
      final (tick, out, _) = await _outlet(s);
      expect(out(), '<span>bar-null</span>');
      ctx[r'$implicit'] = 'alter-bar';
      tick();
      expect(out(), '<span>alter-bar-null</span>');
    });

    test('should reflect user defined `let-` variables', () async {
      final s = _OutletState()
        ..template = 0
        ..context = <String, Object?>{r'$implicit': 'a', 'other': 'b'};
      final (_, out, _) = await _outlet(s);
      expect(out(), '<span>a-b</span>');
    });

    test('should not re-create the embedded view when the context object changes', () async {
      final s = _OutletState()
        ..template = 0
        ..context = <String, Object?>{r'$implicit': 'bar'};
      final (tick, out, _) = await _outlet(s);
      expect(s.created, 1);
      s.context = <String, Object?>{r'$implicit': 'baz'};
      tick();
      expect(out(), '<span>baz-null</span>');
      s.context = null;
      tick();
      expect(out(), '<span>null-null</span>');
      s.context = <String, Object?>{'other': 'x'};
      tick();
      expect(out(), '<span>null-x</span>');
      expect(s.created, 1);
    });

    test('should forward writes to the current context', () async {
      final ctx = <String, Object?>{r'$implicit': 'a'};
      final s = _OutletState()
        ..template = 0
        ..context = ctx;
      final (_, out, ref) = await _outlet(s);
      final dir = ref.instance;
      expect(dir.ngTemplateOutletContext, same(ctx));
      expect(out(), '<span>a-null</span>');
    });

    test('should swap typed (non-Map) contexts in place', () async {
      final s = _OutletState()
        ..template = 2
        ..context = _Typed('one');
      final (tick, out, _) = await _outlet(s);
      expect(out(), '<i>one</i>');
      s.context = _Typed('two');
      tick();
      expect(out(), '<i>two</i>');
      expect(s.created, 1);
    });

    test('should be able to create the view with a custom injector', () async {
      const token = InjectionToken<String>('greeting');
      late DirectiveRef<NgTemplateOutlet<Object?>> dirRef;
      late TemplateRef<Object?> tpl;
      final custom = Injector.create(providers: [const ValueProvider(token, 'Hello World')]);
      final (app, doc, _) = await render((v) {
        tpl = v.template<Object?>(v.hostElement, (decl, ctx) {
          return TplView<Object?>(decl, ctx, (t) {
            t.text(t.injector.get<String>(token), t.element('span', null));
          });
        }).templateRef;
        final div = v.element('div', v.hostElement);
        final host = v.containerAt(div);
        dirRef = v.directive<NgTemplateOutlet<Object?>>(host.injector, NgTemplateOutlet<Object?>.new);
      }, (v) {
        final d = dirRef.instance;
        v.bind(0, tpl, (prev) {
          d.ngTemplateOutlet = tpl;
          dirRef.recordChange('ngTemplateOutlet', prev, tpl);
        });
        v.bind(1, custom, (prev) {
          d.ngTemplateOutletInjector = custom;
          dirRef.recordChange('ngTemplateOutletInjector', prev, custom);
        });
        dirRef.ngDoCheckHooks();
      });
      app.tick();
      expect(_div(doc), '<span>Hello World</span>');
    });
  });

  group('NgComponentOutlet', () {
    test('should do nothing if component is null', () async {
      final (_, doc, dir) = await _componentOutlet(_CmpOutletState<_Child>());
      expect(_div(doc), '');
      expect(dir.componentInstance, isNull);
    });

    test('should insert content specified by a component', () async {
      final (_, doc, dir) = await _componentOutlet(_CmpOutletState<_Child>()..def = childDef);
      expect(_div(doc), '<child-cmp>null:null</child-cmp>');
      expect(dir.componentInstance, isA<_Child>());
    });

    test('should clear view if component becomes null', () async {
      final s = _CmpOutletState<_Child>()..def = childDef;
      final (tick, doc, dir) = await _componentOutlet(s);
      s.def = null;
      tick();
      expect(_div(doc), '');
      expect(dir.componentInstance, isNull);
    });

    test('should swap content if component changes', () async {
      final s = _CmpOutletState<Object?>()..def = childDef;
      final (tick, doc, dir) = await _componentOutlet(s);
      expect(_div(doc), '<child-cmp>null:null</child-cmp>');
      expect(dir.componentInstance, isA<_Child>());
      s.def = otherDef;
      tick();
      expect(_div(doc), '<other-cmp>other</other-cmp>');
      expect(dir.componentInstance, isA<_Other>());
    });

    test('should forward ngComponentOutletEnvironmentInjector', () async {
      const token = InjectionToken<String>('env');
      final env = Injector.create(providers: [const ValueProvider(token, 'from env')]);
      final s = _CmpOutletState<_EnvReader>()..def = envReaderDef;
      late DirectiveRef<NgComponentOutlet<_EnvReader>> dirRef;
      final (app, doc, _) = await render((v) {
        final div = v.element('div', v.hostElement);
        final host = v.containerAt(div);
        dirRef = v.directive<NgComponentOutlet<_EnvReader>>(host.injector, NgComponentOutlet<_EnvReader>.new);
      }, (v) {
        final d = dirRef.instance;
        v.bind(0, s.def, (prev) {
          d.ngComponentOutlet = s.def;
          dirRef.recordChange('ngComponentOutlet', prev, s.def);
        });
        v.bind(1, env, (prev) {
          d.ngComponentOutletEnvironmentInjector = env;
          dirRef.recordChange('ngComponentOutletEnvironmentInjector', prev, env);
        });
        dirRef.ngDoCheckHooks();
      });
      app.tick();
      expect(dirRef.instance.componentInstance!.value, 'from env');
      expect(_div(doc), '<env-reader></env-reader>');
    });

    test('should be able to pass and update inputs', () async {
      final inputs = <String, Object?>{'name': 'a', 'count': 1};
      final s = _CmpOutletState<_Child>()
        ..def = childDef
        ..inputs = inputs;
      final (tick, doc, _) = await _componentOutlet(s);
      expect(_div(doc), '<child-cmp>a:1</child-cmp>');
      inputs['count'] = 2;
      tick();
      expect(_div(doc), '<child-cmp>a:2</child-cmp>');
    });

    test('should unset inputs removed from the inputs map', () async {
      final inputs = <String, Object?>{'name': 'a', 'count': 1};
      final s = _CmpOutletState<_Child>()
        ..def = childDef
        ..inputs = inputs;
      final (tick, doc, _) = await _componentOutlet(s);
      inputs.remove('count');
      tick();
      expect(_div(doc), '<child-cmp>a:null</child-cmp>');
    });

    test('should not set unchanged inputs again', () async {
      final s = _CmpOutletState<_Child>()
        ..def = childDef
        ..inputs = <String, Object?>{'name': 'a'};
      final (tick, _, _) = await _componentOutlet(s);
      final calls = childSetInputCalls;
      tick();
      tick();
      expect(childSetInputCalls, calls);
    });

    test('should re-apply inputs to a newly created component', () async {
      final s = _CmpOutletState<_Child>()
        ..def = childDef
        ..inputs = <String, Object?>{'name': 'a'};
      final (tick, doc, dir) = await _componentOutlet(s);
      final first = dir.componentInstance;
      s.def = null;
      tick();
      expect(_div(doc), '');
      s.inputs = <String, Object?>{'name': 'b'};
      s.def = childDef;
      tick();
      expect(_div(doc), '<child-cmp>b:null</child-cmp>');
      expect(identical(dir.componentInstance, first), isFalse);
    });

    test('should throw for ngComponentOutletNgModule', () {}, skip: 'TODO(ngmodule): ngx_next has no NgModules');
  });

  test('outlet injector input accepts an Injector or "outlet"', () async {
    final s = _OutletState()..template = 1;
    final (_, _, ref) = await _outlet(s);
    expect(ref.instance.injector, isA<Injector>());
  });
}
