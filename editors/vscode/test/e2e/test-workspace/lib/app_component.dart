import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  template: '<h1>Hello {{ name }}</h1>',
)
class AppComponent {
  String name = 'ngx';
}
