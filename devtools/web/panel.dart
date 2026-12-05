// Entry point of the DevTools panel page (panel.html): an ngx_next app
// talking to the background service worker over a Chrome port named after
// the inspected tab (shell-browser/src/app/app.config.ts).
import 'package:ngx_devtools/src/panel/app.ngx.dart';
import 'package:ngx_devtools/src/panel/devtools_client.dart';
import 'package:ngx_devtools/src/shell/chrome.dart';
import 'package:ngx_devtools/src/shell/chrome_ports.dart';
import 'package:ngx_next/browser.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/devtools_protocol.dart';

Future<void> main() async {
  final tabId = chrome.devtools!.inspectedWindow.tabId;
  final port = chrome.runtime.connect(ConnectInfo(name: '$tabId'));
  final MessageBus bus = PriorityAwareMessageBus(ChromeMessageBus(port));
  final client = DevToolsClient(bus, inspectedTabId: tabId);
  // TODO(ngx): deep links (`angular-devtools://component/<id>` from the
  // performance panel) are not handled; the backend does not emit
  // instance ids yet.
  await bootstrapApplication(DevToolsAppNgDef, providers: [ValueProvider(DevToolsClient, client)]);
}
