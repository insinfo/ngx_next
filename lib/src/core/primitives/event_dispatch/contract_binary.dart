// Port of angular/packages/core/primitives/event-dispatch/contract_binary.ts
// (plus src/bootstrap_app_scoped.ts bootstrapAppScopedEarlyEventContract,
// src/earlyeventcontract.ts createEarlyJsactionData/addEvents and
// src/event_info.ts createEventInfoFromParameters, hand-ported to ES5).
//
// VM-safe: no package:web / dart:js_interop imports. The server renderer
// inlines [eventDispatchContractScript] into the HTML.
//
// ## Global contract
//
// The script defines exactly one global:
//
// ```js
// window.__jsaction_bootstrap = function(container, appId, bubbleEventTypes,
//                                        captureEventTypes) {...}
// ```
//
// which (like Angular's `bootstrapAppScopedEarlyEventContract`) creates an
// `EarlyJsactionData` object and stores it in `window._ejsas[appId]`:
//
// ```js
// {
//   c: container,        // HTMLElement listening to events
//   q: [],               // queued EventInfo objects
//   et: [...],           // bubble event types that were registered
//   etc: [...],          // capture event types that were registered
//   d: function(eventInfo) { q.push(eventInfo); },  // dispatcher
//   h: function(event) { d(createEventInfoFromParameters(...)); } // listener
// }
// ```
//
// and calls `c.addEventListener(type, h, capture)` for every event type.
// As in Angular, `h` closes over the *initial* `d` (so replacing `data.d`
// does not affect `h`).
//
// Every queued `EventInfo` has the properties listed in
// `EventInfoProperty.fromParameters` (event_info_properties.dart), exactly
// like Angular's `createEventInfoFromParameters`:
//
// ```js
// {eventType: event.type, event: event, targetElement: event.target,
//  eic: container, timeStamp: Date.now(), eia: undefined, eirp: undefined,
//  eiack: undefined}
// ```
//
// The Dart side (`EarlyJsactionData`, `EventInfo` extension types in
// earlyeventcontract.dart / event_info.dart) reads these objects directly.
//
// ## Server usage (mirrors angular/packages/platform-server/src/utils.ts)
//
// ```html
// <script type="text/javascript" id="ng-event-dispatch-contract">
//   ...eventDispatchContractScript...
// </script>
// <script>window.__jsaction_bootstrap(document.body,"<appId>",
//   ["click",...],["focus",...]);</script>
// ```
//
// The second script (see [buildEventDispatchBootstrapCall]) is emitted by the
// server renderer right after the contract script.

import 'dart:convert' show jsonEncode;

/// The "id" attribute value of the inlined event dispatch (JSAction) script.
///
/// Angular: `EVENT_DISPATCH_SCRIPT_ID` in platform-server/src/utils.ts.
const String eventDispatchScriptId = 'ng-event-dispatch-contract';

/// The early event contract, as plain dependency-free ES5 JavaScript.
///
/// Angular: the `contract_binary.ts` bundle
/// (`window['__jsaction_bootstrap'] = bootstrapAppScopedEarlyEventContract`).
const String eventDispatchContractScript = r'''(function(w){
function a(x,t,p){for(var i=0;i<t.length;i++){var e=t[i];(p?x.etc:x.et).push(e);x.c.addEventListener(e,x.h,p)}}
w.__jsaction_bootstrap=function(c,id,b,p){
var q=[],d=function(i){q.push(i)},h=function(e){d({eventType:e.type,event:e,targetElement:e.target,eic:c,timeStamp:Date.now(),eia:void 0,eirp:void 0,eiack:void 0})},
x={c:c,q:q,et:[],etc:[],d:d,h:h};
if(!w._ejsas)w._ejsas={};w._ejsas[id]=x;a(x,b);a(x,p,true)}
})(window);''';

/// Builds the inline call that bootstraps the app-scoped early event contract
/// for [appId], to be emitted right after [eventDispatchContractScript].
///
/// Mirrors `insertEventRecordScript` in
/// angular/packages/platform-server/src/utils.ts:
/// `window.__jsaction_bootstrap(document.body,"<appId>",[...],[...]);`
/// (the app id is JSON-encoded here, which is identical for valid app ids).
String buildEventDispatchBootstrapCall(
  String appId,
  Iterable<String> bubbleEventTypes,
  Iterable<String> captureEventTypes,
) =>
    'window.__jsaction_bootstrap('
    'document.body,'
    '${jsonEncode(appId)},'
    '${jsonEncode(bubbleEventTypes.toList())},'
    '${jsonEncode(captureEventTypes.toList())}'
    ');';
