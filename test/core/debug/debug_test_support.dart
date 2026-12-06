// A small hand-written component, shaped like ngx compiler output, rendered
// with the server renderer.
import 'package:ngx_next/src/core/application_ref.dart';
import 'package:ngx_next/src/core/debug/debug.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/control_flow.dart';
import 'package:ngx_next/src/core/view/view.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';

class Greeter {
  String greet(String n) => 'Hello $n';
}

class HelloComponent implements OnInit, DoCheck {
  final greeter = inject<Greeter>(Greeter);
  String name = 'ngx';
  final count = signal(0);
  final show = signal(true);
  final log = <String>[];

  @override
  void ngOnInit() => log.add('init');

  @override
  void ngDoCheck() => log.add('check');

  void inc(DomEvent _) => count.update((c) => c + 1);
}

// <p>{{ greeter.greet(name) }}</p>
// <button (click)="inc($event)">{{ count() }}</button>
// @if (show()) {<span>shown</span>}
final class HelloView extends ComponentView<HelloComponent> {
  HelloView(super.ref);

  late Object _t1;
  late Object _t3;
  late ConditionalContainer _c0;
  Object? _b0 = unset;
  Object? _b1 = unset;

  @override
  void createView() {
    final r = renderer;
    final host = hostElement;
    final p = r.createElement('p');
    r.appendChild(host, p);
    _t1 = r.createText('');
    r.appendChild(p, _t1);
    final b = r.createElement('button');
    r.appendChild(host, b);
    _t3 = r.createText('');
    r.appendChild(b, _t3);
    listen(b, 'click', (e) => ctx.inc(e));
    final a0 = r.createComment('');
    r.appendChild(host, a0);
    addContainer(_c0 = ConditionalContainer(this, a0));
  }

  @override
  void updateView() {
    final ctx = this.ctx;
    final v0 = str(ctx.greeter.greet(ctx.name));
    if (bindingUpdated(_b0, v0)) {
      _b0 = v0;
      renderer.setValue(_t1, v0);
    }
    final v1 = str(ctx.count());
    if (bindingUpdated(_b1, v1)) {
      _b1 = v1;
      renderer.setValue(_t3, v1);
    }
    _c0.update(ctx.show() ? 0 : -1, (_, __) => _IfView(this));
  }
}

final class _IfView extends EmbeddedView<HelloView> {
  _IfView(super.declaration);

  @override
  void createView() {
    final r = renderer;
    final e = r.createElement('span');
    root(e);
    r.appendChild(e, r.createText('shown'));
  }
}

List<DebugProperty> _helloProps() => [
      DebugProperty('name', (o) => (o as HelloComponent).name, write: (o, v) => (o as HelloComponent).name = v as String),
      DebugProperty('count', (o) => (o as HelloComponent).count),
      DebugProperty('show', (o) => (o as HelloComponent).show),
      DebugProperty('log', (o) => (o as HelloComponent).log),
    ];

const helloDef = ComponentDef<HelloComponent>(
  type: HelloComponent,
  selector: 'x-hello',
  factory: HelloComponent.new,
  template: HelloView.new,
  inputs: {'name': 'name'},
  debugInfo: ClassDebugInfo(className: 'HelloComponent', filePath: 'test/hello.dart', lineNumber: 1, properties: _helloProps),
);

Future<(ApplicationRef, SDocument)> bootHello() async {
  final doc = SDocument();
  doc.body.appendChild(SElement('x-hello'));
  final app = await createApplicationRef(
    renderer: ServerRenderer(doc),
    platformId: 'server',
    document: doc,
    providers: [FactoryProvider(Greeter, Greeter.new)],
  );
  return (app, doc);
}
