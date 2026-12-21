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
//     },
//     "optimization": false,
//     "sourceMap": false,
//     "extendedDiagnostics": {
//       "defaultCategory": "warning",
//       "checks": {"unusedLetDeclaration": "suppress"}
//     },
//     "i18n": {
//       "sourceLocale": "pt",
//       "locales": {"fr": "messages.fr.xlf"}
//     },
//     "browserslist": ["last 2 versions", "not dead"],
//     "localize": true,
//     "i18nMissingTranslation": "warning",
//     "serve": {"port": 4200, "proxyConfig": "proxy.conf.json"},
//     "configurations": {
//       "production": {"optimization": true, "sourceMap": false},
//       "development": {"optimization": false, "sourceMap": true}
//     }
//   }
//
// `optimization` is a boolean or `{"styles": <boolean or {"minify",
// "inlineCritical", "removeSpecialComments"}>}` (`scripts` and `fonts` are
// accepted and ignored), normalized like the CLI's `normalizeOptimization`.
// `sourceMap` is a boolean or `{"styles", "hidden", "vendor",
// "sourcesContent"}` (`scripts` is accepted and ignored), normalized like
// `normalizeSourceMaps` (`sourcesContent` defaults to true, as esbuild does
// when the CLI leaves it undefined). Both default to false here (the CLI
// defaults `optimization` to true), so a build without a configuration
// produces the stylesheets as compiled.
//
// `browserslist` has the queries of the browsers the stylesheets are for; none
// (`[]`) leaves the CSS as it is. Without it they come from the browserslist
// configuration of the project, as in the CLI (`.browserslistrc`,
// `browserslist` or package.json), else they are the ones Angular supports.
//
// `extendedDiagnostics` is Angular's compiler option of the same name: the
// category (`warning`, `error` or `suppress`) of the extended template
// diagnostics, by name (see `compiler/ngx/extended_diagnostics.dart`).
// `strictUnclaimedEventNames` (false by default) is Angular's too: whether an
// event that looks like a misspelled output is an error, and so is
// `enableTemplateSourceLocations` (false by default): whether the elements get
// a `data-ng-source-location` attribute telling where their template declares
// them (`<path>@o:<offset>,l:<line>,c:<column>`, 0-based), for tools.
// `i18nNormalizeLineEndingsInICUs` (false by default), also of Angular,
// normalizes the line endings of the ICU expressions of template files.
// `defaultChangeDetection` is not Angular's: `onPush` (the default, as in
// Angular 22) or `eager`, the change detection of the components without a
// `changeDetection`, e.g. for a package moved from AngularDart. Angular only
// has the per-component `ChangeDetectionStrategy.Eager` (see
// `ngx migrate change-detection-eager`).
//
// `i18n` is the one of an Angular project: `sourceLocale` (a locale, or
// `{"code", "subPath"}`; `en-US` by default) and `locales`, with the
// translation files of each one (a path, an array of paths, or
// `{"translation", "subPath"}`). `baseHref` is that of the index.html of the
// application output (see below). `localize` selects the locales of a build: true for
// all of them, or an array; `i18nMissingTranslation` and
// `i18nDuplicateTranslation` are `warning` (the default), `error` or `ignore`.
//
// `serve` has options of the CLI's `serve` target: `port`, `host`, `open`,
// `ssl`, `sslCert`, `sslKey` and `proxyConfig`.
//
// Configurations (`ngx build|watch|serve -c <name>[,<name>...]`) override
// the top-level options they set, in order, like angular.json's target
// configurations. `production` and `development` are built in (with the
// values above) unless ngx.json defines them. `ngx watch` and `ngx serve`
// use `development` when no configuration is given; `ngx build` none.
// Command line options override everything.
//
// The options of the application output of `ngx build` (`browser`,
// `outputPath`, `outputHashing`, `baseHref`, `deployUrl`, `index`, `assets`,
// `subresourceIntegrity`, `crossOrigin`, `extractLicenses`,
// `deleteOutputPath`, `compiler`, `compilerOptions`, and the `scripts` and
// `fonts` of `optimization` and `scripts` of `sourceMap`) are read by
// `cli/application/options.dart`; with `browser`, `ngx build` uses
// `defaultConfiguration` (default: `production`) when no configuration is
// given. The built-in `production` also has `"outputHashing": "all"` and
// `development` `"extractLicenses": false`, as in the angular.json of
// `ng new`.
import 'dart:convert';
import 'dart:io';

import '../compiler/ngx/extended_diagnostics.dart';
import '../compiler/styles/browser_targets.dart' show loadBrowserTargets;
import '../compiler/styles/style_options.dart';
import '../localize/tools/diagnostics.dart' show DiagnosticHandlingStrategy;
import 'localize.dart' show LocaleOutput;

/// The name of the project configuration file.
const String projectConfigFile = 'ngx.json';

/// The configurations every project has (see the file comment), unless its
/// ngx.json defines one with the same name.
const Map<String, Map<String, Object?>> builtInConfigurations = {
  'production': {'optimization': true, 'sourceMap': false, 'outputHashing': 'all'},
  'development': {'optimization': false, 'sourceMap': true, 'extractLicenses': false},
};

/// The stylesheet options of the package at [root]: `ngx.json` (when
/// present) with the [configurations] applied in order, overridden by the
/// command line options [optimization], [sourceMap], [inlineStyleLanguage]
/// and [includePaths] when given. Throws a [FormatException] for an invalid
/// configuration or an unknown configuration name. [onWarning] gets the
/// warnings about the browsers of the project.
StyleOptions loadStyleOptions(String root,
    {String? inlineStyleLanguage,
    List<String>? includePaths,
    List<String> configurations = const [],
    bool? optimization,
    bool? sourceMap,
    void Function(String message)? onWarning}) {
  final options = _loadOptions(root, configurations);
  if (optimization != null) options['optimization'] = optimization;
  if (sourceMap != null) options['sourceMap'] = sourceMap;
  var styles = _styleOptions(root, options, onWarning);
  if (inlineStyleLanguage != null) styles = styles.copyWith(inlineStyleLanguage: _language(inlineStyleLanguage, '--inline-style-language'));
  if (includePaths != null && includePaths.isNotEmpty) styles = styles.copyWith(includePaths: includePaths);
  return styles;
}

/// The `extendedDiagnostics` option of the package at [root], with the
/// [configurations] applied in order. Throws a [FormatException] as
/// [loadStyleOptions] does.
ExtendedDiagnosticsOptions loadExtendedDiagnostics(String root, {List<String> configurations = const []}) {
  final options = _loadOptions(root, configurations);
  bool flag(String name) {
    final value = options[name] ?? false;
    if (value is! bool) throw FormatException('$projectConfigFile: "$name" must be true or false.');
    return value;
  }

  final strictEvents = flag('strictUnclaimedEventNames');
  final sourceLocations = flag('enableTemplateSourceLocations');
  final normalizeIcus = flag('i18nNormalizeLineEndingsInICUs');
  final eager = switch (options['defaultChangeDetection']) {
    null || 'onPush' => false,
    'eager' => true,
    _ => throw const FormatException('$projectConfigFile: "defaultChangeDetection" must be onPush or eager.'),
  };
  final json = options['extendedDiagnostics'];
  if (json == null) {
    return ExtendedDiagnosticsOptions(
        strictUnclaimedEventNames: strictEvents,
        enableTemplateSourceLocations: sourceLocations,
        i18nNormalizeLineEndingsInICUs: normalizeIcus,
        eagerByDefault: eager);
  }
  if (json is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "extendedDiagnostics" must be an object.');
  }
  _keys(json, const {'defaultCategory', 'checks'}, 'extendedDiagnostics');
  DiagnosticCategory category(Object? value, String what) =>
      DiagnosticCategory.values.asNameMap()[value] ??
      (throw FormatException('$projectConfigFile: "$what" must be warning, error or suppress.'));
  final checks = json['checks'];
  if (checks != null && checks is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "extendedDiagnostics.checks" must be an object.');
  }
  final names = ExtendedDiagnostic.values.asNameMap();
  return ExtendedDiagnosticsOptions(
    strictUnclaimedEventNames: strictEvents,
    enableTemplateSourceLocations: sourceLocations,
    i18nNormalizeLineEndingsInICUs: normalizeIcus,
    eagerByDefault: eager,
    defaultCategory: json['defaultCategory'] == null
        ? DiagnosticCategory.warning
        : category(json['defaultCategory'], 'extendedDiagnostics.defaultCategory'),
    checks: {
      for (final MapEntry(:key, :value) in (checks as Map<String, Object?>? ?? const {}).entries)
        names[key] ??
                (throw FormatException('$projectConfigFile: unknown check "extendedDiagnostics.checks.$key" '
                    '(expected ${names.keys.join(', ')}).')):
            category(value, 'extendedDiagnostics.checks.$key'),
    },
  );
}

/// The `serve` options of `ngx.json`.
class ServeSettings {
  const ServeSettings({this.port, this.host, this.open, this.ssl, this.sslCert, this.sslKey, this.proxyConfig});

  final int? port;
  final String? host;
  final bool? open;
  final bool? ssl;

  /// Paths, relative to the package root.
  final String? sslCert;
  final String? sslKey;
  final String? proxyConfig;
}

/// The `serve` options of the package at [root], with the [configurations]
/// applied in order: each one overrides the options it sets. Throws a
/// [FormatException] as [loadStyleOptions] does.
ServeSettings loadServeSettings(String root, {List<String> configurations = const []}) {
  final serve = _loadOptions(root, configurations)['serve'] as Map<String, Object?>? ?? const {};
  _keys(serve, const {'port', 'host', 'open', 'ssl', 'sslCert', 'sslKey', 'proxyConfig'}, 'serve');
  T? read<T>(String name, String expected) {
    final value = serve[name];
    if (value == null || value is T) return value as T?;
    throw FormatException('$projectConfigFile: "serve.$name" must be $expected.');
  }

  final port = read<int>('port', 'a port number');
  if (port != null && (port < 0 || port > 65535)) {
    throw FormatException('$projectConfigFile: "serve.port" must be a port number.');
  }
  return ServeSettings(
    port: port,
    host: read<String>('host', 'a string'),
    open: read<bool>('open', 'a boolean'),
    ssl: read<bool>('ssl', 'a boolean'),
    sslCert: read<String>('sslCert', 'a path'),
    sslKey: read<String>('sslKey', 'a path'),
    proxyConfig: read<String>('proxyConfig', 'a path'),
  );
}

/// The locales of `ngx.json` (`i18n`), and how a build uses them.
class I18nSettings {
  const I18nSettings({
    this.sourceLocale = const LocaleOutput('en-US'),
    this.locales = const {},
    this.localize = const [],
    this.defined = false,
    this.missingTranslation,
    this.duplicateTranslation,
  });

  /// The locale of the messages in the sources.
  final LocaleOutput sourceLocale;

  /// The translation files of the other ones.
  final Map<LocaleOutput, List<String>> locales;

  /// The locales selected by `localize`, in the order of [all].
  final List<LocaleOutput> localize;

  /// Whether the project has an `i18n` option.
  final bool defined;
  final DiagnosticHandlingStrategy? missingTranslation;
  final DiagnosticHandlingStrategy? duplicateTranslation;

  List<LocaleOutput> get all => [sourceLocale, ...locales.keys];

  /// The translation files of those of [outputs] that have them.
  Map<String, List<String>> translationsOf(Iterable<LocaleOutput> outputs) => {
        for (final o in outputs)
          if (locales[o] case final files? when files.isNotEmpty) o.locale: files,
      };
}

/// The i18n options of the package at [root], with the [configurations]
/// applied in order. Throws a [FormatException] as [loadStyleOptions] does.
///
/// Port of `createI18nOptions` of the Angular CLI
/// (@angular/build/src/utils/i18n-options.ts).
I18nSettings loadI18nSettings(String root, {List<String> configurations = const []}) {
  final options = _loadOptions(root, configurations);
  Never fail(String message) => throw FormatException('$projectConfigFile: $message');
  DiagnosticHandlingStrategy? strategy(String name) {
    final value = options[name];
    if (value == null) return null;
    return DiagnosticHandlingStrategy.values.asNameMap()[value] ?? fail('"$name" must be warning, error or ignore.');
  }

  final i18n = options['i18n'];
  if (i18n != null && i18n is! Map<String, Object?>) fail('"i18n" must be an object.');
  i18n as Map<String, Object?>?;
  _keys(i18n ?? const {}, const {'sourceLocale', 'locales'}, 'i18n');

  LocaleOutput output(String locale, Map<String, Object?> value, String what) {
    if (!_localeId.hasMatch(locale)) fail('"$what" has an invalid locale "$locale".');
    final subPath = value['subPath'];
    if (subPath != null && (subPath is! String || !RegExp(r'^[\w-]*$').hasMatch(subPath))) {
      fail('"$what.subPath" must be a string of letters, numbers, hyphens and underscores.');
    }
    if (value['baseHref'] != null) {
      if (value['baseHref'] is! String) fail('"$what.baseHref" must be a string.');
      if (subPath != null) fail('"$what" cannot have both "subPath" and "baseHref".');
    }
    return LocaleOutput(locale, subPath: subPath as String?, baseHref: value['baseHref'] as String?);
  }

  final source = i18n?['sourceLocale'];
  final LocaleOutput sourceLocale;
  switch (source) {
    case null:
      sourceLocale = const LocaleOutput('en-US');
    case String():
      sourceLocale = output(source, const {}, 'i18n.sourceLocale');
    case Map<String, Object?>():
      _keys(source, const {'code', 'baseHref', 'subPath'}, 'i18n.sourceLocale');
      final code = source['code'] ?? 'en-US';
      if (code is! String) fail('"i18n.sourceLocale.code" must be a string.');
      sourceLocale = output(code, source, 'i18n.sourceLocale');
    default:
      fail('"i18n.sourceLocale" must be a string or an object.');
  }

  final locales = <LocaleOutput, List<String>>{};
  final defined = i18n?['locales'];
  if (defined != null && defined is! Map<String, Object?>) fail('"i18n.locales" must be an object.');
  for (final MapEntry(key: locale, :value) in (defined as Map<String, Object?>? ?? const {}).entries) {
    final what = 'i18n.locales.$locale';
    final object = value is Map<String, Object?> ? value : {'translation': value};
    _keys(object, const {'translation', 'baseHref', 'subPath'}, what);
    if (locale == sourceLocale.locale) fail('the locale "$locale" cannot both be the source locale and have translations.');
    locales[output(locale, object, what)] = switch (object['translation']) {
      null => const [],
      final String path => [path],
      final List<Object?> paths when paths.every((p) => p is String) => paths.cast<String>(),
      _ => fail('the translation of "$what" must be a path or an array of paths.'),
    };
  }
  final all = [sourceLocale, ...locales.keys];
  for (final a in all) {
    for (final b in all) {
      if (!identical(a, b) && a.subPath == b.subPath) {
        fail('the locales "${a.locale}" and "${b.locale}" cannot have the same subPath: "${a.subPath}".');
      }
    }
  }

  final localize = options['localize'] ?? false;
  final Set<Object?> selected;
  if (localize is bool) {
    selected = {if (localize) for (final l in all) l.locale};
  } else if (localize is List<Object?> && localize.every((l) => l is String)) {
    selected = localize.toSet();
    for (final l in selected) {
      if (!all.any((o) => o.locale == l)) fail('the locale "$l" of "localize" is not defined for the project.');
    }
  } else {
    fail('"localize" must be a boolean or an array of locales.');
  }
  return I18nSettings(
    sourceLocale: sourceLocale,
    locales: locales,
    localize: [for (final o in all) if (selected.contains(o.locale)) o],
    defined: i18n != null,
    missingTranslation: strategy('i18nMissingTranslation'),
    duplicateTranslation: strategy('i18nDuplicateTranslation'),
  );
}

final RegExp _localeId = RegExp(r'^[A-Za-z]{2,3}(?:-[A-Za-z0-9]+)*$');

/// The options of the `ngx.json` at [root] (empty without one), with the
/// [configurations] applied in order. Throws a [FormatException] as
/// [loadStyleOptions] does.
Map<String, Object?> loadProjectOptions(String root, {List<String> configurations = const []}) =>
    _loadOptions(root, configurations);

/// The options of the `ngx.json` at [root], if there is one, with the
/// [configurations] applied.
Map<String, Object?> _loadOptions(String root, List<String> configurations) {
  final file = File('$root${Platform.pathSeparator}$projectConfigFile');
  var json = <String, Object?>{};
  if (file.existsSync()) {
    final Object? decoded;
    try {
      decoded = jsonDecode(file.readAsStringSync());
    } on FormatException catch (e) {
      throw FormatException('$projectConfigFile: invalid JSON: ${e.message}');
    }
    if (decoded is! Map<String, Object?>) throw const FormatException('$projectConfigFile: expected a JSON object.');
    json = decoded;
  }
  final defined = json['configurations'];
  if (defined != null && defined is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "configurations" must be an object.');
  }
  final options = {...json}..remove('configurations');
  for (final name in configurations) {
    final configuration = (defined as Map<String, Object?>?)?[name] ?? builtInConfigurations[name];
    if (configuration == null) {
      throw FormatException('Unknown configuration "$name" (not in $projectConfigFile "configurations"; '
          'built in: ${builtInConfigurations.keys.join(', ')}).');
    }
    if (configuration is! Map<String, Object?>) {
      throw FormatException('$projectConfigFile: configuration "$name" must be an object.');
    }
    final serve = _serve(options);
    options.addAll(configuration);
    if (_serve(configuration) case final override?) options['serve'] = {...?serve, ...override};
  }
  _serve(options);
  return options;
}

Map<String, Object?>? _serve(Map<String, Object?> options) {
  final serve = options['serve'];
  if (serve != null && serve is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "serve" must be an object.');
  }
  return serve as Map<String, Object?>?;
}

/// Splits `--configuration` values (`-c production,local`, repeatable).
List<String> parseConfigurations(Iterable<String> values) => [
      for (final v in values)
        for (final name in v.split(','))
          if (name.trim().isNotEmpty) name.trim(),
    ];

StyleOptions _styleOptions(String root, Map<String, Object?> json, void Function(String message)? onWarning) {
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
  final optimization = _optimization(json['optimization']);
  final sourceMap = _sourceMap(json['sourceMap']);
  return StyleOptions(
    inlineStyleLanguage: language == null
        ? StyleLanguage.css
        : _language(language is String ? language : '$language', '"inlineStyleLanguage"'),
    includePaths: _strings(preMap?['includePaths'], 'stylePreprocessorOptions.includePaths'),
    silenceDeprecations: _strings(sassMap?['silenceDeprecations'], 'stylePreprocessorOptions.sass.silenceDeprecations'),
    fatalDeprecations: _strings(sassMap?['fatalDeprecations'], 'stylePreprocessorOptions.sass.fatalDeprecations'),
    futureDeprecations: _strings(sassMap?['futureDeprecations'], 'stylePreprocessorOptions.sass.futureDeprecations'),
    minify: optimization.minify,
    removeSpecialComments: optimization.removeSpecialComments,
    inlineCritical: optimization.inlineCritical,
    sourceMap: sourceMap.styles,
    sourceMapHidden: sourceMap.hidden,
    sourceMapVendor: sourceMap.vendor,
    sourcesContent: sourceMap.sourcesContent,
    targets: _targets(root, json['browserslist'], onWarning),
  );
}

CssTargets _targets(String root, Object? value, void Function(String message)? onWarning) {
  final queries = value == null || value is String ? value as String? : _strings(value, 'browserslist');
  if (queries == null) return loadBrowserTargets(root, onWarning: onWarning);
  try {
    return loadBrowserTargets(root,
        queries: queries is String ? [queries] : queries as List<String>, onWarning: onWarning);
  } on FormatException catch (e) {
    throw FormatException('$projectConfigFile: "browserslist": ${e.message}');
  }
}

/// The style part of the CLI's `normalizeOptimization` (absent: false).
({bool minify, bool removeSpecialComments, bool inlineCritical}) _optimization(Object? value) {
  if (value == null || value is bool) {
    final on = value == true;
    return (minify: on, removeSpecialComments: on, inlineCritical: on);
  }
  if (value is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "optimization" must be a boolean or an object.');
  }
  _keys(value, const {'scripts', 'styles', 'fonts'}, 'optimization');
  final styles = value['styles'];
  if (styles == null || styles is bool) {
    final on = styles == true;
    return (minify: on, removeSpecialComments: on, inlineCritical: on);
  }
  if (styles is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "optimization.styles" must be a boolean or an object.');
  }
  _keys(styles, const {'minify', 'inlineCritical', 'removeSpecialComments'}, 'optimization.styles');
  return (
    minify: _bool(styles['minify'], 'optimization.styles.minify'),
    removeSpecialComments: _bool(styles['removeSpecialComments'], 'optimization.styles.removeSpecialComments'),
    inlineCritical: _bool(styles['inlineCritical'], 'optimization.styles.inlineCritical'),
  );
}

/// The style part of the CLI's `normalizeSourceMaps` (absent: false).
({bool styles, bool hidden, bool vendor, bool sourcesContent}) _sourceMap(Object? value) {
  if (value == null || value is bool) {
    return (styles: value == true, hidden: false, vendor: false, sourcesContent: true);
  }
  if (value is! Map<String, Object?>) {
    throw const FormatException('$projectConfigFile: "sourceMap" must be a boolean or an object.');
  }
  _keys(value, const {'scripts', 'styles', 'hidden', 'vendor', 'sourcesContent'}, 'sourceMap');
  return (
    styles: _bool(value['styles'], 'sourceMap.styles'),
    hidden: _bool(value['hidden'], 'sourceMap.hidden'),
    vendor: _bool(value['vendor'], 'sourceMap.vendor'),
    // Undefined in the CLI, which esbuild treats as true.
    sourcesContent: value['sourcesContent'] == null || _bool(value['sourcesContent'], 'sourceMap.sourcesContent'),
  );
}

bool _bool(Object? value, String what) {
  if (value == null) return false;
  if (value is bool) return value;
  throw FormatException('$projectConfigFile: "$what" must be a boolean.');
}

void _keys(Map<String, Object?> map, Set<String> allowed, String what) {
  for (final key in map.keys) {
    if (!allowed.contains(key)) {
      throw FormatException('$projectConfigFile: unknown option "$what.$key" (expected ${allowed.join(', ')}).');
    }
  }
}

StyleLanguage _language(String value, String what) =>
    StyleLanguage.tryParse(value) ??
    (throw FormatException('$what must be css, scss, sass or less, got "$value".'));

List<String> _strings(Object? value, String what) {
  if (value == null) return const [];
  if (value is List && value.every((e) => e is String)) return value.cast<String>();
  throw FormatException('$projectConfigFile: "$what" must be a list of strings.');
}
