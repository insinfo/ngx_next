// Port of angular/packages/core/primitives/signals/src/formatter.ts: renders
// signals in the console of the browser as `Signal(value)`.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../../core/debug/debug.dart' show debugClassNameOf, debugNodeAdapter;
import '../../core/signals/api.dart' show Signal, reactiveNodeOf;
import '../../core/signals/primitives/computed.dart' show ComputedNode;
import '../../core/signals/primitives/linked_signal.dart' show LinkedSignalNode;
import 'debug_global_utils.dart' show dartObjectOfDebugValue, toJsDebugValue;

bool _installed = false;

/// Installs the formatter of signals, which shows them in an easy-to-read form
/// when the custom formatters are enabled in the settings of the DevTools
/// (Chrome and Firefox).
///
/// Dart objects logged by an application are JS objects for the browser only
/// when it is compiled to JavaScript: with dart2wasm, only the signals given
/// by the `ng` debug utilities are formatted.
///
/// See https://firefox-source-docs.mozilla.org/devtools-user/custom_formatters/index.html.
void installDevToolsSignalFormatter() {
  if (_installed) return;
  _installed = true;
  final existing = globalContext['devtoolsFormatters'];
  final JSArray<JSAny?> formatters;
  if (existing != null && existing.isA<JSArray>()) {
    formatters = existing as JSArray<JSAny?>;
  } else {
    globalContext['devtoolsFormatters'] = formatters = <JSAny?>[].toJS;
  }
  formatters.callMethod<JSAny?>(
      'push'.toJS,
      JSObject()
        ..['header'] = _header.toJS
        ..['hasBody'] = _hasBody.toJS
        ..['body'] = _body.toJS);
}

/// The signal [value] is or stands for (see `toJsDebugValue`).
Signal<Object?>? _signalOf(JSAny? value) {
  if (value == null || !(value.typeofEquals('object') || value.typeofEquals('function'))) return null;
  // ignore: unnecessary_cast
  final Object object = value as Object;
  if (object is Signal<Object?>) return object;
  // With dart2js, the other Dart objects are not `JSObject`s either.
  // ignore: invalid_runtime_check_with_js_interop_types
  if (object is! JSObject) return null;
  final unwrapped = dartObjectOfDebugValue(object);
  return unwrapped is Signal<Object?> ? unwrapped : null;
}

bool _skips(JSAny? config) {
  if (config == null || !config.typeofEquals('object')) return false;
  return (config as JSObject)['ngSkipFormatting']?.dartify() == true;
}

JSArray<JSAny?> _element(String tag, JSObject attributes, List<JSAny?> children) =>
    [tag.toJS, attributes, ...children].toJS;

JSObject _style(String style) => JSObject()..['style'] = style.toJS;

JSArray<JSAny?> _object(JSAny? object, [JSObject? config]) {
  final reference = JSObject()..['object'] = object;
  if (config != null) reference['config'] = config;
  return ['object'.toJS, reference].toJS;
}

// The parameters are optional: JavaScript callers may omit `config`.

/// Null when the formatter does not apply.
JSAny? _header([JSAny? value, JSAny? config]) {
  if (_skips(config)) return null;
  final signal = _signalOf(value);
  return signal == null ? null : _format(signal);
}

JSAny _format(Signal<Object?> signal) {
  final Object? value;
  try {
    value = signal();
  } catch (e) {
    return ['span'.toJS, 'Signal(⚠️ Error): $e'.toJS].toJS;
  }
  final node = reactiveNodeOf(signal);
  final kind = node is ComputedNode<Object?> || node is LinkedSignalNode<Object?, Object?> ? 'Computed' : 'Signal';
  final JSAny preview;
  if (value is Signal<Object?>) {
    preview = _format(value);
  } else if (value is String || value is num || value is bool) {
    // The browser highlights the primitives.
    preview = _object(toJsDebugValue(value));
  } else {
    preview = _preview(value).toJS;
  }
  return _element('span', JSObject(), [
    _element('span', JSObject(), ['$kind('.toJS]),
    preview,
    _element('span', JSObject(), [')'.toJS]),
  ]);
}

String _preview(Object? value) {
  if (value == null) return 'null';
  if (value is List<Object?>) return 'Array(${value.length})';
  if (value is Map<Object?, Object?>) return '{…}';
  if (value is Function) return '() => {…}';
  if (debugNodeAdapter.isNode(value)) {
    final tagName = (value as JSObject)['tagName'];
    return tagName == null ? '${value['nodeName']?.dartify()}' : '<${'${tagName.dartify()}'.toLowerCase()}>';
  }
  return '${debugClassNameOf(value)} {}';
}

bool _hasBody([JSAny? value, JSAny? config]) {
  final signal = _signalOf(value);
  if (signal == null) return false;
  try {
    signal();
  } catch (_) {
    return false;
  }
  return !_skips(config);
}

JSAny? _body([JSAny? value, JSAny? config]) {
  final signal = _signalOf(value);
  if (signal == null) return null;
  // A system color, to fit the theme of the DevTools of Chromium; the other
  // browsers use the default color.
  const color = 'color: var(--sys-color-primary)';
  const indent = 'padding-left: .5rem;';
  return _element('div', _style('background: #FFFFFF10; padding-left: 4px; padding-top: 2px; padding-bottom: 2px;'), [
    _element('div', _style(color), ['Signal value: '.toJS]),
    _element('div', _style(indent), [_object(toJsDebugValue(signal()))]),
    _element('div', _style(color), ['Signal object: '.toJS]),
    _element('div', _style(indent), [_object(value, JSObject()..['ngSkipFormatting'] = true.toJS)]),
  ]);
}
