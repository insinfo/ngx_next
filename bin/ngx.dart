/// The ngx command line tool.
///
///   ngx build [--root <dir>] [-v] [--no-cache]  compile templates into *.ngx.dart files
///     [--translation <locale>=<file>]... [--missing-translation error|warning|ignore]
///     [--localize <entry.dart> [--output-path <dir>]]  inline translations, per-locale dart2js
///   ngx watch [--root <dir>]        rebuild incrementally on changes
///   ngx clean [--root <dir>]        delete generated *.ngx.dart files and the build cache
///   ngx extract-i18n [options]      extract i18n messages (ngx extract-i18n --help)
///   ngx serve [options]             dev server with live reload (ngx serve --help)
///   ngx new <name> [options]        create an app (ngx new --help)
///   ngx ngsw-config <outputDir> ...  generate ngsw.json (ngx ngsw-config --help)
///   ngx language-server [options]   LSP server for editors over stdio (ngx language-server --help)
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/extract_i18n.dart';
import 'package:ngx_next/src/cli/new_project.dart';
import 'package:ngx_next/src/cli/ngsw.dart';
import 'package:ngx_next/src/cli/serve.dart';
import 'package:ngx_next/src/language_server/language_server.dart';
import 'package:ngx_next/src/localize/tools/diagnostics.dart';

const _usage = '''
Usage: ngx <command> [options]

Commands:
  build    Compile components, directives, pipes and injectables.
  watch    Build, then rebuild incrementally when sources change.
  clean    Remove generated *.ngx.dart files and the build cache.
  extract-i18n  Extract i18n messages (ngx extract-i18n --help).
  serve    Serve the app with live reload, rebuilding on changes.
  new      Create a new app.
  ngsw-config   Generate ngsw.json for the service worker (ngx ngsw-config --help).
  language-server  Run the language server for editors (LSP over stdio).

Options:
  --root <dir>   Package root (default: current directory).
  -v, --verbose  Verbose output.
  --no-cache     Neither read nor write the build cache (.dart_tool/ngx/build_cache.bin,
                 which lets a build only recompile what changed since the last one).

i18n (build, watch):
  --translation <locale>=<file>  Inline the translations of <file> (XLIFF 1.2/2.0, XTB,
                                 JSON or ARB) for <locale>; repeat for more files/locales.
                                 Select the locale at compile time with -Dngx.locale=<locale>.
  --missing-translation <error|warning|ignore>  Report missing translations (default: warning).
  --localize <entry.dart>        After building, compile <entry.dart> with dart2js once per
                                 locale into <output-path>/<locale>/ (build only).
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
  // serve and new parse their own options (and their own --help).
  if (args.isNotEmpty && (args.first == 'serve' || args.first == 'new')) {
    final code = args.first == 'serve' ? await runServe(args.sublist(1)) : await runNew(args.sublist(1));
    await Future.wait([stdout.flush(), stderr.flush()]);
    exit(code);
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
  final missing = _optionValues(args, '--missing-translation');
  final missingTranslation = DiagnosticHandlingStrategy.values
      .where((s) => missing.isNotEmpty && s.name == missing.last)
      .firstOrNull;
  if (missing.isNotEmpty && missingTranslation == null) {
    stderr.writeln('ngx: --missing-translation must be error, warning or ignore.');
    exitCode = 64;
    return;
  }
  final options = BuildOptions(
    root: root,
    verbose: verbose,
    translations: translations,
    missingTranslation: missingTranslation ?? DiagnosticHandlingStrategy.warning,
    useCache: !args.contains('--no-cache'),
  );

  switch (command) {
    case 'build':
      final stats = Builder(options).build();
      stdout.writeln(stats);
      exitCode = stats.errors > 0 ? 1 : 0;
      final entry = _optionValues(args, '--localize');
      if (exitCode == 0 && entry.isNotEmpty) {
        final out = _optionValues(args, '--output-path');
        exitCode = await compileLocales(options, entry.last, out.isEmpty ? 'build/i18n' : out.last);
      }
    case 'watch':
      final builder = Builder(options);
      stdout.writeln(builder.build());
      stdout.writeln('ngx: watching for changes...');
      builder.watch((stats) => stdout.writeln(stats));
    case 'clean':
      var n = 0;
      for (final e in root.listSync(recursive: true, followLinks: false)) {
        if (e is File && e.path.endsWith('.ngx.dart') && !e.path.contains('/.dart_tool/')) {
          if (e.readAsStringSync().startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND.')) {
            e.deleteSync();
            n++;
          }
        }
      }
      final cache = Builder.deleteCache(root);
      stdout.writeln('ngx: removed $n generated files${cache ? ' and the build cache' : ''}');
    default:
      stderr.write('Unknown command "$command".\n\n$_usage');
      exitCode = 64;
  }
}
