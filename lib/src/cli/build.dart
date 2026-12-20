// `ngx build` / `ngx watch`: compiles every annotated library of a package
// into `*.ngx.dart` files. No build_runner, no package:analyzer.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../compiler/codegen/view_generator.dart';
import '../compiler/i18n/compile_time_translation.dart';
import '../compiler/ngx/compiler.dart';
import '../compiler/ngx/extended_diagnostics.dart' show ExtendedDiagnosticsOptions;
import '../compiler/ngx/fingerprint.dart';
import '../compiler/ngx/metadata.dart' show NgxDiagnostic;
import '../compiler/ngx/program.dart';
import '../compiler/ngx/source_spans.dart' show GeneratedSourceMap;
import '../compiler/styles/style_options.dart';
import '../compiler/styles/style_resources.dart' show StyleResourceOutput;
import '../compiler/styles/stylesheet_compiler.dart';
import '../localize/tools/diagnostics.dart';
import 'build_cache.dart';
import 'global_styles.dart';
import 'hot_update.dart';
import 'media.dart';
import 'paths.dart';
import 'template_maps.dart';
import 'watch_tree.dart';

/// The options of a build.
///
/// Every option that can change what a build produces (generated code,
/// diagnostics) must be part of [cacheKeyInputs], so that the persistent
/// build cache is not reused across a change of it.
class BuildOptions {
  BuildOptions(
      {required Directory root,
      this.dirs = const ['lib', 'web', 'bin', 'test', 'example', 'benchmark'],
      this.verbose = false,
      this.printDiagnostics = true,
      this.externalRuntimeStyles = false,
      this.translations = const {},
      this.missingTranslation = DiagnosticHandlingStrategy.warning,
      this.duplicateTranslation = DiagnosticHandlingStrategy.warning,
      StyleOptions? styles,
      this.extendedDiagnostics = const ExtendedDiagnosticsOptions(),
      this.globalStyles = true,
      this.useCache = true})
      : root = Directory(absolutePath(root.path)),
        styles = styles ?? StyleOptions();

  /// The package root, absolute and normalized (see [normalizePath]), so
  /// that the paths of the sources, of the files they read and of the
  /// changed files are spelled alike (on Windows, with `\` only).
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

  /// How a message that several files of a locale translate is reported (Angular CLI
  /// `i18nDuplicateTranslation`, default `warning`).
  final DiagnosticHandlingStrategy duplicateTranslation;

  /// Stylesheet preprocessing (Angular CLI `inlineStyleLanguage` and
  /// `stylePreprocessorOptions`); see [StyleOptions.cacheKey].
  final StyleOptions styles;

  /// The categories of the extended template diagnostics (Angular's
  /// `extendedDiagnostics` compiler option).
  final ExtendedDiagnosticsOptions extendedDiagnostics;

  /// Compiles the global stylesheets of `web/` (every non-partial `.scss` /
  /// `.sass` / `.less` file, when [dirs] contains `web`) to `.css` files next
  /// to them (see `global_styles.dart`). `ngx serve` compiles them on the fly
  /// instead.
  final bool globalStyles;

  /// Whether [Builder.build] writes diagnostics to stderr (they are always
  /// available in [BuildStats.diagnostics]).
  final bool printDiagnostics;

  /// Whether builds read and write the persistent build cache
  /// (`.dart_tool/ngx/build_cache.bin`, see [Builder]); `ngx build --no-cache`.
  final bool useCache;

  /// [path] of [translations], resolved against [root].
  String resolveTranslationPath(String path) => File(path).isAbsolute ? path : '${root.path}/$path';

  /// What a build's outputs depend on in these options and in the
  /// environment, besides the sources: part of the build cache key.
  ///
  /// Not included: [root] (the cache lives in it), [verbose],
  /// [printDiagnostics] and [useCache], which do not change what is built,
  /// and [globalStyles], which only selects whether the global stylesheets
  /// are built (their outputs are recorded separately).
  List<String> cacheKeyInputs() => [
        'dirs ${dirs.join('\x00')}',
        'externalRuntimeStyles $externalRuntimeStyles',
        'missingTranslation ${missingTranslation.name}',
        'duplicateTranslation ${duplicateTranslation.name}',
        for (final MapEntry(key: locale, value: paths) in translations.entries)
          for (final p in paths) 'translation $locale ${_fileFingerprint(resolveTranslationPath(p))}',
        // inlineStyleLanguage, include paths, deprecation options and the
        // SASS_PATH load paths (the environment variable when not given).
        'styles ${styles.cacheKey}',
        'application $isApplication',
        'extendedDiagnostics ${extendedDiagnostics.cacheKey}',
      ];

  /// Whether the package has a `web/` directory, where the files its
  /// stylesheets reference are copied (see `media.dart`); they are embedded
  /// in the stylesheets of a library.
  bool get isApplication => Directory(joinPath(root.path, 'web')).existsSync();

  static String _fileFingerprint(String path) {
    final f = File(path);
    try {
      return '$path ${Fingerprint.ofBytes(f.readAsBytesSync())}';
    } on FileSystemException {
      return '$path missing';
    }
  }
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

  /// Global stylesheets compiled by this build (the others kept their
  /// output).
  final List<String> compiledStylesheets = [];

  /// Translation errors and warnings of this build (see [BuildOptions.translations]).
  final List<String> translationDiagnostics = [];

  /// Sources compiled by this build (all of them in a full build; in an
  /// incremental build, those a change can affect).
  final List<String> recompiledPaths = [];

  /// Generated files written (created or changed) by this build.
  final List<String> writtenPaths = [];

  /// Whether nothing but templates and styles of components changed since the
  /// last build of this builder (see [onlyViewsChanged]).
  bool onlyViewsChanged = false;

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
///
/// The builder records what each build depended on: every file it read
/// (libraries, including those of dependencies, and resources such as
/// templates and stylesheets) with its stat and content fingerprint, the
/// import/export/part graph with the shape of every library
/// ([Program.unitShapeOf]), and the output of every discovered source
/// (generated file, diagnostics, resources read). With
/// [BuildOptions.useCache] this state is persisted in
/// `.dart_tool/ngx/build_cache.bin` after each build that changed it (an
/// incremental build with [build]'s `changedPaths`, as in watch mode,
/// writes it right after returning, from the event loop), so that a build
/// in a new process (`ngx build`, the first build of `ngx watch` /
/// `ngx serve`) only recompiles what changed since: a no-op build stats the
/// files and compiles nothing.
class Builder {
  Builder(this.options) : _packages = PackageResolver.load(options.root) {
    _program = _newProgram();
  }

  final BuildOptions options;
  PackageResolver _packages;
  late Program _program;

  /// Shared by every build, so unchanged stylesheets are not recompiled.
  /// Every file it reads or probes goes through [Program.readFile] (so the
  /// build records it, found or missing, see [_readFile]).
  late StylesheetCompiler _stylesheets = _newStylesheets();
  late bool _isApplication = options.isApplication;

  StylesheetCompiler _newStylesheets() => StylesheetCompiler(
      options: options.styles,
      workspaceRoot: options.root.path,
      packageResolver: (uri) => _packages.resolve(uri),
      packageUrlFor: (uri) => _packages.canonicalize(uri),
      readFile: (path) => _program.readFile(path),
      readBytes: _readBytes,
      resources: _isApplication
          ? StyleResourceOutput.media(joinPath(options.root.path, 'web'))
          : const StyleResourceOutput.inline());
  List<CompileTimeTranslator> _translators = const [];

  /// Created on first use: a build that compiles nothing does not load the
  /// translation files.
  NgxCompiler? _compilerOrNull;
  NgxCompiler get _compiler => _compilerOrNull ??= _newCompiler();

  /// Whether a build ran with the current [_program] (it then holds the
  /// libraries that build loaded).
  bool _built = false;

  Program _newProgram() => Program(_packages, readFile: _readFile);

  NgxCompiler _newCompiler() {
    _translators = _loadTranslators();
    return NgxCompiler(_program, ViewGenerator(_program,
        externalRuntimeStyles: options.externalRuntimeStyles, translators: _translators, extendedDiagnostics: options.extendedDiagnostics,
        stylesheets: _stylesheets));
  }

  /// Loads the translation files of [BuildOptions.translations] (on each full build).
  List<CompileTimeTranslator> _loadTranslators() {
    final locales = options.translations.keys.toList();
    if (locales.isEmpty) return const [];
    final bundles = loadTranslationBundles(
      [for (final l in locales) [for (final p in options.translations[l]!) options.resolveTranslationPath(p)]],
      translationFileLocales: locales,
      duplicateTranslation: options.duplicateTranslation,
    );
    return [
      for (final b in bundles) CompileTimeTranslator.forBundle(b, missingTranslation: options.missingTranslation),
    ];
  }

  // ---------------------------------------------------------------------------
  // Build state (what the last build depended on and produced)
  // ---------------------------------------------------------------------------

  /// Every file read by the program, as it was when read (and the files of
  /// a loaded cache). A changed file is removed until it is read again.
  final Map<String, FileRecord> _files = {};

  /// The dependency graph of the last build: every library the program
  /// loaded (or found missing), and those of a loaded cache.
  final Map<Uri, LibraryRecord> _graph = {};

  /// What the last build produced for each discovered source (by its
  /// discovered path), reused by incremental builds for the libraries a
  /// change cannot affect.
  final Map<String, LibraryOutput> _outputs = {};

  /// What the last build produced for each global stylesheet (by its
  /// path), reused while none of its inputs changed (see
  /// [_buildGlobalStyles]).
  final Map<String, StyleOutput> _styleOutputs = {};

  /// The cache key of the state, or null when it is not persisted.
  Fingerprint? _key;

  /// Modification time (ms) of the cache file the state was last written to
  /// or loaded from: files recorded with this modification time or a later
  /// one may have changed again within the timestamp granularity ("racily
  /// clean", as in git) and are verified by content. Null: every file is.
  int? _cacheTime;

  /// Whether the state changed since it was last written.
  bool _dirty = false;

  /// The write of the build cache scheduled by a watch-mode build.
  Timer? _pendingCacheWrite;

  static int _millis(FileStat s) => s.modified.millisecondsSinceEpoch;

  /// [Program.readFile]: stats then reads [path], recording what was read.
  String? _readFile(String path) {
    final bytes = _readBytes(path);
    if (bytes == null) return null;
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw FileSystemException("Failed to decode data using encoding 'utf-8'", path);
    }
  }

  /// Reads the file at [path] (null: not a file), recording it.
  Uint8List? _readBytes(String path) {
    final f = File(path);
    final st = f.statSync();
    if (st.type != FileSystemEntityType.file) {
      _files[path] = FileRecord.missing;
      return null;
    }
    final bytes = f.readAsBytesSync();
    // Stat before reading: a change after the read changes the stat. A size
    // mismatch means a change in between: verify the file next time.
    _files[path] = bytes.length == st.size
        ? FileRecord(_millis(st), st.size, Fingerprint.ofBytes(bytes))
        : FileRecord.unknown;
    return bytes;
  }

  /// Builds the package.
  ///
  /// With [changedPaths] (absolute paths of created, edited or deleted Dart
  /// sources, templates and stylesheets since the last build of this
  /// builder) the build is incremental: only the libraries that can observe
  /// a change are recompiled (those reaching a changed Dart library through
  /// imports, exports or parts — or only the changed library itself when
  /// its shape did not change — and those that read a changed resource);
  /// the output and diagnostics of the others are reused.
  ///
  /// Without it (or on the first build of this builder), with
  /// [BuildOptions.useCache], the builder finds what changed since the last
  /// build — of this builder, or recorded in the build cache — by statting
  /// the files it depended on (and hashing those whose stat changed), then
  /// builds incrementally. Otherwise the package is reloaded and fully
  /// rebuilt.
  BuildStats build({Set<String>? changedPaths}) {
    try {
      return _build(changedPaths);
    } on Object {
      // A failed build may leave the state half updated: forget it (the
      // build cache on disk stays valid, see [_reconcile]).
      _resetState();
      rethrow;
    }
  }

  BuildStats _build(Set<String>? changedPaths) {
    final sw = Stopwatch()..start();
    // This build writes the state if it is still dirty.
    _pendingCacheWrite?.cancel();
    _pendingCacheWrite = null;
    final stats = BuildStats();
    final sources = Program.discoverSources(options.root, dirs: options.dirs);
    Set<String>? changed;
    final forced = <String>{};
    if (changedPaths != null && _built) {
      changed = {for (final p in changedPaths) absolutePath(p)};
    } else {
      // Pick up package configuration changes.
      if (_built) _packages = PackageResolver.load(options.root);
      if (_isApplication != options.isApplication) {
        _isApplication = !_isApplication;
        _stylesheets = _newStylesheets();
        _resetState();
      }
      final key = options.useCache ? _cacheKey() : null;
      if (key == null || key != _key) {
        _resetState();
        if (key != null) _loadCache(key);
      }
      if (_key != null) {
        changed = _reconcile(sources, forced);
      } else {
        _key = key;
        _dirty = true;
      }
    }
    _built = true;

    _stylesheets.beginBuild();
    final before = changedPaths == null || changed == null ? null : _changedLibraries(changed);
    final Set<Uri> affected;
    if (changed != null && changed.isNotEmpty) {
      _dirty = true;
      affected = _invalidate(changed);
    } else {
      affected = const {};
    }
    if (forced.isNotEmpty) _dirty = true;

    final discovered = <String>{};
    for (final f in sources) {
      discovered.add(f.path);
      var output = _outputs[f.path];
      if (output == null ||
          affected.contains(output.library) ||
          forced.contains(f.path) ||
          !_restoreDiagnostics(output)) {
        final lib = _program.load(f.absolute.uri);
        if (lib == null) {
          _outputs.remove(f.path);
          continue;
        }
        _dirty = true;
        final (compiled, content, companion, sourceMap) = _compile(lib);
        output = _outputs[f.path] = compiled;
        stats.recompiledPaths.add(f.path);
        if (content != null) {
          final bytes = _writeGenerated(compiled, content, stats);
          _writeTemplateMap(
              compiled.generatedPath!, compiled.generated?.fingerprint ?? Fingerprint.ofBytes(bytes), sourceMap);
          _writeCompanion(compiled, companion, stats);
        } else {
          // Remove the generated file of a source that no longer has
          // annotations (detected against the discovered path: the resolved
          // library path may spell the same file differently, e.g. Windows
          // 8.3 short names or drive letter case).
          _deleteGenerated(NgxCompiler.generatedPathFor(f.path), stats);
          deleteTemplateMap(options.root.path, NgxCompiler.generatedPathFor(f.path));
        }
      } else if (output.generatedPath != null) {
        stats.unchangedFiles++;
      }
      if (output.generatedPath != null) stats.compiledLibraries++;
      stats.diagnostics.addAll(output.diagnostics!);
      stats.translationDiagnostics.addAll(output.translationDiagnostics);
    }
    // Sources deleted since the last build.
    for (final path in [..._outputs.keys]) {
      if (discovered.contains(path)) continue;
      _dirty = true;
      if (_outputs.remove(path)?.generatedPath != null) {
        _deleteGenerated(NgxCompiler.generatedPathFor(path), stats);
        deleteTemplateMap(options.root.path, NgxCompiler.generatedPathFor(path));
      }
    }
    if (options.globalStyles && options.dirs.contains('web')) _buildGlobalStyles(changed, stats);
    if (_isApplication) {
      writeMedia(
          options.root.path,
          {
            for (final o in _outputs.values) ...o.media,
            for (final o in _styleOutputs.values) ...o.media,
          },
          stats);
    }
    for (final d in stats.styleDiagnostics) {
      if (d.isError) {
        stats.errors++;
      } else {
        stats.warnings++;
      }
      if (options.printDiagnostics) stderr.writeln(d);
    }
    _recordGraph();
    stats.onlyViewsChanged = before != null &&
        before.entries.every((e) {
          final after = _program.load(File(e.key).uri);
          return after != null && onlyViewsChanged(e.value, after);
        });
    if (_key != null && _dirty) {
      if (changedPaths != null) {
        // Watch mode: persist right after the build returns, off the
        // rebuild's critical path (coalesced with the next build's).
        _pendingCacheWrite = Timer(Duration.zero, () {
          _pendingCacheWrite = null;
          if (_key != null && _dirty) _writeCache();
        });
      } else {
        _writeCache();
      }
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

  /// Forgets everything: the next build is a full build.
  void _resetState() {
    _pendingCacheWrite?.cancel();
    _pendingCacheWrite = null;
    if (_built) _program = _newProgram();
    _compilerOrNull = null;
    _built = false;
    _files.clear();
    _graph.clear();
    _outputs.clear();
    _styleOutputs.clear();
    _key = null;
    _cacheTime = null;
  }

  /// The Dart libraries of [changed] as the last build read them, by path; null
  /// when one is not in memory (a new file, or one whose output came from the
  /// build cache).
  Map<String, LibraryNode>? _changedLibraries(Set<String> changed) {
    final paths = {for (final p in changed) if (p.endsWith('.dart')) p};
    if (paths.isEmpty) return const {};
    final loaded = {
      for (final library in _program.libraries)
        if (paths.contains(library.path)) library.path: library,
    };
    return loaded.length == paths.length ? loaded : null;
  }

  /// Invalidates the libraries [changed] files can affect and returns them.
  Set<Uri> _invalidate(Set<String> changed) {
    final libraryPaths = {
      for (final r in _graph.values)
        if (r.path case final p?) p,
    };
    // Templates, stylesheets and other resources affect the libraries that
    // read them (the component's own library, and parents reading a child's
    // ng-content selectors).
    final readers = <String, List<Uri>>{};
    for (final o in _outputs.values) {
      for (final r in o.resources) {
        (readers[r] ??= []).add(o.library);
      }
    }
    final dartChanges = <Uri>[];
    final resourceOwners = <Uri>{};
    for (final p in changed) {
      _files.remove(p);
      if (p.endsWith('.dart') || libraryPaths.contains(p)) dartChanges.add(File(p).uri);
      resourceOwners.addAll(readers[p] ?? const []);
    }
    if (dartChanges.isEmpty) return resourceOwners;
    final invalidation = _program.invalidateChanged(dartChanges, graph: _BuildGraph(_program, _graph));
    _compilerOrNull?.forgetMetadata(invalidation.stale);
    // Their records are taken again from the reloaded libraries.
    for (final u in dartChanges) {
      _graph.remove(_program.canonicalize(u));
    }
    invalidation.units.forEach(_graph.remove);
    return {...invalidation.recompile, ...resourceOwners};
  }

  /// Records the libraries loaded (or found missing) since the last build
  /// in the dependency graph.
  void _recordGraph() {
    while (true) {
      final pending = [
        for (final lib in _program.libraries)
          if (!_graph.containsKey(lib.uri)) lib,
      ];
      if (pending.isEmpty) break;
      for (final lib in pending) {
        // unitShapeOf may load parts: recorded by the next round.
        _graph[lib.uri] = LibraryRecord(lib.path, _program.directDependencies(lib).toList(growable: false),
            _program.partDirectiveTargets(lib).toList(growable: false), _program.unitShapeOf(lib.uri));
      }
    }
    for (final u in _program.missingLibraries) {
      if (_graph.containsKey(u)) continue;
      // A missing generated library stands for its source (Program.load).
      final source = Program.sourceOfGenerated(u);
      _graph[u] = LibraryRecord(_program.pathOf(u), [if (source != null) source], const [], null);
    }
  }

  /// Compiles [lib], recording the resources it reads and the translation
  /// diagnostics of its messages. Returns its output and generated code.
  (LibraryOutput, String?, String?, GeneratedSourceMap?) _compile(LibraryNode lib) {
    final result = CompileResult();
    final resources = _program.resourceReads = <String>{};
    final media = _program.resourceMedia = <String, String>{};
    GeneratedFile? file;
    try {
      file = _compiler.compileLibrary(lib, result);
    } on ProgramError catch (e) {
      // A name imported from two libraries, where it is not reported closer.
      result.diagnostics.add(NgxDiagnostic(lib, 0, 0, e.message));
    } finally {
      _program.resourceReads = null;
      _program.resourceMedia = null;
    }
    final translationDiagnostics = <String>[];
    for (final tr in _translators) {
      for (final m in tr.diagnostics.messages) {
        final error = m.type == DiagnosticType.error;
        translationDiagnostics.add('${error ? 'error' : 'warning'} [${tr.locale}]: ${m.message}');
      }
      tr.diagnostics.messages.clear();
    }
    return (
      LibraryOutput(lib.uri, file?.path, null, result.diagnostics, translationDiagnostics, resources)
        ..media = media,
      file?.content,
      file?.companion,
      file?.sourceMap,
    );
  }

  /// Writes the template map of the generated library [path] (see
  /// `template_maps.dart`; a library without spans has an empty map).
  void _writeTemplateMap(String path, Fingerprint generated, GeneratedSourceMap? map) {
    try {
      writeTemplateMap(options.root.path, path, generated, map ?? GeneratedSourceMap(const [], const []));
    } on FileSystemException catch (e) {
      // Diagnostics of the Dart tools are then reported in generated code.
      if (options.verbose) stderr.writeln('ngx: could not write the template map of $path: $e');
    }
  }

  /// Writes the generated library of [output] unless the file already has
  /// [content], and records the file. Returns the content's bytes.
  static Uint8List _writeGenerated(LibraryOutput output, String content, BuildStats stats) {
    final path = output.generatedPath!;
    final bytes = utf8.encode(content);
    final out = File(path);
    final st = out.statSync();
    if (st.type == FileSystemEntityType.file && st.size == bytes.length && _sameBytes(out.readAsBytesSync(), bytes)) {
      stats.unchangedFiles++;
      output.generated = FileRecord(_millis(st), st.size, Fingerprint.ofBytes(bytes));
      return bytes;
    }
    out.writeAsBytesSync(bytes);
    stats.writtenFiles++;
    stats.writtenPaths.add(path);
    final written = out.statSync();
    output.generated = written.size == bytes.length
        ? FileRecord(_millis(written), written.size, Fingerprint.ofBytes(bytes))
        : FileRecord.unknown;
    return bytes;
  }

  /// Writes (or, when [content] is null, deletes) the `.template.dart`
  /// library generated next to the source of [output] for AngularDart
  /// compatibility, and records it.
  static void _writeCompanion(LibraryOutput output, String? content, BuildStats stats) {
    final path = NgxCompiler.templatePathFor(output.generatedPath!);
    if (content == null) {
      output.companion = null;
      _deleteGenerated(path, stats);
      return;
    }
    final bytes = utf8.encode(content);
    final out = File(path);
    final st = out.statSync();
    if (st.type == FileSystemEntityType.file && st.size == bytes.length && _sameBytes(out.readAsBytesSync(), bytes)) {
      output.companion = FileRecord(_millis(st), st.size, Fingerprint.ofBytes(bytes));
      return;
    }
    out.writeAsBytesSync(bytes);
    stats.writtenFiles++;
    stats.writtenPaths.add(path);
    final written = out.statSync();
    output.companion = written.size == bytes.length
        ? FileRecord(_millis(written), written.size, Fingerprint.ofBytes(bytes))
        : FileRecord.unknown;
  }

  static bool _sameBytes(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  static const String _generatedHeader = '// GENERATED CODE - DO NOT MODIFY BY HAND.';

  static void _deleteGenerated(String path, BuildStats stats) {
    if (path.endsWith('.ngx.dart')) _deleteGenerated(NgxCompiler.templatePathFor(path), stats);
    final g = File(path);
    if (_isGenerated(g)) {
      g.deleteSync();
      stats.deletedFiles++;
      stats.deletedPaths.add(path);
    }
  }

  static bool _isGenerated(File g) => g.existsSync() && g.readAsStringSync().startsWith(_generatedHeader);

  /// Turns the diagnostic records of a cached [output] back into
  /// diagnostics (loading the libraries they refer to). False when they
  /// cannot be restored exactly: the source is then recompiled.
  bool _restoreDiagnostics(LibraryOutput output) {
    if (output.diagnostics != null) return true;
    final restored = <NgxDiagnostic>[];
    for (final r in output.diagnosticRecords!) {
      final lib = _program.load(r.library);
      if (lib == null) return false;
      String? text;
      if (r.filePath case final path? when r.fileTextFingerprint != null) {
        text = _program.readFile(path);
        if (text == null || Fingerprint.ofString(text) != r.fileTextFingerprint) return false;
      }
      restored.add(NgxDiagnostic(lib, r.offset, r.end, r.message,
          isError: r.isError, code: r.code, filePath: r.filePath, fileText: text));
    }
    output.diagnostics = restored;
    return true;
  }

  // ---------------------------------------------------------------------------
  // Global stylesheets
  // ---------------------------------------------------------------------------

  /// Compiles the global stylesheets of `web/` (see `global_styles.dart`)
  /// and writes the `.css` files that changed; removes generated `.css` files
  /// whose stylesheet was deleted. A stylesheet none of whose inputs is in
  /// [changed] (the files changed since the last build; null: unknown, there
  /// is no state) keeps its output, unless its CSS file was edited or
  /// deleted. Results and diagnostics go to [stats].
  ///
  /// The stylesheets are read, and every file their compilation reads or
  /// probes, through [Program.readFile] (recorded, see [_readFile]).
  void _buildGlobalStyles(Set<String>? changed, BuildStats stats) {
    final webDir = joinPath(options.root.path, 'web');
    final outputs = <String>{};
    final sources = <String>{};
    String? previous;
    for (final source in globalStylesheets(webDir)) {
      sources.add(source);
      final output = cssPathFor(source);
      if (!outputs.add(output)) {
        stats.styleDiagnostics.add(conflictingStylesheet(source, previous!, output));
        if (_styleOutputs.remove(source) != null) _dirty = true;
        continue;
      }
      previous = source;
      final cached = _styleOutputs[source];
      if (cached == null || changed == null || !_reuseGlobalStyle(source, output, cached, changed, stats)) {
        _dirty = true;
        stats.compiledStylesheets.add(source);
        _styleOutputs[source] = _compileGlobalStyle(source, output, stats);
      }
      if (_styleOutputs[source]!.map != null) outputs.add(sourceMapPathFor(output));
    }
    for (final source in [..._styleOutputs.keys]) {
      if (sources.contains(source)) continue;
      _styleOutputs.remove(source);
      _dirty = true;
    }
    deleteStaleGeneratedCss(webDir, outputs, stats);
  }

  /// Reports the cached output [o] of [source] again, unless it may have
  /// changed (false: it is compiled again).
  bool _reuseGlobalStyle(String source, String output, StyleOutput o, Set<String> changed, BuildStats stats) {
    if (changed.contains(source) || o.inputs.any(changed.contains)) return false;
    final diagnostics = o.restored ??= _restoreStyleDiagnostics(o);
    if (diagnostics == null) return false;
    if (!o.failed) {
      final record = o.generated;
      if (record == null) return false;
      final current = _verify(output, record);
      if (current == null) return false;
      final mapRecord = o.map;
      final currentMap = mapRecord == null ? null : _verify(sourceMapPathFor(output), mapRecord);
      if (mapRecord != null && currentMap == null) return false;
      if (!identical(current, record)) {
        o.generated = current;
        _dirty = true;
      }
      if (!identical(currentMap, mapRecord)) {
        o.map = currentMap;
        _dirty = true;
      }
      stats.unchangedFiles += mapRecord == null ? 1 : 2;
    }
    stats.styleDiagnostics.addAll(diagnostics);
    return true;
  }

  /// The diagnostics of a cached global stylesheet output, or null when one
  /// cannot be restored exactly (its file changed).
  List<StylesheetDiagnostic>? _restoreStyleDiagnostics(StyleOutput o) {
    final restored = <StylesheetDiagnostic>[];
    for (final d in o.diagnostics) {
      String? text;
      if (d.path case final path?) {
        text = _program.readFile(path);
        if (text == null || Fingerprint.ofString(text) != d.textFingerprint) return null;
      }
      restored.add(StylesheetDiagnostic(d.message,
          isError: d.isError, path: d.path, text: text, offset: d.offset, end: d.end));
    }
    return restored;
  }

  /// Compiles the global stylesheet [source] and writes its CSS to [output].
  StyleOutput _compileGlobalStyle(String source, String output, BuildStats stats) {
    final text = _program.readFile(source) ?? '';
    final result = _stylesheets.compileFile(source, text, global: true);
    final diagnostics = [
      for (final d in result.diagnostics)
        d.path != null ? d : StylesheetDiagnostic(d.message, isError: d.isError, path: source, text: text),
    ];
    FileRecord? generated;
    FileRecord? map;
    if (result.css case final css?) {
      // A source map next to the CSS file (`styles.css.map`), linked unless
      // hidden (the CLI's global styles bundle uses esbuild's `linked` /
      // `external` source maps).
      final sourceMap = result.sourceMap;
      final mapPath = sourceMapPathFor(output);
      final linked = sourceMap != null && !options.styles.sourceMapHidden;
      generated = _writeGeneratedCss(
          output, generatedCss(source, linked ? '$css${linkedSourceMapComment(_basename(mapPath))}' : css), stats);
      // Not recorded: the output is not reused while the file stays.
      if (generated == null) {
        diagnostics.add(handWrittenCss(source, text, output));
      } else if (sourceMap != null) {
        map = _writeIfChanged(mapPath, utf8.encode(generatedSourceMap(sourceMap)), stats);
      }
    }
    stats.styleDiagnostics.addAll(diagnostics);
    return StyleOutput(
      result.failed,
      generated,
      [
        for (final d in diagnostics)
          StyleDiagnosticRecord(d.message, d.isError, d.path, d.offset, d.end,
              d.text == null ? null : Fingerprint.ofString(d.text!)),
      ],
      {source, ...result.inputs},
      map,
    )
      ..media = result.media
      ..restored = diagnostics;
  }

  /// Writes the generated CSS [content] to [path] unless the file already
  /// has it; returns the file as written, or null when [path] exists and
  /// was not generated by ngx (it is left as is).
  static FileRecord? _writeGeneratedCss(String path, String content, BuildStats stats) {
    final bytes = utf8.encode(content);
    final out = File(path);
    final st = out.statSync();
    if (st.type == FileSystemEntityType.file) {
      final existing = out.readAsBytesSync();
      if (!isGeneratedCss(utf8.decode(existing, allowMalformed: true))) return null;
      if (_sameBytes(existing, bytes)) {
        stats.unchangedFiles++;
        return FileRecord(_millis(st), st.size, Fingerprint.ofBytes(bytes));
      }
    }
    return _writeIfChanged(path, bytes, stats);
  }

  static String _basename(String path) => path.substring(path.lastIndexOf(RegExp(r'[/\\]')) + 1);

  /// Writes [bytes] to [path] unless the file already has them; returns the
  /// file as written.
  static FileRecord _writeIfChanged(String path, Uint8List bytes, BuildStats stats) {
    final out = File(path);
    final st = out.statSync();
    if (st.type == FileSystemEntityType.file && st.size == bytes.length && _sameBytes(out.readAsBytesSync(), bytes)) {
      stats.unchangedFiles++;
      return FileRecord(_millis(st), st.size, Fingerprint.ofBytes(bytes));
    }
    out.writeAsBytesSync(bytes);
    stats.writtenFiles++;
    stats.writtenPaths.add(path);
    final written = out.statSync();
    return written.size == bytes.length
        ? FileRecord(_millis(written), written.size, Fingerprint.ofBytes(bytes))
        : FileRecord.unknown;
  }

  // ---------------------------------------------------------------------------
  // Persistent build cache
  // ---------------------------------------------------------------------------

  /// The fingerprint of the compiler and of everything global the outputs
  /// depend on: a cache of another key is not reused.
  Fingerprint _cacheKey() {
    final b = FingerprintBuilder()
      ..add(BuildCacheData.formatVersion)
      ..addString(compilerIdentity);
    // The package configuration as the compiler resolves it.
    for (final name in _packages.packages.toList()..sort()) {
      b
        ..addString(name)
        ..addString(_packages.packageLibDir(name).toString());
    }
    for (final input in options.cacheKeyInputs()) {
      b.addString(input);
    }
    return b.finish();
  }

  /// Loads the build cache of [key] into the (empty) state, if there is one.
  void _loadCache(Fingerprint key) {
    final file = BuildCacheData.cacheFile(options.root);
    final FileStat st;
    final Uint8List bytes;
    try {
      // Stat first: a cache replaced in between only makes more files racy.
      st = file.statSync();
      if (st.type != FileSystemEntityType.file) return;
      bytes = file.readAsBytesSync();
    } on FileSystemException {
      return;
    }
    final data = BuildCacheData.decode(bytes, key);
    if (data == null) return;
    _files.addAll(data.files);
    _graph.addAll(data.libraries);
    _outputs.addAll(data.outputs);
    _styleOutputs.addAll(data.styles);
    _key = key;
    _cacheTime = _millis(st);
    _dirty = false;
  }

  /// Finds what changed since the state was recorded: the changed, created
  /// and deleted files it depended on and the created and deleted sources
  /// (returned), and the sources whose generated file is missing, was
  /// edited, or exists although they have none ([forced]).
  Set<String> _reconcile(List<File> sources, Set<String> forced) {
    final changed = <String>{};
    final updated = <String, FileRecord>{};
    _files.forEach((path, record) {
      final current = _verify(path, record);
      if (current == null) {
        changed.add(path);
      } else if (!identical(current, record)) {
        updated[path] = current;
      }
    });
    _files.addAll(updated);
    if (updated.isNotEmpty) _dirty = true;

    final discovered = {for (final f in sources) f.path};
    for (final p in discovered) {
      if (!_outputs.containsKey(p)) changed.add(p);
    }
    _outputs.forEach((path, output) {
      if (!discovered.contains(path)) {
        changed.add(path);
        return;
      }
      if (output.generatedPath case final g?) {
        final record = output.generated;
        final current = record == null ? null : _verify(g, record);
        final companion = output.companion;
        final currentCompanion = companion == null ? null : _verify(NgxCompiler.templatePathFor(g), companion);
        if (current == null ||
            (companion != null && currentCompanion == null) ||
            !hasTemplateMap(options.root.path, g)) {
          forced.add(path);
        } else {
          if (!identical(current, record)) {
            output.generated = current;
            _dirty = true;
          }
          if (companion != null && !identical(currentCompanion, companion)) {
            output.companion = currentCompanion;
            _dirty = true;
          }
        }
      } else if (_isGenerated(File(NgxCompiler.generatedPathFor(path)))) {
        // A stale generated library a full build would remove.
        forced.add(path);
      }
    });
    return changed;
  }

  /// The current record of [path] when its content is still the one of
  /// [record] ([record] itself when its stat did not change either), or null
  /// when it changed (or nothing is known of it).
  FileRecord? _verify(String path, FileRecord record) {
    if (record.isUnknown) return null;
    final st = FileStat.statSync(path);
    final isFile = st.type == FileSystemEntityType.file;
    if (record.isMissing) return isFile ? null : record;
    if (!isFile || st.size != record.size) return null;
    final mtime = _millis(st);
    final cacheTime = _cacheTime;
    if (mtime == record.mtime && cacheTime != null && mtime < cacheTime) return record;
    // Touched, or racily clean: compare the content.
    final Uint8List bytes;
    try {
      bytes = File(path).readAsBytesSync();
    } on FileSystemException {
      return null;
    }
    if (bytes.length != record.size || Fingerprint.ofBytes(bytes) != record.fingerprint) return null;
    return FileRecord(mtime, record.size, record.fingerprint);
  }

  /// Writes the state to the build cache (atomically: a temporary file
  /// renamed over the cache), keeping only what the outputs depend on: the
  /// libraries reachable from the sources and from their diagnostics, and
  /// the resources the sources read.
  void _writeCache() {
    final reachable = <Uri, LibraryRecord>{};
    final seen = <Uri>{};
    final queue = <Uri>[
      for (final o in _outputs.values) ...[o.library, ...o.diagnosticLibraries],
    ];
    while (queue.isNotEmpty) {
      final u = queue.removeLast();
      if (!seen.add(u)) continue;
      final r = _graph[u];
      if (r == null) continue;
      reachable[u] = r;
      queue.addAll(r.dependencies);
    }
    final files = <String, FileRecord>{};
    for (final r in reachable.values) {
      if (r.path case final p?) files[p] = _files[p] ?? FileRecord.unknown;
    }
    for (final o in _outputs.values) {
      for (final p in o.resources) {
        files[p] = _files[p] ?? FileRecord.unknown;
      }
    }
    for (final o in _styleOutputs.values) {
      for (final p in o.inputs) {
        files[p] = _files[p] ?? FileRecord.unknown;
      }
    }
    final bytes = BuildCacheData(_key!, files, reachable, _outputs, _styleOutputs).encode();
    final file = BuildCacheData.cacheFile(options.root);
    final tmp = File('${file.path}.$pid.tmp');
    try {
      file.parent.createSync(recursive: true);
      tmp.writeAsBytesSync(bytes);
      tmp.renameSync(file.path);
      _cacheTime = _millis(file.statSync());
      _dirty = false;
    } on FileSystemException catch (e) {
      // The state stays valid in memory; without a cache time, the next
      // reconciliation verifies every file by content.
      _cacheTime = null;
      if (options.verbose) stderr.writeln('ngx: could not write the build cache: $e');
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } on FileSystemException {
        // Best effort.
      }
    }
  }

  /// Deletes the build cache of the package at [root] (`ngx clean`).
  static bool deleteCache(Directory root) {
    final file = BuildCacheData.cacheFile(root);
    if (!file.existsSync()) return false;
    file.deleteSync();
    return true;
  }

  static const List<String> _watchedExtensions = ['.dart', '.html', '.css', ...StyleLanguage.preprocessedExtensions];

  /// Rebuilds on file changes until the returned subscription is cancelled.
  ///
  /// [onBuild] is given the changed paths too, for the type checker of
  /// `ngx watch --check`. Without it, the type errors of templates are
  /// reported by `ngx check` and `ngx serve` (the language server shows the
  /// last ones recorded).
  StreamSubscription<FileSystemEvent> watch(void Function(BuildStats stats, Set<String> changedPaths) onBuild) {
    final pending = <String>{};
    Timer? debounce;
    final streams = [
      for (final d in options.dirs)
        if (Directory(joinPath(options.root.path, d)).existsSync())
          watchTree(joinPath(options.root.path, d)),
    ];
    final merged = StreamGroupLite.merge(streams);
    return merged.listen((event) {
      final paths = [
        for (final path in pathsOf(event))
          if (!path.endsWith('.ngx.dart') &&
              // Or a file a stylesheet references, or looked for.
              (_watchedExtensions.any(path.endsWith) || _files.containsKey(absolutePath(path))))
            path,
      ];
      if (paths.isEmpty) return;
      pending.addAll(paths);
      debounce?.cancel();
      debounce = Timer(const Duration(milliseconds: 50), () {
        final changed = Set<String>.of(pending);
        pending.clear();
        onBuild(build(changedPaths: changed), changed);
      });
    });
  }
}

/// The dependency graph recorded by a [Builder], as
/// [Program.invalidateChanged] sees it.
class _BuildGraph implements LibraryGraph {
  _BuildGraph(this._program, this._libraries) {
    _libraries.forEach((u, r) {
      for (final d in r.dependencies) {
        (_dependents[d] ??= []).add(u);
      }
      for (final p in r.parts) {
        (_partOwners[p] ??= []).add(u);
      }
    });
  }

  final Program _program;
  final Map<Uri, LibraryRecord> _libraries;
  final Map<Uri, List<Uri>> _dependents = {};
  final Map<Uri, List<Uri>> _partOwners = {};

  @override
  Iterable<Uri> dependentsOf(Uri uri) => _dependents[uri] ?? const [];

  @override
  Iterable<Uri> partOwnersOf(Uri uri) => _partOwners[uri] ?? const [];

  /// A library the last build did not load cannot have affected its
  /// outputs: as for [Program.loadedGraph], its "before" shape is its
  /// current one.
  @override
  Fingerprint? unitShapeOf(Uri uri) {
    final r = _libraries[uri];
    return r == null ? _program.unitShapeOf(uri) : r.unitShape;
  }
}

/// Tiny stream merger (avoids a dependency on package:async).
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
