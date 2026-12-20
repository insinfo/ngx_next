// The compilation "program": lazily scanned Dart libraries plus import /
// export namespace resolution. Plays the role of ng-analyze's query engine
// (query/engine.rs, query/scope.rs, query/module_scope.rs) on top of the
// dependency-free Dart scanner — no package:analyzer.
import 'dart:convert';
import 'dart:io';

import '../dart_scanner/dart_scanner.dart';
import 'fingerprint.dart';

/// A top-level declaration resolved to the library that declares it.
class Declaration {
  Declaration(this.library, this.name, this.kind, {this.classInfo});

  final LibraryNode library;
  final String name;
  final DeclarationKind kind;
  final DartClassInfo? classInfo;

  @override
  String toString() => '$name (${library.uri})';
}

enum DeclarationKind { classLike, function, variable, typedef }

/// A scanned library.
class LibraryNode {
  LibraryNode(this.uri, this.path, this.source, this.info);

  /// Canonical URI: `package:x/y.dart` when under a package's lib/,
  /// otherwise `file:///abs/path.dart`.
  final Uri uri;
  final String path;
  final String source;
  final DartLibraryInfo info;

  Map<String, Declaration>? _declarations;
  Map<String, Declaration>? _exportNamespace;

  /// Public and private top-level declarations of this library (parts are
  /// merged in by [Program]).
  Map<String, Declaration> get declarations => _declarations!;

  bool get isPart => info.directives.any((d) => d.kind == DartDirectiveKind.partOf);

  /// Fingerprint of [Program.shapeOf] this library (computed once: a node's
  /// source never changes).
  late final Fingerprint shapeFingerprint = Program.shapeFingerprintOf(this);

  /// For a part file loaded through its library's `part` directive: that
  /// library, whose imports and namespace the part shares.
  LibraryNode? partOwner;
}

class ProgramError implements Exception {
  ProgramError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Resolves `package:` URIs using `.dart_tool/package_config.json`.
class PackageResolver {
  PackageResolver._(this._roots);

  /// Package name → absolute directory of its `lib/` (as a URI with a
  /// trailing slash).
  final Map<String, Uri> _roots;

  static PackageResolver load(Directory projectRoot) {
    final file = File('${projectRoot.path}/.dart_tool/package_config.json');
    if (!file.existsSync()) {
      throw ProgramError('Missing ${file.path}. Run `dart pub get` first.');
    }
    final configUri = file.absolute.uri;
    final json = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    final roots = <String, Uri>{};
    for (final p in (json['packages']! as List<Object?>).cast<Map<String, Object?>>()) {
      final rootUri = configUri.resolve(_dirUri(p['rootUri']! as String));
      final packageUri = rootUri.resolve(_dirUri((p['packageUri'] as String?) ?? 'lib/'));
      roots[p['name']! as String] = packageUri;
    }
    return PackageResolver._(roots);
  }

  static String _dirUri(String s) => s.endsWith('/') ? s : '$s/';

  Iterable<String> get packages => _roots.keys;

  Uri? packageLibDir(String package) => _roots[package];

  /// `package:a/b.dart` → file URI.
  Uri? resolve(Uri packageUri) {
    if (packageUri.scheme != 'package') return packageUri;
    final segments = packageUri.pathSegments;
    if (segments.isEmpty) return null;
    final root = _roots[segments.first];
    if (root == null) return null;
    return root.resolveUri(Uri(pathSegments: segments.skip(1)));
  }

  /// The path of [fileUri] relative to the root directory of the package
  /// containing it (`test/foo.dart`), or null when it is in no package.
  /// Used for files outside `lib/`, which have no `package:` URI, so that
  /// generated code does not embed machine-specific absolute paths.
  String? packageRelativePath(Uri fileUri) {
    final s = fileUri.toString();
    String? best;
    for (final libDir in _roots.values) {
      final root = libDir.resolve('..').toString();
      if (s.startsWith(root)) {
        final rel = s.substring(root.length);
        if (best == null || rel.length < best.length) best = rel;
      }
    }
    return best;
  }

  /// file URI → `package:` URI when it lives under a package's lib/.
  Uri canonicalize(Uri fileUri) {
    final s = fileUri.toString();
    for (final e in _roots.entries) {
      final root = e.value.toString();
      if (s.startsWith(root)) {
        return Uri.parse('package:${e.key}/${s.substring(root.length)}');
      }
    }
    return fileUri;
  }
}

/// The set of libraries known to the compiler.
class Program {
  Program(this.packages, {this.readFile = _readFile});

  final PackageResolver packages;
  final String? Function(String path) readFile;

  final Map<Uri, LibraryNode?> _libraries = {};

  static String? _readFile(String path) {
    final f = File(path);
    return f.existsSync() ? f.readAsStringSync() : null;
  }

  Iterable<LibraryNode> get libraries => _libraries.values.whereType<LibraryNode>();

  /// Number of source bytes scanned so far (for statistics).
  int scannedBytes = 0;

  /// Loads (scanning on first use) the library at [uri] (`package:` or
  /// `file:`). Returns null for `dart:` libraries and missing files.
  ///
  /// A generated library (`x.ngx.dart`) that does not exist yet, as in a
  /// clean checkout, stands for its source, which it will export.
  LibraryNode? load(Uri uri) {
    final library = _load(uri);
    if (library != null) return library;
    final source = sourceOfGenerated(canonicalize(uri));
    return source == null ? null : _load(source);
  }

  /// The source of the generated library [uri] (canonical), or null when
  /// [uri] is not one.
  static Uri? sourceOfGenerated(Uri uri) {
    const extension = '.ngx.dart';
    if (!uri.path.endsWith(extension)) return null;
    return uri.replace(path: '${uri.path.substring(0, uri.path.length - extension.length)}.dart');
  }

  LibraryNode? _load(Uri uri) {
    if (uri.scheme == 'dart') return null;
    final canonical = canonicalize(uri);
    if (_libraries.containsKey(canonical)) return _libraries[canonical];
    final path = pathOf(canonical);
    if (path == null) return _libraries[canonical] = null;
    final source = readFile(path);
    if (source == null) return _libraries[canonical] = null;
    scannedBytes += source.length;
    final info = scanDartLibrary(source, uri: canonical.toString());
    final node = LibraryNode(canonical, path, source, info);
    _libraries[canonical] = node;
    return node;
  }

  /// Canonical form of [uri]: `package:` when the file is under a
  /// package's lib/, otherwise the file URI.
  Uri canonicalize(Uri uri) => uri.scheme == 'package' || uri.scheme == 'dart' ? uri : packages.canonicalize(uri);

  /// Replaces the source of a library (watch mode / tests). Drops every
  /// derived namespace; see [invalidateChanged] for a precise invalidation.
  void invalidate(Uri uri) {
    _libraries.remove(canonicalize(uri));
    // Namespaces depend on other libraries: drop all derived data.
    for (final l in libraries) {
      l._declarations = null;
      l._exportNamespace = null;
    }
  }

  /// Resource files (templates, stylesheets) read through [readResource]
  /// while this set is non-null; the incremental builder records them per
  /// compiled library to know which libraries a resource change affects.
  Set<String>? resourceReads;

  /// The files the stylesheets compiled while this map is non-null need in
  /// the media directory (see `StylesheetResult.media`).
  Map<String, String>? resourceMedia;

  /// Reads a component resource (templateUrl / styleUrls), recording it in
  /// [resourceReads].
  String? readResource(String path) {
    resourceReads?.add(path);
    return readFile(path);
  }

  /// Canonical URIs of the libraries [lib] names in its directives
  /// (imports, exports and parts, including configurable-import
  /// alternatives), whether or not they exist: a library that is missing
  /// now may be created later.
  Iterable<Uri> directDependencies(LibraryNode lib) sync* {
    for (final d in lib.info.directives) {
      if (d.kind == DartDirectiveKind.library || d.kind == DartDirectiveKind.partOf) continue;
      yield canonicalize(resolveDirective(lib, d.uri));
      for (final c in d.configurations) {
        yield canonicalize(resolveDirective(lib, c.uri));
      }
    }
  }

  /// Canonical URIs of the libraries looked up and found missing (no file,
  /// or a `package:` URI of an unknown package).
  Iterable<Uri> get missingLibraries sync* {
    for (final e in _libraries.entries) {
      if (e.value == null) yield e.key;
    }
  }

  /// The file path of the library [uri] (canonical), or null when it cannot
  /// be resolved (`dart:` libraries, unknown packages, URIs that name no
  /// file).
  String? pathOf(Uri uri) {
    if (uri.scheme == 'dart') return null;
    return _filePath(uri.scheme == 'package' ? packages.resolve(uri) : uri);
  }

  /// The path of the resource [url] (templateUrl / styleUrls) of a class
  /// written in [unit], or null when it names no file.
  String? resourcePath(LibraryNode unit, String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.scheme == 'package') return _filePath(packages.resolve(uri));
    return uri.scheme.isEmpty ? _filePath(Uri.file(unit.path).resolveUri(uri)) : null;
  }

  static String? _filePath(Uri? uri) {
    try {
      return uri?.toFilePath();
    } on UnsupportedError {
      // Another scheme, a query or a fragment.
      return null;
    } on ArgumentError {
      // An encoded separator.
      return null;
    }
  }

  /// The canonical URIs [lib] names in its `part` directives.
  Iterable<Uri> partDirectiveTargets(LibraryNode lib) sync* {
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.part) continue;
      yield canonicalize(resolveDirective(lib, d.uri));
      for (final c in d.configurations) {
        yield canonicalize(resolveDirective(lib, c.uri));
      }
    }
  }

  /// The dependency graph and shapes of the libraries loaded now (see
  /// [invalidateChanged]).
  LibraryGraph get loadedGraph {
    final dependents = <Uri, List<Uri>>{};
    final partOwners = <Uri, List<Uri>>{};
    for (final lib in libraries) {
      for (final t in directDependencies(lib)) {
        (dependents[t] ??= []).add(lib.uri);
      }
      for (final t in partDirectiveTargets(lib)) {
        (partOwners[t] ??= []).add(lib.uri);
      }
    }
    // A missing generated library stands for its source (see [load]).
    for (final missing in missingLibraries) {
      final source = sourceOfGenerated(missing);
      if (source != null) (dependents[source] ??= []).add(missing);
    }
    return _LoadedLibraryGraph(this, dependents, partOwners);
  }

  /// Invalidates the libraries whose sources [changed] (created, edited or
  /// deleted) and returns what the change can affect.
  ///
  /// [graph] is the import/export/part graph and the library shapes *before*
  /// the change: by default, those of the libraries loaded now
  /// ([loadedGraph]); a persistent build passes the graph it recorded, whose
  /// libraries need not be loaded.
  ///
  /// Every library reaching a changed library through imports, exports or
  /// parts loses its derived namespaces ([Invalidation.stale]); the rest of
  /// the program (and its scanned sources) is kept.
  ///
  /// Everything the compiler derives for a library (namespaces, metadata,
  /// generated code) only depends on its own source and on the *shape* of
  /// the libraries it reaches ([shapeOf]: directives, declarations,
  /// signatures, field initializers, annotations — not function bodies).
  /// Like ngtsc's semantic dependency graph, a changed library whose shape
  /// is unchanged (an edit inside a function body) therefore only needs to
  /// be recompiled itself; its dependents are recompiled only when the
  /// shape changed ([Invalidation.recompile]).
  Invalidation invalidateChanged(Iterable<Uri> changed, {LibraryGraph? graph}) {
    graph ??= loadedGraph;
    final changedUris = {for (final u in changed) canonicalize(u)};

    // The units whose source changed: a part's changes are its library's.
    final units = <Uri>{};
    for (final u in changedUris) {
      final owners = graph.partOwnersOf(u);
      if (owners.isNotEmpty) {
        units.addAll(owners);
      } else {
        units.add(u);
      }
    }
    final before = <Uri, Fingerprint?>{for (final u in units) u: graph.unitShapeOf(u)};

    Set<Uri> reachingAny(Iterable<Uri> roots) {
      final out = <Uri>{};
      final queue = [...roots];
      while (queue.isNotEmpty) {
        final u = queue.removeLast();
        if (!out.add(u)) continue;
        queue.addAll(graph!.dependentsOf(u));
      }
      return out;
    }

    final stale = reachingAny(changedUris);
    for (final u in changedUris) {
      _libraries.remove(u);
    }
    for (final u in stale) {
      final l = _libraries[u];
      if (l == null) continue;
      l._declarations = null;
      l._exportNamespace = null;
    }

    final recompile = <Uri>{...changedUris, ...units};
    final shapeChanged = [
      for (final u in units)
        if (before[u] == null || before[u] != unitShapeOf(u)) u,
    ];
    recompile.addAll(reachingAny(shapeChanged));
    return Invalidation(stale, recompile, units);
  }

  /// The fingerprint of the shape of the library [uri] with its parts, or
  /// null when it does not exist (loading it if needed).
  Fingerprint? unitShapeOf(Uri uri) {
    final lib = load(uri);
    if (lib == null) return null;
    if (lib.isPart) return lib.shapeFingerprint;
    final parts = partsOf(lib);
    if (parts.isEmpty) return lib.shapeFingerprint;
    final b = FingerprintBuilder()..addFingerprint(lib.shapeFingerprint);
    for (final part in parts) {
      b.addFingerprint(part.shapeFingerprint);
    }
    return b.finish();
  }

  /// What other libraries can observe of [lib]: its directives, top-level
  /// declarations, class headers, members and signatures, field and
  /// variable initializers, annotations, doc comments and scan errors —
  /// everything except function and method bodies and source positions.
  static String shapeOf(LibraryNode lib) {
    final sink = _StringShapeSink(lib.source);
    _writeShape(lib, sink);
    return sink.buffer.toString();
  }

  /// The fingerprint of [shapeOf] [lib], computed without building the
  /// string (see [LibraryNode.shapeFingerprint]).
  static Fingerprint shapeFingerprintOf(LibraryNode lib) {
    final sink = _FingerprintShapeSink(lib.source);
    _writeShape(lib, sink);
    return sink.builder.finish();
  }

  static void _writeShape(LibraryNode lib, _ShapeSink b) {
    final info = lib.info;
    void annotations(List<DartAnnotation> list) {
      for (final a in list) {
        b.text(a.offset, a.end);
      }
    }

    void parameters(List<DartParameter> list) {
      b.write('(');
      for (final p in list) {
        annotations(p.annotations);
        b
          ..text(p.offset, p.end)
          ..write(p.isNamed
              ? 'n'
              : p.isOptionalPositional
                  ? 'o'
                  : 'p');
      }
      b.write(')');
    }

    void method(String? doc, List<DartAnnotation> anns, String kind, bool isStatic, bool isAbstract, bool isExternal,
        String? returnType, String name, String? typeParameters, List<DartParameter> params, String? asyncModifier) {
      b.write('$doc\x00');
      annotations(anns);
      b.write('$kind $isStatic $isAbstract $isExternal $returnType $name $typeParameters');
      parameters(params);
      b.write('$asyncModifier\x00');
    }

    b.write('library ${info.libraryName}\x00');
    for (final d in info.directives) {
      annotations(d.annotations);
      b.text(d.offset, d.end);
    }
    for (final c in info.classes) {
      b.write('class ${c.docComment}\x00');
      annotations(c.annotations);
      b.text(c.offset, c.bodyOffset);
      for (final v in c.enumValues) {
        b.text(v.offset, v.end);
      }
      for (final f in c.fields) {
        b
          ..write('${f.docComment}\x00')
          ..text(f.offset, f.end);
      }
      for (final k in c.constructors) {
        // Constructors are kept whole: initializer lists and redirections
        // are part of what const evaluation and DI factories observe.
        b
          ..write('${k.docComment}\x00')
          ..text(k.offset, k.end);
      }
      for (final m in c.methods) {
        method(m.docComment, m.annotations, m.kind.name, m.isStatic, m.isAbstract, m.isExternal, m.returnType, m.name,
            m.typeParameters, m.parameters, m.asyncModifier);
      }
    }
    for (final v in info.variables) {
      b
        ..write('${v.docComment}\x00')
        ..text(v.offset, v.end);
    }
    for (final f in info.functions) {
      method(f.docComment, f.annotations, f.kind.name, false, false, f.isExternal, f.returnType, f.name,
          f.typeParameters, f.parameters, f.asyncModifier);
    }
    for (final t in info.typedefs) {
      b.text(t.offset, t.end);
    }
    for (final e in info.errors) {
      b.write('error ${e.message}\x00');
    }
  }

  Uri resolveDirective(LibraryNode from, String uri) {
    // An invalid URI names a file that does not exist: Dart reports it.
    final parsed = Uri.tryParse(uri) ?? Uri(pathSegments: [uri]);
    if (parsed.scheme.isNotEmpty) return parsed;
    if (from.uri.scheme == 'package') {
      // Relative import inside a package stays a package: URI.
      return from.uri.resolveUri(parsed);
    }
    return from.uri.resolveUri(parsed);
  }

  /// Selects the URI of a directive honoring configurable imports
  /// (`if (dart.library.js_interop) 'web.dart'`): ngx compiles for the
  /// platform-neutral default, so the default URI is used.
  String _directiveUri(DartDirective d) => d.uri;

  /// All top-level declarations of [lib], including those of its parts.
  Map<String, Declaration> declarationsOf(LibraryNode lib) {
    final cached = lib._declarations;
    if (cached != null) return cached;
    final map = <String, Declaration>{};
    void addFrom(LibraryNode owner, DartLibraryInfo info) {
      for (final c in info.classes) {
        map[c.name] = Declaration(owner, c.name, DeclarationKind.classLike, classInfo: c);
      }
      for (final f in info.functions) {
        map[f.name] = Declaration(owner, f.name, DeclarationKind.function);
      }
      for (final v in info.variables) {
        map[v.name] = Declaration(owner, v.name, DeclarationKind.variable);
      }
      for (final t in info.typedefs) {
        map[t.name] = Declaration(owner, t.name, DeclarationKind.typedef);
      }
    }

    addFrom(lib, lib.info);
    for (final part in partsOf(lib)) {
      addFrom(lib, part.info);
    }
    return lib._declarations = map;
  }

  /// The part files of [lib] (each with [LibraryNode.partOwner] set to it).
  List<LibraryNode> partsOf(LibraryNode lib) {
    final parts = <LibraryNode>[];
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.part) continue;
      final part = load(resolveDirective(lib, _directiveUri(d)));
      if (part == null || _isOwner(part, lib)) continue;
      part.partOwner = lib;
      parts.add(part);
    }
    return parts;
  }

  /// Whether [node] is [lib] or the library it is a part of: such a file
  /// cannot be a part of [lib] (Dart reports it).
  static bool _isOwner(LibraryNode node, LibraryNode lib) {
    for (LibraryNode? owner = lib; owner != null; owner = owner.partOwner) {
      if (identical(owner, node)) return true;
    }
    return false;
  }

  /// The export namespace of [lib]: its public declarations plus everything
  /// re-exported (honoring show/hide), computed with cycle protection.
  Map<String, Declaration> exportNamespace(LibraryNode lib, [Set<Uri>? visiting]) {
    final cached = lib._exportNamespace;
    if (cached != null) return cached;
    visiting ??= {};
    if (!visiting.add(lib.uri)) return const {};
    final ns = <String, Declaration>{};
    declarationsOf(lib).forEach((name, decl) {
      if (!name.startsWith('_')) ns[name] = decl;
    });
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.export) continue;
      final target = load(resolveDirective(lib, _directiveUri(d)));
      if (target == null) continue;
      exportNamespace(target, visiting).forEach((name, decl) {
        if (_combinatorsAllow(d, name)) ns.putIfAbsent(name, () => decl);
      });
    }
    visiting.remove(lib.uri);
    return lib._exportNamespace = ns;
  }

  /// The names the import [d] gives that the declarations of [lib] shadow.
  ///
  /// The generated library imports [lib] along with the imports of [lib]:
  /// there, both would be imported, and the name ambiguous.
  List<String> importedNamesShadowed(LibraryNode lib, DartDirective d) {
    if (d.prefix != null) return const [];
    final target = load(resolveDirective(lib, _directiveUri(d)));
    if (target == null) return const [];
    final imported = exportNamespace(target);
    return [
      for (final MapEntry(key: name, value: declaration) in declarationsOf(lib).entries)
        if (imported[name] case final other? when other.library != declaration.library && _combinatorsAllow(d, name)) name,
    ]..sort();
  }

  /// The names [lib] exports from other libraries that mean something else in
  /// it, where they are imported (see [importedNamesShadowed]).
  List<String> reexportsHiddenByImports(LibraryNode lib) {
    if (!lib.info.directives.any((d) => d.kind == DartDirectiveKind.export)) return const [];
    final exported = exportNamespace(lib);
    final local = declarationsOf(lib);
    final names = <String>{};
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import || d.prefix != null) continue;
      final target = load(resolveDirective(lib, _directiveUri(d)));
      if (target == null) continue;
      exportNamespace(target).forEach((name, declaration) {
        final other = exported[name];
        if (other == null || other.library == declaration.library || local.containsKey(name)) return;
        if (_combinatorsAllow(d, name)) names.add(name);
      });
    }
    return names.toList()..sort();
  }

  static bool _combinatorsAllow(DartDirective d, String name) {
    if (d.show.isNotEmpty && !d.show.contains(name)) return false;
    if (d.hide.contains(name)) return false;
    return true;
  }

  /// Resolves an identifier as seen from [lib] (`Foo` or `prefix.Foo`).
  /// Local declarations shadow imports, as in Dart.
  Declaration? resolve(LibraryNode lib, String name, {String? prefix}) {
    // A part resolves names in the scope of its library.
    final owner = lib.partOwner;
    if (owner != null) return resolve(owner, name, prefix: prefix);
    if (prefix == null) {
      final local = declarationsOf(lib)[name];
      if (local != null) return local;
    }
    Declaration? found;
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import) continue;
      if (d.prefix != prefix) continue;
      if (!_combinatorsAllow(d, name)) continue;
      final target = load(resolveDirective(lib, _directiveUri(d)));
      if (target == null) continue;
      final decl = exportNamespace(target)[name];
      if (decl != null) {
        if (found != null && !identical(found.classInfo, decl.classInfo) && found.library.uri != decl.library.uri) {
          throw ProgramError("'$name' is imported from both ${found.library.uri} and ${decl.library.uri} in ${lib.uri}");
        }
        found = decl;
      }
    }
    return found;
  }

  /// Files of the root package that may contain components (lib/, web/, bin/, test/).
  static List<File> discoverSources(Directory root, {List<String> dirs = const ['lib', 'web', 'bin', 'test', 'example', 'benchmark']}) {
    final out = <File>[];
    void walk(Directory dir) {
      for (final e in dir.listSync(followLinks: false)) {
        final name = e.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
        if (e is Directory) {
          // Hidden directories (`.dart_tool`) and nested packages (an
          // `example/` with its own pubspec.yaml, built on its own) are not
          // part of the package.
          if (name.startsWith('.') || File('${e.path}/pubspec.yaml').existsSync()) continue;
          walk(e);
        } else if (e is File && name.endsWith('.dart') && !name.endsWith('.ngx.dart')) {
          out.add(e);
        }
      }
    }

    for (final d in dirs) {
      // The platform separator: the entries' paths start with this one.
      final dir = Directory('${root.path}${Platform.pathSeparator}$d');
      if (!dir.existsSync() || File('${dir.path}/pubspec.yaml').existsSync()) continue;
      walk(dir);
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }
}

/// Receives the shape of a library ([Program.shapeOf]).
abstract class _ShapeSink {
  _ShapeSink(this.source);

  final String source;

  void write(String s);

  /// The source text from [start] to [end], followed by a separator.
  void text(int start, int end);
}

final class _StringShapeSink extends _ShapeSink {
  _StringShapeSink(super.source);

  final StringBuffer buffer = StringBuffer();

  @override
  void write(String s) => buffer.write(s);

  @override
  void text(int start, int end) => buffer
    ..write(source.substring(start, end))
    ..write('\x00');
}

/// Hashes the parts of the shape, each with its length: at least as
/// discriminating as the string.
final class _FingerprintShapeSink extends _ShapeSink {
  _FingerprintShapeSink(super.source);

  final FingerprintBuilder builder = FingerprintBuilder();

  @override
  void write(String s) => builder.addString(s);

  @override
  void text(int start, int end) => builder.addStringRange(source, start, end);
}

/// The import/export/part graph of a set of libraries and the shapes of
/// their units, as [Program.invalidateChanged] sees them before a change.
abstract interface class LibraryGraph {
  /// Libraries naming [uri] in an import, export or part directive
  /// (including configurable-import alternatives).
  Iterable<Uri> dependentsOf(Uri uri);

  /// Libraries naming [uri] in a part directive.
  Iterable<Uri> partOwnersOf(Uri uri);

  /// The fingerprint of [Program.unitShapeOf] the library [uri], or null
  /// when it did not exist or is unknown.
  Fingerprint? unitShapeOf(Uri uri);
}

class _LoadedLibraryGraph implements LibraryGraph {
  _LoadedLibraryGraph(this._program, this._dependents, this._partOwners);

  final Program _program;
  final Map<Uri, List<Uri>> _dependents;
  final Map<Uri, List<Uri>> _partOwners;

  @override
  Iterable<Uri> dependentsOf(Uri uri) => _dependents[uri] ?? const [];

  @override
  Iterable<Uri> partOwnersOf(Uri uri) => _partOwners[uri] ?? const [];

  @override
  Fingerprint? unitShapeOf(Uri uri) => _program.unitShapeOf(uri);
}

/// The result of [Program.invalidateChanged].
class Invalidation {
  Invalidation(this.stale, this.recompile, this.units);

  /// Libraries whose derived data (namespaces, metadata) was dropped: every
  /// library reaching a changed one.
  final Set<Uri> stale;

  /// Libraries whose generated code may differ: the changed ones, plus the
  /// libraries reaching a changed library whose shape changed.
  final Set<Uri> recompile;

  /// The units (libraries with their parts) whose source changed: the
  /// changed libraries, with changed parts replaced by their libraries.
  final Set<Uri> units;
}
