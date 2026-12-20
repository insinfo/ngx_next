// Components of the platform navigation specs.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';

@Component(template: '<router-outlet />', imports: [RouterOutlet])
class RootCmp {}

@Component(template: '')
class ThrowingCmp {
  ThrowingCmp() {
    throw StateError('error during activation');
  }
}
