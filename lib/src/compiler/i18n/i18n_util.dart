// Ported from angular/packages/compiler/src/render3/view/i18n/util.ts (and `toPublicName` from
// angular/packages/compiler/src/i18n/serializers/xmb.ts, which re-exports it).
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
//
// The output-AST helpers of util.ts (`placeholdersToParams`, `formatI18nPlaceholderNamesInMap`)
// produce `o.LiteralExpr`s; ngx's code generator has no output AST, so generic versions are
// provided instead.
// ignore_for_file: constant_identifier_names

import '../ml_parser/ast.dart' as html;
import 'i18n_ast.dart' as i18n;

/// Name of the i18n attributes
const String I18N_ATTR = 'i18n';
const String I18N_ATTR_PREFIX = 'i18n-';

/// Prefix of var expressions used in ICUs
const String I18N_ICU_VAR_PREFIX = 'VAR_';

bool isI18nAttribute(String name) => name == I18N_ATTR || name.startsWith(I18N_ATTR_PREFIX);

bool hasI18nAttrs(html.Element node) => node.attrs.any((attr) => isI18nAttribute(attr.name));

/// The root ICU node of an ICU message.
///
/// TS declares the result as `i18n.IcuPlaceholder` but an ICU message (a single expansion) always
/// has an [i18n.Icu] as its only node, which is what is returned (and what gets its
/// [i18n.Icu.name] assigned by the `I18nMetaVisitor`).
i18n.Icu icuFromI18nMessage(i18n.Message message) => message.nodes[0] as i18n.Icu;

/// Converts a map of placeholder name -> values into the params used by the i18n runtime: a single
/// value as is, several values as `[v1|v2|...]` (TS returns `o.literal(...)`s).
Map<String, String> placeholdersToParams(Map<String, List<String>> placeholders) {
  final params = <String, String>{};
  placeholders.forEach((key, values) {
    params[key] = values.length > 1 ? '[${values.join('|')}]' : values[0];
  });
  return params;
}

/// Format the placeholder names in a map of placeholders to expressions.
///
/// The placeholder names are converted from "internal" format (e.g. `START_TAG_DIV_1`) to
/// "external" format (e.g. `startTagDiv_1`).
Map<String, T> formatI18nPlaceholderNamesInMap<T>(Map<String, T>? params, bool useCamelCase) {
  final formatted = <String, T>{};
  if (params != null && params.isNotEmpty) {
    params.forEach((key, value) {
      formatted[formatI18nPlaceholderName(key, useCamelCase)] = value;
    });
  }
  return formatted;
}

final RegExp _DIGITS = RegExp(r'^\d+$');

/// Converts internal placeholder names to public-facing format
/// (for example to use in goog.getMsg call).
/// Example: `START_TAG_DIV_1` is converted to `startTagDiv_1`.
String formatI18nPlaceholderName(String name, [bool useCamelCase = true]) {
  final publicName = toPublicName(name);
  if (!useCamelCase) {
    return publicName;
  }
  final chunks = publicName.split('_');
  if (chunks.length == 1) {
    // if no "_" found - just lowercase the value
    return name.toLowerCase();
  }
  String? postfix;
  // eject last element if it's a number
  if (_DIGITS.hasMatch(chunks[chunks.length - 1])) {
    postfix = chunks.removeLast();
  }
  var raw = chunks.removeAt(0).toLowerCase();
  if (chunks.isNotEmpty) {
    raw += chunks
        .map((c) => c.isEmpty ? '' : c[0].toUpperCase() + c.substring(1).toLowerCase())
        .join('');
  }
  return postfix != null && postfix.isNotEmpty ? '${raw}_$postfix' : raw;
}

final RegExp _NON_PUBLIC_CHARS = RegExp('[^A-Z0-9_]');

/// XMB/XTB placeholders can only contain A-Z, 0-9 and _
String toPublicName(String internalName) =>
    internalName.toUpperCase().replaceAll(_NON_PUBLIC_CHARS, '_');
