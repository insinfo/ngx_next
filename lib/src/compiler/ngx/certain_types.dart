// What the declarations tell for certain about the types a template reads, for
// the diagnostic TypeScript's checker gives Angular (NGX2339). Dart, which
// infers the types of the generated code, has the last word: whatever is not
// certain here is unknown, and is not reported.
import '../dart_scanner/dart_scanner.dart';
import 'member_types.dart';
import 'metadata.dart' show MetadataExtractor, initializerCalleeOf, mentionsTypeParameter, parseTypeParameters;
import 'program.dart';

/// The type of an expression.
class CertainType {
  const CertainType(this.type, {this.callResult});

  /// The type, or null when only [callResult] is known.
  final SourceType? type;

  /// What calling the value gives: the value of a signal.
  final SourceType? callResult;
}

/// The instance members of a class, inherited ones included.
class _MemberSet {
  final Set<String> names = {'hashCode', 'runtimeType', 'toString', 'noSuchMethod'};

  /// Whether the class has no other member.
  bool isComplete = true;

  /// The libraries declaring the class and its supertypes.
  final Set<LibraryNode> libraries = {};
}

/// The extensions a library may see, and the libraries that depend on the
/// platform it is compiled for.
class _Surroundings {
  final Set<String> extensionMembers = {
    // dart:js_interop has extensions on every type.
    'jsify', 'toJSBox', 'toExternalReference',
  };
  bool isComplete = true;

  /// The libraries a conditional import or export replaces.
  final Set<LibraryNode> conditional = {};
}

/// Answers for one compilation: it remembers the declarations it has read.
class CertainTypes {
  CertainTypes(this.program);
  final Program program;

  final Map<DartClassInfo, _MemberSet> _memberSets = Map.identity();
  final Map<LibraryNode, _Surroundings> _surroundings = Map.identity();

  static const _signals = {'Signal', 'WritableSignal', 'InputSignal', 'InputSignalWithTransform', 'ModelSignal'};

  // ----- types ---------------------------------------------------------------

  /// The declared type [type].
  CertainType of(SourceType type) {
    final declaration = _resolve(type);
    final signal = _signals.contains(type.name) &&
        declaration != null &&
        MetadataExtractor.isFrameworkLibrary(declaration.library.uri);
    return CertainType(type, callResult: signal ? type.argument(0) : null);
  }

  /// The elements of [type], an iterable of dart:core.
  SourceType? elementOf(SourceType type) {
    final (known, declaration) = _lookup(type);
    return known && declaration == null ? type.element : null;
  }

  /// What `[key]` gives for [type], a list or a map of dart:core.
  SourceType? entryOf(SourceType type) {
    final (known, declaration) = _lookup(type);
    if (!known || declaration != null) return null;
    return switch (type.name) { 'Map' => type.argument(1), 'List' => type.argument(0), _ => null };
  }

  (bool, Declaration?) _lookup(SourceType type) {
    final text = type.text.trim().split('<').first.replaceAll('?', '').trim();
    final dot = text.indexOf('.');
    try {
      return (
        true,
        program.resolve(type.unit, text.substring(dot + 1), prefix: dot < 0 ? null : text.substring(0, dot)),
      );
    } on ProgramError {
      return (false, null);
    }
  }

  Declaration? _resolve(SourceType type) => _lookup(type).$2;

  /// Whether [c] has the members its declaration and supertypes list. (Enums,
  /// extensions and extension types have others.)
  static bool _isClass(DartClassInfo? c) =>
      c != null &&
      !c.isAugment &&
      (c.kind == DartClassKind.classDecl || c.kind == DartClassKind.mixinDecl || c.kind == DartClassKind.mixinApplication);

  // ----- members -------------------------------------------------------------

  static List<String> _supertypes(DartClassInfo c) =>
      [...c.mixins, if (c.superclass case final superclass?) superclass, ...c.interfaces, ...c.onTypes];

  _MemberSet _membersOf(LibraryNode unit, DartClassInfo c) => _memberSets[c] ??= () {
        final set = _MemberSet();
        final seen = Set<DartClassInfo>.identity();
        void visit(LibraryNode unit, DartClassInfo c) {
          if (!seen.add(c)) return;
          final library = unit.partOwner ?? unit;
          set.libraries.add(library);
          if (!_isClass(c) || _hasErrors(library)) set.isComplete = false;
          for (final f in c.fields) {
            if (!f.isStatic) set.names.add(f.name);
          }
          for (final m in c.methods) {
            if (m.isStatic) continue;
            set.names.add(m.name);
            if (m.name == 'noSuchMethod') set.isComplete = false;
          }
          for (final t in _supertypes(c)) {
            final (known, declaration) = _lookup(SourceType(t, unit));
            final info = declaration?.classInfo;
            if (info != null) {
              visit(declaration!.library, info);
            } else if (!known || declaration != null || t.trim() != 'Object') {
              set.isComplete = false;
            }
          }
        }

        visit(unit, c);
        return set;
      }();

  bool _hasErrors(LibraryNode library) =>
      library.info.hasErrors || program.partsOf(library).any((p) => p.info.hasErrors);

  /// The instance member [name] of [c], declared in [unit], or null when it
  /// is unknown.
  ({CertainType? type, bool isMethod})? member(LibraryNode unit, DartClassInfo c, String name) {
    if (!_membersOf(unit, c).names.contains(name)) return null;
    final passed = <(LibraryNode, DartClassInfo)>[];
    final seen = Set<DartClassInfo>.identity();
    (LibraryNode, DartClassInfo)? at = (unit, c);
    while (at != null) {
      final (library, info) = at;
      if (!_isClass(info) || !seen.add(info)) return null;
      final own = _declared(library, info, name, inherits: () => _mayDeclare(library, _supertypes(info), name));
      if (own != null) {
        // A mixin or an interface of a subclass may refine the type.
        for (final (u, sub) in passed) {
          if (_mayDeclare(u, [...sub.mixins, ...sub.interfaces, ...sub.onTypes], name)) return null;
        }
        return own;
      }
      passed.add(at);
      final superclass = info.superclass;
      final declaration = superclass == null ? null : _resolve(SourceType(superclass, library));
      at = declaration?.classInfo == null ? null : (declaration!.library, declaration.classInfo!);
    }
    return null;
  }

  bool _mayDeclare(LibraryNode unit, List<String> supertypes, String name) {
    for (final t in supertypes) {
      final declaration = _resolve(SourceType(t, unit));
      final info = declaration?.classInfo;
      if (info == null) {
        if (t.trim() == 'Object') continue;
        return true;
      }
      final set = _membersOf(declaration!.library, info);
      if (!set.isComplete || set.names.contains(name)) return true;
    }
    return false;
  }

  ({CertainType? type, bool isMethod})? _declared(LibraryNode unit, DartClassInfo c, String name,
      {required bool Function() inherits}) {
    bool generic(String type, [String? typeParameters]) => mentionsTypeParameter(type, {
          for (final list in [c.typeParameters, typeParameters])
            ...?parseTypeParameters(list)?.map((p) => p.name),
        });

    for (final f in c.fields) {
      if (f.name != name || f.isStatic) continue;
      if (f.type case final type?) return (type: generic(type) ? null : of(SourceType(type, unit)), isMethod: false);
      // Its type may be the one of the member it overrides.
      return (type: inherits() ? null : _inferred(unit, f.initializerExpression), isMethod: false);
    }
    ({CertainType? type, bool isMethod})? setter;
    for (final m in c.methods) {
      if (m.name != name || m.isStatic) continue;
      if (m.isSetter) {
        setter = (type: null, isMethod: false);
        continue;
      }
      final type = m.returnType;
      return (
        type: type == null || generic(type, m.typeParameters) ? null : of(SourceType(type, unit)),
        isMethod: m.kind == DartMethodKind.method,
      );
    }
    return setter;
  }

  /// The type Dart infers for a member initialized with [e].
  CertainType? _inferred(LibraryNode unit, ConstExpr? e) {
    if (e is! Instantiation) return null;
    final arguments = e.typeArguments ?? '';
    final (known, declaration) = _lookup(SourceType([e.prefix, e.typeName].nonNulls.join('.'), unit));
    if (!known || declaration == null) return null;
    if (_isClass(declaration.classInfo)) {
      // `Foo.create()` may be a static method, of any type.
      final name = e.constructorName;
      if (name != null && !declaration.classInfo!.constructors.any((k) => k.name == name)) return null;
      return CertainType(SourceType([e.prefix, '${e.typeName}$arguments'].nonNulls.join('.'), unit));
    }
    if (declaration.classInfo != null) return null;
    if (MetadataExtractor.isFrameworkLibrary(declaration.library.uri)) {
      final argument = SourceType('_$arguments', unit).arguments.length == 1
          ? SourceType('_$arguments', unit).argument(0)
          : null;
      switch (initializerCalleeOf(program, unit, e.callee)) {
        case 'signal' || 'model' || 'input':
          final value = argument == null && arguments.isEmpty ? _inferred(unit, e.arguments.positional.firstOrNull) : null;
          final result = argument ?? value?.type;
          return result == null ? null : CertainType(null, callResult: result);
        case 'computed' || 'model.required' || 'input.required':
          return argument == null ? null : CertainType(null, callResult: argument);
        // Without a type argument, `inject` gives `dynamic`.
        case 'inject':
          return argument == null ? null : of(argument);
      }
    }
    if (declaration.kind != DeclarationKind.function || e.constructorName != null) return null;
    for (final u in [declaration.library, ...program.partsOf(declaration.library)]) {
      for (final f in u.info.functions) {
        if (f.name != e.typeName || f.kind != DartMethodKind.method) continue;
        return f.returnType == null || f.typeParameters != null ? null : of(SourceType(f.returnType!, declaration.library));
      }
    }
    return null;
  }

  // ----- missing members -------------------------------------------------------

  /// The class [type] names.
  (LibraryNode, DartClassInfo)? classOf(SourceType type) {
    final declaration = _resolve(type);
    return _isClass(declaration?.classInfo) ? (declaration!.library, declaration.classInfo!) : null;
  }

  /// Whether the code generated for [library] cannot read the member [name]
  /// of an instance of [c], declared in [unit].
  bool isMissing(LibraryNode library, LibraryNode unit, DartClassInfo c, String name) {
    final members = _membersOf(unit, c);
    if (members.names.contains(name) || !members.isComplete) return false;
    final around = _surroundings[library] ??= _surroundingsOf(library.partOwner ?? library);
    return around.isComplete &&
        !around.extensionMembers.contains(name) &&
        !members.libraries.any(around.conditional.contains);
  }

  /// Reads the libraries [library] reaches. The generated library imports
  /// more than its source does, so every extension they declare counts.
  _Surroundings _surroundingsOf(LibraryNode library) {
    final out = _Surroundings();
    final seen = Set<LibraryNode>.identity();
    final queue = <LibraryNode>[library];

    /// The library [uri] names; what is missing hides the names it gives to
    /// the code that sees it ([visible]).
    LibraryNode? load(LibraryNode from, String uri, {required bool visible}) {
      final target = program.resolveDirective(from, uri);
      if (target.scheme == 'dart') return null;
      final node = program.load(target);
      if (node == null && visible) out.isComplete = false;
      return node;
    }

    void replaced(LibraryNode? node) {
      if (node == null || !out.conditional.add(node)) return;
      for (final d in node.info.exports) {
        replaced(program.load(program.resolveDirective(node, d.uri)));
      }
    }

    // What the library sees: its imports, with what they export.
    final visible = Set<LibraryNode>.identity();
    void see(LibraryNode node) {
      if (!visible.add(node)) return;
      if (_hasErrors(node)) out.isComplete = false;
      for (final d in node.info.directives) {
        if (d.kind != DartDirectiveKind.export && d.kind != DartDirectiveKind.part) continue;
        final target = load(node, d.uri, visible: true);
        if (target != null && d.kind == DartDirectiveKind.export) see(target);
      }
    }

    see(library);
    for (final d in library.info.imports) {
      final target = load(library, d.uri, visible: true);
      if (target != null) see(target);
    }

    if (program.load(Uri.parse('package:ngx_next/runtime.dart')) case final runtime?) queue.add(runtime);
    while (queue.isNotEmpty) {
      final node = queue.removeLast();
      if (!seen.add(node)) continue;
      for (final c in node.info.classes) {
        if (!c.isExtension) continue;
        out.extensionMembers
          ..addAll([for (final m in c.methods) if (!m.isStatic) m.name])
          ..addAll([for (final f in c.fields) if (!f.isStatic) f.name]);
      }
      for (final d in node.info.directives) {
        if (d.kind == DartDirectiveKind.library || d.kind == DartDirectiveKind.partOf) continue;
        final target = load(node, d.uri, visible: false);
        if (target != null) queue.add(target);
        if (d.configurations.isEmpty) continue;
        replaced(target);
        for (final c in d.configurations) {
          if (load(node, c.uri, visible: false) case final other?) queue.add(other);
        }
      }
    }
    return out;
  }
}
