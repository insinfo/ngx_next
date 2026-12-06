// Port of angular/packages/core/primitives/event-dispatch/src/event_contract_defines.ts
//
// VM-safe: no package:web / dart:js_interop imports.

/// Support for the non-bubbling mouseenter and mouseleave events.
///
/// Angular: `MOUSE_SPECIAL_SUPPORT` (a `goog.define` in google3, `false` in
/// the third-party build). It can be overridden at compile time with
/// `-Djsaction.EventContract.MOUSE_SPECIAL_SUPPORT=true`; at runtime
/// `EventContract.mouseSpecialSupport` can also be toggled (as Angular's tests
/// do with `EventContract.MOUSE_SPECIAL_SUPPORT`).
const bool mouseSpecialSupport =
    bool.fromEnvironment('jsaction.EventContract.MOUSE_SPECIAL_SUPPORT');
