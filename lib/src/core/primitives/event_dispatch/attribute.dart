// Port of angular/packages/core/primitives/event-dispatch/src/attribute.ts
//
// VM-safe: no package:web / dart:js_interop imports, so the server renderer
// can use it too.

/// The jsaction attribute defines a mapping of a DOM event to a
/// generic event (aka jsaction), to which the actual event handlers
/// that implement the behavior of the application are bound. The
/// value is a semicolon separated list of colon separated pairs of
/// an optional DOM event name and a jsaction name. If the optional
/// DOM event name is omitted, 'click' is assumed. The jsaction names
/// are dot separated pairs of a namespace and a simple jsaction
/// name.
///
/// See grammar in angular/packages/core/primitives/event-dispatch/README.md
/// for expected syntax in the attribute value.
const String jsactionAttribute = 'jsaction';

/// Angular's `Attribute` object (`Attribute.JSACTION`), with Dart-style
/// member names (`Attribute.jsaction`).
abstract final class Attribute {
  /// See [jsactionAttribute].
  static const String jsaction = jsactionAttribute;
}
