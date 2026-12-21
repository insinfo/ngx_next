// The application output of `ngx build`, as the Angular CLI application
// builder writes it (execute-build.ts, execute-post-bundle.ts, @angular/build
// 22.3.0): after the `*.ngx.dart` files are generated, the application is
// compiled and published in `outputPath`:
//
//   dist/<project>/
//     3rdpartylicenses.txt          extractLicenses
//     browser/
//       index.html                  index
//       main-<hash>.js (+ .map)     the entry point (dart2js)
//       chunk-<hash>.js (+ .map)    the part files of `@defer`
//       styles-<hash>.css (+ .map)  the global stylesheets index.html links
//       media/<name>-<hash>.<ext>   the files the stylesheets reference
//       ...                         assets
//
// @license
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license
import 'dart:convert';
import 'dart:io';

import '../../compiler/styles/style_resources.dart' show assetHash, hashOfMediaFileName, unhashedMediaFileName;
import '../../compiler/styles/stylesheet_compiler.dart' show isGeneratedCss;
import '../../third_party/path/path.dart' as p;
import '../media.dart' show mediaManifest;
import '../serve/diagnostics.dart';
import '../serve/processes.dart';
import '../serve/web_compiler.dart';
import '../template_maps.dart';
import 'assets.dart';
import 'augment_index_html.dart' show languageDirectionFromLocales, sriIntegrity;
import 'dart2js_output.dart';
import 'html_rewriting_stream.dart';
import 'index_html_generator.dart';
import 'licenses.dart';
import 'options.dart';
import 'stats_table.dart';

/// The result of [buildApplication].
class ApplicationBuildResult {
  ApplicationBuildResult({required this.errors, required this.warnings, required this.files, required this.elapsed});

  final List<String> errors;
  final List<String> warnings;

  /// The files written, relative to the output base, with `/` separators.
  final List<String> files;
  final Duration elapsed;

  bool get success => errors.isEmpty;
}

/// Compiles and publishes the application of [options] (whose `*.ngx.dart`
/// files are generated). [onLog] gets the progress and the table of the files.
Future<ApplicationBuildResult> buildApplication(ApplicationOptions options,
    {required DartSdk sdk, bool verbose = false, bool colors = false, void Function(String line)? onLog}) async {
  final sw = Stopwatch()..start();
  final log = onLog ?? stdout.writeln;
  final errors = <String>[];
  final warnings = <String>[];
  ApplicationBuildResult done([List<String> files = const []]) =>
      ApplicationBuildResult(errors: errors, warnings: warnings, files: files, elapsed: sw.elapsed);

  final root = options.root;
  final packagesFile = File(p.join(root, '.dart_tool', 'package_config.json'));
  if (!packagesFile.existsSync()) {
    errors.add('${packagesFile.path} does not exist; run "dart pub get".');
    return done();
  }
  final packages = PackageConfig.load(packagesFile);

  String? html;
  if (options.index case final index?) {
    try {
      html = utf8.decode(File(index.input).readAsBytesSync());
    } on FileSystemException catch (e) {
      errors.add('Failed to read index HTML file "${index.input}": ${e.message}.');
      return done();
    }
  }

  // Compile.
  final compiledDir = p.join(root, '.dart_tool', 'ngx', 'application', options.compiler.name);
  final compiled = Directory(compiledDir);
  if (compiled.existsSync()) compiled.deleteSync(recursive: true);
  compiled.createSync(recursive: true);
  const compiledName = 'main.js';
  final args = [
    'compile',
    'js',
    '-O${options.effectiveOptimizationLevel}',
    if (options.optimizationScripts) '-Dngx.prod=true' else '--enable-asserts',
    ...defineArguments(options.defines),
    if (!options.sourceMapScripts) '--no-source-maps',
    '-o',
    p.join(compiledDir, compiledName),
    p.relative(options.browser, from: root),
  ];
  if (verbose) log('ngx: ${sdk.dart} ${args.join(' ')}');
  final r = await runTool(sdk.dart, args, workingDirectory: root);
  final output = '${r.stdout}\n${r.stderr}';
  final mapper = TemplateDiagnosticMapper(root,
      resolvePackageUri: (u) => packages.resolve(u.pathSegments.first, u.pathSegments.skip(1).join('/')));
  final diagnostics = mapper.mapAll(parseCfeDiagnostics(output, source: 'dart2js', root: root));
  for (final d in diagnostics) {
    (d.isError ? errors : warnings).add(d.format());
  }
  if (r.exitCode != 0) {
    if (!diagnostics.any((d) => d.isError)) errors.add('dart2js failed:\n${output.trim()}');
    return done();
  }

  final Dart2JsBundle bundle;
  try {
    bundle = finalizeDart2JsOutput(
      compiledDir: compiledDir,
      compiledName: compiledName,
      name: options.entryName,
      hashBundles: options.hashBundles,
      sourceMap: options.sourceMapScripts,
      sourceMapHidden: options.sourceMapHidden,
      sourcesContent: options.sourcesContent,
      root: root,
      sdkRoot: sdk.root,
      packages: packages,
    );
  } on StateError catch (e) {
    errors.add(e.message);
    return done();
  }
  final files = <OutputFile>[...bundle.files];
  final initialFiles = <String, InitialFile>{
    bundle.main: InitialFile(name: options.entryName, type: 'script', entrypoint: true)
  };
  final references = <String, String>{options.developmentScriptUrl: bundle.main};
  final excludedAssets = <String>{if (options.index case final index?) index.input};

  // The global stylesheets the page links.
  final stylesheetNames = <String>[];
  if (html != null) {
    for (final href in _stylesheetLinks(html)) {
      final source = p.normalize(p.join(p.dirname(options.index!.input), href));
      if (!p.isWithin(options.webDir, source) || !source.endsWith('.css') || !File(source).existsSync()) continue;
      final rel = p.split(p.relative(source, from: options.webDir)).join('/');
      if (references.containsKey(rel)) continue;
      final css = _globalStylesheet(source, rel, options);
      files.addAll(css);
      final name = p.basenameWithoutExtension(source);
      initialFiles[css.first.path] = InitialFile(name: name, type: 'style', entrypoint: true);
      stylesheetNames.add(name);
      references[rel] = css.first.path;
      excludedAssets
        ..add(source)
        ..add('$source.map');
    }
  }

  // The files the stylesheets reference (copied to web/media/ by the build).
  final mediaDir = p.join(options.webDir, 'media');
  final media = _readMediaManifest(root);
  final published = <String, String>{};
  for (final name in media) {
    final source = p.join(mediaDir, name);
    excludedAssets.add(source);
    final file = File(source);
    if (!file.existsSync()) continue;
    final outName = options.hashMedia ? name : unhashedMediaFileName(name);
    final previous = published[outName];
    if (previous != null && previous != name) {
      errors.add('Two output files share the same path but have different contents: '
          '${options.outputMedia}/$outName (from web/media/$previous and web/media/$name).');
      continue;
    }
    published[outName] = name;
    files.add(OutputFile('${options.outputMedia}/$outName', file.readAsBytesSync()));
  }

  // Assets.
  final List<AssetFile> assets;
  try {
    assets = options.assets == null
        ? resolveDefaultAssets(options.webDir, excludedAssets)
        : resolveAssets(options.assets!, root);
  } on FormatException catch (e) {
    errors.add(e.message);
    return done();
  }

  // index.html.
  if (html != null) {
    final byPath = {for (final f in files) f.path: f};
    String readAsset(String file) {
      final f = byPath[file];
      if (f == null) throw StateError('Output file does not exist: $file');
      return f.text;
    }

    final ngx = packages.packages['ngx_next'];
    final result = generateIndexHtml(
      html: html,
      options: options,
      initialFiles: initialFiles,
      readAsset: readAsset,
      // The CLI's insertion order: polyfills, global styles, global scripts, main.
      entrypoints: [
        for (final name in stylesheetNames) (name, false),
        (options.entryName, false),
      ],
      references: references,
      deferredChunksIntegrity: options.subresourceIntegrity
          ? {
              for (final chunk in bundle.chunks) chunk: sriIntegrity(readAsset(chunk)),
            }
          : null,
      lang: options.lang,
      languageDirection: ngx == null ? null : languageDirectionFromLocales(p.join(ngx, 'locales')),
    );
    warnings.addAll(result.warnings);
    errors.addAll(result.errors);
    files.add(OutputFile.text(options.index!.output, result.csrContent));
  }
  if (errors.isNotEmpty) return done();

  // Write.
  final base = Directory(options.outputBase);
  if (options.deleteOutputPath) _emptyDirectory(base);
  final browser = options.browserOutput;
  final written = <String>[];
  final browserPrefix = options.outputBrowser.isEmpty ? '' : '${options.outputBrowser}/';
  for (final f in files) {
    File(_onDisk(browser, f.path))
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(f.bytes);
    written.add('$browserPrefix${f.path}');
  }
  for (final asset in assets) {
    final target = File(_onDisk(browser, asset.destination))..parent.createSync(recursive: true);
    File(asset.source).copySync(target.path);
    written.add('$browserPrefix${asset.destination}');
  }
  if (options.extractLicenses) {
    final text = extractLicenses(bundle.inputs, root: root, sdkRoot: sdk.root, packages: packages);
    File(p.join(options.outputBase, '3rdpartylicenses.txt'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    written.add('3rdpartylicenses.txt');
  }

  // The table of the files.
  final estimate = options.optimizationScripts || options.minifyStyles;
  final stats = [
    for (final f in files)
      if (RegExp(r'\.(?:css|m?js)$').hasMatch(f.path))
        BundleStats(
          initial: initialFiles.containsKey(f.path),
          file: f.path,
          name: initialFiles[f.path]?.name ?? '-',
          rawSize: f.bytes.length,
          transferSize:
              estimate && (f.path.endsWith('.js') || f.path.endsWith('.css')) ? estimatedTransferSize(f.bytes) : null,
        ),
  ];
  final table = generateBuildStatsTable(stats,
      colors: colors, showTotalSize: true, showEstimatedTransferSize: estimate, verbose: verbose);
  if (table.isNotEmpty) log('$table\n');
  return done(written);
}

/// The `href`s of the stylesheets [html] links.
List<String> _stylesheetLinks(String html) {
  final hrefs = <String>[];
  RewritingStream(onStartTag: (tag, raw) {
    if (tag.tagName != 'link') return;
    final rel = tag.attribute('rel')?.toLowerCase().split(RegExp(r'\s+')) ?? const [];
    final href = tag.attribute('href');
    if (!rel.contains('stylesheet') || href == null || href.isEmpty) return;
    if (RegExp(r'^((?:\w+:)?\/\/|data:|\/|#)').hasMatch(href) || RegExp(r'^[A-Za-z][\w+.-]*:').hasMatch(href)) return;
    final cut = href.indexOf(RegExp('[?#]'));
    hrefs.add(Uri.decodeComponent(cut < 0 ? href : href.substring(0, cut)));
  }).transform(html);
  return hrefs;
}

/// The output files of the global stylesheet [source] (`rel` in `web/`): the
/// CSS file, named `[name]-[hash]` with `outputHashing` `all` or `bundles`,
/// and its map with `sourceMap.styles`. The marker of a stylesheet the build
/// compiled is removed, with the line of its map.
///
/// TODO(application): a hand-written `.css` file of `web/` is published as it
/// is (as `ngx serve` serves it); the CLI bundles, converts and minifies the
/// files of its `styles` option, which would need the esbuild port to process
/// plain global stylesheets too.
List<OutputFile> _globalStylesheet(String source, String rel, ApplicationOptions options) {
  var css = utf8.decode(File(source).readAsBytesSync());
  final generated = isGeneratedCss(css);
  final mapFile = File('$source.map');
  String? map = mapFile.existsSync() && options.sourceMapStyles ? mapFile.readAsStringSync() : null;
  if (generated) {
    css = css.substring(css.indexOf('\n') + 1);
    // generatedSourceMap: one line down.
    if (map != null) map = map.replaceFirst('"mappings": ";', '"mappings": "');
  }
  css = css.replaceFirst(RegExp(r'\n?/\*# sourceMappingURL=[^*]*\*/\s*$'), '\n');
  final dir = p.posix.dirname(rel);
  final name = p.basenameWithoutExtension(source);
  final outName = options.hashBundles ? '$name-${assetHash(utf8.encode(css))}.css' : '$name.css';
  final out = dir == '.' ? outName : '$dir/$outName';
  if (map == null) return [OutputFile.text(out, css)];
  final json = jsonDecode(map) as Map<String, Object?>;
  json['file'] = outName;
  if (!options.sourceMapHidden) css = '$css/*# sourceMappingURL=$outName.map */\n';
  return [OutputFile.text(out, css), OutputFile.text('$out.map', jsonEncode(json))];
}

Set<String> _readMediaManifest(String root) {
  try {
    return {
      for (final name in File(p.join(root, mediaManifest)).readAsLinesSync())
        if (name.isNotEmpty && hashOfMediaFileName(name) != null) name,
    };
  } on FileSystemException {
    return const {};
  }
}

/// The file [rel] (an output path, with `/` separators) of [dir].
String _onDisk(String dir, String rel) => p.normalize(p.joinAll([dir, ...rel.split('/')]));

/// Removes the contents of [dir], not [dir] itself (it may be mounted or a
/// symbolic link), as the CLI's `deleteOutputDir` does.
void _emptyDirectory(Directory dir) {
  if (!dir.existsSync()) return;
  for (final e in dir.listSync(followLinks: false)) {
    e.deleteSync(recursive: true);
  }
}
