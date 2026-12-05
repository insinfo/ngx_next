// The extension's `devtools_page` (port of shell-browser/src/devtools.ts):
// creates the panel.
import 'dart:js_interop';

import 'package:ngx_devtools/src/shell/chrome.dart';

void main() {
  final panels = chrome.devtools!.panels;
  final dark = panels.themeName == 'dark';
  // TODO(ngx): setOpenResourceHandler deep links (see panel.dart).
  panels.create('ngx', dark ? 'assets/icon16.png' : 'assets/icon-bw16.png', 'panel.html', ((JSAny? _) {}).toJS);
}
