// The ngx compiler: turns annotated Dart libraries into generated
// `*.ngx.dart` libraries (component/directive/pipe definitions, compiled
// views, DI factories and injectable registrations).
//
// Pipeline (mirrors ngtsc's analyze → resolve → compile phases):
//   1. scan     — dependency-free Dart scanner (no package:analyzer)
//   2. analyze  — metadata extraction (metadata.dart)
//   3. resolve  — imports/scopes, directive & pipe resolution (program.dart)
//   4. compile  — template parsing + view code generation (codegen/)
//   5. emit     — one generated library per source library
import '../dart_scanner/dart_scanner.dart';
import '../codegen/code_writer.dart';
import 'compat_dialect.dart' show CompatProviderScanner;
import 'component_id.dart' show computeComponentId;
import 'deferred_dependencies.dart';
import 'host_directives.dart';
import 'metadata.dart';
import 'program.dart';
import 'source_spans.dart';

/// Generates the views of one component. Implemented by
/// `codegen/view_generator.dart`; injected to keep this layer independent.
abstract class TemplateCompiler {
  /// Whether a component without `changeDetection` is eager instead of OnPush
  /// (the `defaultChangeDetection` option of ngx.json).
  bool get eagerByDefault;

  /// Emits the component's view classes into [out].
  CompiledTemplate compileComponent(
      ComponentMeta meta, String componentId, CompilationScope scope, CodeWriter out, List<NgxDiagnostic> diagnostics);

  /// Emits the host bindings of a directive or component as a
  /// `HostBindings` subclass and returns its name (and whether the code names
  /// `package:web` types), or null when it has none.
  ({String name, bool usesWebTypes})? compileHostBindings(DirectiveMeta meta, CodeWriter out, List<NgxDiagnostic> diagnostics);

  /// Emits the content-query functions of a directive or component
  /// (`<name>Create` / `<name>Refresh`) and returns `<name>`, or null when
  /// it declares no content queries.
  String? compileContentQueries(DirectiveMeta meta, CodeWriter out, List<NgxDiagnostic> diagnostics);

  /// Which entries of [scope] the template of [meta] uses outside of
  /// `@defer` main blocks and in each block, or null when it has no `@defer`
  /// block (ngtsc's `resolveComponentDependencies`). Template problems are
  /// reported by [compileComponent].
  DeferUsage? analyzeDeferUsage(ComponentMeta meta, CompilationScope scope);

  /// Records the template spans of the code it generates (see
  /// `source_spans.dart`), or null when it does not.
  SourceSpanRecorder? get sourceSpans;
}

/// Usage of a component's template dependencies by its `@defer` blocks.
class DeferUsage {
  DeferUsage(this.eager, this.blocks);

  /// Entries used outside of every `@defer` main block (the placeholder,
  /// loading and error blocks are eager).
  final Set<ScopeEntry<ClassMeta>> eager;

  /// Per `@defer` block (its template node), the entries used by its main
  /// content, nested `@defer` blocks excluded.
  final Map<Object, Set<ScopeEntry<ClassMeta>>> blocks;
}

/// Result of compiling a component's template and styles.
class CompiledTemplate {
  CompiledTemplate(this.viewClass, this.ngContentSelectors, this.styles,
      {this.externalStyles = const [], this.encapsulation, this.usesWebTypes = false});

  /// Whether the view code names `package:web` types (prefix `ngxw`).
  final bool usesWebTypes;

  /// Name of the component view class.
  final String viewClass;

  /// Selectors of the `<ng-content>` slots, in slot order.
  final List<String> ngContentSelectors;

  /// Component styles, already scoped for the component's encapsulation
  /// (with the `%COMP%` and `%NS%` placeholders).
  final List<String> styles;

  /// URLs of the external runtime stylesheets.
  final List<String> externalStyles;

  /// The effective encapsulation (emulated components without styles are
  /// compiled with none), or null for the declared one.
  final Encapsulation? encapsulation;
}

/// A directive/component/pipe visible from a component's template, with the
/// Dart expression prefix to reach it from the generated library.
class ScopeEntry<M extends ClassMeta> {
  ScopeEntry(this.meta, this.generatedPrefix, this.sourcePrefix, {this.importExpr});
  final M meta;

  /// Prefix of the import of the generated library defining its NgDef
  /// (empty when defined in the same generated library).
  final String generatedPrefix;

  /// Prefix through which the class itself is reachable ('' when imported
  /// without prefix or declared in the same library).
  final String sourcePrefix;

  /// The entry of the component's own `imports` list naming the class
  /// (null for entries of importable arrays, entries listed more than once
  /// and the component itself).
  ConstExpr? importExpr;

  /// The host directives [meta] applies to its elements, in application
  /// order (see `host_directives.dart`).
  List<HostDirectiveEntry> hostDirectives = const [];

  /// Whether the directive is applied by another directive of the node (its
  /// [meta] then only has the exposed inputs and outputs).
  bool isHostDirective = false;

  /// Prefix of the `deferred as` import of the generated library defining
  /// its NgDef, when only `@defer` blocks use it (code splitting, see
  /// `deferred_dependencies.dart`). Its definition is then reachable once
  /// the blocks loaded the library; its class stays a type of [generatedPrefix].
  String? deferredPrefix;

  String get defRef => '${deferredPrefix ?? generatedPrefix}${meta.name}${meta is PipeMeta ? 'NgPipe' : 'NgDef'}';

  /// The generated constant of the `transform:` of [input].
  String transformRef(InputMeta input) =>
      '${deferredPrefix ?? generatedPrefix}${meta.name}${input.transformConstant}';

  /// The class, reached through the generated library (which re-exports its
  /// source library), so it is nameable even when the component imports it
  /// indirectly (importable arrays).
  String get classRef => '$generatedPrefix${meta.name}';

  /// The class as a type (instantiated to bounds when generic).
  String get classType => '$generatedPrefix${meta.typeName}';

  /// The type constructor of a generic directive (see
  /// [DirectiveMeta.typeCtorInputs]).
  String get typeCtorRef => '$generatedPrefix${meta.name}NgTypeCtor';
}

/// A host directive of a [ScopeEntry], reachable from the generated library.
class HostDirectiveEntry {
  HostDirectiveEntry(this.use, this.generatedPrefix);
  final HostDirectiveUse use;

  /// See [ScopeEntry.generatedPrefix].
  final String generatedPrefix;

  /// See [ScopeEntry.deferredPrefix].
  String? deferredPrefix;

  /// The directive as a match of a node, exposing [exposed]'s inputs and
  /// outputs ([use] merged with the other hosts of the node).
  ScopeEntry<DirectiveMeta> toMatch(HostDirectiveUse exposed) =>
      ScopeEntry<DirectiveMeta>(use.meta.exposing(exposed.inputs, exposed.outputs), generatedPrefix, '')
        ..deferredPrefix = deferredPrefix
        ..isHostDirective = true;
}

/// Template scope of a component: the directives and pipes it imports.
class CompilationScope {
  final List<ScopeEntry<DirectiveMeta>> directives = [];
  final Map<String, ScopeEntry<PipeMeta>> pipes = {};

  /// Per `@defer` block (its template node), the prefixes of the deferred
  /// generated libraries its dependency function loads.
  final Map<Object, List<String>> deferBlockDependencies = {};

  /// [text], a constant expression of the source of [unit], as the generated
  /// library of the component names it.
  late final String Function(LibraryNode unit, String text) sourceText;
}

class GeneratedFile {
  GeneratedFile(this.sourcePath, this.path, this.content, {this.companion, this.sourceMap});
  final String sourcePath;
  final String path;
  final String content;

  /// The template spans of [content] (null when the template compiler does
  /// not record them).
  final GeneratedSourceMap? sourceMap;

  /// Content of the `.template.dart` library generated next to the source
  /// for AngularDart compatibility ([NgxCompiler.templatePathFor]), or null.
  final String? companion;
}

class CompileResult {
  final List<GeneratedFile> files = [];
  final List<NgxDiagnostic> diagnostics = [];
  bool get hasErrors => diagnostics.any((d) => d.isError);
}

class NgxCompiler {
  NgxCompiler(this.program, this.templates);

  final Program program;
  final TemplateCompiler templates;
  late final MetadataExtractor _extractor = MetadataExtractor(program, eagerByDefault: templates.eagerByDefault);
  final Map<Uri, LibraryMeta> _metaCache = {};
  late final HostDirectivesResolver hostDirectives = HostDirectivesResolver(program, metaOf);

  /// Metadata of [lib] (cached).
  LibraryMeta metaOf(LibraryNode lib) =>
      _metaCache[lib.uri] ??= _mightContainAnnotations(lib) ? _extractor.extract(lib) : LibraryMeta(lib);

  bool _mightContainAnnotations(LibraryNode lib) =>
      mightContainAngularAnnotations(lib.source) ||
      program.partsOf(lib).any((p) => mightContainAngularAnnotations(p.source));

  void invalidate(Uri uri) {
    _metaCache.clear();
    program.invalidate(uri);
  }

  /// Invalidates the libraries whose sources [changed] and returns the
  /// libraries whose generated code may differ (see
  /// [Program.invalidateChanged]); metadata of the libraries a change cannot
  /// reach stays cached.
  Set<Uri> invalidateChanged(Iterable<Uri> changed, {LibraryGraph? graph}) {
    final invalidation = program.invalidateChanged(changed, graph: graph);
    forgetMetadata(invalidation.stale);
    return invalidation.recompile;
  }

  /// Drops the cached metadata of [libraries] (after
  /// [Program.invalidateChanged] made them stale).
  void forgetMetadata(Iterable<Uri> libraries) {
    for (final u in libraries) {
      _metaCache.remove(u);
    }
  }

  /// Compiles [lib] into its generated library, or returns null when it
  /// has nothing annotated.
  GeneratedFile? compileLibrary(LibraryNode lib, CompileResult result) {
    if (lib.isPart) return null;
    final meta = metaOf(lib);
    result.diagnostics.addAll(meta.diagnostics);
    // The other libraries are checked while extracting their metadata.
    if (!_mightContainAnnotations(lib)) _extractor.checkInitializers(lib, result.diagnostics);
    if (meta.isEmpty) return null;
    final spans = templates.sourceSpans?..reset();
    final emitter = _LibraryEmitter(this, lib, meta, result.diagnostics);
    var content = emitter.emit();
    var companion = emitter.emitTemplateLibrary();
    GeneratedSourceMap? sourceMap;
    if (spans != null) {
      final stripped = spans.strip(content);
      content = stripped.code;
      sourceMap = stripped.map;
      if (companion != null) companion = spans.strip(companion).code;
      spans.reset();
    }
    final path = generatedPathFor(lib.path);
    final file = GeneratedFile(lib.path, path, content, companion: companion, sourceMap: sourceMap);
    result.files.add(file);
    return file;
  }

  static String generatedPathFor(String sourcePath) =>
      '${sourcePath.substring(0, sourcePath.length - '.dart'.length)}.ngx.dart';

  /// The AngularDart `.template.dart` library next to a source, from the path
  /// of its generated library ([generatedPathFor]).
  static String templatePathFor(String generatedPath) =>
      '${generatedPath.substring(0, generatedPath.length - '.ngx.dart'.length)}.template.dart';

  static String generatedUriFor(String sourceUri) =>
      '${sourceUri.substring(0, sourceUri.length - '.dart'.length)}.ngx.dart';
}

/// Emits the generated library for one source library.
class _LibraryEmitter {
  _LibraryEmitter(this.compiler, this.lib, this.meta, this.diagnostics);

  final NgxCompiler compiler;
  final LibraryNode lib;
  final LibraryMeta meta;
  final List<NgxDiagnostic> diagnostics;
  Program get program => compiler.program;

  /// Generated libraries imported for definitions: uri → prefix.
  final Map<String, String> _generatedImports = {};

  String _generatedPrefixFor(LibraryNode declaring) {
    if (declaring.uri == lib.uri) return '';
    final uri = NgxCompiler.generatedUriFor(_importUriFor(declaring));
    final prefix = _generatedImports.putIfAbsent(uri, () => '_ngx${_generatedImports.length}');
    return '$prefix.';
  }

  /// A URI usable from the generated library to import [target].
  String _importUriFor(LibraryNode target) {
    if (target.uri.scheme == 'package') return target.uri.toString();
    // Same package, outside lib/: relative path.
    final from = Uri.file(lib.path);
    final to = Uri.file(target.path);
    return _relative(from, to);
  }

  static String _relative(Uri from, Uri to) {
    final fromSegs = from.pathSegments.sublist(0, from.pathSegments.length - 1);
    final toSegs = to.pathSegments;
    var i = 0;
    while (i < fromSegs.length && i < toSegs.length - 1 && fromSegs[i] == toSegs[i]) {
      i++;
    }
    final up = List.filled(fromSegs.length - i, '..');
    return [...up, ...toSegs.sublist(i)].join('/');
  }

  /// Generic classes whose `NgType` alias is emitted (a class may be both a
  /// pipe and an injectable).
  final Set<String> _typeAliases = {};

  /// Generated libraries imported `deferred as` for `@defer` blocks: uri →
  /// prefix.
  final Map<String, String> _deferredImports = {};

  /// Import directives of the source library whose names only `@defer`
  /// blocks use (their generated libraries are loaded by the blocks).
  final Set<DartDirective> _deferredImportDirectives = Set.identity();

  /// Compilation scopes of the components, resolved once.
  final Map<ComponentMeta, CompilationScope> _scopes = Map.identity();

  CompilationScope _scopeOf(ComponentMeta m) => _scopes[m] ??= _resolveScope(m);

  String _deferredPrefixFor(LibraryNode declaring) {
    final uri = NgxCompiler.generatedUriFor(_importUriFor(declaring));
    return _deferredImports.putIfAbsent(uri, () => '_ngxd${_deferredImports.length}');
  }

  /// Decides which dependencies of the components are loaded by their
  /// `@defer` blocks (see `deferred_dependencies.dart`): sets
  /// [ScopeEntry.deferredPrefix] and [CompilationScope.deferBlockDependencies].
  void _resolveDeferredDependencies() {
    DeferredSymbolTracker? tracker;
    final candidates = <(ComponentMeta, ScopeEntry<ClassMeta>, DartDirective)>[];
    final usages = <ComponentMeta, DeferUsage>{};
    for (final m in meta.directives) {
      if (m is! ComponentMeta || m.name.startsWith('_')) continue;
      final scope = _scopeOf(m);
      final entries = <ScopeEntry<ClassMeta>>[
        for (final e in [...scope.directives, ...scope.pipes.values])
          if (e.importExpr != null && e.meta.library.uri != lib.uri) e,
      ];
      if (entries.isEmpty) continue;
      final usage = compiler.templates.analyzeDeferUsage(m, scope);
      if (usage == null) continue;
      usages[m] = usage;
      final deferred = {for (final used in usage.blocks.values) ...used};
      for (final entry in entries) {
        // Used by `@defer` blocks only.
        if (!deferred.contains(entry) || usage.eager.contains(entry)) continue;
        final expr = entry.importExpr!;
        final (prefix, name) = switch (expr) {
          Identifier(:final prefix, :final name) => (prefix, name),
          PropertyAccess(target: Identifier(name: final prefix), :final name) => (prefix, name),
          _ => (null, ''),
        };
        if (name.isEmpty) continue;
        final t = tracker ??= DeferredSymbolTracker(program, lib);
        final import = t.importOf(name, prefix: prefix);
        if (import == null) continue;
        t.markAsDeferrableCandidate(m.sourceUnit, expr, import);
        candidates.add((m, entry, import));
      }
    }
    if (tracker == null) return;
    for (final (_, entry, import) in candidates) {
      if (!tracker.canDefer(import)) continue;
      entry.deferredPrefix = '${_deferredPrefixFor(entry.meta.library)}.';
      _deferredImportDirectives.add(import);
      // Its host directives are loaded with it.
      for (final h in entry.hostDirectives) {
        if (h.use.meta.library.uri != lib.uri) h.deferredPrefix = '${_deferredPrefixFor(h.use.meta.library)}.';
      }
    }
    usages.forEach((m, usage) {
      final scope = _scopeOf(m);
      usage.blocks.forEach((block, used) {
        final prefixes = <String>{
          for (final entry in used) ...[
            if (entry.deferredPrefix case final prefix?) prefix.substring(0, prefix.length - 1),
            for (final h in entry.hostDirectives)
              if (h.deferredPrefix case final prefix?) prefix.substring(0, prefix.length - 1),
          ],
        };
        if (prefixes.isNotEmpty) scope.deferBlockDependencies[block] = prefixes.toList()..sort();
      });
    });
  }

  String emit() {
    final body = CodeWriter();
    final initCalls = <String>{};

    // Scopes first (in declaration order, which numbers the generated
    // imports), then the dependencies the `@defer` blocks load.
    for (final d in meta.directives) {
      if (d is ComponentMeta && !d.name.startsWith('_')) _scopeOf(d);
    }
    _resolveDeferredDependencies();

    // Directives & components.
    for (final d in meta.directives) {
      if (d is ComponentMeta) {
        _emitComponent(d, body);
      } else {
        _emitDirective(d, body);
      }
      body.blank();
    }
    for (final p in meta.pipes) {
      _emitPipe(p, body);
      body.blank();
    }
    for (final i in meta.injectables) {
      _emitInjectable(i, body);
      body.blank();
    }

    // ngxInit: registers this library's injectables and those of every
    // generated library reachable through the source's imports. Libraries
    // without generated code (barrels such as `package:ngx_next/forms.dart`)
    // are looked through: the generated libraries they export are what the
    // importer sees, so their `providedIn` injectables (e.g. `FormBuilder`)
    // are registered too, as Angular's `ɵprov` makes them available to
    // whoever can name the class.
    final visited = <LibraryNode>{lib};
    void addInit(LibraryNode? target) {
      if (target == null || target.isPart || !visited.add(target)) return;
      if (!compiler.metaOf(target).isEmpty) {
        initCalls.add('${_generatedPrefixFor(target)}ngxInit();');
        return;
      }
      for (final d in target.info.directives) {
        if (d.kind == DartDirectiveKind.export) addInit(program.load(program.resolveDirective(target, d.uri)));
      }
    }

    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import && d.kind != DartDirectiveKind.export) continue;
      // The `@defer` blocks register the libraries they load.
      if (_deferredImportDirectives.contains(d)) continue;
      addInit(program.load(program.resolveDirective(lib, d.uri)));
    }
    _emitCompatOutputs(body);
    final registrations = _compatRegistrations();
    body
      ..line('bool _ngxInitialized = false;')
      ..blank()
      ..line('/// Registers the injectables of this library and its imports.')
      ..block('void ngxInit()', () {
        body.line('if (_ngxInitialized) return;');
        body.line('_ngxInitialized = true;');
        for (final i in meta.injectables) {
          if (i.providedIn != null) body.line('ngx.registerInjectable(${i.name}NgInjectable);');
        }
        registrations.forEach(body.line);
        for (final c in initCalls) {
          body.line(c);
        }
      });

    final out = CodeWriter()
      ..line('// GENERATED CODE - DO NOT MODIFY BY HAND.')
      ..line('// Generated by the ngx compiler from ${Uri.file(lib.path).pathSegments.last}.')
      ..line('// ignore_for_file: type=lint, unused_import, unnecessary_non_null_assertion, '
          'unnecessary_cast, unused_element, unused_field, prefer_const_constructors, '
          'non_constant_identifier_names, invalid_use_of_internal_member, '
          'unnecessary_import, duplicate_import, unused_local_variable, unused_shown_name, dead_code, '
          'deprecated_member_use, deprecated_member_use_from_same_package, unnecessary_null_comparison, '
          'invalid_null_aware_operator, dead_null_aware_expression, invalid_use_of_visible_for_testing_member, '
          'invalid_use_of_protected_member')
      ..blank()
      // The generated views assign every `late` field in their creation
      // pass before any read (or initialize it lazily): dart2js omits the
      // late initialization checks that would otherwise guard each access.
      ..line("@pragma('dart2js:late:trust')")
      ..line('library;')
      ..blank()
      ..line("import 'package:ngx_next/runtime.dart' as ngx;")
      ..line("import '${Uri.file(lib.path).pathSegments.last}'${_hide(program.reexportsHiddenByImports(lib))};");
    // Copy the source library's imports verbatim so every type and token
    // written by the user resolves identically in generated code. Their
    // metadata is not: without a `library` directive, the annotations of the
    // first import are the library's (`@TestOn(...)`).
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import) continue;
      final start = d.annotations.isEmpty ? d.offset : d.annotations.last.end;
      final text = lib.source.substring(start, d.end).trim();
      final hidden = _hide(program.importedNamesShadowed(lib, d));
      out.line(hidden.isEmpty ? text : '${text.substring(0, text.lastIndexOf(';')).trimRight()}$hidden;');
    }
    final gen = _generatedImports.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final g in gen) {
      out.line("import '${g.key}' as ${g.value};");
    }
    for (final g in _deferredImports.entries) {
      out.line("import '${g.key}' deferred as ${g.value};");
    }
    if (_usesCompat) out.line("import 'package:ngx_next/src/compat/core/runtime.dart' as ngxc;");
    // AngularDart on package:web: typed element references (the library
    // imports package:web itself).
    if (_usesWebTypes) out.line("import 'package:web/web.dart' as ngxw;");
    for (final g in _scopeImports.entries) {
      out.line("import '${g.key}' as ${g.value};");
    }
    // An explicit `dart:core` import, even a prefixed one, drops the
    // implicit unprefixed one the generated code relies on.
    if (_dartScopeImports.any((i) => i.startsWith("import 'dart:core'"))) out.line("import 'dart:core';");
    _dartScopeImports.forEach(out.line);
    // Re-export the source so other generated libraries reach its classes
    // through the prefix they already use for its definitions.
    out.line("export '${Uri.file(lib.path).pathSegments.last}';");
    out
      ..blank()
      ..raw(body.toString());
    return out.toString();
  }

  // ---------------------------------------------------------------------------

  static String _hide(List<String> names) => names.isEmpty ? '' : ' hide ${names.join(', ')}';

  String _factory(ClassMeta m, {String? typeArguments}) {
    typeArguments ??= m.regularTypeArguments ?? '';
    final deps = m.deps;
    // The definition of an abstract class only serves its subclasses.
    final info = m.classInfo;
    final abstract = info.isAbstract && !info.constructors.any((c) => c.isFactory && (c.name?.isEmpty ?? true));
    if (deps == null || abstract) return '() => throw StateError(${_str('${m.name} cannot be created by DI')})';
    final directive = m is DirectiveMeta && m.isCompat;
    return '() => ${m.name}$typeArguments(${_arguments(deps, (t) => t, directive: directive)})';
  }

  /// The arguments of a constructor or function call injecting [deps],
  /// whose tokens are written in a scope [scoped] maps to the generated
  /// library's.
  String _arguments(List<DependencyMeta> deps, String Function(String) scoped, {bool directive = false}) {
    final positional = <String>[];
    final named = <String>[];
    for (final d in deps) {
      final expr = _dependency(d, scoped, directive: directive);
      if (d.isNamed) {
        named.add('${d.name}: $expr');
      } else {
        positional.add(expr);
      }
    }
    return [...positional, ...named].join(', ');
  }

  /// The expression injecting [d]. [directive]: the dependency of an
  /// AngularDart directive or component (whose `ComponentLoader` loads next
  /// to its element).
  String _dependency(DependencyMeta d, String Function(String) scoped, {bool directive = false}) {
    if (d.attributeName != null) return 'ngx.injectAttribute(${_str(d.attributeName!)})';
    final opts = <String>[
      if (d.optional) 'optional: true',
      if (d.self) 'self: true',
      if (d.skipSelf) 'skipSelf: true',
      if (d.host) 'host: true',
    ];
    switch (d.compatKind) {
      case CompatDependencyKind.hostElement:
        return '$_ngxc.hostElement(${d.optional ? 'optional: true' : ''})';
      case CompatDependencyKind.componentLoader when directive:
        return '$_ngxc.ComponentLoader.forContainer(ngx.inject(ngx.ViewContainerRef))';
      case CompatDependencyKind.injector:
        return '$_ngxc.compatInjector(ngx.inject<ngx.Injector>(ngx.Injector${opts.isEmpty ? '' : ', ${opts.join(', ')}'}))';
      default:
        break;
    }
    final token = switch (d.unit) { null => scoped(d.token), final unit => _sourceText(unit, d.token) };
    final inject = 'ngx.inject($token${opts.isEmpty ? '' : ', ${opts.join(', ')}'})';
    // The token may be a MultiToken, whose value is typed by `multiValue`.
    if (d.tokenValue) return '$_ngxc.multiValue($token, $inject)';
    return inject;
  }

  // ---------------------------------------------------------------------------
  // AngularDart dialect: provider factories, component factories, injectors.
  // ---------------------------------------------------------------------------

  /// Whether the generated library imports the AngularDart runtime.
  bool _usesCompat = false;

  /// Whether the generated code names `package:web` types (prefix `ngxw`).
  bool _usesWebTypes = false;

  /// Prefix of the AngularDart runtime (`package:ngx_next/src/compat/core/runtime.dart`).
  String get _ngxc {
    _usesCompat = true;
    return 'ngxc';
  }

  /// Libraries imported to name declarations of other libraries in
  /// generated provider factories: uri → prefix.
  final Map<String, String> _scopeImports = {};

  /// Prefixes importing the `dart:` libraries of another library's scope
  /// (`<library uri>|<import prefix>` → prefix), and their import directives.
  final Map<String, String> _dartScopes = {};
  final List<String> _dartScopeImports = [];

  static const Set<String> _reservedWords = {
    'as', 'const', 'dynamic', 'false', 'Function', 'is', 'Never', 'new', 'null', 'super', 'this', 'true', 'void', //
  };

  static bool _isIdentifierStart(int c) =>
      (c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F || c == 0x24;

  static bool _isIdentifierPart(int c) => _isIdentifierStart(c) || (c >= 0x30 && c <= 0x39);

  /// Rewrites the identifiers of [text], source of [unit] (a type or a
  /// constant expression), to name the same declarations from the generated
  /// library: declarations of other libraries through prefixed imports of
  /// their declaring libraries, `dart:` names through the `dart:` imports of
  /// [unit]'s library.
  ///
  /// With [keepVisible], the names with the same meaning in the source
  /// library, whose imports the generated one copies, are left as written.
  /// The names [except] are left as written too.
  String _inScopeOf(LibraryNode unit, String text, {bool keepVisible = false, Set<String> except = const {}}) {
    final owner = unit.partOwner ?? unit;
    if (owner.uri == lib.uri) return text;
    final out = StringBuffer();
    var i = 0;
    var previous = -1; // Last non-space code unit written.
    while (i < text.length) {
      final c = text.codeUnitAt(i);
      if (c == 0x27 || c == 0x22) {
        // A string literal (tokens are constants: no interpolation).
        var j = i + 1;
        while (j < text.length && text.codeUnitAt(j) != c) {
          if (text.codeUnitAt(j) == 0x5C) j++;
          j++;
        }
        j = j < text.length ? j + 1 : j;
        out.write(text.substring(i, j));
        previous = c;
        i = j;
        continue;
      }
      if (!_isIdentifierStart(c) || previous == 0x2E || (i > 0 && _isIdentifierPart(text.codeUnitAt(i - 1)))) {
        out.writeCharCode(c);
        if (c != 0x20 && c != 0x0A && c != 0x09 && c != 0x0D) previous = c;
        i++;
        continue;
      }
      var j = i + 1;
      while (j < text.length && _isIdentifierPart(text.codeUnitAt(j))) {
        j++;
      }
      var name = text.substring(i, j);
      String? prefix;
      if (j + 1 < text.length &&
          text.codeUnitAt(j) == 0x2E &&
          _isIdentifierStart(text.codeUnitAt(j + 1)) &&
          owner.info.directives.any((d) => d.kind == DartDirectiveKind.import && d.prefix == name)) {
        var k = j + 2;
        while (k < text.length && _isIdentifierPart(text.codeUnitAt(k))) {
          k++;
        }
        prefix = name;
        name = text.substring(j + 1, k);
        j = k;
      }
      var next = j;
      while (next < text.length && text.codeUnitAt(next) == 0x20) {
        next++;
      }
      final isLabel = prefix == null &&
          (previous == 0x28 || previous == 0x2C) &&
          next < text.length &&
          text.codeUnitAt(next) == 0x3A;
      out.write(isLabel || except.contains(name) ? name : _scopedName(owner, name, prefix, keepVisible: keepVisible) ?? text.substring(i, j));
      previous = 0x61;
      i = j;
    }
    return out.toString();
  }

  /// [text], a constant expression of the source of [unit] (the library of a
  /// superclass or of a directive), in the scope of the generated library.
  String _sourceText(LibraryNode unit, String text) => _inScopeOf(unit, text, keepVisible: true);

  /// See [InheritedTypeScope.resolve].
  String _inheritedType(LibraryNode unit, String text, Map<String, String> names) {
    final owner = unit.partOwner ?? unit;
    // The names are replaced by placeholders (no identifier of a source has
    // them), which keep the rest of the type in the scope of [unit].
    final marks = {for (final (i, name) in names.keys.indexed) name: '\$\$ngx$i'};
    var type = substituteTypeParameters(text, marks);
    if (owner.uri != lib.uri) type = _inScopeOf(unit, type, keepVisible: true, except: marks.values.toSet());
    return substituteTypeParameters(type, {for (final e in marks.entries) e.value: names[e.key]!});
  }

  /// Whether [name] (imported with [prefix]), which is [decl] in the scope of
  /// [owner], is the same in the one of [lib].
  bool _meansTheSameHere(LibraryNode owner, String name, String? prefix, Declaration? decl) {
    final Declaration? here;
    try {
      here = program.resolve(lib, name, prefix: prefix);
    } on ProgramError {
      return false;
    }
    if (decl != null) return here != null && here.name == decl.name && here.library.uri == decl.library.uri;
    // dart:core, unless another `dart:` library may declare the name.
    return here == null &&
        prefix == null &&
        !owner.info.directives
            .any((d) => d.kind == DartDirectiveKind.import && d.prefix == null && d.uri.startsWith('dart:'));
  }

  /// [name] (imported with [prefix]) of [owner]'s scope, as the generated
  /// library names it.
  String? _scopedName(LibraryNode owner, String name, String? prefix, {bool keepVisible = false}) {
    if (prefix == null && _reservedWords.contains(name)) return null;
    Declaration? decl;
    try {
      decl = program.resolve(owner, name, prefix: prefix);
    } on ProgramError {
      decl = null;
    }
    if (keepVisible && _meansTheSameHere(owner, name, prefix, decl)) return null;
    if (decl != null) {
      final declaring = decl.library.partOwner ?? decl.library;
      if (declaring.uri == lib.uri) return name;
      final p = _scopeImports.putIfAbsent(_importUriFor(declaring), () => '_ngxs${_scopeImports.length}');
      return '$p.$name';
    }
    // Not declared by a scanned library: `dart:` (dart:core included).
    final key = '${owner.uri}|${prefix ?? ''}';
    final p = _dartScopes.putIfAbsent(key, () {
      final p = '_ngxl${_dartScopes.length}';
      if (prefix == null) _dartScopeImports.add("import 'dart:core' as $p;");
      for (final d in owner.info.directives) {
        if (d.kind != DartDirectiveKind.import || d.prefix != prefix || !d.uri.startsWith('dart:')) continue;
        final show = d.show.isEmpty ? '' : ' show ${d.show.join(', ')}';
        final hide = d.hide.isEmpty ? '' : ' hide ${d.hide.join(', ')}';
        _dartScopeImports.add("import '${d.uri}' as $p$show$hide;");
      }
      return p;
    });
    return '$p.$name';
  }

  bool _isPublicTarget(LibraryNode unit, String name, int offset) {
    if (!name.startsWith('_') && !name.contains('._')) return true;
    diagnostics.add(NgxDiagnostic(unit, offset, offset + name.length,
        "'$name' is private: AngularDart providers can only name public classes and functions "
        '(ngx generates their factories in a separate library)',
        code: 'NGX0001'));
    return false;
  }

  /// `registerClassFactory` / `registerFunctionFactory` calls for the
  /// classes and functions named by the AngularDart providers of this
  /// library (ngcompiler generates their factories in the same way, from
  /// their constructor and parameter types).
  List<String> _compatRegistrations() {
    final scanner = CompatProviderScanner(program);
    var any = false;
    for (final d in meta.directives) {
      if (!d.isCompat) continue;
      any = true;
      if (d.providersExpr case final e?) scanner.scan(d.sourceUnit, e);
      if (d is ComponentMeta) {
        if (d.viewProvidersExpr case final e?) scanner.scan(d.sourceUnit, e);
      }
    }
    for (final i in meta.injectors) {
      any = true;
      scanner.scan(i.unit, i.providers);
    }
    final out = <String>[];
    // AngularDart `@Injectable()` classes of this library.
    final local = <String>{};
    for (final i in meta.injectables) {
      if (!i.isCompat || i.name.startsWith('_')) continue;
      local.add(i.name);
      out.add('$_ngxc.registerClassFactory(${i.name}, _${i.name}\$factory);');
    }
    if (!any) return out;
    final targets = scanner.targets;
    for (final (unit, c) in targets.classes.values) {
      final owner = unit.partOwner ?? unit;
      if (owner.uri == lib.uri && local.contains(c.name)) continue;
      final declaring = scanner.unitOfClass(unit, c);
      if (!_isPublicTarget(declaring, c.name, c.nameOffset)) continue;
      final r = compiler._extractor.compatClassDeps(declaring, c, diagnostics);
      if (r == null) continue;
      final (ctor, deps) = r;
      String scoped(String t) => _inScopeOf(declaring, t);
      final cls = scoped(c.name);
      out.add('$_ngxc.registerClassFactory($cls, () => $cls${ctor == null ? '' : '.$ctor'}(${_arguments(deps, scoped)}));');
    }
    for (final (unit, name, parameters) in targets.functions.values) {
      if (!_isPublicTarget(unit, name, 0)) continue;
      final deps = compiler._extractor.compatFunctionDeps(unit, name, parameters, diagnostics);
      if (deps == null) continue;
      String scoped(String t) => _inScopeOf(unit, t);
      final fn = scoped(name);
      out.add('$_ngxc.registerFunctionFactory($fn, () => $fn(${_arguments(deps, scoped)}));');
    }
    // TODO(compat): report provider entries the scanner could not follow
    // (`targets.unresolved`) once the non-class entries it meets (tokens,
    // values) are told apart; until then they fail at run time with
    // "No factory for ...".
    return out;
  }

  /// The definitions of the `@Injectable(providedIn: null)` classes listed as
  /// types by the providers of [m]: `ngxInit` does not register them, so that
  /// the ones that nothing provides are tree-shaken.
  List<String> _unregisteredInjectables(DirectiveMeta m, String kind) {
    final expr = kind == 'viewProviders' ? (m as ComponentMeta).viewProvidersExpr : m.providersExpr;
    if (expr == null) return const [];
    final scanner = CompatProviderScanner(program)..scan(m.sourceUnit, expr);
    return [
      for (final (unit, c) in scanner.targets.classes.values)
        if (compiler.metaOf(unit.partOwner ?? unit).injectables.any((i) => i.name == c.name && i.providedIn == null))
          '${_generatedPrefixFor(unit.partOwner ?? unit)}${c.name}NgInjectable',
    ];
  }

  /// The `providers:` / `viewProviders:` function of a definition.
  void _emitProviders(DirectiveMeta m, String kind, String source, CodeWriter w) {
    if (!m.isCompat) {
      final registrations = _unregisteredInjectables(m, kind);
      if (registrations.isEmpty) {
        w.line('List<Object> _${m.name}\$$kind() => ngx.flattenProviders($source);');
        return;
      }
      w.block('List<Object> _${m.name}\$$kind()', () {
        for (final def in registrations) {
          w.line('ngx.registerInjectable($def);');
        }
        w.line('return ngx.flattenProviders($source);');
      });
      return;
    }
    // The factories of the classes and functions they name are registered
    // by ngxInit.
    w.block('List<Object> _${m.name}\$$kind()', () {
      w.line('ngxInit();');
      final view = m is ComponentMeta ? m.viewProvidersSource : null;
      w.line(switch ((m.providersSource, view)) {
        (final providers?, final view?) when kind == 'viewProviders' =>
          'return $_ngxc.componentViewProviders($providers, $view);',
        (final providers?, final view?) => 'return $_ngxc.componentProviders($providers, $view);',
        _ => 'return $_ngxc.compatProviders($source);',
      });
    });
  }

  /// `<Name>NgFactory` and `create<Name>Factory()` of AngularDart components,
  /// and `<name>$Injector` of
  /// `@GenerateInjector`s (re-exported by the `.template.dart` library).
  void _emitCompatOutputs(CodeWriter w) {
    for (final d in meta.directives) {
      if (d is! ComponentMeta || !d.isCompat || d.name.startsWith('_')) continue;
      w.line('/// The AngularDart factory of [${d.name}].');
      w.line('const ${d.name}NgFactory = $_ngxc.ComponentFactory<${d.typeName}>(${d.name}NgDef);');
      final parameters = parseTypeParameters(d.classInfo.typeParameters);
      if (parameters == null || parameters.isEmpty) {
        w.line('$_ngxc.ComponentFactory<${d.name}> create${d.name}Factory() => ${d.name}NgFactory;');
      } else {
        final arguments = '<${parameters.map((p) => p.name).join(', ')}>';
        w.line('/// The factory of [${d.name}] with the given type arguments ([${d.name}NgFactory] is instantiated to bounds).');
        w.block('$_ngxc.ComponentFactory<${d.name}$arguments> '
            'create${d.name}Factory${d.classInfo.typeParameters!.trim()}()', () {
          w.line('final (:factory, :template) = ${d.name}NgTypeCtor$arguments();');
          w.line('return $_ngxc.ComponentFactory.instantiated('
              '${d.name}NgDef.instantiated(factory: factory, template: template));');
        });
      }
      w.blank();
    }
    for (final i in meta.injectors) {
      w.line('/// The injector of `@GenerateInjector` [${i.name}].');
      w.block('$_ngxc.Injector ${i.name}\$Injector($_ngxc.Injector parent)', () {
        w.line('ngxInit();');
        w.line('return $_ngxc.generatedInjector(${i.providersSource}, parent);');
      });
      w.blank();
    }
  }

  /// The `.template.dart` library of an AngularDart-dialect library
  /// (ngcompiler's output, imported by AngularDart applications for
  /// `<Name>NgFactory`, `create<Name>Factory()` and `<name>$Injector`), or null when it has none.
  String? emitTemplateLibrary() {
    final names = <String>[
      for (final d in meta.directives)
        if (d is ComponentMeta && d.isCompat && !d.name.startsWith('_')) ...[
          '${d.name}NgFactory',
          'create${d.name}Factory',
        ],
      for (final i in meta.injectors) '${i.name}\$Injector',
    ];
    if (names.isEmpty) return null;
    final source = Uri.file(lib.path).pathSegments.last;
    final generated = Uri.file(NgxCompiler.generatedPathFor(lib.path)).pathSegments.last;
    return (CodeWriter()
          ..line('// GENERATED CODE - DO NOT MODIFY BY HAND.')
          ..line('// Generated by the ngx compiler from $source: the AngularDart `.template.dart` library.')
          ..blank()
          ..line("export '$generated' show ${names.join(', ')};"))
        .toString();
  }

  String _str(String s) {
    final b = StringBuffer("'");
    for (final c in s.runes) {
      if (c == 0x27 || c == 0x5C || c == 0x24) b.write(r'\');
      if (c == 0x0A) {
        b.write(r'\n');
        continue;
      }
      if (c == 0x0D) {
        // CRLF stylesheets and templates.
        b.write(r'\r');
        continue;
      }
      b.writeCharCode(c);
    }
    b.write("'");
    return b.toString();
  }

  /// `typedef <Name>NgType = <Name><instantiated to bounds>;` for a generic
  /// class ([ClassMeta.typeName]).
  void _emitTypeAlias(ClassMeta m, CodeWriter w) {
    if (m.typeName == m.name || !_typeAliases.add(m.name)) return;
    // TODO(ngx): a type parameter list the scanner can't split is aliased raw.
    w.line('typedef ${m.typeName} = ${m.name}${m.instantiatedTypeArguments ?? ''};');
  }

  /// The type constructor of a generic directive or component (Angular's
  /// inline type constructor, `TcbDirectiveCtorOp` / `type_constructor.ts`):
  /// a generic function whose parameters are witnesses of the inputs whose
  /// type mentions the class's type parameters. Generated views call it with
  /// the expressions bound on an element, in a branch never taken
  /// (`false ? expr.ngxWitness : null`), so Dart infers the type arguments
  /// from their static types, and create the directive with the factory it
  /// returns. A `dynamic` expression constrains nothing (the
  /// `ngxWitness` extension does not apply to it), like `any` in TypeScript;
  /// type parameters nothing constrains are instantiated to bounds.
  /// [viewClass] is the component view class of a component: its type
  /// constructor also provides the view typed with the inferred arguments.
  void _emitTypeCtor(DirectiveMeta m, CodeWriter w, {String? viewClass}) {
    if (!m.hasTypeCtor) return;
    final params = parseTypeParameters(m.classInfo.typeParameters)!;
    final typeParams = m.classInfo.typeParameters!.trim();
    final typeArgs = '<${params.map((p) => p.name).join(', ')}>';
    final type = '${m.name}$typeArgs';
    final witnesses = <String>[
      for (final i in m.typeCtorInputs) ...[
        'ngx.TypeWitness<${i.scope?.resolve(i.type, _inheritedType) ?? i.type}>? ${i.parameter}',
        if (i.boundType != null) 'ngx.TypeWitness<${i.boundType}>? ${i.boundParameter}',
      ],
    ];
    final parameters = witnesses.isEmpty ? '()' : '({${witnesses.join(', ')}})';
    w.line('$type _${m.name}\$factoryOf$typeParams() => (${_factory(m, typeArguments: typeArgs)})();');
    w.line('/// Type constructor of [${m.name}]: infers its type arguments from the bound inputs.');
    if (viewClass == null) {
      w.line('$type Function() ${m.name}NgTypeCtor$typeParams$parameters => '
          '_${m.name}\$factoryOf$typeArgs;');
    } else {
      w.line('({$type Function() factory, ngx.ComponentView<${m.typeName}> Function(ngx.ComponentRef<${m.typeName}>) '
          'template}) ${m.name}NgTypeCtor$typeParams$parameters => '
          '(factory: _${m.name}\$factoryOf$typeArgs, template: $viewClass$typeArgs.new);');
    }
  }

  void _emitInjectable(InjectableMeta m, CodeWriter w) {
    _emitTypeAlias(m, w);
    if (!_checkPublic(m)) return;
    w.line('const ${m.name}NgInjectable = ngx.InjectableDef<${m.typeName}>(');
    w.indent(() {
      w.line('token: ${m.name},');
      w.line('factory: _${m.name}\$factory,');
      w.line('providedIn: ${m.providedIn == null ? 'null' : _str(m.providedIn!)},');
    });
    w.line(');');
    final use = m.useSource;
    final body = switch (m.useKind) {
      'useFactory' => 'ngx.typedValue(($use)())',
      'useExisting' => 'ngx.inject($use)',
      'useValue' => 'ngx.typedValue($use)',
      'useClass' => '$use()',
      _ => '(${_factory(m)})()',
    };
    w.line('${m.typeName} _${m.name}\$factory() => $body;');
  }

  void _emitPipe(PipeMeta m, CodeWriter w) {
    _emitTypeAlias(m, w);
    if (!_checkPublic(m)) return;
    w.line('${m.typeName} _${m.name}\$factory() => (${_factory(m)})();');
    w.line('const ${m.name}NgPipe = ngx.PipeDef<${m.typeName}>(type: ${m.name}, name: ${_str(m.pipeName)}, '
        'factory: _${m.name}\$factory, pure: ${m.pure});');
  }

  bool _checkPublic(ClassMeta m) {
    if (!m.name.startsWith('_')) return true;
    diagnostics.add(NgxDiagnostic(m.sourceUnit, m.classInfo.nameOffset, m.classInfo.nameOffset + m.name.length,
        "'${m.name}' must be a public class: ngx generates its definition in a separate library",
        code: 'NGX0001'));
    return false;
  }

  void _emitDirective(DirectiveMeta m, CodeWriter w) {
    _emitTypeAlias(m, w);
    if (!_checkPublic(m)) return;
    final hostBindings = compiler.templates.compileHostBindings(m, w, diagnostics);
    // The host bindings of AngularDart directives use the AngularDart runtime.
    if (hostBindings != null && m.isCompat) _usesCompat = true;
    if (hostBindings?.usesWebTypes ?? false) _usesWebTypes = true;
    final contentQueries = compiler.templates.compileContentQueries(m, w, diagnostics);
    w.line('${m.typeName} _${m.name}\$factory() => (${_factory(m)})();');
    _emitTypeCtor(m, w);
    w.line('const ${m.name}NgDef = ngx.DirectiveDef<${m.typeName}>(');
    w.indent(() {
      w.line('type: ${m.name},');
      w.line('selector: ${_str(m.selector ?? '')},');
      w.line('factory: _${m.name}\$factory,');
      _emitIoMaps(m, w);
      if (m.exportAs.isNotEmpty) w.line('exportAs: [${m.exportAs.map(_str).join(', ')}],');
      if (m.providersSource != null) w.line('providers: _${m.name}\$providers,');
      if (hostBindings != null) w.line('hostBindings: ${hostBindings.name}.new,');
      _emitHostDirectives(m, w);
      if (contentQueries != null) {
        w.line('createContentQuery: ${contentQueries}Create,');
        w.line('refreshContentQuery: ${contentQueries}Refresh,');
      }
      _emitDebugInfoRef(m, w);
    });
    w.line(');');
    _emitSetInput(m, w);
    _emitDebugInfo(m, w);
    if (m.providersSource case final source?) _emitProviders(m, 'providers', source, w);
  }

  /// `debugInfo:` argument of a definition. Guarded by the const dev-mode
  /// flag so release builds drop the metadata and its accessors.
  void _emitDebugInfoRef(DirectiveMeta m, CodeWriter w) {
    w.line('debugInfo: ngx.ngDevModeEnabled ? _${m.name}\$debugInfo : null,');
  }

  /// Dev-mode class debug info (Angular's `ɵsetClassDebugInfo`) plus typed
  /// accessors of the public instance members, which stand in for the JS
  /// reflection Angular DevTools uses to read and edit component state.
  void _emitDebugInfo(DirectiveMeta m, CodeWriter w) {
    final unit = m.sourceUnit;
    final line = '\n'.allMatches(unit.source.substring(0, m.classInfo.nameOffset)).length + 1;
    final filePath = _sourcePath(unit.uri);
    w.line('const _${m.name}\$debugInfo = ngx.ClassDebugInfo(className: ${_str(m.name)}, '
        'filePath: ${_str(filePath)}, lineNumber: $line, properties: _${m.name}\$debugProps);');
    final props = <String, ({bool read, bool write, bool getter})>{};
    void addClass(LibraryNode from, DartClassInfo info, Set<DartClassInfo> seen) {
      if (!seen.add(info)) return;
      // Superclass and mixin members first, like JS own-property order of
      // an instance created by a derived class.
      for (final t in [if (info.superclass != null) info.superclass!, ...info.mixins]) {
        final ref = t.split('<').first.trim();
        final dot = ref.indexOf('.');
        final decl = dot < 0
            ? program.resolve(from, ref)
            : program.resolve(from, ref.substring(dot + 1), prefix: ref.substring(0, dot));
        final ci = decl?.classInfo;
        if (decl != null && ci != null) addClass(decl.library, ci, seen);
      }
      for (final f in info.fields) {
        if (f.isStatic || f.isConst || f.name.startsWith('_')) continue;
        props[f.name] = (read: true, write: !f.isFinal, getter: false);
      }
      for (final mt in info.methods) {
        if (mt.isStatic || mt.name.startsWith('_')) continue;
        final prev = props[mt.name];
        if (mt.isGetter) {
          props[mt.name] = (read: true, write: prev?.write ?? false, getter: true);
        } else if (mt.isSetter) {
          props[mt.name] = (read: prev?.read ?? false, write: true, getter: prev?.getter ?? false);
        }
      }
    }

    addClass(lib, m.classInfo, {});
    w.block('List<ngx.DebugProperty> _${m.name}\$debugProps()', () {
      w.line('return [');
      w.indent(() {
        props.forEach((name, p) {
          // TODO(ngx): setter-only members have no readable value to show.
          if (!p.read) return;
          final write = p.write ? ', write: (o, v) { (o as ${m.typeName}).$name = ngx.typedValue(v); }' : '';
          final getter = p.getter ? ', isGetter: true' : '';
          w.line('ngx.DebugProperty(${_str(name)}, (o) => (o as ${m.typeName}).$name$write$getter),');
        });
      });
      w.line('];');
    });
  }

  void _emitIoMaps(DirectiveMeta m, CodeWriter w) {
    if (m.inputs.isNotEmpty) {
      w.line('inputs: {${m.inputs.map((i) => '${_str(i.bindingPropertyName)}: ${_str(i.classPropertyName)}').join(', ')}},');
      w.line('setInput: _${m.name}\$setInput,');
      if (m.isComponent && m.inputs.any(m.isReadable)) w.line('readInput: _${m.name}\$readInput,');
      final transforms = m.inputs.where((i) => i.hasDecoratorTransform);
      if (transforms.isNotEmpty) {
        w.line('inputTransforms: {${transforms.map((i) => '${_str(i.bindingPropertyName)}: '
            '_${m.name}\$transform\$${i.classPropertyName}').join(', ')}},');
      }
    }
    if (m.outputs.isNotEmpty) {
      w.line('readOutput: _${m.name}\$readOutput,');
      w.line('outputs: {${m.outputs.map((o) => '${_str(o.bindingPropertyName)}: ${_str(o.classPropertyName)}').join(', ')}},');
    }
  }

  void _emitSetInput(DirectiveMeta m, CodeWriter w) {
    if (m.outputs.isNotEmpty) {
      w.line('Object? _${m.name}\$readOutput(${m.typeName} instance, String name) => switch (name) { '
          '${m.outputs.map((o) => '${_str(o.bindingPropertyName)} => instance.${o.classPropertyName}').join(', ')}, '
          '_ => null };');
    }
    if (m.inputs.isEmpty) return;
    final readable = m.inputs.where(m.isReadable);
    if (m.isComponent && readable.isNotEmpty) {
      w.line('Object? _${m.name}\$readInput(${m.typeName} instance, String name) => switch (name) { '
          '${readable.map((i) => '${_str(i.bindingPropertyName)} => instance.${i.classPropertyName}${i.isSignal ? '()' : ''}').join(', ')}, '
          '_ => null };');
    }
    for (final i in m.inputs) {
      if (!i.hasDecoratorTransform) continue;
      w.line('const ${m.name}${i.transformConstant} = ${_sourceText(i.transformUnit!, i.transformSource!)};');
      w.line('Object? _${m.name}\$transform\$${i.classPropertyName}(Object? value) => '
          '${m.name}${i.transformConstant}(ngx.typedValue(value));');
    }
    w.block('void _${m.name}\$setInput(${m.typeName} instance, String name, Object? value)', () {
      w.block('switch (name)', () {
        for (final i in m.inputs) {
          w.line('case ${_str(i.bindingPropertyName)}:');
          w.indent(() {
            if (i.isSignal) {
              w.line('instance.${i.classPropertyName}.applyValue(ngx.typedValue(value));');
            } else {
              w.line('instance.${i.classPropertyName} = ngx.typedValue(value);');
            }
          });
        }
      });
    });
  }

  /// Reports the entries of `directiveTypes:` typing no directive of the
  /// template scope (ngcompiler's `UnusedDirectiveTypeError`) or one that
  /// takes no type arguments.
  void _checkDirectiveTypes(ComponentMeta m, CompilationScope scope) {
    for (final type in m.directiveTypes) {
      final name = type.directive.name;
      final directive = scope.directives.where((d) => type.types(d.meta)).firstOrNull?.meta;
      final String message;
      if (directive == null) {
        message = 'Entry in "directiveTypes" missing corresponding entry in "directives" for "$name"';
      } else if (!directive.isGeneric) {
        message = 'Expected a generic type to be used as a type argument of "Typed", but "$name" is not generic';
      } else if (!directive.hasTypeCtor) {
        // TODO(compat): only the directives of the AngularDart dialect always
        // have a type constructor.
        message = '"$name" cannot be typed by "directiveTypes": it is not an AngularDart directive';
      } else {
        continue;
      }
      diagnostics.add(NgxDiagnostic(m.sourceUnit, type.offset, type.end, message, code: 'NG2012'));
    }
  }

  void _emitComponent(ComponentMeta m, CodeWriter w) {
    _emitTypeAlias(m, w);
    if (!_checkPublic(m)) return;
    final scope = _scopeOf(m);
    _checkDirectiveTypes(m, scope);
    final id = componentId(m);
    // Generated code of the template outside of any finer span maps to the
    // component class.
    final spans = compiler.templates.sourceSpans;
    final span = spans?.open(SourceSpanTarget(
        m.sourceUnit.path, m.classInfo.nameOffset, m.classInfo.nameOffset + m.name.length, m.sourceUnit.source));
    if (span != null) w.raw(span.marker);
    final compiled = compiler.templates.compileComponent(m, id, scope, w, diagnostics);
    if (span != null) w.raw(spans!.close(span.id));
    if (compiled.usesWebTypes) _usesWebTypes = true;
    final hostBindings = compiler.templates.compileHostBindings(m, w, diagnostics);
    if (hostBindings?.usesWebTypes ?? false) _usesWebTypes = true;
    final contentQueries = compiler.templates.compileContentQueries(m, w, diagnostics);
    w.line('${m.typeName} _${m.name}\$factory() => (${_factory(m)})();');
    _emitTypeCtor(m, w, viewClass: compiled.viewClass);
    w.line('const ${m.name}NgDef = ngx.ComponentDef<${m.typeName}>(');
    w.indent(() {
      w.line('type: ${m.name},');
      w.line('selector: ${_str(m.selector ?? 'ng-component')},');
      w.line('factory: _${m.name}\$factory,');
      w.line('template: ${compiled.viewClass}${m.regularTypeArguments ?? ''}.new,');
      w.line('id: ${_str(id)},');
      if (compiled.ngContentSelectors.isNotEmpty) {
        w.line('ngContentSelectors: [${compiled.ngContentSelectors.map(_str).join(', ')}],');
      }
      if (compiled.styles.isNotEmpty) {
        w.line('styles: [${compiled.styles.map(_str).join(', ')}],');
      }
      if (compiled.externalStyles.isNotEmpty) {
        w.line('externalStyles: [${compiled.externalStyles.map(_str).join(', ')}],');
      }
      w.line('encapsulation: ngx.ViewEncapsulation.${(compiled.encapsulation ?? m.encapsulation).name},');
      if (hostBindings != null) w.line('hostBindings: ${hostBindings.name}.new,');
      _emitHostDirectives(m, w);
      if (contentQueries != null) {
        w.line('createContentQuery: ${contentQueries}Create,');
        w.line('refreshContentQuery: ${contentQueries}Refresh,');
      }
      _emitIoMaps(m, w);
      if (m.onPush) w.line('onPush: true,');
      if (m.exportAs.isNotEmpty) w.line('exportAs: [${m.exportAs.map(_str).join(', ')}],');
      if (m.providersSource != null) w.line('providers: _${m.name}\$providers,');
      if (m.viewProvidersSource != null) w.line('viewProviders: _${m.name}\$viewProviders,');
      if (m.isCompat && !m.visibilityAll) w.line('localVisibility: true,');
      if (m.animationsSource != null) w.line('animations: ${m.animationsSource},');
      if (m.animatedSuperclass case (final library, final name)?) {
        w.line('animatedSuperclass: ${_generatedPrefixFor(library)}${name}NgDef,');
      }
      w.line('ngxInit: ngxInit,');
      _emitDebugInfoRef(m, w);
    });
    w.line(');');
    _emitSetInput(m, w);
    _emitDebugInfo(m, w);
    if (m.providersSource case final source?) _emitProviders(m, 'providers', source, w);
    if (m.viewProvidersSource case final source?) _emitProviders(m, 'viewProviders', source, w);
  }

  /// The component id, computed like Angular's `getComponentId` (see
  /// [computeComponentId]).
  String componentId(ComponentMeta m) =>
      computeComponentId(m, classIdentity: m.isCompat ? '${_sourcePath(m.sourceUnit.uri)}#${m.name}' : null);

  /// The path of [uri] in generated code: `package:` URIs for lib/, paths
  /// relative to the package root for files elsewhere (test/, benchmark/,
  /// bin/): no absolute local paths.
  String _sourcePath(Uri uri) =>
      uri.scheme == 'file' ? program.packages.packageRelativePath(uri) ?? uri.pathSegments.last : uri.toString();

  static (String?, String)? _identifierOf(ConstExpr e) {
    if (e is Identifier) return (e.prefix, e.name);
    if (e is PropertyAccess) {
      final parts = e.dottedName?.split('.');
      if (parts != null && parts.length == 2) return (parts[0], parts[1]);
    }
    return null;
  }

  /// The class a `typedef Name = Class<...>;` aliases, or null.
  Declaration? _typedefTarget(Declaration typedef) {
    for (final unit in [typedef.library, ...program.partsOf(typedef.library)]) {
      for (final t in unit.info.typedefs) {
        if (t.name != typedef.name) continue;
        final m = RegExp(r'=\s*(?:([A-Za-z_$][\w$]*)\.)?([A-Za-z_$][\w$]*)').firstMatch(unit.source.substring(t.offset, t.end));
        if (m == null) return null;
        try {
          final target = program.resolve(unit, m.group(2)!, prefix: m.group(1));
          return target?.kind == DeclarationKind.classLike ? target : null;
        } on ProgramError {
          return null;
        }
      }
    }
    return null;
  }

  ScopeEntry<DirectiveMeta> _withHostDirectives(ScopeEntry<DirectiveMeta> entry) {
    final uses = compiler.hostDirectives.resolve(entry.meta);
    if (uses.isNotEmpty) {
      entry.hostDirectives = [for (final u in uses) HostDirectiveEntry(u, _generatedPrefixFor(u.meta.library))];
    }
    return entry;
  }

  /// The `hostDirectives:` argument of a definition: read when the directive
  /// is created outside a template (templates apply host directives
  /// statically).
  void _emitHostDirectives(DirectiveMeta m, CodeWriter w) {
    if (m.hostDirectives.isEmpty) return;
    compiler.hostDirectives.validate(m, diagnostics);
    String map(Map<String, String> names) => '{${names.entries.map((e) => '${_str(e.key)}: ${_str(e.value)}').join(', ')}}';
    final entries = <String>[
      for (final config in m.hostDirectives)
        if (compiler.hostDirectives.directiveOf(config) case final d? when !d.isComponent)
          'ngx.HostDirectiveDef(${_generatedPrefixFor(d.library)}${d.name}NgDef'
              '${config.inputs.isEmpty ? '' : ', inputs: ${map(config.inputs)}'}'
              '${config.outputs.isEmpty ? '' : ', outputs: ${map(config.outputs)}'})',
    ];
    if (entries.isNotEmpty) w.line('hostDirectives: [${entries.join(', ')}],');
  }

  /// Resolves `imports: [...]` of a standalone component into directives
  /// and pipes (Angular's standalone scope reader).
  CompilationScope _resolveScope(ComponentMeta m) {
    final scope = CompilationScope()..sourceText = _sourceText;
    final included = <DirectiveMeta>{m};
    late void Function(LibraryNode unit, ConstExpr e, ConstExpr at) addElement;

    void addDecl(Declaration decl, ConstExpr at, ConstExpr? direct) {
      final declMeta = compiler.metaOf(decl.library);
      // The generated library is imported only when it declares the
      // directive or pipe (not for a library that only holds a const list).
      String? gp;
      const sp = '';
      var found = false;
      for (final d in declMeta.directives) {
        if (d.name == decl.name) {
          // A directive imported more than once (itself, or through two
          // lists) is in the scope once, as Angular deduplicates imports.
          if (included.add(d)) {
            scope.directives.add(_withHostDirectives(
                ScopeEntry<DirectiveMeta>(d, gp ??= _generatedPrefixFor(decl.library), sp, importExpr: direct)));
          } else {
            // Also reached through another entry: not a deferrable candidate.
            for (final e in scope.directives) {
              if (identical(e.meta, d)) e.importExpr = null;
            }
          }
          found = true;
        }
      }
      for (final p in declMeta.pipes) {
        if (p.name == decl.name) {
          final previous = scope.pipes[p.pipeName];
          scope.pipes[p.pipeName] = ScopeEntry<PipeMeta>(p, gp ??= _generatedPrefixFor(decl.library), sp,
              importExpr: previous != null && identical(previous.meta, p) ? null : direct);
          found = true;
        }
      }
      if (!found && decl.kind == DeclarationKind.typedef) {
        // `typedef NgFor = NgForOf<Object?>;` names the aliased class.
        final target = _typedefTarget(decl);
        if (target != null) {
          addDecl(target, at, direct);
          return;
        }
      }
      if (!found && decl.kind == DeclarationKind.variable) {
        // A top-level const list of imports (Angular's importable arrays),
        // possibly built from spreads of other lists (`CommonModule`).
        for (final unit in [decl.library, ...program.partsOf(decl.library)]) {
          for (final v in unit.info.variables) {
            final init = v.initializerExpression;
            if (v.name != decl.name || init is! ListLiteral) continue;
            for (final el in init.elements) {
              addElement(unit, el, at);
            }
            found = true;
          }
        }
      }
      if (!found) {
        diagnostics.add(NgxDiagnostic(m.sourceUnit, at.offset, at.end,
            "'${decl.name}' is not a component, directive or pipe and cannot be imported by ${m.name}",
            code: 'NG2012'));
      }
    }

    /// Adds an element of an imports list declared in [unit]: a reference,
    /// a nested list (Angular flattens nested arrays) or a spread. [at] is
    /// where diagnostics are reported (the entry of the component's own
    /// `imports`).
    addElement = (LibraryNode unit, ConstExpr e, ConstExpr at) {
      final report = identical(unit, lib) ? e : at;
      if (e is ListLiteral) {
        for (final el in e.elements) {
          addElement(unit, el, at);
        }
        return;
      }
      if (e is SpreadElement) {
        addElement(unit, e.expression, at);
        return;
      }
      final ref = _identifierOf(e);
      if (ref == null) {
        diagnostics.add(
            NgxDiagnostic(m.sourceUnit, report.offset, report.end, 'Unsupported entry in imports', code: 'NG2012'));
        return;
      }
      final Declaration? decl;
      try {
        decl = program.resolve(unit, ref.$2, prefix: ref.$1);
      } on ProgramError catch (e) {
        // Imported from two libraries.
        diagnostics.add(NgxDiagnostic(m.sourceUnit, report.offset, report.end, e.message, code: 'NG2012'));
        return;
      }
      if (decl == null) {
        diagnostics.add(NgxDiagnostic(m.sourceUnit, report.offset, report.end,
            "Cannot resolve '${ref.$2}' in imports of ${m.name}",
            code: 'NG2012'));
        return;
      }
      // An identifier of the component's own `imports` list (Angular only
      // defers those: `registerDeferrableCandidate`).
      addDecl(decl, report, identical(unit, lib) && identical(e, at) ? e : null);
    };

    // The component itself is always in its own scope (recursive templates).
    // (Scope order matters for directive matching order.)
    scope.directives.add(_withHostDirectives(ScopeEntry<DirectiveMeta>(m, '', '')));
    for (final e in m.imports) {
      addElement(lib, e, e);
    }
    return scope;
  }
}
