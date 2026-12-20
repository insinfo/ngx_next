// A lightweight Dart type model for template expressions, built on the
// dependency-free scanner's declaration model (no package:analyzer).
//
// It plays the part TypeScript's type checker plays for Angular's language
// service (member lookup, type display, simple generic inference), limited
// to what templates need: resolving declared types written in source,
// walking class hierarchies with type argument substitution, inferring the
// type of field initializers (`signal(0)`, `input.required<String>()`,
// `<String>[]`), and looking members up on SDK classes, which are scanned
// lazily from the Dart SDK the service runs on.
library;

import 'dart:convert';
import 'dart:io';

import '../cli/paths.dart' show joinPath;
import '../compiler/dart_scanner/dart_scanner.dart';
import '../compiler/ngx/metadata.dart' show parseTypeParameters;
import '../compiler/ngx/program.dart';

// ---------------------------------------------------------------------------
// Types
// ---------------------------------------------------------------------------

sealed class DType {
  const DType(this.isNullable);

  final bool isNullable;

  DType withNullability(bool nullable);

  DType get nonNullable => withNullability(false);

  /// Source-like display (`List<String>?`, `int Function(String)`).
  String get display;

  /// Whether nothing is known statically (dynamic/unknown).
  bool get isDynamic => false;

  @override
  String toString() => display;
}

class DynamicType extends DType {
  const DynamicType() : super(true);
  @override
  DType withNullability(bool nullable) => this;
  @override
  String get display => 'dynamic';
  @override
  bool get isDynamic => true;
}

class VoidType extends DType {
  const VoidType() : super(true);
  @override
  DType withNullability(bool nullable) => this;
  @override
  String get display => 'void';
}

class NeverType extends DType {
  const NeverType([super.isNullable = false]);
  @override
  DType withNullability(bool nullable) => NeverType(nullable);

  /// `Null` is `Never?`.
  @override
  String get display => isNullable ? 'Null' : 'Never';
}

/// A type written in source that could not be resolved (typedef of a
/// record, unknown import...). Displayed verbatim, treated as dynamic.
class UnknownType extends DType {
  const UnknownType(this.text, [super.isNullable = false]);
  final String text;
  @override
  DType withNullability(bool nullable) => UnknownType(text, nullable);
  @override
  String get display => isNullable && !text.endsWith('?') ? '$text?' : text;
  @override
  bool get isDynamic => true;
}

/// An unbound type variable (e.g. a method's `<T>` before inference).
class TypeParameterType extends DType {
  const TypeParameterType(this.name, [super.isNullable = false]);
  final String name;
  @override
  DType withNullability(bool nullable) => TypeParameterType(name, nullable);
  @override
  String get display => isNullable ? '$name?' : name;
  @override
  bool get isDynamic => true;
}

class InterfaceType extends DType {
  const InterfaceType(this.element, this.typeArguments, [super.isNullable = false, this.alias]);

  final ClassElement element;
  final List<DType> typeArguments;

  /// Typedef name this type was written as (for display), e.g. `InputSignal<int>`.
  final String? alias;

  String get name => element.name;

  @override
  DType withNullability(bool nullable) => InterfaceType(element, typeArguments, nullable, alias);

  @override
  String get display {
    final base = alias ?? element.name;
    final args = alias != null
        ? (typeArguments.isEmpty ? '' : '<${typeArguments.first.display}>')
        : (typeArguments.isEmpty ? '' : '<${typeArguments.map((t) => t.display).join(', ')}>');
    return '$base$args${isNullable ? '?' : ''}';
  }
}

class ParameterInfo {
  const ParameterInfo(this.name, this.type, {this.isNamed = false, this.isOptional = false, this.isRequired = true});
  final String name;
  final DType type;
  final bool isNamed;
  final bool isOptional;
  final bool isRequired;

  String get display => isNamed ? '${isRequired ? 'required ' : ''}${type.display} $name' : '${type.display} $name';
}

class FunctionType extends DType {
  const FunctionType(this.returnType, this.parameters, {this.typeParameters = const [], bool isNullable = false})
      : super(isNullable);

  final DType returnType;
  final List<ParameterInfo> parameters;
  final List<String> typeParameters;

  @override
  DType withNullability(bool nullable) =>
      FunctionType(returnType, parameters, typeParameters: typeParameters, isNullable: nullable);

  /// `(int a, [String b], {bool c})` parameter list display.
  String get parameterList {
    final positional = [for (final p in parameters) if (!p.isNamed && !p.isOptional) p.display];
    final optional = [for (final p in parameters) if (!p.isNamed && p.isOptional) p.display];
    final named = [for (final p in parameters) if (p.isNamed) p.display];
    final parts = <String>[
      ...positional,
      if (optional.isNotEmpty) '[${optional.join(', ')}]',
      if (named.isNotEmpty) '{${named.join(', ')}}',
    ];
    return '(${parts.join(', ')})';
  }

  @override
  String get display {
    final tp = typeParameters.isEmpty ? '' : '<${typeParameters.join(', ')}>';
    final s = '${returnType.display} Function$tp$parameterList';
    return isNullable ? '($s)?' : s;
  }
}

const DType dynamicType = DynamicType();
const DType voidType = VoidType();

// ---------------------------------------------------------------------------
// Elements
// ---------------------------------------------------------------------------

/// A class-like declaration (class, mixin, enum, extension type) together
/// with the library declaring it.
class ClassElement {
  ClassElement(this.library, this.info) : typeParameters = parseTypeParameterNames(info.typeParameters);

  final LibraryNode library;
  final DartClassInfo info;
  final List<String> typeParameters;

  String get name => info.name;

  @override
  String toString() => '$name (${library.uri})';
}

enum MemberKind { field, getter, setter, method }

/// An instance or static member, with its type substituted for the type
/// arguments of the receiver it was looked up on.
class MemberElement {
  MemberElement(this.owner, this.name, this.kind, this.type, {this.field, this.method, this.isStatic = false});

  final ClassElement owner;
  final String name;
  final MemberKind kind;

  /// Value type for fields/getters, [FunctionType] for methods.
  final DType type;
  final DartField? field;
  final DartMethod? method;
  final bool isStatic;

  LibraryNode get library => owner.library;
  int get nameOffset => field?.nameOffset ?? method!.nameOffset;
  int get offset => field?.offset ?? method!.offset;
  int get end => field?.end ?? method!.end;
  String? get docComment => field?.docComment ?? method?.docComment;
  bool get isMethod => kind == MemberKind.method;

  /// The value of reading this member (methods are tear-offs).
  DType get valueType => type;

  String get displayKind => switch (kind) {
        MemberKind.method => 'method',
        MemberKind.getter => 'getter',
        MemberKind.setter => 'setter',
        MemberKind.field => 'property',
      };

  /// `(property) App.title: String` / `(method) App.save(int id): void`.
  String get signature {
    final t = type;
    if (kind == MemberKind.method && t is FunctionType) {
      final tp = t.typeParameters.isEmpty ? '' : '<${t.typeParameters.join(', ')}>';
      return '($displayKind) ${owner.name}.$name$tp${t.parameterList}: ${t.returnType.display}';
    }
    return '($displayKind) ${owner.name}.$name: ${t.display}';
  }

  @override
  String toString() => '${owner.name}.$name';
}

/// A resolved top-level name.
class TopLevelElement {
  TopLevelElement(this.library, this.name, {this.classInfo, this.function, this.variable, this.typedef});
  final LibraryNode library;
  final String name;
  final DartClassInfo? classInfo;
  final DartFunctionInfo? function;
  final DartTopLevelVariable? variable;
  final DartTypedefInfo? typedef;
}

/// Context for resolving type names written in a library.
class TypeContext {
  const TypeContext(this.library, [this.typeVariables = const {}]);
  final LibraryNode library;
  final Map<String, DType> typeVariables;

  TypeContext withVariables(Map<String, DType> vars) =>
      vars.isEmpty ? this : TypeContext(library, {...typeVariables, ...vars});
}

/// Names of a `<T, U extends Object>` type parameter list.
List<String> parseTypeParameterNames(String? text) {
  if (text == null) return const [];
  var s = text.trim();
  if (s.startsWith('<')) s = s.substring(1);
  if (s.endsWith('>')) s = s.substring(0, s.length - 1);
  final out = <String>[];
  var depth = 0;
  var start = 0;
  void add(String part) {
    final p = part.trim();
    if (p.isEmpty) return;
    final m = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*').firstMatch(p);
    if (m != null) out.add(m.group(0)!);
  }

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (c == '<' || c == '(' || c == '{' || c == '[') depth++;
    if (c == '>' || c == ')' || c == '}' || c == ']') depth--;
    if (c == ',' && depth == 0) {
      add(s.substring(start, i));
      start = i + 1;
    }
  }
  add(s.substring(start));
  return out;
}

// ---------------------------------------------------------------------------
// SDK libraries
// ---------------------------------------------------------------------------

/// Lazily scanned `dart:` libraries of the Dart SDK (see [locate]).
class SdkLibraries {
  SdkLibraries({String? sdkRoot}) : _root = locate(explicit: sdkRoot);

  final String? _root;
  final Map<String, LibraryNode?> _libraries = {};
  Map<String, String>? _uriMap;
  final Map<String, Map<String, TopLevelElement>> _namespaces = {};
  final Map<String, Map<String, TopLevelElement>> _declarations = {};

  /// The Dart SDK of the types: [explicit], else the one running this program,
  /// `DART_SDK`, or the one of the `dart` on PATH (which may be Flutter's), for
  /// a server compiled to an executable. Null when there is none.
  static String? locate({String? explicit, String? executable, Map<String, String>? environment}) {
    final env = environment ?? Platform.environment;
    String? sdkOf(String path) {
      try {
        final file = File(path);
        if (!file.existsSync()) return null;
        final bin = File(file.resolveSymbolicLinksSync()).parent;
        for (final root in [bin.parent.path, joinPath(bin.path, 'cache/dart-sdk')]) {
          if (isSdk(root)) return root;
        }
      } on FileSystemException {
        // Not readable.
      }
      return null;
    }

    if (explicit != null && isSdk(explicit)) return explicit;
    if (sdkOf(executable ?? Platform.resolvedExecutable) case final root?) return root;
    if (env['DART_SDK'] case final root? when isSdk(root)) return root;
    for (final dir in (env['PATH'] ?? env['Path'] ?? '').split(Platform.isWindows ? ';' : ':')) {
      if (dir.isEmpty) continue;
      for (final name in Platform.isWindows ? const ['dart.exe', 'dart.bat'] : const ['dart']) {
        if (sdkOf(joinPath(dir, name)) case final root?) return root;
      }
    }
    return null;
  }

  /// Whether [root] is the directory of a Dart SDK.
  static bool isSdk(String root) => File(joinPath(root, 'lib/libraries.json')).existsSync();

  Map<String, String> get _uris {
    final cached = _uriMap;
    if (cached != null) return cached;
    final map = <String, String>{};
    final root = _root;
    if (root != null) {
      try {
        final json = jsonDecode(File('$root/lib/libraries.json').readAsStringSync()) as Map<String, Object?>;
        // Prefer the VM view, then the web ones (js_interop, html...).
        for (final target in const ['vm_common', 'vm', '_dart2js_common', 'dart2js', 'dartdevc', 'wasm_common']) {
          final t = json[target];
          if (t is! Map<String, Object?>) continue;
          final libs = t['libraries'];
          if (libs is! Map<String, Object?>) continue;
          libs.forEach((name, v) {
            if (v is Map<String, Object?> && v['uri'] is String) {
              map.putIfAbsent(name, () => '$root/lib/${v['uri']}');
            }
          });
        }
      } on Object {
        // Malformed libraries.json: no SDK types.
      }
    }
    return _uriMap = map;
  }

  /// The `dart:[name]` library with its parts merged in.
  LibraryNode? library(String name) {
    if (_libraries.containsKey(name)) return _libraries[name];
    _libraries[name] = null; // cycle guard
    final path = _uris[name];
    if (path == null) return null;
    final file = File(path);
    if (!file.existsSync()) return null;
    final source = file.readAsStringSync();
    final info = scanDartLibrary(source, uri: 'dart:$name');
    final classes = [...info.classes];
    final functions = [...info.functions];
    final variables = [...info.variables];
    final typedefs = [...info.typedefs];
    final dir = file.parent.uri;
    for (final d in info.directives) {
      if (d.kind != DartDirectiveKind.part) continue;
      final partFile = File.fromUri(dir.resolve(d.uri));
      if (!partFile.existsSync()) continue;
      final partSrc = partFile.readAsStringSync();
      final partInfo = scanDartLibrary(partSrc, uri: 'dart:$name/${d.uri}');
      // Part members keep offsets into their own file: wrap them in their
      // own library nodes so locations stay correct.
      final partNode = LibraryNode(Uri.parse('dart:$name'), partFile.path, partSrc, partInfo);
      classes.addAll(partInfo.classes);
      functions.addAll(partInfo.functions);
      variables.addAll(partInfo.variables);
      typedefs.addAll(partInfo.typedefs);
      for (final c in partInfo.classes) {
        _ownerOf[c] = partNode;
        for (final f in c.fields) {
          _ownerOf[f] = partNode;
        }
        for (final m in c.methods) {
          _ownerOf[m] = partNode;
        }
      }
      for (final f in partInfo.functions) {
        _ownerOf[f] = partNode;
      }
      for (final v in partInfo.variables) {
        _ownerOf[v] = partNode;
      }
      for (final t in partInfo.typedefs) {
        _ownerOf[t] = partNode;
      }
    }
    final merged = DartLibraryInfo(
      uri: 'dart:$name',
      libraryName: info.libraryName,
      directives: info.directives,
      classes: classes,
      variables: variables,
      functions: functions,
      typedefs: typedefs,
      errors: const [],
    );
    final node = LibraryNode(Uri.parse('dart:$name'), path, source, merged);
    return _libraries[name] = node;
  }

  /// Declaration → the library node whose source holds it (parts differ from
  /// the merged library node).
  final Map<Object, LibraryNode> _ownerOf = Map.identity();

  /// The node whose `source` contains [decl] (for locations).
  LibraryNode sourceNodeOf(LibraryNode lib, Object decl) => _ownerOf[decl] ?? lib;

  /// The `dart:` library name of [lib] if it is an SDK library.
  static String? sdkName(LibraryNode lib) => lib.uri.scheme == 'dart' ? lib.uri.path : null;

  Map<String, TopLevelElement> declarations(String name) {
    final cached = _declarations[name];
    if (cached != null) return cached;
    final lib = library(name);
    final map = <String, TopLevelElement>{};
    if (lib != null) {
      for (final c in lib.info.classes) {
        map[c.name] = TopLevelElement(lib, c.name, classInfo: c);
      }
      for (final f in lib.info.functions) {
        map[f.name] = TopLevelElement(lib, f.name, function: f);
      }
      for (final v in lib.info.variables) {
        map[v.name] = TopLevelElement(lib, v.name, variable: v);
      }
      for (final t in lib.info.typedefs) {
        map[t.name] = TopLevelElement(lib, t.name, typedef: t);
      }
    }
    return _declarations[name] = map;
  }

  /// The export namespace of `dart:[name]`.
  Map<String, TopLevelElement> namespace(String name, [Set<String>? visiting]) {
    final cached = _namespaces[name];
    if (cached != null) return cached;
    visiting ??= {};
    if (!visiting.add(name)) return const {};
    final ns = <String, TopLevelElement>{};
    declarations(name).forEach((k, v) {
      if (!k.startsWith('_')) ns[k] = v;
    });
    final lib = library(name);
    if (lib != null) {
      for (final d in lib.info.directives) {
        if (d.kind != DartDirectiveKind.export || !d.uri.startsWith('dart:')) continue;
        namespace(d.uri.substring(5), visiting).forEach((k, v) {
          if (d.show.isNotEmpty && !d.show.contains(k)) return;
          if (d.hide.contains(k)) return;
          ns.putIfAbsent(k, () => v);
        });
      }
    }
    visiting.remove(name);
    return _namespaces[name] = ns;
  }
}

// ---------------------------------------------------------------------------
// Type system
// ---------------------------------------------------------------------------

class TypeSystem {
  TypeSystem(this.program, this.sdk);

  final Program program;
  final SdkLibraries sdk;

  final Map<DartClassInfo, ClassElement> _classes = Map.identity();
  final Map<Object, DType> _inferred = Map.identity();
  final Set<Object> _inferring = Set.identity();

  ClassElement classElement(LibraryNode lib, DartClassInfo info) => _classes[info] ??= ClassElement(lib, info);

  /// The library node whose source text contains [decl] (SDK parts).
  LibraryNode sourceLibrary(LibraryNode lib, Object decl) => sdk.sourceNodeOf(lib, decl);

  // ----- name resolution ----------------------------------------------------

  /// Resolves `name` / `prefix.name` as seen from [lib], including `dart:`
  /// imports and the implicit `dart:core` import.
  TopLevelElement? resolveName(LibraryNode lib, String name, {String? prefix}) {
    final sdkName = SdkLibraries.sdkName(lib);
    if (sdkName != null) {
      if (prefix == null) {
        final own = sdk.declarations(sdkName)[name];
        if (own != null) return own;
      }
      for (final d in lib.info.directives) {
        if (d.kind != DartDirectiveKind.import || d.prefix != prefix || !d.uri.startsWith('dart:')) continue;
        if (d.show.isNotEmpty && !d.show.contains(name)) continue;
        if (d.hide.contains(name)) continue;
        final found = sdk.namespace(d.uri.substring(5))[name];
        if (found != null) return found;
      }
      if (prefix == null && sdkName != 'core') return sdk.namespace('core')[name];
      return null;
    }
    Declaration? decl;
    try {
      decl = program.resolve(lib, name, prefix: prefix);
    } on ProgramError {
      decl = null;
    }
    if (decl != null) return _fromDeclaration(decl);
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.import || d.prefix != prefix || !d.uri.startsWith('dart:')) continue;
      if (d.show.isNotEmpty && !d.show.contains(name)) continue;
      if (d.hide.contains(name)) continue;
      final found = sdk.namespace(d.uri.substring(5))[name];
      if (found != null) return found;
    }
    if (prefix == null) return sdk.namespace('core')[name];
    return null;
  }

  TopLevelElement _fromDeclaration(Declaration decl) {
    final lib = decl.library;
    switch (decl.kind) {
      case DeclarationKind.classLike:
        return TopLevelElement(lib, decl.name, classInfo: decl.classInfo);
      case DeclarationKind.function:
        return TopLevelElement(lib, decl.name, function: _find(lib, (i) => i.functions, decl.name));
      case DeclarationKind.variable:
        return TopLevelElement(lib, decl.name, variable: _find(lib, (i) => i.variables, decl.name));
      case DeclarationKind.typedef:
        return TopLevelElement(lib, decl.name, typedef: _find(lib, (i) => i.typedefs, decl.name));
    }
  }

  T? _find<T>(LibraryNode lib, List<T> Function(DartLibraryInfo) list, String name) {
    for (final x in list(lib.info)) {
      if (_nameOf(x) == name) return x;
    }
    // Declared in a part.
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.part) continue;
      final part = program.load(program.resolveDirective(lib, d.uri));
      if (part == null) continue;
      for (final x in list(part.info)) {
        if (_nameOf(x) == name) {
          _partOwner[x as Object] = part;
          return x;
        }
      }
    }
    return null;
  }

  final Map<Object, LibraryNode> _partOwner = Map.identity();

  /// Library node whose source holds [decl] (a class, member, function,
  /// variable or typedef): part files differ from the declaring library.
  LibraryNode declarationSource(LibraryNode lib, Object decl) {
    final cached = _partOwner[decl];
    if (cached != null) return cached;
    if (lib.uri.scheme == 'dart') return sdk.sourceNodeOf(lib, decl);
    if (_declares(lib.info, decl)) return lib;
    for (final d in lib.info.directives) {
      if (d.kind != DartDirectiveKind.part) continue;
      final part = program.load(program.resolveDirective(lib, d.uri));
      if (part != null && _declares(part.info, decl)) return _partOwner[decl] = part;
    }
    return lib;
  }

  static bool _declares(DartLibraryInfo info, Object decl) {
    for (final c in info.classes) {
      if (identical(c, decl)) return true;
      for (final f in c.fields) {
        if (identical(f, decl)) return true;
      }
      for (final m in c.methods) {
        if (identical(m, decl)) return true;
      }
      for (final k in c.constructors) {
        if (identical(k, decl)) return true;
      }
    }
    return info.functions.any((f) => identical(f, decl)) ||
        info.variables.any((v) => identical(v, decl)) ||
        info.typedefs.any((t) => identical(t, decl));
  }

  static String _nameOf(Object? x) => switch (x) {
        DartFunctionInfo f => f.name,
        DartTopLevelVariable v => v.name,
        DartTypedefInfo t => t.name,
        _ => '',
      };

  /// A core class (`String`, `int`, `List`...).
  ClassElement? coreClass(String name) {
    final e = sdk.namespace('core')[name];
    final info = e?.classInfo;
    return info == null ? null : classElement(e!.library, info);
  }

  /// `dart:core`'s [name] instantiated with [args], or dynamic when the SDK
  /// is unavailable.
  DType coreType(String name, [List<DType> args = const [], bool nullable = false]) {
    final c = coreClass(name);
    if (c == null) return UnknownType(args.isEmpty ? name : '$name<${args.map((a) => a.display).join(', ')}>', nullable);
    final full = args.isEmpty && c.typeParameters.isNotEmpty ? [for (final _ in c.typeParameters) dynamicType] : args;
    return InterfaceType(c, full, nullable);
  }

  /// The class declared as [className] in the library [uri] (`package:`).
  InterfaceType? typeFromLibrary(String uri, String className, [List<DType> args = const []]) {
    final lib = program.load(Uri.parse(uri));
    if (lib == null) return null;
    final decl = program.declarationsOf(lib)[className];
    final info = decl?.classInfo;
    if (decl == null || info == null) return null;
    final c = classElement(decl.library, info);
    final full = args.isEmpty && c.typeParameters.isNotEmpty ? [for (final _ in c.typeParameters) dynamicType] : args;
    return InterfaceType(c, full);
  }

  // ----- type strings --------------------------------------------------------

  /// Resolves a type written in source (`List<Hero>?`, `void Function(int)`).
  DType resolveTypeString(String? text, TypeContext ctx) {
    if (text == null) return dynamicType;
    final t = text.trim();
    if (t.isEmpty) return dynamicType;
    final p = _TypeParser(t, this, ctx);
    try {
      final result = p.parseType();
      p.skipWs();
      if (!p.atEnd) return UnknownType(t);
      return result;
    } on FormatException {
      return UnknownType(t);
    }
  }

  DType _namedType(String? prefix, String name, List<DType> args, bool nullable, TypeContext ctx) {
    if (prefix == null) {
      final tv = ctx.typeVariables[name];
      if (tv != null) return nullable ? tv.withNullability(true) : tv;
      switch (name) {
        case 'dynamic':
          return dynamicType;
        case 'void':
          return voidType;
        case 'Never':
          return NeverType(nullable);
        case 'Null':
          return const NeverType(true);
      }
    }
    final e = resolveName(ctx.library, name, prefix: prefix);
    if (e == null) {
      final text = '${prefix == null ? '' : '$prefix.'}$name${args.isEmpty ? '' : '<${args.map((a) => a.display).join(', ')}>'}';
      return UnknownType(text, nullable);
    }
    final info = e.classInfo;
    if (info != null) {
      final c = classElement(e.library, info);
      var full = args;
      if (full.length != c.typeParameters.length) {
        full = [for (var i = 0; i < c.typeParameters.length; i++) i < args.length ? args[i] : dynamicType];
      }
      return InterfaceType(c, full, nullable);
    }
    final td = e.typedef;
    if (td != null) return _expandTypedef(e.library, td, args, nullable);
    return UnknownType(name, nullable);
  }

  final Set<DartTypedefInfo> _expanding = Set.identity();

  DType _expandTypedef(LibraryNode lib, DartTypedefInfo td, List<DType> args, bool nullable) {
    final src = declarationSource(lib, td).source;
    if (td.end > src.length || !_expanding.add(td)) return UnknownType(td.name, nullable);
    try {
      final text = src.substring(td.offset, td.end);
      final params = parseTypeParameterNames(td.typeParameters);
      final env = <String, DType>{
        for (var i = 0; i < params.length; i++) params[i]: i < args.length ? args[i] : dynamicType,
      };
      final ctx = TypeContext(lib, env);
      final eq = _topLevelEquals(text);
      DType result;
      if (eq >= 0) {
        var body = text.substring(eq + 1).trim();
        if (body.endsWith(';')) body = body.substring(0, body.length - 1);
        result = resolveTypeString(body, ctx);
        // An alias of its type argument (`NonNullInTemplate<T> = T`) is
        // shown as the argument.
        if (params.contains(body.trim())) return nullable ? result.withNullability(true) : result;
      } else {
        // Old-style `typedef R Name(params);`.
        final m = RegExp(r'^\s*typedef\s+(.*?)\b' + RegExp.escape(td.name) + r'\s*(<[^>]*>)?\s*\((.*)\)\s*;?\s*$',
                dotAll: true)
            .firstMatch(text);
        if (m == null) return UnknownType(td.name, nullable);
        final ret = m.group(1)!.trim();
        result = resolveTypeString('${ret.isEmpty ? 'dynamic' : ret} Function(${m.group(3)})', ctx);
      }
      if (result is InterfaceType) {
        return InterfaceType(result.element, result.typeArguments, nullable || result.isNullable, td.name);
      }
      return nullable ? result.withNullability(true) : result;
    } finally {
      _expanding.remove(td);
    }
  }

  static int _topLevelEquals(String text) {
    var depth = 0;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '<' || c == '(' || c == '{' || c == '[') depth++;
      if (c == '>' || c == ')' || c == '}' || c == ']') depth--;
      if (c == '=' && depth == 0) return i;
    }
    return -1;
  }

  // ----- hierarchy -----------------------------------------------------------

  /// Type variable environment of [t]'s class (`T` → argument).
  Map<String, DType> environment(InterfaceType t) {
    final params = t.element.typeParameters;
    if (params.isEmpty) return const {};
    return {
      for (var i = 0; i < params.length; i++) params[i]: i < t.typeArguments.length ? t.typeArguments[i] : dynamicType,
    };
  }

  /// Direct supertypes (superclass, mixins, interfaces, `on` types).
  List<InterfaceType> directSupertypes(InterfaceType t) {
    final info = t.element.info;
    final ctx = TypeContext(t.element.library, environment(t));
    final out = <InterfaceType>[];
    void add(String? s) {
      if (s == null) return;
      final r = resolveTypeString(s, ctx);
      if (r is InterfaceType) out.add(r.withNullability(false) as InterfaceType);
    }

    add(info.superclass);
    info.mixins.forEach(add);
    info.interfaces.forEach(add);
    if (info.kind == DartClassKind.mixinDecl) info.onTypes.forEach(add);
    if (info.superclass == null && info.kind == DartClassKind.classDecl && info.name != 'Object') {
      final obj = coreClass('Object');
      if (obj != null && !identical(obj.info, info)) out.add(InterfaceType(obj, const []));
    }
    if (info.kind == DartClassKind.enumDecl) {
      final e = coreClass('Enum');
      if (e != null) out.add(InterfaceType(e, const []));
    }
    return out;
  }

  /// [t] and all its supertypes, nearest first (breadth-first, no repeats).
  List<InterfaceType> allSupertypes(InterfaceType t) {
    final out = <InterfaceType>[];
    final seen = <DartClassInfo>{};
    final queue = <InterfaceType>[t];
    while (queue.isNotEmpty) {
      final c = queue.removeAt(0);
      if (!seen.add(c.element.info)) continue;
      out.add(c);
      queue.addAll(directSupertypes(c));
    }
    return out;
  }

  /// The instantiation of [target] in [t]'s hierarchy (e.g. `Iterable<E>`
  /// of a `List<int>` → `Iterable<int>`).
  InterfaceType? asInstanceOf(DType t, String targetName, {String? libraryScheme}) {
    if (t is! InterfaceType) return null;
    for (final s in allSupertypes(t)) {
      if (s.element.name == targetName && (libraryScheme == null || s.element.library.uri.scheme == libraryScheme)) {
        return s;
      }
    }
    return null;
  }

  // ----- members -------------------------------------------------------------

  /// Looks up instance member [name] on [t] (inherited members included).
  MemberElement? lookupMember(DType t, String name, {bool setter = false}) {
    if (t is InterfaceType) {
      for (final s in allSupertypes(t)) {
        final m = _declaredMember(s, name, setter: setter, wantStatic: false);
        if (m != null) return m;
      }
      return null;
    }
    if (t is FunctionType && name == 'call') {
      return null;
    }
    return null;
  }

  /// Static member [name] declared on [c].
  MemberElement? lookupStatic(ClassElement c, String name) =>
      _declaredMember(InterfaceType(c, [for (final _ in c.typeParameters) dynamicType]), name,
          setter: false, wantStatic: true);

  MemberElement? _declaredMember(InterfaceType owner, String name, {required bool setter, required bool wantStatic}) {
    final info = owner.element.info;
    final ctx = TypeContext(owner.element.library, environment(owner));
    DartMethod? setterMethod;
    for (final m in info.methods) {
      if (m.name != name || m.isStatic != wantStatic) continue;
      if (m.kind == DartMethodKind.setter) {
        setterMethod = m;
        continue;
      }
      if (!setter || m.kind != DartMethodKind.getter) return _methodMember(owner.element, m, ctx);
    }
    for (final f in info.fields) {
      if (f.name != name || f.isStatic != wantStatic) continue;
      return MemberElement(owner.element, name, MemberKind.field, fieldType(owner.element, f, ctx),
          field: f, isStatic: f.isStatic);
    }
    if (setterMethod != null) return _methodMember(owner.element, setterMethod, ctx);
    if (setter) {
      for (final m in info.methods) {
        if (m.name == name && m.isStatic == wantStatic && m.kind == DartMethodKind.getter) {
          return _methodMember(owner.element, m, ctx);
        }
      }
    }
    return null;
  }

  MemberElement _methodMember(ClassElement owner, DartMethod m, TypeContext ctx) {
    switch (m.kind) {
      case DartMethodKind.getter:
        return MemberElement(owner, m.name, MemberKind.getter, resolveTypeString(m.returnType, ctx),
            method: m, isStatic: m.isStatic);
      case DartMethodKind.setter:
        final t = m.parameters.isEmpty ? dynamicType : resolveTypeString(m.parameters.first.type, ctx);
        return MemberElement(owner, m.name, MemberKind.setter, t, method: m, isStatic: m.isStatic);
      case DartMethodKind.method:
      case DartMethodKind.operator:
        return MemberElement(owner, m.name, MemberKind.method, functionTypeOf(m.returnType, m.typeParameters, m.parameters, ctx),
            method: m, isStatic: m.isStatic);
    }
  }

  /// Every instance member visible on [t] (nearest declaration wins), for
  /// completions. Private members are excluded unless [includePrivate].
  List<MemberElement> allMembers(DType t, {bool includePrivate = false}) {
    if (t is! InterfaceType) return const [];
    final byName = <String, MemberElement>{};
    for (final s in allSupertypes(t)) {
      final info = s.element.info;
      final ctx = TypeContext(s.element.library, environment(s));
      for (final f in info.fields) {
        if (f.isStatic || (!includePrivate && f.name.startsWith('_'))) continue;
        byName.putIfAbsent(
            f.name, () => MemberElement(s.element, f.name, MemberKind.field, fieldType(s.element, f, ctx), field: f));
      }
      for (final m in info.methods) {
        if (m.isStatic || m.kind == DartMethodKind.operator || (!includePrivate && m.name.startsWith('_'))) continue;
        if (m.kind == DartMethodKind.setter) {
          if (info.methods.any((x) => x.name == m.name && x.kind == DartMethodKind.getter)) continue;
        }
        byName.putIfAbsent(m.name, () => _methodMember(s.element, m, ctx));
      }
    }
    return byName.values.toList();
  }

  FunctionType functionTypeOf(
      String? returnType, String? typeParameters, List<DartParameter> params, TypeContext ctx) {
    final tps = parseTypeParameterNames(typeParameters);
    final inner = ctx.withVariables({for (final p in tps) p: TypeParameterType(p)});
    return FunctionType(
      returnType == null ? dynamicType : resolveTypeString(returnType, inner),
      [
        for (final p in params)
          ParameterInfo(p.name, p.type == null ? dynamicType : resolveTypeString(p.type, inner),
              isNamed: p.isNamed, isOptional: p.isOptionalPositional || (p.isNamed && !p.isRequired), isRequired: p.isRequired),
      ],
      typeParameters: tps,
    );
  }

  /// The type of field [f] of [owner]: declared, or inferred from its
  /// initializer.
  DType fieldType(ClassElement owner, DartField f, TypeContext ctx) {
    if (f.type != null) return resolveTypeString(f.type, ctx);
    final cached = _inferred[f];
    if (cached != null) return cached;
    if (!_inferring.add(f)) return dynamicType;
    try {
      final init = f.initializerExpression;
      final t = init == null ? dynamicType : inferExpression(init, ctx, owner: owner);
      return _inferred[f] = t;
    } finally {
      _inferring.remove(f);
    }
  }

  /// The type of top-level variable [v].
  DType variableType(LibraryNode lib, DartTopLevelVariable v) {
    final ctx = TypeContext(lib);
    if (v.type != null) return resolveTypeString(v.type, ctx);
    final cached = _inferred[v];
    if (cached != null) return cached;
    if (!_inferring.add(v)) return dynamicType;
    try {
      final init = v.initializerExpression;
      return _inferred[v] = init == null ? dynamicType : inferExpression(init, ctx);
    } finally {
      _inferring.remove(v);
    }
  }

  // ----- initializer inference ------------------------------------------------

  /// Infers the static type of a scanned constant-ish expression (field and
  /// variable initializers).
  DType inferExpression(ConstExpr e, TypeContext ctx, {ClassElement? owner}) {
    switch (e) {
      case StringLiteral():
        return coreType('String');
      case IntLiteral():
        return coreType('int');
      case DoubleLiteral():
        return coreType('double');
      case BoolLiteral():
        return coreType('bool');
      case NullLiteral():
        return const NeverType(true);
      case ListLiteral(:final typeArgument, :final elements):
        return coreType('List', [_elementType(typeArgument, elements, ctx, owner)]);
      case SetLiteral(:final typeArgument, :final elements):
        return coreType('Set', [_elementType(typeArgument, elements, ctx, owner)]);
      case MapLiteral(:final typeArguments, :final entries):
        if (typeArguments != null) {
          final t = resolveTypeString('Map$typeArguments', ctx);
          if (t is InterfaceType) return t;
        }
        if (entries.isEmpty) return coreType('Map', [dynamicType, dynamicType]);
        return coreType('Map', [
          _lub([for (final en in entries) inferExpression(en.key, ctx, owner: owner)]),
          _lub([for (final en in entries) inferExpression(en.value, ctx, owner: owner)]),
        ]);
      case Identifier(:final name, :final prefix):
        if (prefix == null && owner != null) {
          final m = lookupMember(InterfaceType(owner, [for (final p in owner.typeParameters) TypeParameterType(p)]), name);
          if (m != null) return m.valueType;
        }
        final e2 = resolveName(ctx.library, name, prefix: prefix);
        if (e2 == null) return dynamicType;
        if (e2.variable != null) return variableType(e2.library, e2.variable!);
        if (e2.function != null) {
          final f = e2.function!;
          return functionTypeOf(f.returnType, f.typeParameters, f.parameters, TypeContext(e2.library));
        }
        if (e2.classInfo != null) return coreType('Type');
        return dynamicType;
      case PropertyAccess(:final target, :final name):
        if (target is Identifier) {
          final cls = resolveName(ctx.library, target.name, prefix: target.prefix);
          if (cls?.classInfo != null) {
            final c = classElement(cls!.library, cls.classInfo!);
            if (c.info.kind == DartClassKind.enumDecl && c.info.enumValues.any((v) => v.name == name)) {
              return InterfaceType(c, const []);
            }
            final s = lookupStatic(c, name);
            if (s != null) return s.valueType;
          }
        }
        final t = inferExpression(target, ctx, owner: owner);
        return lookupMember(t, name)?.valueType ?? dynamicType;
      case Instantiation():
        return _inferInvocation(e, ctx, owner);
      case FunctionReference(:final target):
        return inferExpression(target, ctx, owner: owner);
      case SpreadElement():
      case RawExpr():
        return dynamicType;
    }
  }

  DType _elementType(String? typeArgument, List<ConstExpr> elements, TypeContext ctx, ClassElement? owner) {
    if (typeArgument != null) {
      var s = typeArgument.trim();
      if (s.startsWith('<') && s.endsWith('>')) s = s.substring(1, s.length - 1);
      return resolveTypeString(s, ctx);
    }
    if (elements.isEmpty) return dynamicType;
    return _lub([for (final el in elements) inferExpression(el, ctx, owner: owner)]);
  }

  /// A simplified least upper bound: equal types, nullable unions, numbers.
  DType _lub(List<DType> types) {
    if (types.isEmpty) return dynamicType;
    var nullable = false;
    final nonNull = <DType>[];
    for (final t in types) {
      if (t is NeverType && t.isNullable) {
        nullable = true;
        continue;
      }
      if (t.isNullable) nullable = true;
      nonNull.add(t.withNullability(false));
    }
    if (nonNull.isEmpty) return const NeverType(true);
    final first = nonNull.first;
    if (nonNull.every((t) => t.display == first.display)) return first.withNullability(nullable);
    if (nonNull.every((t) => t is InterfaceType && (t.name == 'int' || t.name == 'double' || t.name == 'num'))) {
      return coreType('num', const [], nullable);
    }
    return coreType('Object', const [], nullable);
  }

  DType _inferInvocation(Instantiation e, TypeContext ctx, ClassElement? owner) {
    final explicit = <DType>[];
    final ta = e.typeArguments;
    if (ta != null) {
      for (final s in _splitTypeArgs(ta)) {
        explicit.add(resolveTypeString(s, ctx));
      }
    }
    final args = [for (final a in e.arguments.positional) inferExpression(a, ctx, owner: owner)];
    final named = {for (final n in e.arguments.named.entries) n.key: inferExpression(n.value, ctx, owner: owner)};

    // `a.b.c(...)` chains: typeName holds every segment but the last.
    final segments = e.typeName.split('.');
    final head = segments.first;
    final rest = [...segments.skip(1), if (e.constructorName != null) e.constructorName!];

    // Member of the enclosing class (`foo()` inside a field initializer).
    if (e.prefix == null && owner != null && segments.length == 1) {
      final self = InterfaceType(owner, [for (final p in owner.typeParameters) TypeParameterType(p)]);
      final m = lookupMember(self, head);
      if (m != null) {
        return _applyCallChain(m.valueType, rest, explicit, args, named);
      }
    }
    final top = resolveName(ctx.library, head, prefix: e.prefix);
    if (top == null) return dynamicType;
    final cls = top.classInfo;
    if (cls != null) {
      final c = classElement(top.library, cls);
      if (rest.isNotEmpty) {
        // Named constructor or static method.
        final s = lookupStatic(c, rest.first);
        if (s != null) return _applyCallChain(s.valueType, rest.skip(1).toList(), explicit, args, named, invoke: true);
        // Named constructor: an instance of the class.
      }
      if (explicit.length == c.typeParameters.length) return InterfaceType(c, explicit);
      return InterfaceType(c, _inferConstructorArgs(c, rest.isEmpty ? null : rest.first, args));
    }
    final td = top.typedef;
    if (td != null) {
      final t = _expandTypedef(top.library, td, explicit, false);
      return t;
    }
    final fn = top.function;
    if (fn != null) {
      final ft = functionTypeOf(fn.returnType, fn.typeParameters, fn.parameters, TypeContext(top.library));
      return _applyCallChain(ft, rest, explicit, args, named, invoke: true);
    }
    final v = top.variable;
    if (v != null) {
      final vt = variableType(top.library, v);
      return _applyCallChain(vt, rest, explicit, args, named, invokeCall: true);
    }
    return dynamicType;
  }

  /// Applies `.member` accesses then invokes the final callee with [args].
  DType _applyCallChain(DType start, List<String> rest, List<DType> explicit, List<DType> args,
      Map<String, DType> named,
      {bool invoke = false, bool invokeCall = false}) {
    var t = start;
    if (rest.isEmpty) {
      if (invoke && t is FunctionType) return instantiateCall(t, explicit, args, named).returnType;
      if (invokeCall || invoke) return invokeType(t, explicit, args, named);
      return t;
    }
    for (var i = 0; i < rest.length; i++) {
      final m = lookupMember(t, rest[i]);
      if (m == null) return dynamicType;
      if (i == rest.length - 1) {
        final mt = m.valueType;
        if (mt is FunctionType) return instantiateCall(mt, explicit, args, named).returnType;
        return invokeType(mt, explicit, args, named);
      }
      t = m.valueType;
    }
    return t;
  }

  /// Result of invoking a value of type [t] (function, or object with `call`).
  DType invokeType(DType t, List<DType> explicit, List<DType> args, Map<String, DType> named) {
    if (t is FunctionType) return instantiateCall(t, explicit, args, named).returnType;
    final call = lookupMember(t, 'call');
    final ct = call?.valueType;
    if (ct is FunctionType) return instantiateCall(ct, explicit, args, named).returnType;
    return dynamicType;
  }

  /// Instantiates a generic function type for a call with [args]: explicit
  /// type arguments, else inferred by matching parameter types against
  /// argument types; unresolved type variables become `dynamic`.
  FunctionType instantiateCall(FunctionType f, List<DType> explicit, List<DType> args, Map<String, DType> named) {
    if (f.typeParameters.isEmpty) return f;
    final env = <String, DType>{};
    if (explicit.length == f.typeParameters.length) {
      for (var i = 0; i < explicit.length; i++) {
        env[f.typeParameters[i]] = explicit[i];
      }
    } else {
      final positional = [for (final p in f.parameters) if (!p.isNamed) p];
      for (var i = 0; i < args.length && i < positional.length; i++) {
        _unify(positional[i].type, args[i], env);
      }
      for (final p in f.parameters) {
        final a = named[p.name];
        if (p.isNamed && a != null) _unify(p.type, a, env);
      }
    }
    for (final tp in f.typeParameters) {
      env.putIfAbsent(tp, () => dynamicType);
    }
    return FunctionType(
      substitute(f.returnType, env),
      [for (final p in f.parameters) ParameterInfo(p.name, substitute(p.type, env), isNamed: p.isNamed, isOptional: p.isOptional, isRequired: p.isRequired)],
    );
  }

  void _unify(DType param, DType arg, Map<String, DType> env) {
    if (param is TypeParameterType) {
      if (!env.containsKey(param.name) && !arg.isDynamic) {
        env[param.name] = param.isNullable ? arg.withNullability(false) : arg;
      }
      return;
    }
    if (param is InterfaceType && arg is InterfaceType) {
      final asParam = asInstanceOf(arg, param.element.name);
      if (asParam == null) return;
      for (var i = 0; i < param.typeArguments.length && i < asParam.typeArguments.length; i++) {
        _unify(param.typeArguments[i], asParam.typeArguments[i], env);
      }
    }
    if (param is FunctionType && arg is FunctionType) {
      _unify(param.returnType, arg.returnType, env);
    }
  }

  /// Instantiates generic class [c] from `(parameter type, argument type)`
  /// constraints, the parameter types written in [c]'s library in terms of
  /// its type parameters (the inputs of a directive's type constructor and
  /// the types of the expressions bound to them). Type parameters nothing
  /// constrains are instantiated to their bounds (`dynamic` without one), as
  /// Dart infers the call of a type constructor.
  InterfaceType inferInstance(ClassElement c, Iterable<(String, DType)> constraints) {
    if (c.typeParameters.isEmpty) return InterfaceType(c, const []);
    final ctx = TypeContext(c.library, {for (final p in c.typeParameters) p: TypeParameterType(p)});
    final env = <String, DType>{};
    for (final (param, arg) in constraints) {
      _unify(resolveTypeString(param, ctx), arg, env);
    }
    final declared = parseTypeParameters(c.info.typeParameters) ?? const [];
    final args = <DType>[];
    for (final p in c.typeParameters) {
      var t = env[p];
      if (t == null) {
        String? bound;
        for (final d in declared) {
          if (d.name == p) bound = d.bound;
        }
        t = bound == null
            ? dynamicType
            : resolveTypeString(
                bound, TypeContext(c.library, {for (final q in c.typeParameters) q: env[q] ?? dynamicType}));
      }
      args.add(t);
    }
    return InterfaceType(c, args);
  }

  List<DType> _inferConstructorArgs(ClassElement c, String? ctorName, List<DType> args) {
    if (c.typeParameters.isEmpty) return const [];
    DartConstructor? ctor;
    for (final k in c.info.constructors) {
      if (k.name == ctorName) ctor = k;
    }
    final env = <String, DType>{};
    if (ctor != null) {
      final ctx = TypeContext(c.library, {for (final p in c.typeParameters) p: TypeParameterType(p)});
      final positional = [for (final p in ctor.parameters) if (!p.isNamed) p];
      for (var i = 0; i < args.length && i < positional.length; i++) {
        final p = positional[i];
        String? typeText = p.type;
        if (typeText == null && p.isInitializingFormal) typeText = c.info.field(p.name)?.type;
        if (typeText == null) continue;
        _unify(resolveTypeString(typeText, ctx), args[i], env);
      }
    }
    return [for (final p in c.typeParameters) env[p] ?? dynamicType];
  }

  static List<String> _splitTypeArgs(String src) {
    var s = src.trim();
    if (s.startsWith('<') && s.endsWith('>')) s = s.substring(1, s.length - 1);
    final out = <String>[];
    var depth = 0;
    var start = 0;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '<' || ch == '(' || ch == '[' || ch == '{') depth++;
      if (ch == '>' || ch == ')' || ch == ']' || ch == '}') depth--;
      if (ch == ',' && depth == 0) {
        out.add(s.substring(start, i).trim());
        start = i + 1;
      }
    }
    final last = s.substring(start).trim();
    if (last.isNotEmpty) out.add(last);
    return out;
  }

  /// Replaces unbound type variables of [t] using [env].
  DType substitute(DType t, Map<String, DType> env) {
    if (env.isEmpty) return t;
    switch (t) {
      case TypeParameterType(:final name, :final isNullable):
        final r = env[name];
        if (r == null) return t;
        return isNullable ? r.withNullability(true) : r;
      case InterfaceType(:final element, :final typeArguments, :final isNullable, :final alias):
        return InterfaceType(element, [for (final a in typeArguments) substitute(a, env)], isNullable, alias);
      case FunctionType(:final returnType, :final parameters, :final typeParameters, :final isNullable):
        final inner = {...env}..removeWhere((k, _) => typeParameters.contains(k));
        return FunctionType(
          substitute(returnType, inner),
          [for (final p in parameters) ParameterInfo(p.name, substitute(p.type, inner), isNamed: p.isNamed, isOptional: p.isOptional, isRequired: p.isRequired)],
          typeParameters: typeParameters,
          isNullable: isNullable,
        );
      default:
        return t;
    }
  }

  // ----- well-known shapes ------------------------------------------------------

  /// Element type of an iterable (`List<Hero>` → `Hero`), or dynamic.
  DType iterableElementType(DType t) {
    final it = asInstanceOf(t.withNullability(false), 'Iterable', libraryScheme: 'dart');
    if (it == null || it.typeArguments.isEmpty) return dynamicType;
    return it.typeArguments.first;
  }

  bool isSubtypeNamed(DType t, String name) => asInstanceOf(t.withNullability(false), name) != null;
}

/// Recursive-descent parser for type annotations as written in source.
class _TypeParser {
  _TypeParser(this.s, this.ts, this.ctx);

  final String s;
  final TypeSystem ts;
  final TypeContext ctx;
  int i = 0;

  bool get atEnd => i >= s.length;

  void skipWs() {
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        i++;
      } else if (c == 0x2F && i + 1 < s.length && s.codeUnitAt(i + 1) == 0x2F) {
        while (i < s.length && s.codeUnitAt(i) != 0x0A) {
          i++;
        }
      } else if (c == 0x2F && i + 1 < s.length && s.codeUnitAt(i + 1) == 0x2A) {
        final e = s.indexOf('*/', i + 2);
        i = e < 0 ? s.length : e + 2;
      } else {
        break;
      }
    }
  }

  bool peek(String t) {
    skipWs();
    return s.startsWith(t, i);
  }

  bool accept(String t) {
    if (peek(t)) {
      i += t.length;
      return true;
    }
    return false;
  }

  void expect(String t) {
    if (!accept(t)) throw const FormatException('unexpected');
  }

  String? identifier() {
    skipWs();
    final start = i;
    while (i < s.length) {
      final c = s.codeUnitAt(i);
      final ok = (c >= 0x61 && c <= 0x7A) ||
          (c >= 0x41 && c <= 0x5A) ||
          c == 0x5F ||
          c == 0x24 ||
          (i > start && c >= 0x30 && c <= 0x39);
      if (!ok) break;
      i++;
    }
    return i > start ? s.substring(start, i) : null;
  }

  bool _isWordAt(String w) {
    skipWs();
    if (!s.startsWith(w, i)) return false;
    final e = i + w.length;
    if (e >= s.length) return true;
    final c = s.codeUnitAt(e);
    return !((c >= 0x61 && c <= 0x7A) || (c >= 0x41 && c <= 0x5A) || c == 0x5F || c == 0x24 || (c >= 0x30 && c <= 0x39));
  }

  DType parseType() {
    DType t;
    if (_isWordAt('Function')) {
      t = dynamicType;
    } else {
      t = _parsePrimary();
    }
    while (_isWordAt('Function')) {
      i += 'Function'.length;
      t = _parseFunctionTail(t);
    }
    return t;
  }

  DType _parseFunctionTail(DType returnType) {
    var tps = const <String>[];
    if (peek('<')) {
      final start = i;
      _skipBalanced('<', '>');
      tps = parseTypeParameterNames(s.substring(start, i));
    }
    final inner = tps.isEmpty ? ctx : ctx.withVariables({for (final n in tps) n: TypeParameterType(n)});
    final sub = _TypeParser(s, ts, inner)..i = i;
    final params = sub._parseParameterList();
    i = sub.i;
    final nullable = accept('?');
    return FunctionType(returnType, params, typeParameters: tps, isNullable: nullable);
  }

  void _skipBalanced(String open, String close) {
    expect(open);
    var depth = 1;
    while (i < s.length && depth > 0) {
      final c = s[i];
      if (c == open) depth++;
      if (c == close) depth--;
      i++;
    }
  }

  List<ParameterInfo> _parseParameterList() {
    expect('(');
    final out = <ParameterInfo>[];
    var optional = false;
    var named = false;
    var index = 0;
    while (!peek(')')) {
      if (accept('[')) {
        optional = true;
        continue;
      }
      if (accept('{')) {
        named = true;
        continue;
      }
      if (accept(']') || accept('}')) continue;
      if (accept(',')) continue;
      var required = !optional && !named;
      if (_isWordAt('required')) {
        i += 'required'.length;
        required = true;
      }
      if (_isWordAt('covariant')) i += 'covariant'.length;
      final type = parseType();
      final name = identifier() ?? 'p$index';
      // Default values are not part of function types; skip defensively.
      out.add(ParameterInfo(name, type, isNamed: named, isOptional: optional || (named && !required), isRequired: required));
      index++;
      if (atEnd) throw const FormatException('unterminated');
    }
    expect(')');
    return out;
  }

  DType _parsePrimary() {
    if (peek('(')) {
      // Record type: kept verbatim.
      final start = i;
      _skipBalanced('(', ')');
      final text = s.substring(start, i);
      final nullable = accept('?');
      return UnknownType(text, nullable);
    }
    final first = identifier();
    if (first == null) throw const FormatException('identifier expected');
    String? prefix;
    var name = first;
    if (peek('.') && !s.startsWith('..', i)) {
      i++;
      final second = identifier();
      if (second == null) throw const FormatException('identifier expected');
      prefix = first;
      name = second;
    }
    final args = <DType>[];
    if (accept('<')) {
      while (true) {
        args.add(parseType());
        if (accept(',')) continue;
        expect('>');
        break;
      }
    }
    final nullable = accept('?');
    return ts._namedType(prefix, name, args, nullable, ctx);
  }
}

