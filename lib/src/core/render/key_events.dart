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
  if (fullKeyCode.contains('code.')) {
    keycode = event.code;
    key = 'code.';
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
