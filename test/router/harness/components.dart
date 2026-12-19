// Components of the RouterTestingHarness specs.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

@Component(template: 'hello {{name}}')
class HelloCmp {
  String name = 'world';
}

@Component(template: 'other')
class OtherCmp {}

@Component(template: "{{(route.params | async)?.['id']}}", imports: [AsyncPipe])
class ParamsCmp {
  ParamsCmp(this.route);
  final ActivatedRoute route;
}
