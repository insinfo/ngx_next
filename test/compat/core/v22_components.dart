// Angular-style (v22) components of the mixed AngularDart / Angular test in
// dialect_test.dart.
import 'package:ngx_next/core.dart';

import 'dialect_test.dart' show CompatChild;

@Component(selector: 'v22-child', template: '<i class="v22">{{ value() }}</i>')
class V22Child {
  final value = input<String>('');
}

@Component(
  selector: 'v22-parent',
  template: '<compat-child [value]="text"></compat-child>',
  imports: [CompatChild],
)
class V22Parent {
  String text = 'from v22';
}

@Component(selector: 'v22-push', template: '{{ text }},', changeDetection: ChangeDetectionStrategy.onPush)
class V22Push {
  String text = 'old';
}
