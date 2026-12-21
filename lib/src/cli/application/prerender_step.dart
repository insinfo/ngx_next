// The prerendering step of the application output: the program that renders
// the routes (see lib/src/ssr/prerender.dart) is generated in
// `.dart_tool/ngx/prerender/`, with the `server` library of the application,
// and run by the Dart VM, with the constants of the compilation of the
// browser application (`-Dngx.prod=true`, `-Dngx.locale=<locale>`, `-D`).
import 'dart:convert';
import 'dart:io';

import '../../ssr/prerender_protocol.dart' show PrerenderRequest, PrerenderResult;
import '../../third_party/path/path.dart' as p;
import '../localize.dart' show findLocaleLibrary;
import '../serve/diagnostics.dart';
import '../serve/processes.dart';
import '../serve/web_compiler.dart';
import '../template_maps.dart';
import 'options.dart';

/// Renders the routes of [request] with the server application of
/// [options], in the locale [locale] (null: not localized). Null when the
/// program fails ([errors] says why).
Future<PrerenderResult?> runPrerenderProgram(ApplicationOptions options, PrerenderRequest request,
    {required String? locale,
    required Map<String, String> defines,
    required DartSdk sdk,
    required PackageConfig packages,
    required TemplateDiagnosticMapper mapper,
    required bool verbose,
    required void Function(String) log,
    required List<String> errors,
    required List<String> warnings}) async {
  final root = options.root;
  final dir = p.join(root, '.dart_tool', 'ngx', 'prerender', locale ?? '_');
  Directory(dir).createSync(recursive: true);
  final program = p.join(dir, 'main.dart');
  File(program).writeAsStringSync(_program(options, program, locale, packages, warnings));
  final requestFile = p.join(dir, 'request.json');
  final resultFile = p.join(dir, 'result.json');
  File(requestFile).writeAsStringSync(jsonEncode(request.toJson()));
  if (File(resultFile).existsSync()) File(resultFile).deleteSync();
  // The VM runs the program (`dartvm` on newer SDKs, else `dart`, as
  // `ngx serve --ssr` runs the server): `dart run` of newer SDKs resolves the
  // dependencies of the package first (an implicit `pub get`, which rewrites
  // its package configuration), and looks for the configuration from the
  // program, generated in .dart_tool. The configuration is given.
  final args = [
    '--packages=${p.join(root, '.dart_tool', 'package_config.json')}',
    if (!options.optimizationScripts) '--enable-asserts',
    ...defineArguments({
      if (options.optimizationScripts) 'ngx.prod': 'true',
      ...defines,
      ...options.defines,
    }),
    p.relative(program, from: root),
    requestFile,
    resultFile,
  ];
  if (verbose) log('ngx: ${sdk.vm} ${args.join(' ')}');
  final r = await runTool(sdk.vm, args, workingDirectory: root);
  if (r.exitCode != 0 || !File(resultFile).existsSync()) {
    final output = '${r.stdout}\n${r.stderr}';
    final diagnostics = mapper.mapAll(parseCfeDiagnostics(output, source: 'prerender', root: root));
    if (RegExp(r"(Undefined name|isn't defined).*serverApplication|serverApplication.*isn't defined").hasMatch(output)) {
      errors.add('The "server" library ${p.relative(options.server!, from: root)} must have a top-level '
          '`serverApplication` (a ServerApplication).');
    }
    errors.addAll([for (final d in diagnostics) if (d.isError) d.format()]);
    errors.add('The prerendering failed:\n${output.trim()}');
    return null;
  }
  return PrerenderResult.fromJson(jsonDecode(File(resultFile).readAsStringSync()) as Map<String, Object?>);
}

/// The program, which imports the `server` library of [options] (by its
/// `package:` URI when it is in `lib/`, so that it is the library the
/// application imports).
String _program(ApplicationOptions options, String program, String? locale, PackageConfig packages, List<String> warnings) {
  final server = options.server!;
  final uri = packages.packageUriFor(server)?.toString() ??
      p.split(p.relative(server, from: p.dirname(program))).map(Uri.encodeComponent).join('/');
  final code = StringBuffer('// GENERATED CODE - DO NOT MODIFY BY HAND.\n')
    ..writeln("import 'package:ngx_next/src/ssr/prerender.dart' show runPrerender;");
  LocaleData? localeData;
  if (locale != null) {
    final ngx = packages.packages['ngx_next'];
    final library = ngx == null ? null : findLocaleLibrary(locale, p.join(ngx, 'locales'));
    if (library != null) {
      localeData = (file: library.file, data: library.data, extra: library.extra);
      code
        ..writeln("import 'package:ngx_next/common.dart' show registerLocaleData;")
        ..writeln("import 'package:ngx_next/locales/${library.file}' as locale;");
    }
  }
  code
    ..writeln("import '$uri' as server;")
    ..writeln()
    ..writeln('Future<void> main(List<String> args) async {');
  if (localeData != null) {
    code.writeln("  registerLocaleData(locale.${localeData.data}, '$locale'"
        "${localeData.extra == null ? '' : ', locale.${localeData.extra}'});");
  }
  code
    ..writeln('  await runPrerender(server.serverApplication, args);')
    ..writeln('}');
  return '$code';
}

typedef LocaleData = ({String file, String data, String? extra});
