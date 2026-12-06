// Port of angular/packages/core/primitives/event-dispatch/src/key_code.ts
//
// VM-safe: no package:web / dart:js_interop imports.

/// Special keycodes used by jsaction for the generic click action
/// (Angular's `KeyCode` object with Dart-style member names).
abstract final class KeyCode {
  /// If on a Macintosh with an extended keyboard, the Enter key located in the
  /// numeric pad has a different ASCII code.
  static const int macEnter = 3;

  /// The Enter key.
  static const int enter = 13;

  /// The Space key.
  static const int space = 32;
}
