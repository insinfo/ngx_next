// Port of angular/packages/core/primitives/event-dispatch/src/cache.ts
//
// The parsed action map is stored as a plain JS object in the `__jsaction`
// property of the DOM element (see [Property.jsaction]), exactly as Angular
// does, so it can be shared with other JSAction binaries.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'js_util.dart';
import 'property.dart';

/// A parsed jsaction attribute: a prototype-less JS object mapping event
/// types to action names (Angular: `{[key: string]: string | undefined}`).
extension type ActionMap._(JSObject _) implements JSObject {
  /// Creates an empty action map (`Object.create(null)`).
  ActionMap() : this._(objectCreateNull());

  /// The action name for [eventType], or `null` if there is none.
  String? operator [](String eventType) {
    final value = getProperty<JSAny?>(eventType.toJS);
    return value == null ? null : (value as JSString).toDart;
  }

  /// Sets the action name for [eventType].
  void operator []=(String eventType, String? actionName) {
    setProperty(eventType.toJS, actionName?.toJS);
  }
}

/// Map from jsaction annotation to a parsed map from event name to action
/// name. (Keyed by the attribute text, so a Dart map is fine here.)
final Map<String, ActionMap> _parseCache = <String, ActionMap>{};

/// Reads the jsaction parser cache from the given DOM Element.
ActionMap? get(web.Element element) =>
    element.getProperty<ActionMap?>(Property.jsaction.toJS);

/// Reads the jsaction parser cache for the given DOM element. If no cache is
/// yet present, creates an empty one.
///
/// Exported from the barrel as `getActionCache` (as Angular's index.ts does).
ActionMap getDefaulted(web.Element element) {
  final cache = get(element) ?? ActionMap();
  set(element, cache);
  return cache;
}

/// Writes the jsaction parser cache to the given DOM Element.
void set(web.Element element, ActionMap actionMap) {
  element.setProperty(Property.jsaction.toJS, actionMap);
}

/// Looks up the parsed action map from the source jsaction attribute value.
///
/// [text] is the unparsed jsaction attribute value. Returns the parsed
/// jsaction attribute value, if already present in the cache.
ActionMap? getParsed(String text) => _parseCache[text];

/// Inserts the parse result for the given source jsaction value into the
/// cache.
///
/// [text] is the unparsed jsaction attribute value and [parsed] the attribute
/// value parsed into the action map.
void setParsed(String text, ActionMap parsed) {
  _parseCache[text] = parsed;
}

/// Clears the jsaction parser cache from the given DOM Element.
void clear(web.Element element) {
  if (element.has(Property.jsaction)) {
    element.delete(Property.jsaction.toJS);
  }
}

/// Alias of [getDefaulted] (Angular's index.ts exports
/// `getDefaulted as getActionCache`).
ActionMap getActionCache(web.Element element) => getDefaulted(element);
