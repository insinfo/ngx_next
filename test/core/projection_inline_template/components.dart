import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  selector: 'pit-slots',
  template: '<div class="items"><ng-content select="[item]"></ng-content></div>'
      '<div class="rest"><ng-content></ng-content></div>',
)
class PitSlots {}

/// Elements with a structural directive (an inline template) are projected
/// by the attributes and the tag of the element (Angular matches the
/// template node with them).
@Component(
  selector: 'pit-app',
  imports: [PitSlots, NgIf],
  template: '''
<pit-slots>
  <span *ngIf="show" item>a</span>
  <span item>b</span>
  <span *ngIf="show">c</span>
</pit-slots>
''',
)
class PitApp {
  bool show = true;
}
