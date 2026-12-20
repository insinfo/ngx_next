// Port of angular/packages/platform-browser/src/dom/events/key_events.ts
// (KeyEventsPlugin), independent of the DOM so it can be unit tested.
import 'renderer.dart';

const List<String> _modifierKeys = ['alt', 'control', 'meta', 'shift'];

const Map<String, String> _keyMap = {
  '\b': 'Backspace',
  '\t': 'Tab',
  '\x7F': 'Delete',
  '\x1B': 'Escape',
  'Del': 'Delete',
  'Esc': 'Escape',
  'Left': 'ArrowLeft',
  'Right': 'ArrowRight',
  'Up': 'ArrowUp',
  'Down': 'ArrowDown',
  'Menu': 'ContextMenu',
  'Scroll': 'ScrollLock',
  'Win': 'OS',
};

/// A [DomEvent] that knows the `KeyboardEvent.keyCode` (0 for none).
abstract interface class KeyCodeEvent {
  int get keyCode;
}

/// The names ngdart gives to the key codes other than those of the letters,
/// of the digits of the numeric keypad and of the function keys.
const Map<int, String> _keyCodeNames = {
  8: 'backspace', 9: 'tab', 12: 'clear', 13: 'enter', 16: 'shift', 17: 'control', 18: 'alt', 19: 'pause',
  20: 'capslock', 27: 'escape', 32: 'space', 33: 'pageup', 34: 'pagedown', 35: 'end', 36: 'home', 37:
  'arrowleft', 38: 'arrowup', 39: 'arrowright', 40: 'arrowdown', 45: 'insert', 46: 'delete', 91: 'os', 93:
  'contextmenu', 106: '*', 107: '+', 109: '-', 110: 'dot', 111: '/', 144: 'numlock', 145: 'scrolllock',
};

String? _keyCodeName(int code) {
  if (code >= 65 && code <= 90) return String.fromCharCode(code + 32);
  if (code >= 96 && code <= 105) return '${code - 96}';
  if (code >= 112 && code <= 123) return 'f${code - 111}';
  return _keyCodeNames[code];
}

/// The name the code generated for AngularDart gives to the key event
/// [eventName]: ngdart finds the key by its code, which is the same whatever
/// the keyboard layout and the modifiers (Alt+A is `å` on macOS). It ignores
/// the modifiers it does not know: `keydown.ctrl.enter` is `keydown.enter`.
String keyCodeEventName(String eventName) {
  var name = eventName;
  if (parseKeyEventName(name) == null) {
    final parts = name.split('.');
    if (parts.length < 3) return eventName;
    name = [
      parts.first,
      for (final part in parts.sublist(1, parts.length - 1))
        if (_modifierKeys.contains(part.toLowerCase())) part,
      parts.last,
    ].join('.');
    if (parseKeyEventName(name) == null) return eventName;
  }
  final dot = name.indexOf('.');
  return '${name.substring(0, dot)}.keycode${name.substring(dot)}';
}

/// The name in the template of a listener to [eventName] (see
/// [keyCodeEventName]).
String templateEventName(String eventName) => eventName.replaceFirst('.keycode.', '.');

bool _modifier(String name, DomEvent e) => switch (name) {
      'alt' => e.altKey,
      'control' => e.ctrlKey,
      'meta' => e.metaKey,
      'shift' => e.shiftKey,
      _ => false,
    };

/// Parsed `keydown.shift.enter`-style event name.
class KeyEventName {
  const KeyEventName(this.domEventName, this.fullKey);
  final String domEventName;
  final String fullKey;
}

String _normalizeKey(String keyName) => keyName == 'esc' ? 'escape' : keyName;

/// Returns null when [eventName] is not a key event with a key filter.
KeyEventName? parseKeyEventName(String eventName) {
  // Plain event names (most listeners) have no key filter.
  if (!eventName.contains('.')) return null;
  final parts = eventName.toLowerCase().split('.');
  final domEventName = parts.removeAt(0);
  if (parts.isEmpty || !(domEventName == 'keydown' || domEventName == 'keyup')) {
    return null;
  }
  final key = _normalizeKey(parts.removeLast());
  var fullKey = '';
  final codeIX = parts.indexOf('code');
  if (codeIX > -1) {
    parts.removeAt(codeIX);
    fullKey = 'code.';
  }
  if (parts.remove('keycode')) fullKey = 'keycode.';
  for (final modifierName in _modifierKeys) {
    final index = parts.indexOf(modifierName);
    if (index > -1) {
      parts.removeAt(index);
      fullKey += '$modifierName.';
    }
  }
  fullKey += key;
  if (parts.isNotEmpty || key.isEmpty) return null;
  return KeyEventName(domEventName, fullKey);
}

bool matchEventFullKeyCode(DomEvent event, String fullKeyCode) {
  final eventKey = event.key;
  String? keycode = eventKey == null ? null : (_keyMap[eventKey] ?? eventKey);
  var key = '';
  if (fullKeyCode.startsWith('code.')) {
    keycode = event.code;
    key = 'code.';
  }
  if (fullKeyCode.startsWith('keycode.')) {
    key = 'keycode.';
    // An event created by code may have a key without its code. The other
    // codes without a name match nothing, as in ngdart.
    if (event is KeyCodeEvent && (event as KeyCodeEvent).keyCode != 0) {
      keycode = _keyCodeName((event as KeyCodeEvent).keyCode);
    }
  }
  if (keycode == null || keycode.isEmpty) return false;
  keycode = keycode.toLowerCase();
  if (keycode == ' ') {
    keycode = 'space';
  } else if (keycode == '.') {
    keycode = 'dot';
  }
  for (final modifierName in _modifierKeys) {
    if (modifierName != keycode && _modifier(modifierName, event)) {
      key += '$modifierName.';
    }
  }
  key += keycode;
  return key == fullKeyCode;
}
