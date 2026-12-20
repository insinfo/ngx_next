// The host element of a routed component is the one the core creates: with the
// attributes of its selector and its host directives.
import 'package:ngx_next/compat/ngrouter/ngrouter.dart';
import 'package:ngx_next/compat/ngrouter/testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import '../ng_test_bed.dart';
import 'router_outlet_host_test.ngx.dart' as ng;

void main() {
  registerTestBedHooks(setUp, tearDown);
  test('the host of a routed component', () async {
    final testBed = NgTestBed<AppComponent>(ng.AppComponentNgDef).addProviders(routerProvidersTest);
    final fixture = await testBed.create();
    final host = querySelector(fixture.rootElement, 'routed-page')!;
    expect(textContentOf(host), 'page');
    expect(attributeOf(host, 'data-page'), 'home');
    expect(classesOf(host), contains('marked'));
  });
}

@Directive(selector: '[marker]', host: {'class': 'marked'})
class Marker {}

@Component(selector: 'routed-page[data-page="home"]', template: 'page', hostDirectives: [Marker])
class RoutedPage {}

@Component(
  selector: 'app',
  template: '<router-outlet [routes]="routes"></router-outlet>',
  imports: [RouterOutlet],
)
class AppComponent {
  final routes = [
    RouteDefinition(path: '/', component: const ComponentFactory<RoutedPage>(ng.RoutedPageNgDef)),
  ];
}
