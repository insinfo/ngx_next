// The compilation "program": lazily scanned Dart libraries plus import /
// export namespace resolution. Plays the role of ng-analyze's query engine
// (query/engine.rs, query/scope.rs, query/module_scope.rs) on top of the
// dependency-free Dart scanner — no package:analyzer.
import 'dart:convert';
import 'dart:io';

import '../dart_scanner/dart_scanner.dart';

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
    return root.resolve(segments.skip(1).join('/'));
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
  LibraryNode? load(Uri uri) {
    if (uri.scheme == 'dart') return null;
    final canonical = canonicalize(uri);
    if (_libraries.containsKey(canonical)) return _libraries[canonical];
    final fileUri = canonical.scheme == 'package' ? packages.resolve(canonical) : canonical;
    if (fileUri == null) return _libraries[canonical] = null;
    final path = fileUri.toFilePath();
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

  /// Invalidates the libraries whose sources [changed] (created, edited or
  /// deleted) and returns every loaded library that can observe the change:
  /// those reaching a changed library through imports, exports or parts.
  /// Only their derived namespaces are dropped; the rest of the program
  /// (and its scanned sources) is kept.
  ///
  /// Everything the compiler derives for a library (namespaces, metadata,
  /// generated code) only depends on the libraries it reaches through its
  /// directives, so the returned set is exactly what must be recompiled.
  ///
  /// TODO(compiler): like ngtsc's semantic dependency graph, skip the
  /// dependents of a library whose observable shape (declarations, members,
  /// annotations, directives) did not change, e.g. after an edit inside a
  /// function body of a library every component imports.
  Set<Uri> invalidateChanged(Iterable<Uri> changed) {
    final dependents = <Uri, List<Uri>>{};
    for (final lib in libraries) {
      for (final dep in directDependencies(lib)) {
        (dependents[dep] ??= []).add(lib.uri);
      }
    }
    final affected = <Uri>{};
    final queue = [for (final u in changed) canonicalize(u)];
    while (queue.isNotEmpty) {
      final u = queue.removeLast();
      if (!affected.add(u)) continue;
      final ds = dependents[u];
      if (ds != null) queue.addAll(ds);
    }
    for (final u in changed) {
      _libraries.remove(canonicalize(u));
    }
    for (final u in affected) {
      final l = _libraries[u];
      if (l == null) continue;
      l._declarations = null;
      l._exportNamespace = null;
    }
    return affected;
  }

  Uri resolveDirective(LibraryNode from, String uri) {
    final parsed = Uri.parse(uri);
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
      if (part == null) continue;
      part.partOwner = lib;
      parts.add(part);
    }
    return parts;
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
    for (final d in dirs) {
      final dir = Directory('${root.path}/$d');
      if (!dir.existsSync()) continue;
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is File && e.path.endsWith('.dart') && !e.path.endsWith('.ngx.dart')) out.add(e);
      }
    }
    out.sort((a, b) => a.path.compareTo(b.path));
    return out;
  }
}
