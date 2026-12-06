// Port of angular/packages/core/primitives/event-dispatch/src/restriction.ts
//
// VM-safe: no package:web / dart:js_interop imports.

/// An enum to control who can call certain jsaction APIs.
///
/// Angular: `Restriction.I_AM_THE_JSACTION_FRAMEWORK`.
enum Restriction {
  iAmTheJsactionFramework,
}
