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
import 'component_id.dart' show computeComponentId;
import 'deferred_dependencies.dart';
import 'metadata.dart';
import 'program.dart';

/// Generates the views of one component. Implemented by
/// `codegen/view_generator.dart`; injected to keep this layer independent.
abstract class TemplateCompiler {
  /// Emits the component's view classes into [out].
  CompiledTemplate compileComponent(
      ComponentMeta meta, String componentId, CompilationScope scope, CodeWriter out, List<NgxDiagnostic> diagnostics);

  /// Emits the host bindings of a directive or component as a
  /// `HostBindings` subclass and returns its name, or null when it has none.
  String? compileHostBindings(DirectiveMeta meta, CodeWriter out, List<NgxDiagnostic> diagnostics);

  /// Emits the content-query functions of a directive or component
  /// (`<name>Create` / `<name>Refresh`) and returns `<name>`, or null when
  /// it declares no content queries.
  String? compileContentQueries(DirectiveMeta meta, CodeWriter out, List<NgxDiagnostic> diagnostics);

  /// Which entries of [scope] the template of [meta] uses outside of
  /// `@defer` main blocks and in each block, or null when it has no `@defer`
  /// block (ngtsc's `resolveComponentDependencies`). Template problems are
  /// reported by [compileComponent].
  DeferUsage? analyzeDeferUsage(ComponentMeta meta, CompilationScope scope);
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
      {this.externalStyles = const [], this.encapsulation});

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

  /// Prefix of the `deferred as` import of the generated library defining
  /// its NgDef, when only `@defer` blocks use it (code splitting, see
  /// `deferred_dependencies.dart`). Its definition is then reachable once
  /// the blocks loaded the library; its class stays a type of [generatedPrefix].
  String? deferredPrefix;

  String get defRef => '${deferredPrefix ?? generatedPrefix}${meta.name}${meta is PipeMeta ? 'NgPipe' : 'NgDef'}';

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

/// Template scope of a component: the directives and pipes it imports.
class CompilationScope {
  final List<ScopeEntry<DirectiveMeta>> directives = [];
  final Map<String, ScopeEntry<PipeMeta>> pipes = {};

  /// Per `@defer` block (its template node), the prefixes of the deferred
  /// generated libraries its dependency function loads.
  final Map<Object, List<String>> deferBlockDependencies = {};
}

class GeneratedFile {
  GeneratedFile(this.sourcePath, this.path, this.content);
  final String sourcePath;
  final String path;
  final String content;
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
  late final MetadataExtractor _extractor = MetadataExtractor(program);
  final Map<Uri, LibraryMeta> _metaCache = {};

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
    if (meta.isEmpty) return null;
    final emitter = _LibraryEmitter(this, lib, meta, result.diagnostics);
    final content = emitter.emit();
    final path = generatedPathFor(lib.path);
    final file = GeneratedFile(lib.path, path, content);
    result.files.add(file);
    return file;
  }

  static String generatedPathFor(String sourcePath) =>
      '${sourcePath.substring(0, sourcePath.length - '.dart'.length)}.ngx.dart';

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
    }
    usages.forEach((m, usage) {
      final scope = _scopeOf(m);
      usage.blocks.forEach((block, used) {
        final prefixes = <String>{
          for (final entry in used)
            if (entry.deferredPrefix case final prefix?) prefix.substring(0, prefix.length - 1),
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
          'unnecessary_import, duplicate_import, unused_local_variable, unused_shown_name, dead_code')
      ..blank()
      ..line("import 'package:ngx_next/runtime.dart' as ngx;")
      ..line("import '${Uri.file(lib.path).pathSegments.last}';");
    // Copy the source library's imports verbatim so every type and token
    // written by the user resolves identically in generated code.
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import) continue;
      out.line(lib.source.substring(d.offset, d.end).trim());
    }
    final gen = _generatedImports.entries.toList()..sort((a, b) => a.value.compareTo(b.value));
    for (final g in gen) {
      out.line("import '${g.key}' as ${g.value};");
    }
    for (final g in _deferredImports.entries) {
      out.line("import '${g.key}' deferred as ${g.value};");
    }
    // Re-export the source so other generated libraries reach its classes
    // through the prefix they already use for its definitions.
    out.line("export '${Uri.file(lib.path).pathSegments.last}';");
    out
      ..blank()
      ..raw(body.toString());
    return out.toString();
  }

  // ---------------------------------------------------------------------------

  String _factory(ClassMeta m, {String typeArguments = ''}) {
    final deps = m.deps;
    if (deps == null) return '() => throw StateError(${_str('${m.name} cannot be created by DI')})';
    final positional = <String>[];
    final named = <String>[];
    for (final d in deps) {
      final String expr;
      if (d.attributeName != null) {
        expr = 'ngx.injectAttribute(${_str(d.attributeName!)})';
      } else {
        final opts = <String>[
          if (d.optional) 'optional: true',
          if (d.self) 'self: true',
          if (d.skipSelf) 'skipSelf: true',
          if (d.host) 'host: true',
        ];
        expr = 'ngx.inject(${d.token}${opts.isEmpty ? '' : ', ${opts.join(', ')}'})';
      }
      if (d.isNamed) {
        named.add('${d.name}: $expr');
      } else {
        positional.add(expr);
      }
    }
    return '() => ${m.name}$typeArguments(${[...positional, ...named].join(', ')})';
  }

  String _str(String s) {
    final b = StringBuffer("'");
    for (final c in s.runes) {
      if (c == 0x27 || c == 0x5C || c == 0x24) b.write(r'\');
      if (c == 0x0A) {
        b.write(r'\n');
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
    if (!m.isGeneric || !_typeAliases.add(m.name)) return;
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
        'ngx.TypeWitness<${i.type}>? ${i.parameter}',
        if (i.boundType != null) 'ngx.TypeWitness<${i.boundType}>? ${i.boundParameter}',
      ],
    ];
    w.line('$type _${m.name}\$factoryOf$typeParams() => (${_factory(m, typeArguments: typeArgs)})();');
    w.line('/// Type constructor of [${m.name}]: infers its type arguments from the bound inputs.');
    if (viewClass == null) {
      w.line('$type Function() ${m.name}NgTypeCtor$typeParams({${witnesses.join(', ')}}) => '
          '_${m.name}\$factoryOf$typeArgs;');
    } else {
      w.line('({$type Function() factory, ngx.ComponentView<${m.typeName}> Function(ngx.ComponentRef<${m.typeName}>) '
          'template}) ${m.name}NgTypeCtor$typeParams({${witnesses.join(', ')}}) => '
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
      if (hostBindings != null) w.line('hostBindings: $hostBindings.new,');
      if (contentQueries != null) {
        w.line('createContentQuery: ${contentQueries}Create,');
        w.line('refreshContentQuery: ${contentQueries}Refresh,');
      }
      _emitDebugInfoRef(m, w);
    });
    w.line(');');
    _emitSetInput(m, w);
    _emitDebugInfo(m, w);
    if (m.providersSource != null) {
      w.line('List<Object> _${m.name}\$providers() => ngx.flattenProviders(${m.providersSource});');
    }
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
    // `package:` URIs for lib/; files elsewhere (test/, benchmark/, bin/)
    // are relative to their package root: no absolute local paths.
    final filePath = unit.uri.scheme == 'file'
        ? program.packages.packageRelativePath(unit.uri) ?? unit.uri.pathSegments.last
        : unit.uri.toString();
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
    }
    if (m.outputs.isNotEmpty) {
      w.line('outputs: {${m.outputs.map((o) => '${_str(o.bindingPropertyName)}: ${_str(o.classPropertyName)}').join(', ')}},');
    }
  }

  void _emitSetInput(DirectiveMeta m, CodeWriter w) {
    if (m.inputs.isEmpty) return;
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

  void _emitComponent(ComponentMeta m, CodeWriter w) {
    _emitTypeAlias(m, w);
    if (!_checkPublic(m)) return;
    final scope = _scopeOf(m);
    final id = componentId(m);
    final compiled = compiler.templates.compileComponent(m, id, scope, w, diagnostics);
    final hostBindings = compiler.templates.compileHostBindings(m, w, diagnostics);
    final contentQueries = compiler.templates.compileContentQueries(m, w, diagnostics);
    w.line('${m.typeName} _${m.name}\$factory() => (${_factory(m)})();');
    _emitTypeCtor(m, w, viewClass: compiled.viewClass);
    w.line('const ${m.name}NgDef = ngx.ComponentDef<${m.typeName}>(');
    w.indent(() {
      w.line('type: ${m.name},');
      w.line('selector: ${_str(m.selector ?? 'ng-component')},');
      w.line('factory: _${m.name}\$factory,');
      w.line('template: ${compiled.viewClass}.new,');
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
      if (hostBindings != null) w.line('hostBindings: $hostBindings.new,');
      if (contentQueries != null) {
        w.line('createContentQuery: ${contentQueries}Create,');
        w.line('refreshContentQuery: ${contentQueries}Refresh,');
      }
      _emitIoMaps(m, w);
      if (m.onPush) w.line('onPush: true,');
      if (m.exportAs.isNotEmpty) w.line('exportAs: [${m.exportAs.map(_str).join(', ')}],');
      if (m.providersSource != null) w.line('providers: _${m.name}\$providers,');
      if (m.viewProvidersSource != null) w.line('viewProviders: _${m.name}\$viewProviders,');
      if (m.animationsSource != null) w.line('animations: ${m.animationsSource},');
      w.line('ngxInit: ngxInit,');
      _emitDebugInfoRef(m, w);
    });
    w.line(');');
    _emitSetInput(m, w);
    _emitDebugInfo(m, w);
    if (m.providersSource != null) {
      w.line('List<Object> _${m.name}\$providers() => ngx.flattenProviders(${m.providersSource});');
    }
    if (m.viewProvidersSource != null) {
      w.line('List<Object> _${m.name}\$viewProviders() => ngx.flattenProviders(${m.viewProvidersSource});');
    }
  }

  /// The component id, computed like Angular's `getComponentId` (see
  /// [computeComponentId]).
  String componentId(ComponentMeta m) => computeComponentId(m);

  static (String?, String)? _identifierOf(ConstExpr e) {
    if (e is Identifier) return (e.prefix, e.name);
    if (e is PropertyAccess) {
      final parts = e.dottedName?.split('.');
      if (parts != null && parts.length == 2) return (parts[0], parts[1]);
    }
    return null;
  }

  /// Resolves `imports: [...]` of a standalone component into directives
  /// and pipes (Angular's standalone scope reader).
  CompilationScope _resolveScope(ComponentMeta m) {
    final scope = CompilationScope();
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
            scope.directives
                .add(ScopeEntry<DirectiveMeta>(d, gp ??= _generatedPrefixFor(decl.library), sp, importExpr: direct));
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
      final decl = program.resolve(unit, ref.$2, prefix: ref.$1);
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
    scope.directives.add(ScopeEntry<DirectiveMeta>(m, '', ''));
    for (final e in m.imports) {
      addElement(lib, e, e);
    }
    return scope;
  }
}
