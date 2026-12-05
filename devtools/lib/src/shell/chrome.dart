// Minimal dart:js_interop bindings for the Chrome extension APIs the
// DevTools shell uses (package:web covers the DOM only).
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// `globalThis.chrome`, or null outside an extension context.
Chrome? get chromeOrNull {
  final c = globalContext['chrome'];
  return c == null ? null : c as Chrome;
}

Chrome get chrome {
  final c = chromeOrNull;
  if (c == null) throw StateError('chrome.* APIs are not available in this context');
  return c;
}

extension type Chrome._(JSObject _) implements JSObject {
  external ChromeRuntime get runtime;
  external ChromeDevtools? get devtools;
  external ChromeAction? get action;
}

extension type ChromeRuntime._(JSObject _) implements JSObject {
  external String? get id;
  external ChromePort connect([ConnectInfo? info]);
  external JSPromise<JSAny?>? sendMessage(JSAny? message);
  external String getURL(String path);
  external ChromeEvent get onConnect;
  external ChromeEvent get onMessage;
}

extension type ConnectInfo._(JSObject _) implements JSObject {
  external factory ConnectInfo({String name});
}

/// `chrome.events.Event`.
extension type ChromeEvent._(JSObject _) implements JSObject {
  external void addListener(JSFunction callback);
  external void removeListener(JSFunction callback);
}

/// `chrome.runtime.Port`.
extension type ChromePort._(JSObject _) implements JSObject {
  external String get name;
  external MessageSender? get sender;
  external void postMessage(JSAny? message);
  external void disconnect();
  external ChromeEvent get onMessage;
  external ChromeEvent get onDisconnect;
}

/// `chrome.runtime.MessageSender`.
extension type MessageSender._(JSObject _) implements JSObject {
  external ChromeTab? get tab;
  external int? get frameId;
  external String? get url;
}

extension type ChromeTab._(JSObject _) implements JSObject {
  external int? get id;
}

extension type ChromeDevtools._(JSObject _) implements JSObject {
  external InspectedWindow get inspectedWindow;
  external DevtoolsPanels get panels;
}

extension type InspectedWindow._(JSObject _) implements JSObject {
  external int get tabId;
}

extension type DevtoolsPanels._(JSObject _) implements JSObject {
  external String? get themeName;
  external void create(String title, String iconPath, String pagePath, [JSFunction? callback]);
}

/// `chrome.devtools.panels.ExtensionPanel`.
extension type ExtensionPanel._(JSObject _) implements JSObject {
  external ChromeEvent get onShown;
  external ChromeEvent get onHidden;
}

extension type ChromeAction._(JSObject _) implements JSObject {
  external void setPopup(SetPopupDetails details);
}

extension type SetPopupDetails._(JSObject _) implements JSObject {
  external factory SetPopupDetails({int tabId, String popup});
}

/// Builds the wire message Angular DevTools exchanges over Chrome ports and
/// `window.postMessage`: `{topic, args, __ignore_ng_zone__, __NG_DEVTOOLS_EVENT__}`.
JSObject devtoolsMessage(String topic, JSAny? args, {String? source}) {
  final m = JSObject();
  if (source != null) m['source'] = source.toJS;
  m['topic'] = topic.toJS;
  m['args'] = args;
  m['__ignore_ng_zone__'] = true.toJS;
  m['__NG_DEVTOOLS_EVENT__'] = true.toJS;
  return m;
}

/// `message.topic` of a wire message, or null.
String? wireTopic(JSAny? message) {
  if (message == null || !message.typeofEquals('object')) return null;
  final t = (message as JSObject)['topic'];
  return t != null && t.typeofEquals('string') ? (t as JSString).toDart : null;
}

/// `message.args` of a wire message (raw JS).
JSAny? wireArgs(JSAny? message) {
  if (message == null || !message.typeofEquals('object')) return null;
  return (message as JSObject)['args'];
}
