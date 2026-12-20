// Exercises the view runtime with hand-written views that follow exactly the
// shape the ngx compiler emits, rendered with the server renderer.
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/authoring.dart' show input;
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart';
import 'package:ngx_next/src/core/render/renderer.dart' show Renderer;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/control_flow.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

class Greeter {
  String greet(String n) => 'Hello $n';
}

class CounterComponent implements OnInit {
  final greeter = inject<Greeter>(Greeter);
  String title = 'Counter';
  final count = signal(0);
  final items = signal(<String>['a', 'b', 'c']);
  final log = <String>[];

  @override
  void ngOnInit() => log.add('init');
}

// <h1>{{ title }}</h1>
// <p>{{ greeter.greet('ngx') }}: {{ count() }}</p>
// @if (count() > 2) { <span>big</span> } @else { <span>small</span> }
// <ul>@for (item of items(); track item) { <li>{{ $index }}:{{ item }}</li> }</ul>
final class _CounterView extends ComponentView<CounterComponent> {
  _CounterView(super.ref);

  late Object _t1;
  late Object _t3;
  late ConditionalContainer _c0;
  late RepeaterContainer<String> _c1;
  Object? _b0 = unset;
  Object? _b1 = unset;

  @override
  void createView() {
    final r = renderer;
    final host = hostElement;
    final e0 = r.createElement('h1');
    r.appendChild(host, e0);
    _t1 = r.createText('');
    r.appendChild(e0, _t1);
    final e2 = r.createElement('p');
    r.appendChild(host, e2);
    _t3 = r.createText('');
    r.appendChild(e2, _t3);
    final a0 = r.createComment('');
    r.appendChild(host, a0);
    addContainer(_c0 = ConditionalContainer(this, a0));
    final e4 = r.createElement('ul');
    r.appendChild(host, e4);
    final a1 = r.createComment('');
    r.appendChild(e4, a1);
    addContainer(_c1 = RepeaterContainer<String>(this, a1, (i, item) => item, (host, item, i, n) => _ForView0(host as _CounterView, item, i, n)));
  }

  @override
  void updateView() {
    final ctx = this.ctx;
    final v0 = str(ctx.title);
    if (bindingUpdated(_b0, v0)) {
      _b0 = v0;
      renderer.setValue(_t1, v0);
    }
    final v1 = '${str(ctx.greeter.greet('ngx'))}: ${str(ctx.count())}';
    if (bindingUpdated(_b1, v1)) {
      _b1 = v1;
      renderer.setValue(_t3, v1);
    }
    _c0.update(ctx.count() > 2 ? 0 : 1, _createIf0);
    _c1.update(ctx.items());
  }

  View _createIf0(View host, int branch) => branch == 0 ? _IfView0(this, 'big') : _IfView0(this, 'small');
}

final class _IfView0 extends EmbeddedView<_CounterView> {
  _IfView0(super.declaration, this.text);
  final String text;
  @override
  void createView() {
    final r = renderer;
    final e = r.createElement('span');
    root(e);
    r.appendChild(e, r.createText(text));
  }
}

final class _ForView0 extends ForView<_CounterView, String> {
  _ForView0(super.declaration, super.item, super.index, super.count);
  late Object _t;
  Object? _b0 = unset;
  @override
  void createView() {
    final r = renderer;
    final e = r.createElement('li');
    root(e);
    _t = r.createText('');
    r.appendChild(e, _t);
  }

  @override
  void updateView() {
    final v = '${str(index)}:${str($implicit)}';
    if (bindingUpdated(_b0, v)) {
      _b0 = v;
      renderer.setValue(_t, v);
    }
  }
}

final counterDef = ComponentDef<CounterComponent>(
  type: CounterComponent,
  selector: 'app-counter',
  factory: CounterComponent.new,
  template: _CounterView.new,
);

/// A directive creating an effect in its constructor that reads a required
/// input: as a view effect, it first runs after the input binding is set.
class EffectDir {
  EffectDir(this.log) {
    ref = effect((onCleanup) {
      log.add('run ${value()}');
      onCleanup(() => log.add('cleanup'));
    });
  }

  final List<String> log;
  final value = input.required<String>();
  late final EffectRef ref;
}

class EffectHostComponent {
  final label = signal('a');
  final show = signal(true);
  final log = <String>[];
}

// @if (show()) { <p effectDir [value]="label()"></p> }
final class _EffectHostView extends ComponentView<EffectHostComponent> {
  _EffectHostView(super.ref);

  late ConditionalContainer _c0;

  @override
  void createView() {
    final a0 = renderer.createComment('');
    renderer.appendChild(hostElement, a0);
    addContainer(_c0 = ConditionalContainer(this, a0));
  }

  @override
  void updateView() => _c0.update(ctx.show() ? 0 : -1, (_, __) => _EffectIfView(this));
}

final class _EffectIfView extends EmbeddedView<_EffectHostView> {
  _EffectIfView(super.declaration);

  late EffectDir dir;
  Object? _b0 = unset;

  @override
  void createView() {
    final r = renderer;
    final e = r.createElement('p');
    root(e);
    final injector = NodeInjector(this.injector, e, renderer: r, view: this);
    injector.registerDirectiveFactory(EffectDir, () => EffectDir(declaration.ctx.log));
    dir = injector.directive<EffectDir>(EffectDir);
  }

  @override
  void updateView() {
    final v = declaration.ctx.label();
    if (bindingUpdated(_b0, v)) {
      _b0 = v;
      final prev = setActiveConsumer(null);
      try {
        dir.value.applyValue(v);
      } finally {
        setActiveConsumer(prev);
      }
    }
  }
}

final effectHostDef = ComponentDef<EffectHostComponent>(
  type: EffectHostComponent,
  selector: 'app-counter',
  factory: EffectHostComponent.new,
  template: _EffectHostView.new,
);

class StaticBranchComponent {
  final on = signal(true);
}

// <p>@if (on()) { <b class="x">on</b> } @else { <i>off</i>tail }</p>, the
// branches being static: StaticEmbeddedViews running creation functions.
final class _StaticBranchView extends ComponentView<StaticBranchComponent> {
  _StaticBranchView(super.ref);

  late final NodeInjector _i0;
  late final ConditionalContainer _c0;

  static View _branches(View host, int branch) => switch (branch) {
        0 => StaticEmbeddedView(host, _on, (host as _StaticBranchView)._i0),
        _ => StaticEmbeddedView(host, _off),
      };

  @override
  void createView() {
    final nr = nodeRenderer;
    final e0 = appendElement(nr, hostElement, 'p');
    _i0 = NodeInjector(injector, e0, renderer: renderer, view: this);
    addContainer(_c0 = ConditionalContainer(this, appendAnchor(nr, e0), _branches));
  }

  @override
  void updateView() => _c0.branch(ctx.on() ? 0 : 1);
}

void _on(StaticEmbeddedView view, Renderer nr) {
  final e0 = view.appendElementWithAttributes(nr, null, 'b', const ['class', 'x']);
  view.root(e0);
  view.appendText(nr, e0, 'on');
}

void _off(StaticEmbeddedView view, Renderer nr) {
  final e0 = view.appendElement(nr, null, 'i');
  view.root(e0);
  view.appendText(nr, e0, 'off');
  view.root(view.appendText(nr, null, 'tail'));
}

final staticBranchDef = ComponentDef<StaticBranchComponent>(
  type: StaticBranchComponent,
  selector: 'app-counter',
  factory: StaticBranchComponent.new,
  template: _StaticBranchView.new,
);

Future<(ApplicationRef, SDocument)> boot() async {
  final doc = SDocument();
  doc.body.appendChild(SElement('app-counter'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'server',
    document: doc,
    providers: [FactoryProvider(Greeter, Greeter.new)],
  );
  return (app, doc);
}

void main() {
  test('renders, reacts to signals and reconciles @for', () async {
    final (app, doc) = await boot();
    final ref = app.bootstrap(counterDef);
    final host = doc.querySelector('app-counter')!;
    expect(host.outerHtml,
        '<app-counter><h1>Counter</h1><p>Hello ngx: 0</p><span>small</span><!---->'
        '<ul><li>0:a</li><li>1:b</li><li>2:c</li><!----></ul></app-counter>');

    ref.instance.count.set(3);
    await app.whenStable();
    expect(host.querySelector('span')!.textContent, 'big');
    expect(host.querySelector('p')!.textContent, 'Hello ngx: 3');

    final firstLi = host.querySelectorAll('li').first;
    ref.instance.items.set(['c', 'a', 'x']);
    await app.whenStable();
    expect(host.querySelector('ul')!.outerHtml,
        '<ul><li>0:c</li><li>1:a</li><li>2:x</li><!----></ul>');
    // 'a' view was moved, not recreated.
    expect(identical(host.querySelectorAll('li')[1], firstLi), isTrue);
  });

  test('plain field changes are picked up by an explicit tick', () async {
    final (app, doc) = await boot();
    final ref = app.bootstrap(counterDef);
    ref.instance.title = 'Changed';
    app.tick();
    expect(doc.querySelector('h1')!.textContent, 'Changed');
  });

  test('ngOnInit runs once via hooks and DI works in field initializers', () async {
    final (app, _) = await boot();
    final ref = app.bootstrap(counterDef);
    expect(ref.instance.greeter, isA<Greeter>());
    ref.ngDoCheckHooks();
    ref.ngDoCheckHooks();
    expect(ref.instance.log, ['init']);
  });

  test('checkNoChanges detects expression changes after check', () async {
    final (app, _) = await boot();
    final ref = app.bootstrap(counterDef);
    ref.instance.title = 'other';
    expect(() => ref.componentView.checkNoChanges(),
        throwsA(isA<ExpressionChangedAfterItHasBeenCheckedError>()));
  });

  test('effects created in an element injector are view effects', () async {
    final (app, _) = await boot();
    final ref = app.bootstrap(effectHostDef);
    await app.whenStable();
    final log = ref.instance.log;
    // Ran in the view's change detection, after the input was set.
    expect(log, ['run a']);

    ref.instance.label.set('b');
    await app.whenStable();
    expect(log, ['run a', 'cleanup', 'run b']);

    // Destroyed with its view.
    ref.instance.show.set(false);
    await app.whenStable();
    expect(log, ['run a', 'cleanup', 'run b', 'cleanup']);
    ref.instance.label.set('c');
    await app.whenStable();
    expect(log, ['run a', 'cleanup', 'run b', 'cleanup']);
  });

  test('static embedded views run their creation function', () async {
    final (app, doc) = await boot();
    final ref = app.bootstrap(staticBranchDef);
    final host = doc.querySelector('app-counter')!;
    expect(host.outerHtml, '<app-counter><p><b class="x">on</b><!----></p></app-counter>');
    final view = ref.componentView as _StaticBranchView;
    final on = view._c0.views.single as StaticEmbeddedView;
    // The injector of the block's declaration point, when given.
    expect(on.declarationInjector, same(view._i0));

    ref.instance.on.set(false);
    await app.whenStable();
    expect(host.outerHtml, '<app-counter><p><i>off</i>tail<!----></p></app-counter>');
    final off = view._c0.views.single as StaticEmbeddedView;
    expect(off.declarationInjector, same(view.injector));
  });

  test('destroy tears down views', () async {
    final (app, _) = await boot();
    final ref = app.bootstrap(counterDef);
    var destroyed = false;
    ref.onDestroy(() => destroyed = true);
    app.destroy();
    expect(destroyed, isTrue);
    expect(ref.componentView.destroyed, isTrue);
  });
}
