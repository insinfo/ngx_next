// `ngx build` / `ngx watch`: compiles every annotated library of a package
// into `*.ngx.dart` files. No build_runner, no package:analyzer.
import 'dart:async';
import 'dart:io';

import '../compiler/codegen/view_generator.dart';
import '../compiler/i18n/compile_time_translation.dart';
import '../compiler/ngx/compiler.dart';
import '../compiler/ngx/metadata.dart' show NgxDiagnostic;
import '../compiler/ngx/program.dart';
import '../compiler/styles/style_options.dart';
import '../compiler/styles/stylesheet_compiler.dart';
import '../localize/tools/diagnostics.dart';
import 'global_styles.dart';

class BuildOptions {
  BuildOptions(
      {required this.root,
      this.dirs = const ['lib', 'web', 'bin', 'test', 'example', 'benchmark'],
      this.verbose = false,
      this.printDiagnostics = true,
      this.externalRuntimeStyles = false,
      this.translations = const {},
      this.missingTranslation = DiagnosticHandlingStrategy.warning,
      StyleOptions? styles,
      this.globalStyles = true})
      : styles = styles ?? StyleOptions();
  final Directory root;
  final List<String> dirs;
  final bool verbose;

  /// Emits `styleUrls` as linked external stylesheets instead of inlining
  /// them (see `ViewGenerator.externalRuntimeStyles`).
  final bool externalRuntimeStyles;

  /// Translation files (XLIFF 1.2/2.0, XMB/XTB, JSON or ARB) per target locale, inlined into the
  /// generated code at build time (Angular CLI `i18n.locales` + `localize`). The generated
  /// messages select the translation of `-Dngx.locale=<locale>` (folded by the compilers) and fall
  /// back to `$localize` (runtime translations) for other locales.
  final Map<String, List<String>> translations;

  /// How a message without translation in one of [translations] is reported (Angular CLI
  /// `i18nMissingTranslation`, default `warning`).
  final DiagnosticHandlingStrategy missingTranslation;

  /// Stylesheet preprocessing (Angular CLI `inlineStyleLanguage` and
  /// `stylePreprocessorOptions`); see [StyleOptions.cacheKey].
  final StyleOptions styles;

  /// Compiles the global Sass stylesheets of `web/` (every non-partial
  /// `.scss` / `.sass` file, when [dirs] contains `web`) to `.css` files next
  /// to them (see `global_styles.dart`). `ngx serve` compiles them on the fly
  /// instead.
  final bool globalStyles;

  /// Whether [Builder.build] writes diagnostics to stderr (they are always
  /// available in [BuildStats.diagnostics]).
  final bool printDiagnostics;
}

class BuildStats {
  int scannedFiles = 0;
  int scannedBytes = 0;
  int compiledLibraries = 0;
  int writtenFiles = 0;
  int unchangedFiles = 0;
  int deletedFiles = 0;
  int errors = 0;
  int warnings = 0;
  Duration elapsed = Duration.zero;
  int peakRssBytes = 0;

  /// Errors and warnings of this build, in report order.
  final List<NgxDiagnostic> diagnostics = [];

  /// Errors and warnings of the global stylesheets (see
  /// [BuildOptions.globalStyles]).
  final List<StylesheetDiagnostic> styleDiagnostics = [];

  /// Translation errors and warnings of this build (see [BuildOptions.translations]).
  final List<String> translationDiagnostics = [];

  /// Sources compiled by this build (all of them in a full build; in an
  /// incremental build, those a change can affect).
  final List<String> recompiledPaths = [];

  /// Generated files written (created or changed) by this build.
  final List<String> writtenPaths = [];

  /// Stale generated files removed by this build.
  final List<String> deletedPaths = [];

  @override
  String toString() {
    final mb = (scannedBytes / (1024 * 1024)).toStringAsFixed(2);
    return 'ngx: $scannedFiles files ($mb MB) scanned, $compiledLibraries libraries compiled, '
        '$writtenFiles written, $unchangedFiles unchanged, $deletedFiles removed, '
        '$errors errors, $warnings warnings in ${elapsed.inMilliseconds} ms '
        '(peak RSS ${(peakRssBytes / (1024 * 1024)).toStringAsFixed(0)} MB)';
  }
}

/// One incremental builder per package (kept alive in watch mode so the
/// scanned program is reused).
class Builder {
  Builder(this.options) : _program = Program(PackageResolver.load(options.root));

  final BuildOptions options;
  Program _program;

  /// Shared by every build, so unchanged stylesheets are not recompiled.
  late final StylesheetCompiler _stylesheets = StylesheetCompiler(
      options: options.styles, workspaceRoot: options.root.path, packageResolver: (uri) => _program.packages.resolve(uri));
  List<CompileTimeTranslator> _translators = const [];
  late NgxCompiler _compiler = _newCompiler();

  NgxCompiler _newCompiler() {
    _translators = _loadTranslators();
    return NgxCompiler(_program, ViewGenerator(_program,
        externalRuntimeStyles: options.externalRuntimeStyles, translators: _translators, stylesheets: _stylesheets));
  }

  /// Loads the translation files of [BuildOptions.translations] (on each full build).
  List<CompileTimeTranslator> _loadTranslators() {
    final locales = options.translations.keys.toList();
    if (locales.isEmpty) return const [];
    String resolve(String p) => File(p).isAbsolute ? p : '${options.root.path}/$p';
    final bundles = loadTranslationBundles(
      [for (final l in locales) [for (final p in options.translations[l]!) resolve(p)]],
      translationFileLocales: locales,
    );
    return [
      for (final b in bundles) CompileTimeTranslator.forBundle(b, missingTranslation: options.missingTranslation),
    ];
  }

  /// What the last build produced for each discovered source (by its
  /// discovered path), reused by incremental builds for the libraries a
  /// change cannot affect.
  final Map<String, _LibraryOutput> _outputs = {};

  /// Builds the package.
  ///
  /// With [changedPaths] (absolute paths of created, edited or deleted Dart
  /// sources, templates and stylesheets) the build is incremental: only the
  /// libraries that can observe a change are recompiled (those reaching a
  /// changed Dart library through imports, exports or parts, and those that
  /// read a changed resource); the output and diagnostics of the others are
  /// reused. Without it, the package is reloaded and fully rebuilt.
  BuildStats build({Set<String>? changedPaths}) {
    final sw = Stopwatch()..start();
    final stats = BuildStats();
    _stylesheets.beginBuild();
    final Set<Uri> affected;
    if (changedPaths != null) {
      final dartChanges = <Uri>[];
      final resourceOwners = <Uri>{};
      for (final p in changedPaths) {
        if (p.endsWith('.dart')) {
          dartChanges.add(File(p).absolute.uri);
        } else {
          // Templates and stylesheets affect the libraries that read them
          // (the component's own library, and parents reading a child's
          // ng-content selectors).
          final abs = File(p).absolute.path;
          for (final o in _outputs.values) {
            if (o.resources.contains(abs) || o.resources.contains(p)) resourceOwners.add(o.library);
          }
        }
      }
      affected = {..._compiler.invalidateChanged(dartChanges), ...resourceOwners};
    } else {
      _program = Program(PackageResolver.load(options.root));
      _compiler = _newCompiler();
      _outputs.clear();
      affected = const {};
    }
    final sources = Program.discoverSources(options.root, dirs: options.dirs);
    final discovered = <String>{};
    for (final f in sources) {
      discovered.add(f.path);
      var output = _outputs[f.path];
      if (output == null || affected.contains(output.library)) {
        final lib = _program.load(f.absolute.uri);
        if (lib == null) {
          _outputs.remove(f.path);
          continue;
        }
        output = _outputs[f.path] = _compile(lib);
        stats.recompiledPaths.add(f.path);
        if (output.file case final file?) {
          final out = File(file.path);
          if (out.existsSync() && out.readAsStringSync() == file.content) {
            stats.unchangedFiles++;
          } else {
            out.writeAsStringSync(file.content);
            stats.writtenFiles++;
            stats.writtenPaths.add(file.path);
          }
        } else {
          // Remove the generated file of a source that no longer has
          // annotations (detected against the discovered path: the resolved
          // library path may spell the same file differently, e.g. Windows
          // 8.3 short names or drive letter case).
          _deleteGenerated(NgxCompiler.generatedPathFor(f.path), stats);
        }
      } else if (output.file != null) {
        stats.unchangedFiles++;
      }
      if (output.file != null) stats.compiledLibraries++;
      stats.diagnostics.addAll(output.diagnostics);
      stats.translationDiagnostics.addAll(output.translationDiagnostics);
    }
    // Sources deleted since the last build.
    for (final path in [..._outputs.keys]) {
      if (discovered.contains(path)) continue;
      if (_outputs.remove(path)?.file != null) _deleteGenerated(NgxCompiler.generatedPathFor(path), stats);
    }
    if (options.globalStyles && options.dirs.contains('web')) {
      buildGlobalStyles('${options.root.path}/web', _stylesheets, stats);
    }
    for (final d in stats.styleDiagnostics) {
      if (d.isError) {
        stats.errors++;
      } else {
        stats.warnings++;
      }
      if (options.printDiagnostics) stderr.writeln(d);
    }
    for (final d in stats.diagnostics) {
      if (d.isError) {
        stats.errors++;
      } else {
        stats.warnings++;
      }
      if (options.printDiagnostics) stderr.writeln(d);
    }
    for (final t in stats.translationDiagnostics) {
      if (t.startsWith('error')) {
        stats.errors++;
      } else {
        stats.warnings++;
      }
      if (options.printDiagnostics) stderr.writeln(t);
    }
    stats
      ..scannedFiles = _program.libraries.length
      ..scannedBytes = _program.scannedBytes
      ..elapsed = sw.elapsed
      ..peakRssBytes = ProcessInfo.maxRss;
    return stats;
  }

  /// Compiles [lib], recording the resources it reads and the translation
  /// diagnostics of its messages.
  _LibraryOutput _compile(LibraryNode lib) {
    final result = CompileResult();
    final resources = _program.resourceReads = <String>{};
    final GeneratedFile? file;
    try {
      file = _compiler.compileLibrary(lib, result);
    } finally {
      _program.resourceReads = null;
    }
    final translationDiagnostics = <String>[];
    for (final tr in _translators) {
      for (final m in tr.diagnostics.messages) {
        final error = m.type == DiagnosticType.error;
        translationDiagnostics.add('${error ? 'error' : 'warning'} [${tr.locale}]: ${m.message}');
      }
      tr.diagnostics.messages.clear();
    }
    return _LibraryOutput(lib.uri, file, result.diagnostics, translationDiagnostics, resources);
  }

  static void _deleteGenerated(String path, BuildStats stats) {
    final g = File(path);
    if (g.existsSync() && g.readAsStringSync().startsWith('// GENERATED CODE - DO NOT MODIFY BY HAND.')) {
      g.deleteSync();
      stats.deletedFiles++;
      stats.deletedPaths.add(path);
    }
  }

  /// Rebuilds on file changes until the returned subscription is cancelled.
  StreamSubscription<FileSystemEvent> watch(void Function(BuildStats stats) onBuild) {
    final pending = <String>{};
    Timer? debounce;
    final streams = [
      for (final d in options.dirs)
        if (Directory('${options.root.path}/$d').existsSync())
          Directory('${options.root.path}/$d').watch(recursive: true),
    ];
    final merged = StreamGroupLite.merge(streams);
    return merged.listen((event) {
      final path = event.path;
      if (path.endsWith('.ngx.dart')) return;
      if (!(path.endsWith('.dart') ||
          path.endsWith('.html') ||
          path.endsWith('.css') ||
          path.endsWith('.scss') ||
          path.endsWith('.sass'))) {
        return;
      }
      pending.add(path);
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 50), () {
        final changed = Set<String>.of(pending);
        pending.clear();
        onBuild(build(changedPaths: changed));
      });
    });
  }
}

/// Tiny stream merger (avoids a dependency on package:async).
/// The output of one source library in the last build.
class _LibraryOutput {
  _LibraryOutput(this.library, this.file, this.diagnostics, this.translationDiagnostics, this.resources);

  /// Canonical URI of the library.
  final Uri library;

  /// Its generated library, or null when it has nothing annotated.
  final GeneratedFile? file;
  final List<NgxDiagnostic> diagnostics;
  final List<String> translationDiagnostics;

  /// Templates and stylesheets read while compiling it.
  final Set<String> resources;
}

abstract final class StreamGroupLite {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    late StreamController<T> controller;
    final subs = <StreamSubscription<T>>[];
    controller = StreamController<T>(
      onListen: () {
        for (final s in streams) {
          subs.add(s.listen(controller.add, onError: controller.addError));
        }
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return controller.stream;
  }
}

/// Compiles [entry] (e.g. `web/main.dart`) with dart2js once per locale of
/// [BuildOptions.translations] into `<outDir>/<locale>/<entry name>.js`, with
/// `-Dngx.locale=<locale>` so only that locale's inlined translations are kept (Angular CLI
/// `localize` per-locale output). Returns the exit code of the first failing compilation, else 0.
Future<int> compileLocales(BuildOptions options, String entry, String outDir, {List<String> extraArgs = const []}) async {
  final name = entry.split(RegExp(r'[/\\]')).last.replaceFirst(RegExp(r'\.dart$'), '');
  for (final locale in options.translations.keys) {
    final out = '$outDir/$locale/$name.js';
    final args = ['compile', 'js', '-Dngx.locale=$locale', ...extraArgs, '-o', out, entry];
    stdout.writeln('ngx: dart ${args.join(' ')}');
    final r = await Process.run(Platform.resolvedExecutable, args, workingDirectory: options.root.path);
    if (r.exitCode != 0) {
      stderr
        ..write(r.stdout)
        ..write(r.stderr);
      return r.exitCode;
    }
  }
  return 0;
}
