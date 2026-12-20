// The language service's view of one Dart package: editor overlays over the
// file system, the lazily scanned compilation [Program], metadata and
// template analyses, invalidated incrementally per changed file.
//
// Plays the role of Angular's `LanguageServiceAdapter` + `CompilerFactory`
// (adapters.ts, compiler_factory.ts): the program is kept across requests
// and only the libraries reported as changed are rescanned.
library;

import 'dart:io';

import '../compiler/codegen/view_generator.dart';
import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/ngx/compiler.dart';
import '../compiler/ngx/extended_diagnostics.dart' show ExtendedDiagnosticsOptions;
import '../compiler/ngx/metadata.dart';
import '../compiler/ngx/program.dart';
import '../compiler/render3/template.dart' show ParseTemplateOptions, ParsedTemplate, parseTemplate;
import '../compiler/styles/style_options.dart';
import '../compiler/styles/style_resources.dart' show StyleResourceOutput;
import '../compiler/styles/stylesheet_compiler.dart';
import '../cli/paths.dart' show absolutePath, isWithinPath, joinPath, relativePathWithin;
import '../cli/project_config.dart' show loadExtendedDiagnostics, loadStyleOptions, projectConfigFile;
import '../cli/template_maps.dart' show RecordedTypeDiagnostic, readTypeDiagnostics, typeDiagnosticsFile;
import 'source_map.dart';
import 'template_analysis.dart';
import 'types.dart';

/// Normalizes a file system path (absolute, `.`/`..` resolved, platform
/// separators, upper-case drive letter).
String normalizePath(String path) => absolutePath(path);

class LsProject {
  LsProject._(this.root, this.packages, this._rootAlias, String? dartSdk) : sdk = SdkLibraries(sdkRoot: dartSdk) {
    program = Program(packages, readFile: _readFile);
  }

  /// Locates the package containing [packageRoot] (walking up to the
  /// directory with `.dart_tool/package_config.json`). [dartSdk] is the Dart
  /// SDK to read the `dart:` libraries of, if not the one found.
  factory LsProject.locate(String packageRoot, {String? dartSdk}) {
    var dir = Directory(normalizePath(packageRoot));
    if (!dir.existsSync() && File(dir.path).existsSync()) dir = File(dir.path).parent;
    var probe = dir;
    while (true) {
      if (File('${probe.path}/.dart_tool/package_config.json').existsSync()) break;
      final parent = probe.parent;
      if (parent.path == probe.path) {
        probe = dir;
        break;
      }
      probe = parent;
    }
    // Work with the real path of the package (e.g. macOS `/var` is a link
    // to `/private/var`) and accept the given spelling as an alias.
    var real = probe.path;
    try {
      real = normalizePath(probe.resolveSymbolicLinksSync());
    } on FileSystemException {
      // Keep the given path.
    }
    final alias = normalizePath(probe.path);
    return LsProject._(real, PackageResolver.load(Directory(real)), alias == real ? null : alias, dartSdk);
  }

  /// The package root as given when it differs from its real path.
  final String? _rootAlias;

  /// [path] normalized, with the root alias replaced by the real root.
  String canon(String path) {
    final p = normalizePath(path);
    final alias = _rootAlias;
    if (alias == null) return p;
    final inside = relativePathWithin(p, alias);
    return inside == null ? p : joinPath(root, inside);
  }

  /// Root directory of the package.
  final String root;
  final PackageResolver packages;
  late final Program program;
  final SdkLibraries sdk;

  /// Unsaved editor buffers.
  final Map<String, String> _overlays = {};

  /// Bumped on every change; derived analyses are rebuilt lazily.
  int epoch = 0;

  String? _readFile(String path) {
    final overlay = _overlays[normalizePath(path)];
    if (overlay != null) return overlay;
    final f = File(path);
    try {
      return f.existsSync() ? f.readAsStringSync() : null;
    } on FileSystemException {
      return null;
    }
  }

  /// Current text of [path] (overlay or disk).
  String? readText(String path) => _readFile(path);

  // ---------------------------------------------------------------------------
  // Changes
  // ---------------------------------------------------------------------------

  void setOverlay(String path, String text) {
    final p = canon(path);
    if (_overlays[p] == text) return;
    _overlays[p] = text;
    _changed(p);
  }

  void removeOverlay(String path) {
    final p = canon(path);
    if (_overlays.remove(p) != null) _changed(p);
  }

  void changedOnDisk(String path) {
    final p = canon(path);
    if (_overlays.containsKey(p)) return;
    _changed(p);
  }

  void _changed(String path) {
    epoch++;
    _compiler = null;
    _types = null;
    _analyses.clear();
    _epochCache.clear();
    _lineIndexes.remove(path);
    if (path == joinPath(root, projectConfigFile)) {
      _styleOptions = null;
      _extendedDiagnostics = null;
    }
    if (path.endsWith('.dart')) {
      program.invalidate(Uri.file(path));
      _templateUrlIndexDirty.add(path);
      if (_sourceFiles != null && !_sourceFiles!.contains(path) && _isRootSource(path)) {
        _sourceFiles!.add(path);
      }
    }
  }

  bool _isRootSource(String path) {
    for (final d in const ['lib', 'web', 'bin', 'test', 'example', 'benchmark']) {
      if (isWithinPath(path, joinPath(root, d))) return !path.endsWith('.ngx.dart');
    }
    return false;
  }

  // ---------------------------------------------------------------------------
  // Derived state
  // ---------------------------------------------------------------------------

  final Map<Object, Object?> _epochCache = {};

  /// Memoizes [compute] under [key] until the next change.
  T cached<T>(Object key, T Function() compute) {
    if (_epochCache.containsKey(key)) return _epochCache[key] as T;
    final v = compute();
    _epochCache[key] = v;
    return v;
  }

  (String, List<RecordedTypeDiagnostic>)? _typeDiagnostics;

  /// The template type errors the Dart type checker found through
  /// `ngx serve` or `ngx check` (`cli/template_maps.dart`), re-read when
  /// their file changes.
  List<RecordedTypeDiagnostic> get recordedTypeDiagnostics {
    final st = FileStat.statSync('$root/$typeDiagnosticsFile');
    final key = '${st.type} ${st.modified.microsecondsSinceEpoch} ${st.size}';
    final cached = _typeDiagnostics;
    if (cached != null && cached.$1 == key) return cached.$2;
    final read = st.type == FileSystemEntityType.file ? readTypeDiagnostics(root) : const <RecordedTypeDiagnostic>[];
    _typeDiagnostics = (key, read);
    return read;
  }

  NgxCompiler? _compiler;

  /// A compiler sharing [program] (rebuilt after each change because the
  /// view generator caches parsed templates).
  NgxCompiler get compiler => _compiler ??= NgxCompiler(
      program,
      ViewGenerator(program,
          extendedDiagnostics: extendedDiagnostics,
          stylesheets: StylesheetCompiler(
              options: styleOptions,
              workspaceRoot: root,
              packageResolver: packages.resolve,
              readFile: _readFile,
              resources: Directory(joinPath(root, 'web')).existsSync()
                  ? StyleResourceOutput.media(joinPath(root, 'web'))
                  : const StyleResourceOutput.inline())));

  StyleOptions? _styleOptions;

  /// Stylesheet options of the project (`ngx.json`; defaults when it is
  /// missing or invalid).
  StyleOptions get styleOptions {
    final cached = _styleOptions;
    if (cached != null) return cached;
    try {
      return _styleOptions = loadStyleOptions(root);
    } on FormatException {
      return _styleOptions = StyleOptions();
    }
  }

  ExtendedDiagnosticsOptions? _extendedDiagnostics;

  /// Categories of the extended template diagnostics (`ngx.json`).
  ExtendedDiagnosticsOptions get extendedDiagnostics {
    final cached = _extendedDiagnostics;
    if (cached != null) return cached;
    try {
      return _extendedDiagnostics = loadExtendedDiagnostics(root);
    } on FormatException {
      return _extendedDiagnostics = const ExtendedDiagnosticsOptions();
    }
  }

  /// Resource files (templates, stylesheets and everything Sass or Less loaded)
  /// read by the last compilation of each library, by library path.
  final Map<String, Set<String>> resourcesByLibrary = {};

  /// Libraries of the root package declaring components with styles
  /// (style URLs or inline styles), which may read stylesheets.
  List<LibraryNode> librariesWithStyles() => cached('librariesWithStyles', () {
        final out = <LibraryNode>[];
        for (final f in sourceFiles) {
          final text = _readFile(f);
          if (text == null || !text.contains('style')) continue;
          final lib = libraryForPath(f);
          if (lib == null) continue;
          if (metaOf(lib).directives.any((d) => d is ComponentMeta && (d.styleUrls.isNotEmpty || d.styles.isNotEmpty))) {
            out.add(lib);
          }
        }
        return out;
      });

  TypeSystem? _types;
  TypeSystem get types => _types ??= TypeSystem(program, sdk);

  final Expando<LibraryMeta> _metas = Expando('ngx.ls.meta');

  /// Metadata of [lib] (cached per scanned library instance, so a rescanned
  /// library gets fresh metadata automatically).
  LibraryMeta metaOf(LibraryNode lib) {
    final cached = _metas[lib];
    if (cached != null) return cached;
    final meta = mightContainAngularAnnotations(lib.source) ? MetadataExtractor(program).extract(lib) : LibraryMeta(lib);
    _metas[lib] = meta;
    return meta;
  }

  /// The library of a `.dart` file (null for parts and missing files).
  LibraryNode? libraryForPath(String path) {
    final p = normalizePath(path);
    if (!p.endsWith('.dart')) return null;
    if (_readFile(p) == null) return null;
    return program.load(Uri.file(p));
  }

  final Map<String, LineIndex> _lineIndexes = {};

  LineIndex lineIndex(String path) {
    final p = normalizePath(path);
    final text = _readFile(p) ?? '';
    final cached = _lineIndexes[p];
    if (cached != null && identical(cached.text, text)) return cached;
    return _lineIndexes[p] = LineIndex(text);
  }

  // ---------------------------------------------------------------------------
  // Templates
  // ---------------------------------------------------------------------------

  final Map<ComponentMeta, ComponentAnalysis?> _analyses = Map.identity();

  /// Parsed templates by text (parsing only depends on the text).
  final Map<String, ParsedTemplate> _parsed = {};

  ParsedTemplate parse(String text, String url) {
    final cached = _parsed[text];
    if (cached != null) return cached;
    if (_parsed.length > 256) _parsed.clear();
    // The language service parses like Angular's type-checker "diagnostic
    // nodes": whitespace kept, no leading trivia, and HTML errors do not
    // prevent building the R3 AST.
    return _parsed[text] = parseTemplate(
      text,
      url,
      const ParseTemplateOptions(
        preserveWhitespaces: true,
        preserveLineEndings: true,
        preserveSignificantWhitespace: true,
        leadingTriviaChars: [],
        alwaysAttemptHtmlToR3AstConversion: true,
      ),
    );
  }

  ComponentAnalysis? analysisOf(ComponentMeta meta) {
    if (_analyses.containsKey(meta)) return _analyses[meta];
    return _analyses[meta] = ComponentAnalysis.create(this, meta);
  }

  /// Components declared in the `.dart` file [path].
  List<ComponentMeta> componentsInDartFile(String path) {
    final lib = libraryForPath(path);
    if (lib == null) return const [];
    return [for (final d in metaOf(lib).directives) if (d is ComponentMeta) d];
  }

  /// Analyses of the templates contained in [path]: inline templates of a
  /// `.dart` file, or the components using an `.html` file as templateUrl.
  List<ComponentAnalysis> templatesInFile(String path) {
    final p = normalizePath(path);
    if (p.endsWith('.dart')) {
      return [
        for (final c in componentsInDartFile(p))
          if (c.template != null)
            if (analysisOf(c) case final a?) a,
      ];
    }
    return [
      for (final c in componentsForTemplateFile(p))
        if (analysisOf(c) case final a?) a,
    ];
  }

  /// The template analysis covering [offset] of [path], if any.
  ComponentAnalysis? templateAt(String path, int offset) {
    for (final a in templatesInFile(path)) {
      if (!a.isInline) return a;
      if (a.map.toTemplate(offset) != null) return a;
    }
    return null;
  }

  /// Absolute path of a resource URL of [meta] (templateUrl / styleUrls).
  String? resourcePath(ComponentMeta meta, String url) {
    final uri = Uri.parse(url);
    if (uri.scheme == 'package') return packages.resolve(uri)?.toFilePath();
    if (uri.scheme.isNotEmpty && uri.scheme != 'file') return null;
    return normalizePath(Uri.file(meta.library.path).resolveUri(uri).toFilePath());
  }

  // ---------------------------------------------------------------------------
  // Project-wide index (templateUrl files, potential directives)
  // ---------------------------------------------------------------------------

  List<String>? _sourceFiles;

  /// Dart sources of the root package (lib/, web/, bin/, test/, example/).
  List<String> get sourceFiles =>
      _sourceFiles ??= [for (final f in Program.discoverSources(Directory(root))) normalizePath(f.path)];

  final Map<String, Set<String>> _templateUrlsByDartFile = {};
  final Set<String> _templateUrlIndexDirty = {};
  bool _templateUrlIndexBuilt = false;

  void _indexTemplateUrls(String dartPath) {
    _templateUrlsByDartFile.remove(dartPath);
    final text = _readFile(dartPath);
    if (text == null || !text.contains('templateUrl')) return;
    final lib = libraryForPath(dartPath);
    if (lib == null) return;
    final urls = <String>{};
    for (final d in metaOf(lib).directives) {
      if (d is! ComponentMeta) continue;
      final url = d.templateUrl;
      if (url == null) continue;
      final p = resourcePath(d, url);
      if (p != null) urls.add(p);
    }
    if (urls.isNotEmpty) _templateUrlsByDartFile[dartPath] = urls;
  }

  void _ensureTemplateUrlIndex() {
    if (!_templateUrlIndexBuilt) {
      _templateUrlIndexBuilt = true;
      _templateUrlIndexDirty.clear();
      for (final f in sourceFiles) {
        _indexTemplateUrls(f);
      }
      for (final f in _overlays.keys) {
        if (f.endsWith('.dart') && !sourceFiles.contains(f)) _indexTemplateUrls(f);
      }
      return;
    }
    if (_templateUrlIndexDirty.isEmpty) return;
    final dirty = [..._templateUrlIndexDirty];
    _templateUrlIndexDirty.clear();
    for (final f in dirty) {
      _indexTemplateUrls(f);
    }
  }

  /// Components whose templateUrl is [htmlPath], sorted by file then
  /// declaration order (Angular's `getFirstComponentForTemplateFile`).
  List<ComponentMeta> componentsForTemplateFile(String htmlPath) {
    final p = normalizePath(htmlPath);
    _ensureTemplateUrlIndex();
    final out = <ComponentMeta>[];
    final files = _templateUrlsByDartFile.keys.toList()..sort();
    for (final f in files) {
      if (!_templateUrlsByDartFile[f]!.contains(p)) continue;
      for (final c in componentsInDartFile(f)) {
        final url = c.templateUrl;
        if (url != null && resourcePath(c, url) == p) out.add(c);
      }
    }
    return out;
  }

  /// Every directive/component/pipe the project can see: the root package's
  /// sources plus the export namespaces of packages imported by [from].
  ({List<DirectiveMeta> directives, List<PipeMeta> pipes}) potentialDeclarations(LibraryNode from) {
    final directives = <DirectiveMeta>[];
    final pipes = <PipeMeta>[];
    final seenLibs = <Uri>{};
    void addLib(LibraryNode lib) {
      if (!seenLibs.add(lib.uri)) return;
      final meta = metaOf(lib);
      directives.addAll(meta.directives);
      pipes.addAll(meta.pipes);
    }

    for (final f in sourceFiles) {
      final text = _readFile(f);
      if (text == null || !mightContainAngularAnnotations(text)) continue;
      final lib = program.load(Uri.file(f));
      if (lib != null && !lib.isPart) addLib(lib);
    }
    final rootPackage = packages.canonicalize(Uri.file('$root/lib/x.dart'));
    final rootName = rootPackage.scheme == 'package' ? rootPackage.pathSegments.first : null;
    for (final d in from.info.directives) {
      if (d.kind != DartDirectiveKind.import) continue;
      final uri = Uri.tryParse(d.uri);
      if (uri == null || uri.scheme != 'package' || uri.pathSegments.first == rootName) continue;
      final lib = program.load(uri);
      if (lib == null) continue;
      Map<String, Declaration> ns;
      try {
        ns = program.exportNamespace(lib);
      } on ProgramError {
        continue;
      }
      for (final decl in ns.values) {
        if (decl.kind == DeclarationKind.classLike && mightContainAngularAnnotations(decl.library.source)) {
          addLib(decl.library);
        }
      }
    }
    return (directives: directives, pipes: pipes);
  }
}
