import 'package:ngx_next/core.dart';

/// Shadow DOM with a native `<slot>` and no `<ng-content>`.
@Component(
  selector: 'slot-shadow',
  encapsulation: ViewEncapsulation.shadowDom,
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<div class="box">shadow <slot></slot></div>',
)
class SlotShadow {}

/// Shadow DOM with an `<ng-content select>` slot and a native `<slot>`.
@Component(
  selector: 'mixed-shadow',
  encapsulation: ViewEncapsulation.shadowDom,
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<header><ng-content select="[head]"></ng-content></header><slot></slot>',
)
class MixedShadow {}

/// Emulated encapsulation: content without a slot is not rendered.
@Component(selector: 'no-slot', changeDetection: ChangeDetectionStrategy.eager, template: '<p>no slot</p>')
class NoSlot {}

/// Emulated component re-projecting its content into a Shadow DOM one:
/// `[head]` content into its `<ng-content select="[head]">`, the rest into
/// its light DOM.
@Component(
  selector: 'shadow-relay',
  imports: [MixedShadow],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<mixed-shadow><ng-content select="[head]" ngProjectAs="[head]"></ng-content>'
      '<ng-content></ng-content></mixed-shadow>',
)
class ShadowRelay {}

/// Control flow, re-projection and i18n content of Shadow DOM components.
@Component(
  selector: 'shadow-dynamic-host',
  imports: [SlotShadow, MixedShadow, ShadowRelay],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<slot-shadow id="cf">@if (show) {<em id="cond">c</em>}</slot-shadow>'
      '<shadow-relay><i head id="rhead">h</i><u id="rrest">rest</u></shadow-relay>'
      '<slot-shadow id="i18n-slot" i18n>Hello <b id="i18n-b">b</b></slot-shadow>'
      '<mixed-shadow id="i18n-mixed" i18n><i head id="i18n-head">h</i> and <u id="i18n-rest">rest</u></mixed-shadow>',
)
class ShadowDynamicHost {
  bool show = false;
}

@Component(
  selector: 'shadow-host',
  imports: [SlotShadow, MixedShadow, NoSlot],
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<slot-shadow><b id="slotted">slotted</b></slot-shadow>'
      '<mixed-shadow><i head id="head">h</i><u id="rest">rest</u></mixed-shadow>'
      '<no-slot><s id="dropped">dropped</s></no-slot>',
)
class ShadowHost {}
