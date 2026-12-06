import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  selector: 'pit-slots',
  template: '<div class="items"><ng-content select="[item]"></ng-content></div>'
      '<div class="tags"><ng-content select="em"></ng-content></div>'
      '<div class="tmpl"><ng-content select="[ngIf]"></ng-content></div>'
      '<div class="rest"><ng-content></ng-content></div>',
)
class PitSlots {}

/// Re-projects its content with an `<ng-content>` matched by its attributes.
@Component(
  selector: 'pit-relay',
  imports: [PitSlots],
  template: '<pit-slots><ng-content item></ng-content></pit-slots>',
)
class PitRelay {}

/// Elements with a structural directive (an inline template) are projected
/// by the attributes and the tag of the element (Angular matches the
/// template node with them), not by the template attributes (`*ngIf`); a
/// plain `<ng-template>` by its own attributes and bindings.
@Component(
  selector: 'pit-app',
  imports: [PitSlots, PitRelay, NgIf],
  template: '''
<pit-slots class="direct">
  <span *ngIf="show" item>a</span>
  <span item>b</span>
  <span *ngIf="show">c</span>
  <em *ngIf="show">d</em>
  <ng-template [ngIf]="show"><span>e</span></ng-template>
</pit-slots>
<pit-relay><span>r</span></pit-relay>
''',
)
class PitApp {
  bool show = true;
}
