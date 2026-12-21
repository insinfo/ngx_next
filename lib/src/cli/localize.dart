// The applications of `ngx build --localize`: one compilation with dart2js
// per locale, as the Angular CLI does with the `localize` option.
import 'dart:io';

import 'build.dart';
import 'paths.dart';
import 'serve/processes.dart';
import 'serve/web_compiler.dart' show PackageConfig;

/// A locale that an application is compiled for.
class LocaleOutput {
  const LocaleOutput(this.locale, {String? subPath, this.baseHref}) : subPath = subPath ?? locale;

  final String locale;

  /// The `baseHref` of the locale (i18n.locales.<locale>.baseHref), which
  /// the application output uses instead of `<subPath>/` after the base href.
  final String? baseHref;

  /// The folder of the output path the application is written to, which may be
  /// the output path itself (an empty string).
  final String subPath;

  @override
  bool operator ==(Object other) => other is LocaleOutput && other.locale == locale && other.subPath == subPath;

  @override
  int get hashCode => Object.hash(locale, subPath);

  @override
  String toString() => subPath == locale ? locale : '$locale ($subPath)';
}

/// The library of `package:ngx_next/locales/` with the data of a locale.
class LocaleLibrary {
  LocaleLibrary(this.locale, this.file, this.data, this.extra);

  /// The locale the data is of.
  final String locale;

  /// The name of the file.
  final String file;

  /// The names of the constants.
  final String data;
  final String? extra;
}

/// Finds the data of [locale] in [localesDir], or else that of a less specific
/// locale (`pt` for `pt-BR`); null if there is none.
LocaleLibrary? findLocaleLibrary(String locale, String localesDir) {
  for (var parts = locale.replaceAll('_', '-').split('-'); parts.isNotEmpty; parts = parts.sublist(0, parts.length - 1)) {
    final name = '${parts.join('_').toLowerCase()}.dart';
    final file = File(joinPath(localesDir, name));
    if (!file.existsSync()) continue;
    final code = file.readAsStringSync();
    String? constant(String type) => RegExp('^const $type (\\w+) =', multiLine: true).firstMatch(code)?[1];
    final id = RegExp(r"^  localeId: '([^']*)',", multiLine: true).firstMatch(code)![1]!;
    return LocaleLibrary(id, name, constant('LocaleData')!, constant('ExtraLocaleData'));
  }
  return null;
}

/// Compiles [entry] (e.g. `web/main.dart`) with dart2js once per locale of
/// [outputs] into `<outDir>/<subPath>/<entry name>.js`, with
/// `-Dngx.locale=<locale>` so that only the translations of that locale are
/// kept, and with the data of the locale registered. Returns the exit code of
/// the first failing compilation, else 0.
Future<int> compileLocales(BuildOptions options, String entry, List<LocaleOutput> outputs, String outDir,
    {List<String> extraArgs = const []}) async {
  final name = entry.split(RegExp(r'[/\\]')).last.replaceFirst(RegExp(r'\.dart$'), '');
  for (final LocaleOutput(:locale, :subPath) in outputs) {
    final out = [outDir, if (subPath.isNotEmpty) subPath, '$name.js'].join('/');
    final localized = writeLocaleEntry(options.root.path, entry, locale,
        onWarning: (message) => stderr.writeln('warning: $message'));
    // The entry is generated in .dart_tool, where newer SDKs do not look for
    // the package configuration of the package: it is given.
    final args = [
      'compile',
      'js',
      '--packages=${joinPath(options.root.path, '.dart_tool/package_config.json')}',
      '-Dngx.locale=$locale',
      ...extraArgs,
      '-o',
      out,
      localized,
    ];
    stdout.writeln('ngx: dart ${args.join(' ')}');
    final r = await runTool(Platform.resolvedExecutable, args, workingDirectory: options.root.path);
    if (r.exitCode != 0) {
      stderr
        ..write(r.stdout)
        ..write(r.stderr);
      return r.exitCode;
    }
  }
  return 0;
}

/// Writes the entrypoint of the application of [locale], which registers the
/// data of the locale and runs [entry] (a path, relative to [root] or
/// absolute). Returns its path, relative to [root].
String writeLocaleEntry(String root, String entry, String locale, {required void Function(String message) onWarning}) {
  final packages = PackageConfig.load(File(joinPath(root, '.dart_tool/package_config.json')));
  final ngx = packages.packages['ngx_next'];
  final library = ngx == null ? null : findLocaleLibrary(locale, joinPath(ngx, 'locales'));
  if (library == null) {
    onWarning("Locale data for '$locale' cannot be found. No locale data will be included for this locale.");
  } else if (library.locale != locale && locale != 'en-US') {
    onWarning("Locale data for '$locale' cannot be found. Using locale data for '${library.locale}'.");
  }

  final absolute = File(entry).isAbsolute ? entry : joinPath(root, entry);
  final within = relativePathWithin(absolute, root);
  final path = '.dart_tool/ngx/localize/$locale/${within ?? absolute.split(RegExp(r'[/\\]')).last}';
  final uri = within == null ? '${Uri.file(absolute)}' : '${'../' * (path.split('/').length - 1)}${Uri(path: within)}';
  final code = StringBuffer('// GENERATED CODE - DO NOT MODIFY BY HAND.\n');
  if (library != null) {
    code
      ..writeln("import 'package:ngx_next/common.dart' show registerLocaleData;")
      ..writeln("import 'package:ngx_next/locales/${library.file}' as locale;");
  }
  code
    ..writeln("import '$uri' as app;")
    ..writeln()
    ..writeln('void main() {');
  if (library != null) {
    code.writeln("  registerLocaleData(locale.${library.data}, '$locale'"
        "${library.extra == null ? '' : ', locale.${library.extra}'});");
  }
  code.write('''
  const Object main = app.main;
  if (main is dynamic Function()) {
    main();
  } else {
    (main as dynamic Function(List<String>))(const []);
  }
}
''');
  File(joinPath(root, path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('$code');
  return path;
}
