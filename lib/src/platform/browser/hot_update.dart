// The page's side of hot module replacement: `ngx serve` loads the new
// version of the generated libraries next to the running ones, calls
// `ngxReplaceMetadata` of `window` with each definition of both, then
// `ngxApplyReplacements` (see lib/src/cli/serve/client_script.dart). Only in
// development.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../../core/view/view.dart' show ComponentDef, ngDevModeEnabled, replaceAllMetadata;

bool _installed = false;

/// Publishes the hook, once per page.
void installHotUpdateHook() {
  if (!ngDevModeEnabled || _installed) return;
  _installed = true;
  globalContext['ngxReplaceMetadata'] = _replace.toJS;
  globalContext['ngxApplyReplacements'] = _apply.toJS;
}

final List<(ComponentDef<Object?>, ComponentDef<Object?>)> _replacements = [];

/// Adds [replacement], for the definition [current] of a component, to the
/// update. Other definitions (directives, pipes) have no view: they are the
/// same in both versions.
void _replace(ExternalDartReference<Object> current, ExternalDartReference<Object> replacement) {
  final from = current.toDartObject, to = replacement.toDartObject;
  if (from is ComponentDef && to is ComponentDef) _replacements.add((from, to));
}

/// Applies the update. False when the page has to be reloaded.
bool _apply() {
  final replacements = [..._replacements];
  _replacements.clear();
  return replaceAllMetadata(replacements);
}
