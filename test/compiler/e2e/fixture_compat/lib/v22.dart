// An Angular-style (v22) component used by the AngularDart application.
import 'package:ngx_next/core.dart';

@Component(selector: 'v22-badge', template: '<b class="badge">{{ text() }}</b>')
class V22Badge {
  final text = input<String>('');
}
