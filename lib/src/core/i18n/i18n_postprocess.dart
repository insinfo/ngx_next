// Ported from angular/packages/core/src/render3/i18n/i18n_postprocess.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// Pure Dart (no DOM): used by generated code at runtime (`$localize` mode) and by the ngx compiler
// to post-process messages translated at build time (inline mode).

// i18nPostprocess consts
const int _rootTemplateId = 0;
final RegExp _ppMultiValuePlaceholdersRegexp = RegExp('\\[(\uFFFD.+?\uFFFD?)\\]');
final RegExp _ppPlaceholdersRegexp = RegExp('\\[(\uFFFD.+?\uFFFD?)\\]|(\uFFFD\\/?\\*\\d+:\\d+\uFFFD)');
final RegExp _ppIcuVarsRegexp = RegExp(r'({\s*)(VAR_(PLURAL|SELECT)(_\d+)?)(\s*,)');
final RegExp _ppIcuPlaceholdersRegexp = RegExp(r'{([A-Z0-9_]+)}');
final RegExp _ppIcusRegexp = RegExp('\uFFFDI18N_EXP_(ICU(_\\d+)?)\uFFFD');
final RegExp _ppCloseTemplateRegexp = RegExp(r'\/\*');
final RegExp _ppTemplateIdRegexp = RegExp(r'\d+\:(\d+)');

/// Handles message string post-processing for internationalization.
///
/// Handles message string post-processing by transforming it from intermediate
/// format (that might contain some markers that we need to replace) to the final
/// form, consumable by the i18n runtime. Post processing steps include:
///
/// 1. Resolve all multi-value cases (like `[�*1:1��#2:1�|�#4:1�|�5�]`)
/// 2. Replace all ICU vars (like "VAR_PLURAL")
/// 3. Replace all placeholders used inside ICUs in a form of `{PLACEHOLDER}`
/// 4. Replace all ICU references with corresponding values (like `�ICU_EXP_ICU_1�`)
///    in case multiple ICUs have the same placeholder name
///
/// [message] Raw translation string for post processing.
/// [replacements] Set of replacements that should be applied: a `String` or, for ICU references
/// (step 4), a `List<String>` consumed in order.
///
/// Returns the transformed string that can be consumed by the i18n runtime.
String i18nPostprocess(String message, [Map<String, Object> replacements = const <String, Object>{}]) {
  // Step 1: resolve all multi-value placeholders like [�#5�|�*1:1��#2:1�|�#4:1�]
  //
  // Note: due to the way we process nested templates (BFS), multi-value placeholders are typically
  // grouped by templates, for example: [�#5�|�#6�|�#1:1�|�#3:2�] where �#5� and �#6� belong to root
  // template, �#1:1� belong to nested template with index 1 and �#1:2� - nested template with index
  // 3. However in real templates the order might be different: i.e. �#1:1� and/or �#3:2� may go in
  // front of �#6�. The post processing step restores the right order by keeping track of the
  // template id stack and looks for placeholders that belong to the currently active template.
  var result = message;
  if (_ppMultiValuePlaceholdersRegexp.hasMatch(message)) {
    final matches = <String, List<(int, bool, String)>>{};
    final templateIdsStack = <int>[_rootTemplateId];
    result = result.replaceAllMapped(_ppPlaceholdersRegexp, (m) {
      final content = m[1] ?? m[2]!;
      final placeholders = matches[content] ?? <(int, bool, String)>[];
      if (placeholders.isEmpty) {
        for (final placeholder in content.split('|')) {
          final match = _ppTemplateIdRegexp.firstMatch(placeholder);
          final templateId = match != null ? int.parse(match[1]!) : _rootTemplateId;
          final isCloseTemplateTag = _ppCloseTemplateRegexp.hasMatch(placeholder);
          placeholders.add((templateId, isCloseTemplateTag, placeholder));
        }
        matches[content] = placeholders;
      }

      if (placeholders.isEmpty) {
        throw StateError('i18n postprocess: unmatched placeholder - $content');
      }

      final currentTemplateId = templateIdsStack[templateIdsStack.length - 1];
      var idx = 0;
      // find placeholder index that matches current template id
      for (var i = 0; i < placeholders.length; i++) {
        if (placeholders[i].$1 == currentTemplateId) {
          idx = i;
          break;
        }
      }
      // update template id stack based on the current tag extracted
      final (templateId, isCloseTemplateTag, placeholder) = placeholders[idx];
      if (isCloseTemplateTag) {
        templateIdsStack.removeLast();
      } else if (currentTemplateId != templateId) {
        templateIdsStack.add(templateId);
      }
      // remove processed tag from the list
      placeholders.removeAt(idx);
      return placeholder;
    });
  }

  // return current result if no replacements specified
  if (replacements.isEmpty) {
    return result;
  }

  // Step 2: replace all ICU vars (like "VAR_PLURAL")
  result = result.replaceAllMapped(_ppIcuVarsRegexp, (m) {
    final key = m[2]!;
    final value = replacements[key];
    return value != null ? '${m[1]}$value${m[5]}' : m[0]!;
  });

  // Step 3: replace all placeholders used inside ICUs in a form of {PLACEHOLDER}
  result = result.replaceAllMapped(_ppIcuPlaceholdersRegexp, (m) {
    final value = replacements[m[1]!];
    return value != null ? '$value' : m[0]!;
  });

  // Step 4: replace all ICU references with corresponding values (like �ICU_EXP_ICU_1�) in case
  // multiple ICUs have the same placeholder name
  final lists = <String, List<Object?>>{};
  result = result.replaceAllMapped(_ppIcusRegexp, (m) {
    final key = m[1]!;
    final value = replacements[key];
    if (value != null) {
      final list = lists[key] ??= List<Object?>.of(value as List<Object?>);
      if (list.isEmpty) {
        throw StateError('i18n postprocess: unmatched ICU - ${m[0]} with key: $key');
      }
      return '${list.removeAt(0)}';
    }
    return m[0]!;
  });

  return result;
}
