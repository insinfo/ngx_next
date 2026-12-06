// `ngx.json`: optional project configuration at the package root, read by
// `ngx build` / `ngx watch` / `ngx serve` and the language server. Option
// names follow the Angular CLI application builder options in angular.json:
//
//   {
//     "inlineStyleLanguage": "scss",
//     "stylePreprocessorOptions": {
//       "includePaths": ["lib/styles"],
//       "sass": {
//         "silenceDeprecations": ["import"],
//         "fatalDeprecations": [],
//         "futureDeprecations": []
//       }
//     }
//   }
//
// Command line options override it.
import 'dart:convert';
import 'dart:io';

import '../compiler/styles/style_options.dart';

/// The name of the project configuration file.
const String projectConfigFile = 'ngx.json';

/// The stylesheet options of the package at [root]: `ngx.json` (when
/// present), overridden by [inlineStyleLanguage] and [includePaths] (command
/// line options) when given. Throws a [FormatException] for an invalid
/// configuration.
StyleOptions loadStyleOptions(String root, {String? inlineStyleLanguage, List<String>? includePaths}) {
  final file = File('$root${Platform.pathSeparator}$projectConfigFile');
  var options = StyleOptions();
  if (file.existsSync()) {
    final Object? json;
    try {
      json = jsonDecode(file.readAsStringSync());
    } on FormatException catch (e) {
      throw FormatException('$projectConfigFile: invalid JSON: ${e.message}');
    }
    if (json is! Map<String, Object?>) throw const FormatException('$projectConfigFile: expected a JSON object.');
    options = _styleOptions(json);
  }
  if (inlineStyleLanguage != null) options = options.copyWith(inlineStyleLanguage: _language(inlineStyleLanguage, '--inline-style-language'));
  if (includePaths != null && includePaths.isNotEmpty) options = options.copyWith(includePaths: includePaths);
  return options;
}

StyleOptions _styleOptions(Map<String, Object?> json) {
  final language = json['inlineStyleLanguage'];
  final pre = json['stylePreprocessorOptions'];
  if (pre != null && pre is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "stylePreprocessorOptions" must be an object.');
  }
  final preMap = pre as Map<String, Object?>?;
  final sass = preMap?['sass'];
  if (sass != null && sass is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "stylePreprocessorOptions.sass" must be an object.');
  }
  final sassMap = sass as Map<String, Object?>?;
  return StyleOptions(
    inlineStyleLanguage: language == null
        ? StyleLanguage.css
        : _language(language is String ? language : '$language', '"inlineStyleLanguage"'),
    includePaths: _strings(preMap?['includePaths'], 'stylePreprocessorOptions.includePaths'),
    silenceDeprecations: _strings(sassMap?['silenceDeprecations'], 'stylePreprocessorOptions.sass.silenceDeprecations'),
    fatalDeprecations: _strings(sassMap?['fatalDeprecations'], 'stylePreprocessorOptions.sass.fatalDeprecations'),
    futureDeprecations: _strings(sassMap?['futureDeprecations'], 'stylePreprocessorOptions.sass.futureDeprecations'),
  );
}

StyleLanguage _language(String value, String what) =>
    StyleLanguage.tryParse(value) ??
    (throw FormatException('$what must be css, scss, sass or less, got "$value".'));

List<String> _strings(Object? value, String what) {
  if (value == null) return const [];
  if (value is List && value.every((e) => e is String)) return value.cast<String>();
  throw FormatException('$projectConfigFile: "$what" must be a list of strings.');
}
