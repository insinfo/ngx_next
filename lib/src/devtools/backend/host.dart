// Platform services of the DevTools backend. The browser implementation
// (browser/browser_host.dart) draws overlays, hooks the inspector to mouse
// events and talks to the console; the default one is headless (VM tests,
// server rendering).
import '../protocol/messages.dart' show ElementPosition;
import 'directive_forest.dart';

/// Callbacks of the element inspector (Angular's
/// `ComponentInspectorOptions`).
class ComponentInspectorOptions {
  const ComponentInspectorOptions({required this.onComponentEnter, required this.onComponentSelect, required this.onComponentLeave});

  final void Function(int id) onComponentEnter;
  final void Function(int id) onComponentSelect;
  final void Function() onComponentLeave;
}

abstract class DevToolsHost {
  const DevToolsHost();

  /// Whether [element] is a custom element (`customElements.get`).
  bool isCustomElement(Object element) => false;

  /// Logs [message] at [level] ('log', 'info', 'warn', 'debug', 'error').
  void log(String level, Object? message, [List<Object?> extra = const []]);

  /// Starts the click-to-select element inspector.
  void startInspecting(ComponentInspectorOptions options) {}

  void stopInspecting() {}

  /// Highlights [element] with an overlay labelled [label].
  void highlight(Object element, String label) {}

  /// Removes every highlight overlay.
  void removeAllHighlights() {}

  /// Exposes the last selected nodes as `$ng0`..`$ng4`.
  void setConsoleReference(ComponentTreeNode? node, ElementPosition position) {}

  /// Logs [value] to the console (`logValue`, `logProvider`).
  void consoleLog(Object? value, {String? group}) => log('log', value);
}

/// Headless host: logs with `print`, no overlays.
class HeadlessDevToolsHost extends DevToolsHost {
  const HeadlessDevToolsHost({this.verbose = false});

  final bool verbose;

  @override
  void log(String level, Object? message, [List<Object?> extra = const []]) {
    // ignore: avoid_print
    if (verbose || level == 'error' || level == 'warn') print('[ngx devtools] $level: $message ${extra.join(' ')}');
  }
}
