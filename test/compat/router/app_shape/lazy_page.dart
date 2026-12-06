// A routed page loaded through a deferred import (`RouteDefinition.defer`
// with `loadLibrary()`, as the applications split their bundles).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/compat/core/component_factory.dart';

import 'lazy_page.ngx.dart' as ng;

@Component(selector: 'lazy-page', template: 'Lazy page')
class LazyPage {}

const lazyPageFactory = ComponentFactory<LazyPage>(ng.LazyPageNgDef);
