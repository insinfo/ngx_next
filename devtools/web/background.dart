// Background service worker (port of shell-browser/src/app/background.ts):
// pipes DevTools panels to content scripts and sets the action popup from
// the page detection result.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_devtools/src/shell/chrome.dart';
import 'package:ngx_devtools/src/shell/chrome_ports.dart';
import 'package:ngx_devtools/src/shell/tab_manager.dart';

String popupFor(JSObject detection) {
  bool flag(String name) => detection[name]?.dartify() == true;
  if (!flag('isAngular')) return 'not-angular.html';
  if (!flag('isIvy') || !flag('isSupportedAngularVersion')) return 'unsupported.html';
  if (!flag('isDebugMode')) return 'production.html';
  return 'supported.html';
}

void main() {
  final c = chromeOrNull;
  if (c == null) return;
  final runtime = c.runtime;
  final action = c.action;

  runtime.onMessage.addListener(((JSAny? request, MessageSender? sender) {
    if (request == null || !request.typeofEquals('object')) return;
    final req = request as JSObject;
    if (req['isAngularDevTools']?.dartify() != true) return;
    final tabId = sender?.tab?.id;
    if (tabId != null && action != null) {
      action.setPopup(SetPopupDetails(tabId: tabId, popup: 'popups/${popupFor(req)}'));
      // TODO(ngx): switch the action icon to the colored variant like
      // Angular DevTools (needs the colored/bw icon pairs).
    }
  }).toJS);

  final manager = TabManager({}, extensionUrl: runtime.getURL(''), codec: const JsWireCodec(), log: _log);
  runtime.onConnect.addListener(((ChromePort port) => manager.handleConnect(ChromeExtPort(port))).toJS);
  // TODO(ngx): Angular's BreakpointManager (chrome.debugger based "set
  // breakpoint on directive / route guard") is not ported.
}

void _log(String m) => (globalContext['console'] as JSObject).callMethod('log'.toJS, m.toJS);
