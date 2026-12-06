// Port of angular/packages/core/primitives/event-dispatch/src/property.ts
//
// VM-safe: no package:web / dart:js_interop imports. The names are used as
// JS property names on DOM nodes (via dart:js_interop_unsafe) by the web-only
// files.

/// All properties that are used by jsaction (Angular's `Property` object with
/// Dart-style member names).
abstract final class Property {
  /// The parsed value of the jsaction attribute is stored in this
  /// property on the DOM node. The parsed value is an Object. The
  /// property names of the object are the events; the values are the
  /// names of the actions. This property is attached even on nodes
  /// that don't have a jsaction attribute as an optimization, because
  /// property lookup is faster than attribute access.
  static const String jsaction = '__jsaction';

  /// The owner property references an a logical owner for a DOM node. JSAction
  /// will follow this reference instead of parentNode when traversing the DOM
  /// to find jsaction attributes. This allows overlaying a logical structure
  /// over a document where the DOM structure can't reflect that structure.
  static const String owner = '__owner';
}
