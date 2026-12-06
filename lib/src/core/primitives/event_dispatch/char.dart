// Port of angular/packages/core/primitives/event-dispatch/src/char.ts
//
// VM-safe: no package:web / dart:js_interop imports.

/// Angular's `Char` object (`Char.NAMESPACE_ACTION_SEPARATOR`,
/// `Char.EVENT_ACTION_SEPARATOR`) with Dart-style member names.
abstract final class Char {
  /// The separator between the namespace and the action name in the
  /// jsaction attribute value.
  static const String namespaceActionSeparator = '.';

  /// The separator between the event name and action in the jsaction
  /// attribute value.
  static const String eventActionSeparator = ':';
}
