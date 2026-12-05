// Renders the panel (an ngx_next app) with the server renderer against an
// in-memory backend, to check that the compiled components work.
//
// Needs the generated *.ngx.dart files: run `dart run ngx_next:ngx build`
// (or tool/build.dart) first.
import 'package:ngx_devtools/src/panel/app.ngx.dart';
import 'package:ngx_devtools/src/panel/devtools_client.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/devtools_protocol.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/render.dart';
import 'package:test/test.dart';

void main() {
  test('renders tabs, the component tree and properties', () async {
    final (panel, backend) = InMemoryMessageBus.pair(sync: true);
    final client = DevToolsClient(panel, inspectedTabId: 1);
    final doc = SDocument();
    doc.body.appendChild(SElement('ngx-devtools'));
    final app = await bootstrapServerApplication(doc, providers: [ValueProvider(DevToolsClient, client)]);
    app.bootstrap(DevToolsAppNgDef);
    await app.whenStable();
    expect(doc.body.outerHtml, contains('Waiting for an ngx_next application'));

    backend.emit(Topic.ngAvailability, [
      const NgAvailability(version: '0.1.0', devMode: true, ivy: true, hydration: false).toJson(),
    ]);
    backend.emit(Topic.latestComponentExplorerView, [
      ComponentExplorerView([
        DevToolsNode(
            tagName: 'app-root',
            component: const ComponentType(name: 'App', isElement: false, id: 0),
            children: [DevToolsNode(tagName: 'p', directives: const [DirectiveType(name: 'Tip', id: 1)])]),
      ]).toJson()
    ]);
    client.selectNode([0]);
    backend.emit(Topic.latestComponentExplorerView, [
      ComponentExplorerView([
        DevToolsNode(tagName: 'app-root', component: const ComponentType(name: 'App', isElement: false, id: 0)),
      ], {
        'App': Properties(props: {
          'title': Descriptor(
              type: PropType.string, preview: '"Hi"', expandable: false, editable: false, value: 'Hi', hasValue: true),
        }),
      }).toJson()
    ]);
    app.tick();
    await app.whenStable();
    final html = doc.body.outerHtml;
    expect(html, contains('Components'));
    expect(html, contains('Profiler'));
    expect(html, contains('App'));
    expect(html, contains('title'));
    expect(html, contains('"Hi"'));
  });
}
