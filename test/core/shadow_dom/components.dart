import 'package:ngx_next/core.dart';

/// Shadow DOM with a native `<slot>` and no `<ng-content>`.
@Component(
  selector: 'slot-shadow',
  encapsulation: ViewEncapsulation.shadowDom,
  template: '<div class="box">shadow <slot></slot></div>',
)
class SlotShadow {}

/// Shadow DOM with an `<ng-content select>` slot and a native `<slot>`.
@Component(
  selector: 'mixed-shadow',
  encapsulation: ViewEncapsulation.shadowDom,
  template: '<header><ng-content select="[head]"></ng-content></header><slot></slot>',
)
class MixedShadow {}

/// Emulated encapsulation: content without a slot is not rendered.
@Component(selector: 'no-slot', template: '<p>no slot</p>')
class NoSlot {}

@Component(
  selector: 'shadow-host',
  imports: [SlotShadow, MixedShadow, NoSlot],
  template: '<slot-shadow><b id="slotted">slotted</b></slot-shadow>'
      '<mixed-shadow><i head id="head">h</i><u id="rest">rest</u></mixed-shadow>'
      '<no-slot><s id="dropped">dropped</s></no-slot>',
)
class ShadowHost {}
