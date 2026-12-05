// Ported from angular/packages/localize/tools/src/extract/translation_files/format_options.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'dart:convert';

typedef FormatOptions = Map<String, String>;

/// A valid option: its key and allowed values (TS: `[key: string, values: string[]]`).
typedef ValidOption = (String key, List<String> values);
typedef ValidOptions = List<ValidOption>;

/// Thrown by [validateOptions].
class FormatOptionsError extends Error {
  FormatOptionsError(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Check that the given [options] are allowed based on the given [validOptions].
///
/// [name] The name of the serializer that is receiving the options.
void validateOptions(
    String name, ValidOptions validOptions, FormatOptions options) {
  final validOptionsMap = <String, List<String>>{
    for (final option in validOptions) option.$1: option.$2,
  };
  for (final option in options.keys) {
    final validOptionValues = validOptionsMap[option];
    if (validOptionValues == null) {
      throw FormatOptionsError('Invalid format option for $name: "$option".\n'
          'Allowed options are ${jsonEncode(validOptionsMap.keys.toList())}.');
    }
    final optionValue = options[option]!;
    if (!validOptionValues.contains(optionValue)) {
      throw FormatOptionsError(
          'Invalid format option value for $name: "$option".\n'
          'Allowed option values are ${jsonEncode(validOptionValues)} but received "$optionValue".');
    }
  }
}

/// Parse the given [optionString] into a collection of [FormatOptions].
FormatOptions parseFormatOptions([String? optionString = '{}']) {
  final decoded = jsonDecode(optionString ?? '{}');
  return (decoded as Map<String, Object?>)
      .map((k, v) => MapEntry(k, v! as String));
}
