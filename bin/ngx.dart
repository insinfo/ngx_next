/// The ngx command line tool.
///
///   ngx build [--root <dir>] [-v] [--no-cache]  compile templates into *.ngx.dart files
///     [-c|--configuration <name>[,<name>]] [--[no-]optimization] [--[no-]source-map]
///     [--inline-style-language css|scss|sass|less] [--style-include-path <dir>]...
///     [--translation <locale>=<file>]... [--missing-translation error|warning|ignore]
///     [--localize <entry.dart> [--output-path <dir>]]  inline translations, per-locale dart2js
///   ngx watch [--root <dir>]        rebuild incrementally on changes (-c development by default)
///   ngx check [--root <dir>] [--checker analyzer|cfe]  build, then type-check templates
///     with the Dart SDK, errors reported at the template (ngx check --help)
///   ngx clean [--root <dir>]        delete generated *.ngx.dart files and the build cache
///   ngx extract-i18n [options]      extract i18n messages (ngx extract-i18n --help)
///   ngx serve [options]             dev server with live reload (ngx serve --help)
///   ngx new <name> [options]        create an app (ngx new --help)
///   ngx migrate --from=ngdart [options]  move an AngularDart package to ngx_next (ngx migrate --help)
///   ngx ngsw-config <outputDir> ...  generate ngsw.json (ngx ngsw-config --help)
///   ngx language-server [options]   LSP server for editors over stdio (ngx language-server --help)
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/check.dart';
import 'package:ngx_next/src/cli/global_styles.dart' show isGeneratedCss;
import 'package:ngx_next/src/cli/media.dart' show cleanMedia;
import 'package:ngx_next/src/cli/extract_i18n.dart';
import 'package:ngx_next/src/cli/localize.dart';
import 'package:ngx_next/src/cli/migrate.dart';
import 'package:ngx_next/src/cli/new_project.dart';
import 'package:ngx_next/src/cli/ngsw.dart';
import 'package:ngx_next/src/cli/paths.dart' show toPosixPath;
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/cli/serve.dart';
import 'package:ngx_next/src/cli/serve/web_compiler.dart' show DartSdk;
import 'package:ngx_next/src/cli/template_maps.dart' show templateMapsDir;
import 'package:ngx_next/src/compiler/ngx/extended_diagnostics.dart' show ExtendedDiagnosticsOptions;
import 'package:ngx_next/src/compiler/styles/style_options.dart' show StyleOptions;
import 'package:ngx_next/src/language_server/language_server.dart';
import 'package:ngx_next/src/localize/tools/diagnostics.dart';

const _usage = '''
Usage: ngx <command> [options]

Commands:
  build    Compile components, directives, pipes and injectables.
  watch    Build, then rebuild incrementally when sources change; with --check,
           type-check the templates after each build (the Dart front end).
  check    Build, then type-check the package and its templates with the Dart SDK;
           template type errors are reported at the template (ngx check --help).
  clean    Remove generated *.ngx.dart files and the build cache.
  extract-i18n  Extract i18n messages (ngx extract-i18n --help).
  serve    Serve the app with live reload, rebuilding on changes.
  new      Create a new app.
  migrate  Move an AngularDart package to ngx_next, or keep components eager
           (ngx migrate --help, ngx migrate change-detection-eager --help).
  ngsw-config   Generate ngsw.json for the service worker (ngx ngsw-config --help).
  language-server  Run the language server for editors (LSP over stdio).

Options:
  --root <dir>   Package root (default: current directory).
  -v, --verbose  Verbose output.
  --no-cache     Neither read nor write the build cache (.dart_tool/ngx/build_cache.bin,
                 which lets a build only recompile what changed since the last one).

Styles (build, watch; defaults from ngx.json, see README):
  -c, --configuration <name>[,<name>...]  Apply ngx.json configurations in order
                                 (built in: production = minified styles, no source maps;
                                 development = source maps). Default: none for build,
                                 development for watch.
  --[no-]optimization            Minify stylesheets (optimization.styles).
  --[no-]source-map              Generate stylesheet source maps (sourceMap.styles).
  --inline-style-language <css|scss|sass|less>  Language of inline component styles
                                 (default: css).
  --style-include-path <dir>     Extra Sass and Less load path (relative to the package root);
                                 repeat for more.

i18n (build, watch; the locales and their translations can also be those of "i18n"
and "localize" in ngx.json, see README):
  --translation <locale>=<file>  Inline the translations of <file> (XLIFF 1.2/2.0, XTB,
                                 JSON or ARB) for <locale>; repeat for more files/locales.
                                 Select the locale at compile time with -Dngx.locale=<locale>.
  --missing-translation <error|warning|ignore>  Report missing translations (default: warning).
  --duplicate-translation <error|warning|ignore>  Report the messages that several
                                 files of a locale translate (default: warning).
  --source-locale <locale>       The locale of the messages in the sources; --localize
                                 compiles the application for it too.
  --localize <entry.dart>        After building, compile <entry.dart> with dart2js once per
                                 locale into <output-path>/<locale>/, with the data of the
                                 locale registered (build only).
  --output-path <dir>            Output of --localize (default: build/i18n).
''';

/// The value of option [name] (`--name value` or `--name=value`), if any.
List<String> _optionValues(List<String> args, String name) => [
      for (var i = 0; i < args.length; i++)
        if (args[i] == name && i + 1 < args.length)
          args[i + 1]
        else if (args[i].startsWith('$name='))
          args[i].substring(name.length + 1),
    ];

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && args.first == 'extract-i18n') {
    final code = await extractI18nMain(args.sublist(1));
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
  }
  if (args.isNotEmpty && args.first == 'ngsw-config') {
    final code = await runNgswConfig(args.sublist(1));
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
  }
  // Parses its own options (and --help); stdout carries the LSP stream.
  if (args.isNotEmpty && args.first == 'language-server') {
    final code = await runLanguageServer(args.sublist(1));
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
  }
  if (args.isNotEmpty && args.first == 'migrate') {
    final code = await runMigrate(args.sublist(1));
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
  }
  // serve and new parse their own options (and their own --help).
  if (args.isNotEmpty && (args.first == 'serve' || args.first == 'new')) {
    final code = args.first == 'serve' ? await runServe(args.sublist(1)) : await runNew(args.sublist(1));
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
  }
  if (args.length > 1 && args.first == 'check' && (args.contains('-h') || args.contains('--help'))) {
    stdout.write(checkUsage);
    return;
  }
  if (args.isEmpty || args.contains('-h') || args.contains('--help')) {
    stdout.write(_usage);
    return;
  }
  final command = args.first;
  var root = Directory.current;
  final rootIdx = args.indexOf('--root');
  if (rootIdx >= 0 && rootIdx + 1 < args.length) root = Directory(args[rootIdx + 1]);
  root = root.absolute;
  final verbose = args.contains('-v') || args.contains('--verbose');
  final translations = <String, List<String>>{};
  for (final t in _optionValues(args, '--translation')) {
    final eq = t.indexOf('=');
    if (eq <= 0) {
      stderr.writeln('ngx: --translation expects <locale>=<file>, got "$t".');
      exitCode = 64;
      return;
    }
    (translations[t.substring(0, eq)] ??= []).add(t.substring(eq + 1));
  }
  final strategies = <String, DiagnosticHandlingStrategy>{};
  for (final name in const ['--missing-translation', '--duplicate-translation']) {
    final value = _optionValues(args, name).lastOrNull;
    if (value == null) continue;
    final strategy = DiagnosticHandlingStrategy.values.asNameMap()[value];
    if (strategy == null) {
      stderr.writeln('ngx: $name must be error, warning or ignore.');
      exitCode = 64;
      return;
    }
    strategies[name] = strategy;
  }
  final ProjectOptionsOrError styles =
      _projectOptions(root.path, args, defaultConfiguration: command == 'watch' ? 'development' : null);
  if (styles.error != null) {
    stderr.writeln('ngx: ${styles.error}');
    exitCode = 64;
    return;
  }
  final i18n = styles.i18n;
  final entry = _optionValues(args, '--localize').lastOrNull;
  // Without a selection, `--localize` is for all the locales, as in the CLI.
  final localized = i18n.localize.isEmpty && entry != null && i18n.defined ? i18n.all : i18n.localize;
  final source = _optionValues(args, '--source-locale').lastOrNull;
  final outputs = {
    if (source != null) LocaleOutput(source),
    ...localized.where((o) => source == null || o != i18n.sourceLocale),
    for (final locale in translations.keys)
      if (!localized.any((o) => o.locale == locale)) LocaleOutput(locale),
  }.toList();
  final options = BuildOptions(
    root: root,
    verbose: verbose,
    styles: styles.options,
    extendedDiagnostics: styles.extendedDiagnostics,
    translations: {...i18n.translationsOf(localized), ...translations},
    missingTranslation:
        strategies['--missing-translation'] ?? i18n.missingTranslation ?? DiagnosticHandlingStrategy.warning,
    duplicateTranslation:
        strategies['--duplicate-translation'] ?? i18n.duplicateTranslation ?? DiagnosticHandlingStrategy.warning,
    useCache: !args.contains('--no-cache'),
    // `ngx check` reports the build's diagnostics with the type checker's.
    printDiagnostics: command != 'check',
  );

  switch (command) {
    case 'build':
      final stats = Builder(options).build();
      stdout.writeln(stats);
      exitCode = stats.errors > 0 ? 1 : 0;
      if (exitCode == 0 && entry != null) {
        if (outputs.isEmpty) {
          stderr.writeln('ngx: --localize needs the locales, in "i18n" of ngx.json or with --translation.');
          exitCode = 64;
          return;
        }
        exitCode = await compileLocales(
            options, entry, outputs, _optionValues(args, '--output-path').lastOrNull ?? 'build/i18n');
      }
    case 'check':
      final checkers = _optionValues(args, '--checker');
      final checker = TypeChecker.values.where((c) => checkers.isEmpty || c.name == checkers.last).firstOrNull;
      if (checker == null) {
        stderr.writeln('ngx: --checker must be analyzer or cfe.');
        exitCode = 64;
        return;
      }
      final DartSdk sdk;
      try {
        sdk = DartSdk.detect(override: _optionValues(args, '--dart-sdk').lastOrNull);
      } on StateError catch (e) {
        stderr.writeln(e.message);
        exitCode = 2;
        return;
      }
      final result = await runCheck(options,
          checker: checker,
          sdk: sdk,
          fatalWarnings: args.contains('--fatal-warnings'),
          verbose: verbose,
          analysisCache: _optionValues(args, '--analysis-cache').lastOrNull);
      for (final d in result.diagnostics) {
        (d.isError ? stderr : stdout).writeln(d.format());
      }
      stdout.writeln('ngx check: ${result.errors} errors, ${result.warnings} warnings '
          '(ngx build ${result.buildElapsed.inMilliseconds} ms, '
          '${checker == TypeChecker.analyzer ? 'dart analyze' : 'Dart front end'} ${result.checkElapsed.inMilliseconds} ms)');
      exitCode = result.exitCode;
    case 'watch':
      ResidentChecker? checker;
      if (args.contains('--check')) {
        try {
          checker = ResidentChecker(options,
              sdk: DartSdk.detect(override: _optionValues(args, '--dart-sdk').lastOrNull), verbose: verbose);
        } on StateError catch (e) {
          stderr.writeln(e.message);
          exitCode = 2;
          return;
        }
      }
      Future<void> onBuild(BuildStats stats, [Set<String> changed = const {}]) async {
        stdout.writeln(stats);
        if (checker == null) return;
        final result = await checker.check(stats, changed);
        for (final d in result.diagnostics) {
          (d.isError ? stderr : stdout).writeln(d.format());
        }
        stdout.writeln('ngx check: ${result.errors} errors, ${result.warnings} warnings '
            'in ${result.checkElapsed.inMilliseconds} ms');
      }

      final builder = Builder(options);
      final first = builder.build();
      builder.watch(onBuild);
      stdout.writeln('ngx: watching for changes...');
      await onBuild(first);
    case 'clean':
      var n = 0;
      for (final e in root.listSync(recursive: true, followLinks: false)) {
        final path = toPosixPath(e.path);
        if (e is File && path.endsWith('.ngx.dart') && !path.contains('/.dart_tool/')) {
          if (e.readAsStringSync().startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND.')) {
            e.deleteSync();
            n++;
          }
        } else if (e is File && path.endsWith('.css') && !path.contains('/.dart_tool/') && !path.contains('/node_modules/')) {
          // Global stylesheets compiled from web/**/*.scss (.sass, .less), and their maps.
          if (isGeneratedCss(e.readAsStringSync())) {
            final map = File('${e.path}.map');
            if (map.existsSync()) {
              map.deleteSync();
              n++;
            }
            e.deleteSync();
            n++;
          }
        }
      }
      n += cleanMedia(root.path);
      final maps = Directory('${root.path}/$templateMapsDir');
      if (maps.existsSync()) maps.deleteSync(recursive: true);
      final cache = Builder.deleteCache(root);
      stdout.writeln('ngx: removed $n generated files${cache ? ' and the build cache' : ''}');
    default:
      stderr.write('Unknown command "$command".\n\n$_usage');
      exitCode = 64;
  }
}

typedef ProjectOptionsOrError = ({
  StyleOptions? options,
  ExtendedDiagnosticsOptions extendedDiagnostics,
  I18nSettings i18n,
  String? error
});

/// The last of the boolean flags `--<name>` / `--no-<name>`, if any.
bool? _flag(List<String> args, String name) {
  bool? value;
  for (final a in args) {
    if (a == '--$name') value = true;
    if (a == '--no-$name') value = false;
  }
  return value;
}

/// The options of the project: ngx.json and its configurations (`-c`, else
/// [defaultConfiguration]) overridden by the command line.
ProjectOptionsOrError _projectOptions(String root, List<String> args, {String? defaultConfiguration}) {
  final language = _optionValues(args, '--inline-style-language');
  var configurations = parseConfigurations([..._optionValues(args, '-c'), ..._optionValues(args, '--configuration')]);
  if (configurations.isEmpty && defaultConfiguration != null) configurations = [defaultConfiguration];
  try {
    return (
      options: loadStyleOptions(root,
          inlineStyleLanguage: language.isEmpty ? null : language.last,
          includePaths: _optionValues(args, '--style-include-path'),
          configurations: configurations,
          optimization: _flag(args, 'optimization'),
          sourceMap: _flag(args, 'source-map'),
          onWarning: (message) => stderr.writeln('warning: $message')),
      extendedDiagnostics: loadExtendedDiagnostics(root, configurations: configurations),
      i18n: loadI18nSettings(root, configurations: configurations),
      error: null,
    );
  } on FormatException catch (e) {
    return (options: null, extendedDiagnostics: const ExtendedDiagnosticsOptions(), i18n: const I18nSettings(), error: e.message);
  }
}
