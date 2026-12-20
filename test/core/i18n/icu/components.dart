import 'package:ngx_next/core.dart';

/// An ICU plural (with a nested interpolation) and an ICU select.
@Component(
  selector: 'icu-app',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '''
<p id="plural" i18n>{count, plural, =0 {none} =1 {one item} other {{{count}} items}}</p>
<p id="select" i18n>{kind, select, a {kind a} b {kind b} other {other kind}}</p>
''',
)
class IcuApp {
  int count = 0;
  String kind = 'a';
}
