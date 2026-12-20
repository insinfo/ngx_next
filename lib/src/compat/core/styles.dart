// ngdart 8.0.0-dev.4 lib/src/core/linker/style_encapsulation.dart.
library;

import '../../core/render/shared_styles_host.dart' show SharedStylesHost;
import '../../core/view/view.dart' show ngDevModeEnabled;

/// Removes the styles of every component from the page, typically to reset
/// its `<style>` elements between tests. Only in development mode.
void debugClearComponentStyles() {
  if (!ngDevModeEnabled) throw StateError('debugClearComponentStyles() should only be used in development mode.');
  SharedStylesHost.debugClear();
}
