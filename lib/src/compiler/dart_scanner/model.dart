/// Data model produced by the structural Dart scanner.
///
/// Every node carries `offset`/`end` (UTF-16 code unit offsets into the
/// scanned source) so that later compiler stages can report diagnostics with
/// precise locations.
library;

/// A recoverable problem found while scanning. The scanner never throws on
/// malformed input; it records one of these and resynchronizes.
final class DartScanError {
  final String message;
  final int offset;
  final int end;

  const DartScanError(this.message, this.offset, this.end);

  @override
  String toString() => 'DartScanError($offset..$end: $message)';
}

// ---------------------------------------------------------------------------
// Library level
// ---------------------------------------------------------------------------

/// The result of scanning one Dart compilation unit.
final class DartLibraryInfo {
  final String uri;

  /// Name given by a `library a.b;` directive, if any.
  final String? libraryName;
  final List<DartDirective> directives;
  final List<DartClassInfo> classes;
  final List<DartTopLevelVariable> variables;
  final List<DartFunctionInfo> functions;

  /// Names of `typedef` declarations (their bodies are not analyzed).
  final List<DartTypedefInfo> typedefs;
  final List<DartScanError> errors;

  DartLibraryInfo({
    required this.uri,
    required this.libraryName,
    required this.directives,
    required this.classes,
    required this.variables,
    required this.functions,
    required this.typedefs,
    required this.errors,
  });

  Iterable<DartDirective> get imports =>
      directives.where((d) => d.kind == DartDirectiveKind.import);
  Iterable<DartDirective> get exports =>
      directives.where((d) => d.kind == DartDirectiveKind.export);
  Iterable<DartDirective> get parts =>
      directives.where((d) => d.kind == DartDirectiveKind.part);

  /// The `part of` directive, if this unit is a part file.
  DartDirective? get partOf {
    for (final d in directives) {
      if (d.kind == DartDirectiveKind.partOf) return d;
    }
    return null;
  }

  /// Import prefixes declared by this library (`import 'x' as p;`).
  Set<String> get importPrefixes => {
        for (final d in directives)
          if (d.kind == DartDirectiveKind.import && d.prefix != null) d.prefix!,
      };

  DartClassInfo? classNamed(String name) {
    for (final c in classes) {
      if (c.name == name) return c;
    }
    return null;
  }

  /// Classes (of any kind) annotated with at least one of [annotationNames].
  Iterable<DartClassInfo> classesAnnotatedWith(Set<String> annotationNames) =>
      classes.where(
          (c) => c.annotations.any((a) => annotationNames.contains(a.name)));

  bool get hasErrors => errors.isNotEmpty;
}

enum DartDirectiveKind { import, export, part, partOf, library }

/// `if (dart.library.io) 'io.dart'` clause of a configurable import/export.
final class DartDirectiveConfiguration {
  /// Dotted name tested, e.g. `dart.library.io`.
  final String name;

  /// Value compared against (`== 'true'`), or null when absent.
  final String? value;
  final String uri;

  const DartDirectiveConfiguration(this.name, this.value, this.uri);

  @override
  String toString() => 'if ($name${value == null ? '' : ' == $value'}) $uri';
}

final class DartDirective {
  final DartDirectiveKind kind;

  /// The URI string. For `part of a.b;` (and `library a.b;`) this holds the
  /// dotted library name instead and [isNameReference] is true.
  final String uri;
  final bool isNameReference;
  final String? prefix;
  final bool deferred;
  final List<String> show;
  final List<String> hide;
  final List<DartDirectiveConfiguration> configurations;
  final List<DartAnnotation> annotations;
  final int offset;
  final int end;

  DartDirective({
    required this.kind,
    required this.uri,
    this.isNameReference = false,
    this.prefix,
    this.deferred = false,
    List<String>? show,
    List<String>? hide,
    List<DartDirectiveConfiguration>? configurations,
    List<DartAnnotation>? annotations,
    required this.offset,
    required this.end,
  })  : show = show ?? const [],
        hide = hide ?? const [],
        configurations = configurations ?? const [],
        annotations = annotations ?? const [];

  @override
  String toString() => 'DartDirective(${kind.name} $uri'
      '${prefix == null ? '' : ' as $prefix'}'
      '${deferred ? ' deferred' : ''}'
      '${show.isEmpty ? '' : ' show ${show.join(', ')}'}'
      '${hide.isEmpty ? '' : ' hide ${hide.join(', ')}'})';
}

// ---------------------------------------------------------------------------
// Declarations
// ---------------------------------------------------------------------------

enum DartClassKind {
  classDecl,

  /// `class A = B with C;`
  mixinApplication,
  mixinDecl,
  enumDecl,
  extensionDecl,
  extensionTypeDecl,
}

final class DartEnumValue {
  final String name;
  final List<DartAnnotation> annotations;

  /// Named constructor used (`a.named(...)`), if any.
  final String? constructorName;
  final String? typeArguments;
  final DartArguments? arguments;
  final int offset;
  final int end;

  DartEnumValue({
    required this.name,
    required this.annotations,
    this.constructorName,
    this.typeArguments,
    this.arguments,
    required this.offset,
    required this.end,
  });

  @override
  String toString() => 'DartEnumValue($name)';
}

final class DartClassInfo {
  final DartClassKind kind;

  /// Class name. Empty for an unnamed `extension on T`.
  final String name;

  /// Modifiers in source order (`abstract`, `base`, `final`, `sealed`,
  /// `interface`, `mixin`, `augment`, `macro`, ...).
  final List<String> modifiers;

  /// `<T extends Object>` source text including angle brackets.
  final String? typeParameters;

  /// `extends` clause type (source text).
  final String? superclass;
  final List<String> interfaces;
  final List<String> mixins;

  /// `on` clause types of a mixin, or the extended type of an extension.
  final List<String> onTypes;

  /// For extension types: the representation field type and name.
  final String? representationType;
  final String? representationName;
  final List<DartAnnotation> annotations;
  final List<DartConstructor> constructors;
  final List<DartField> fields;
  final List<DartMethod> methods;
  final List<DartEnumValue> enumValues;
  final String? docComment;
  final int offset;
  final int end;
  final int nameOffset;

  /// Offsets of the `{` and `}` of the body (-1 for mixin applications).
  final int bodyOffset;
  final int bodyEnd;

  DartClassInfo({
    required this.kind,
    required this.name,
    required this.modifiers,
    this.typeParameters,
    this.superclass,
    required this.interfaces,
    required this.mixins,
    required this.onTypes,
    this.representationType,
    this.representationName,
    required this.annotations,
    required this.constructors,
    required this.fields,
    required this.methods,
    required this.enumValues,
    this.docComment,
    required this.offset,
    required this.end,
    required this.nameOffset,
    required this.bodyOffset,
    required this.bodyEnd,
  });

  bool get isAbstract => modifiers.contains('abstract');
  bool get isBase => modifiers.contains('base');
  bool get isFinal => modifiers.contains('final');
  bool get isSealed => modifiers.contains('sealed');
  bool get isInterface => modifiers.contains('interface');

  /// `mixin class` (not a plain `mixin` declaration).
  bool get isMixinClass =>
      kind == DartClassKind.classDecl && modifiers.contains('mixin');
  bool get isAugment => modifiers.contains('augment');

  bool get isEnum => kind == DartClassKind.enumDecl;
  bool get isMixin => kind == DartClassKind.mixinDecl;
  bool get isExtension => kind == DartClassKind.extensionDecl;
  bool get isExtensionType => kind == DartClassKind.extensionTypeDecl;

  /// First annotation with the given simple [name] (ignoring import prefix).
  DartAnnotation? annotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }

  bool hasAnnotation(String name) => annotation(name) != null;

  DartConstructor? get unnamedConstructor {
    for (final c in constructors) {
      if (c.name == null) return c;
    }
    return null;
  }

  DartField? field(String name) {
    for (final f in fields) {
      if (f.name == name) return f;
    }
    return null;
  }

  DartMethod? method(String name) {
    for (final m in methods) {
      if (m.name == name) return m;
    }
    return null;
  }

  @override
  String toString() => 'DartClassInfo(${kind.name} $name)';
}

/// An annotation such as `@Component(...)`, `@ng.Input('x')` or `@override`.
final class DartAnnotation {
  /// Simple name: `Component` for `@ng.Component(...)`.
  final String name;

  /// Import prefix (`ng` in `@ng.Component`), only set when the first
  /// identifier is a known import prefix of the library.
  final String? prefix;

  /// Named constructor (`@Foo.bar()`), or the trailing identifier of a
  /// constant reference like `@Foo.bar`.
  final String? constructorName;

  /// `<int>` in `@Foo<int>()`.
  final String? typeArguments;

  /// Null when the annotation has no argument list (`@override`).
  final DartArguments? arguments;
  final int offset;
  final int end;

  const DartAnnotation({
    required this.name,
    this.prefix,
    this.constructorName,
    this.typeArguments,
    this.arguments,
    required this.offset,
    required this.end,
  });

  /// Full dotted name as written, without the `@` and arguments.
  String get qualifiedName => [
        if (prefix != null) prefix,
        name,
        if (constructorName != null) constructorName,
      ].join('.');

  /// Convenience: the named argument [key], if present.
  ConstExpr? operator [](String key) => arguments?.named[key];

  @override
  String toString() =>
      '@$qualifiedName${typeArguments ?? ''}${arguments ?? ''}';
}

final class DartArguments {
  final List<ConstExpr> positional;
  final Map<String, ConstExpr> named;

  /// Offsets of the parentheses.
  final int offset;
  final int end;

  DartArguments(this.positional, this.named, this.offset, this.end);

  bool get isEmpty => positional.isEmpty && named.isEmpty;

  @override
  String toString() => '(${[
        ...positional.map((e) => '$e'),
        for (final e in named.entries) '${e.key}: ${e.value}',
      ].join(', ')})';
}

/// Shared shape of fields and top-level variables.
abstract base class DartVariable {
  final String name;

  /// Declared type text, null when inferred (`var`, `final x = ...`).
  final String? type;
  final List<DartAnnotation> annotations;
  final bool isStatic;
  final bool isFinal;
  final bool isConst;
  final bool isLate;
  final bool isExternal;
  final bool isCovariant;
  final bool isAbstract;

  /// Initializer source text (after `=`), trimmed.
  final String? initializer;

  /// Dotted callee of the initializer when it is a single invocation, e.g.
  /// `input`, `input.required`, `inject`, `signal`, `EventEmitter`.
  final String? initializerCallee;

  /// Type argument text of that invocation, e.g. `<String>`.
  final String? initializerTypeArgs;
  final DartArguments? initializerArguments;

  /// The initializer as a constant-ish expression, when it could be parsed
  /// cheaply (literal, identifier chain, invocation); null otherwise.
  final ConstExpr? initializerExpression;
  final String? docComment;
  final int offset;
  final int end;
  final int nameOffset;

  DartVariable({
    required this.name,
    this.type,
    required this.annotations,
    this.isStatic = false,
    this.isFinal = false,
    this.isConst = false,
    this.isLate = false,
    this.isExternal = false,
    this.isCovariant = false,
    this.isAbstract = false,
    this.initializer,
    this.initializerCallee,
    this.initializerTypeArgs,
    this.initializerArguments,
    this.initializerExpression,
    this.docComment,
    required this.offset,
    required this.end,
    required this.nameOffset,
  });

  bool get isLateFinal => isLate && isFinal;

  DartAnnotation? annotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }

  bool hasAnnotation(String name) => annotation(name) != null;
}

final class DartField extends DartVariable {
  DartField({
    required super.name,
    super.type,
    required super.annotations,
    super.isStatic,
    super.isFinal,
    super.isConst,
    super.isLate,
    super.isExternal,
    super.isCovariant,
    super.isAbstract,
    super.initializer,
    super.initializerCallee,
    super.initializerTypeArgs,
    super.initializerArguments,
    super.initializerExpression,
    super.docComment,
    required super.offset,
    required super.end,
    required super.nameOffset,
  });

  @override
  String toString() => 'DartField(${type ?? 'var'} $name'
      '${initializer == null ? '' : ' = $initializer'})';
}

final class DartTopLevelVariable extends DartVariable {
  DartTopLevelVariable({
    required super.name,
    super.type,
    required super.annotations,
    super.isFinal,
    super.isConst,
    super.isLate,
    super.isExternal,
    super.initializer,
    super.initializerCallee,
    super.initializerTypeArgs,
    super.initializerArguments,
    super.initializerExpression,
    super.docComment,
    required super.offset,
    required super.end,
    required super.nameOffset,
  });

  @override
  String toString() => 'DartTopLevelVariable(${type ?? 'var'} $name)';
}

final class DartParameter {
  final String name;

  /// Declared type text. For old-style function-typed parameters
  /// (`void cb(int x)`) this is rewritten as `void Function(int x)`.
  final String? type;
  final bool isNamed;
  final bool isOptionalPositional;

  /// True for `required` named parameters and for mandatory positional ones.
  final bool isRequired;
  final bool isInitializingFormal;
  final bool isSuperFormal;
  final bool isCovariant;
  final bool isFinal;
  final String? defaultValue;
  final List<DartAnnotation> annotations;
  final int offset;
  final int end;
  final int nameOffset;

  DartParameter({
    required this.name,
    this.type,
    this.isNamed = false,
    this.isOptionalPositional = false,
    this.isRequired = false,
    this.isInitializingFormal = false,
    this.isSuperFormal = false,
    this.isCovariant = false,
    this.isFinal = false,
    this.defaultValue,
    required this.annotations,
    required this.offset,
    required this.end,
    required this.nameOffset,
  });

  bool get isPositional => !isNamed;

  DartAnnotation? annotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }

  bool hasAnnotation(String name) => annotation(name) != null;

  @override
  String toString() => 'DartParameter('
      '${isRequired && isNamed ? 'required ' : ''}'
      '${type == null ? '' : '$type '}'
      '${isInitializingFormal ? 'this.' : isSuperFormal ? 'super.' : ''}$name'
      '${defaultValue == null ? '' : ' = $defaultValue'})';
}

final class DartConstructor {
  /// Null for the unnamed constructor; `named` for `Foo.named(...)`.
  final String? name;
  final bool isConst;
  final bool isFactory;
  final bool isExternal;
  final List<DartParameter> parameters;

  /// Redirect target: `Bar.baz` for `factory Foo() = Bar.baz;`, or
  /// `this.other` for `Foo() : this.other();`.
  final String? redirect;

  /// Source of the initializer list (after `:`), if any.
  final String? initializers;
  final List<DartAnnotation> annotations;
  final String? docComment;
  final int offset;
  final int end;
  final int nameOffset;

  DartConstructor({
    this.name,
    this.isConst = false,
    this.isFactory = false,
    this.isExternal = false,
    required this.parameters,
    this.redirect,
    this.initializers,
    required this.annotations,
    this.docComment,
    required this.offset,
    required this.end,
    required this.nameOffset,
  });

  @override
  String toString() => 'DartConstructor(${isConst ? 'const ' : ''}'
      '${isFactory ? 'factory ' : ''}${name ?? '<unnamed>'}'
      '(${parameters.join(', ')}))';
}

enum DartMethodKind { method, getter, setter, operator }

final class DartMethod {
  /// Method name; for operators the operator text (`==`, `[]=`, `unary-`).
  final String name;
  final DartMethodKind kind;
  final bool isStatic;

  /// No body (`;`) and not external.
  final bool isAbstract;
  final bool isExternal;
  final String? returnType;
  final String? typeParameters;
  final List<DartParameter> parameters;
  final List<DartAnnotation> annotations;

  /// `async`, `async*`, `sync*`, or null.
  final String? asyncModifier;
  final String? docComment;
  final int offset;
  final int end;
  final int nameOffset;

  DartMethod({
    required this.name,
    required this.kind,
    this.isStatic = false,
    this.isAbstract = false,
    this.isExternal = false,
    this.returnType,
    this.typeParameters,
    required this.parameters,
    required this.annotations,
    this.asyncModifier,
    this.docComment,
    required this.offset,
    required this.end,
    required this.nameOffset,
  });

  bool get isGetter => kind == DartMethodKind.getter;
  bool get isSetter => kind == DartMethodKind.setter;
  bool get isOperator => kind == DartMethodKind.operator;

  DartAnnotation? annotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }

  bool hasAnnotation(String name) => annotation(name) != null;

  @override
  String toString() => 'DartMethod(${kind.name} ${returnType ?? ''} $name)';
}

/// A top-level function, getter or setter.
final class DartFunctionInfo {
  final String name;
  final DartMethodKind kind;
  final bool isExternal;
  final String? returnType;
  final String? typeParameters;
  final List<DartParameter> parameters;
  final List<DartAnnotation> annotations;
  final String? asyncModifier;
  final String? docComment;
  final int offset;
  final int end;
  final int nameOffset;

  DartFunctionInfo({
    required this.name,
    required this.kind,
    this.isExternal = false,
    this.returnType,
    this.typeParameters,
    required this.parameters,
    required this.annotations,
    this.asyncModifier,
    this.docComment,
    required this.offset,
    required this.end,
    required this.nameOffset,
  });

  bool get isGetter => kind == DartMethodKind.getter;
  bool get isSetter => kind == DartMethodKind.setter;

  DartAnnotation? annotation(String name) {
    for (final a in annotations) {
      if (a.name == name) return a;
    }
    return null;
  }

  @override
  String toString() => 'DartFunctionInfo(${returnType ?? ''} $name)';
}

final class DartTypedefInfo {
  final String name;
  final String? typeParameters;
  final List<DartAnnotation> annotations;
  final int offset;
  final int end;
  final int nameOffset;

  DartTypedefInfo({
    required this.name,
    this.typeParameters,
    required this.annotations,
    required this.offset,
    required this.end,
    required this.nameOffset,
  });

  @override
  String toString() => 'DartTypedefInfo($name)';
}

// ---------------------------------------------------------------------------
// Constant-ish expressions
// ---------------------------------------------------------------------------

/// A (mostly) constant expression evaluated syntactically. Anything the
/// scanner does not understand becomes a [RawExpr] carrying its source.
sealed class ConstExpr {
  final int offset;
  final int end;

  const ConstExpr(this.offset, this.end);

  /// Converts literal trees to plain Dart values (String, int, double, bool,
  /// null, List, Map, Set). Returns null for nodes that have no literal
  /// value (identifiers, instantiations, raw expressions, interpolated
  /// strings) and for collections containing such nodes.
  Object? toValue() => null;
}

/// One piece of a string literal: either literal text or an interpolated
/// expression (`$name` or `${expr}`; [value] then holds the expression
/// source without the `$`/`${}` delimiters).
final class StringPart {
  final String value;
  final bool isExpression;
  final int offset;
  final int end;

  const StringPart(this.value, this.isExpression, this.offset, this.end);

  @override
  String toString() => isExpression ? '\${$value}' : value;
}

final class StringLiteral extends ConstExpr {
  /// Decoded value (escapes processed, adjacent strings concatenated). If the
  /// literal is interpolated, interpolations are kept as their raw source
  /// (`$x` / `${expr}`).
  final String value;
  final bool isInterpolated;

  /// Parts of the literal; only populated when [isInterpolated].
  final List<StringPart> parts;

  /// True if every adjacent piece was a raw string.
  final bool isRaw;

  /// True if any piece was triple quoted.
  final bool isMultiline;

  /// Original source (only kept when [isInterpolated]).
  final String? source;

  const StringLiteral(
    this.value,
    super.offset,
    super.end, {
    this.isInterpolated = false,
    this.parts = const [],
    this.isRaw = false,
    this.isMultiline = false,
    this.source,
  });

  @override
  Object? toValue() => isInterpolated ? null : value;

  @override
  String toString() => isInterpolated ? (source ?? value) : _quote(value);
}

String _quote(String s) {
  final b = StringBuffer("'");
  for (final c in s.runes) {
    switch (c) {
      case 0x0A:
        b.write(r'\n');
      case 0x0D:
        b.write(r'\r');
      case 0x09:
        b.write(r'\t');
      case 0x27:
        b.write(r"\'");
      case 0x5C:
        b.write(r'\\');
      case 0x24:
        b.write(r'\$');
      default:
        b.writeCharCode(c);
    }
  }
  b.write("'");
  return b.toString();
}

final class IntLiteral extends ConstExpr {
  final int value;
  const IntLiteral(this.value, super.offset, super.end);
  @override
  Object? toValue() => value;
  @override
  String toString() => '$value';
}

final class DoubleLiteral extends ConstExpr {
  final double value;
  const DoubleLiteral(this.value, super.offset, super.end);
  @override
  Object? toValue() => value;
  @override
  String toString() => '$value';
}

final class BoolLiteral extends ConstExpr {
  final bool value;
  const BoolLiteral(this.value, super.offset, super.end);
  @override
  Object? toValue() => value;
  @override
  String toString() => '$value';
}

final class NullLiteral extends ConstExpr {
  const NullLiteral(super.offset, super.end);
  @override
  String toString() => 'null';
}

/// `...x` / `...?x` inside a collection literal.
final class SpreadElement extends ConstExpr {
  final ConstExpr expression;
  final bool isNullAware;
  const SpreadElement(
      this.expression, this.isNullAware, super.offset, super.end);
  @override
  String toString() => '...${isNullAware ? '?' : ''}$expression';
}

final class ListLiteral extends ConstExpr {
  final List<ConstExpr> elements;

  /// `<T>` source text, e.g. `<Type>`.
  final String? typeArgument;
  final bool isConst;
  const ListLiteral(this.elements, this.typeArgument, super.offset, super.end,
      {this.isConst = false});

  @override
  Object? toValue() {
    final out = <Object?>[];
    for (final e in elements) {
      if (e is SpreadElement || e is RawExpr) return null;
      out.add(e.toValue());
    }
    return out;
  }

  @override
  String toString() => '${typeArgument ?? ''}[${elements.join(', ')}]';
}

final class SetLiteral extends ConstExpr {
  final List<ConstExpr> elements;
  final String? typeArgument;
  final bool isConst;
  const SetLiteral(this.elements, this.typeArgument, super.offset, super.end,
      {this.isConst = false});

  @override
  Object? toValue() {
    final out = <Object?>{};
    for (final e in elements) {
      if (e is SpreadElement || e is RawExpr) return null;
      out.add(e.toValue());
    }
    return out;
  }

  @override
  String toString() => '${typeArgument ?? ''}{${elements.join(', ')}}';
}

final class MapEntryExpr {
  final ConstExpr key;
  final ConstExpr value;
  const MapEntryExpr(this.key, this.value);
  @override
  String toString() => '$key: $value';
}

final class MapLiteral extends ConstExpr {
  final List<MapEntryExpr> entries;

  /// Spread / `if` / `for` elements in source order relative to nothing;
  /// kept separately because they are not key/value pairs.
  final List<ConstExpr> otherElements;
  final String? typeArguments;
  final bool isConst;
  const MapLiteral(this.entries, this.typeArguments, super.offset, super.end,
      {this.isConst = false, this.otherElements = const []});

  /// Entry with a string key equal to [key].
  ConstExpr? operator [](String key) {
    for (final e in entries) {
      final k = e.key;
      if (k is StringLiteral && !k.isInterpolated && k.value == key) {
        return e.value;
      }
    }
    return null;
  }

  @override
  Object? toValue() {
    if (otherElements.isNotEmpty) return null;
    final out = <Object?, Object?>{};
    for (final e in entries) {
      out[e.key.toValue()] = e.value.toValue();
    }
    return out;
  }

  @override
  String toString() => '${typeArguments ?? ''}{${entries.join(', ')}}';
}

/// A simple identifier, optionally qualified by an import prefix.
final class Identifier extends ConstExpr {
  final String name;
  final String? prefix;
  const Identifier(this.name, this.prefix, super.offset, super.end);

  String get qualifiedName => prefix == null ? name : '$prefix.$name';
  @override
  String toString() => qualifiedName;
}

/// `target.name`, e.g. `ChangeDetectionStrategy.onPush`.
final class PropertyAccess extends ConstExpr {
  final ConstExpr target;
  final String name;
  const PropertyAccess(this.target, this.name, super.offset, super.end);

  /// Full dotted name when the target is an identifier chain.
  String? get dottedName {
    final t = target;
    if (t is Identifier) return '${t.qualifiedName}.$name';
    if (t is PropertyAccess) {
      final d = t.dottedName;
      return d == null ? null : '$d.$name';
    }
    return null;
  }

  @override
  String toString() => '$target.$name';
}

/// A call of an identifier chain: `Foo(...)`, `const Foo.named(...)`,
/// `p.Foo<int>(...)`, `inject(Service)`, `input.required<String>()`.
/// Syntactically a constructor call and a function call look the same.
///
/// For chains longer than `Type.name` (e.g. `a.b.c(...)`), [typeName] holds
/// every segment but the last (`a.b`) and [constructorName] the last (`c`).
final class Instantiation extends ConstExpr {
  final String typeName;
  final String? prefix;
  final String? constructorName;

  /// `<...>` source text, wherever it appeared in the callee.
  final String? typeArguments;
  final DartArguments arguments;
  final bool isConst;
  final bool isNew;

  const Instantiation(this.typeName, this.prefix, this.constructorName,
      this.typeArguments, this.arguments, super.offset, super.end,
      {this.isConst = false, this.isNew = false});

  /// Dotted callee without type arguments, e.g. `input.required`.
  String get callee => [
        if (prefix != null) prefix,
        typeName,
        if (constructorName != null) constructorName,
      ].join('.');

  @override
  String toString() =>
      '${isConst ? 'const ' : ''}$callee${typeArguments ?? ''}$arguments';
}

/// Generic instantiation without a call, e.g. `foo<int>` or `Foo<int>.new`.
final class FunctionReference extends ConstExpr {
  final ConstExpr target;
  final String typeArguments;
  const FunctionReference(
      this.target, this.typeArguments, super.offset, super.end);
  @override
  String toString() => '$target$typeArguments';
}

/// Fallback for expressions the scanner does not evaluate.
final class RawExpr extends ConstExpr {
  final String source;
  const RawExpr(this.source, super.offset, super.end);
  @override
  String toString() => source;
}
