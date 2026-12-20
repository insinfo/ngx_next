// The declared types of the members a template reads, as far as the
// declarations tell: what the code generator needs to know before Dart infers
// the types of the code it generates (ngtsc asks TypeScript's checker).
import '../dart_scanner/dart_scanner.dart';
import 'compat_dialect.dart' show splitTypeName;
import 'metadata.dart' show initializerCalleeOf, mentionsTypeParameter, parseTypeParameters, splitTypeArguments;
import 'program.dart';

/// A type as written in the source of [unit].
class SourceType {
  const SourceType(this.text, this.unit);
  final String text;
  final LibraryNode unit;

  /// The class the type names, without its prefix and type arguments.
  String get name => splitTypeName(text).$2;

  List<String> get arguments {
    var t = text.trim();
    if (t.endsWith('?')) t = t.substring(0, t.length - 1).trimRight();
    final lt = t.indexOf('<');
    return lt < 0 || !t.endsWith('>') ? const [] : splitTypeArguments(t.substring(lt + 1, t.length - 1));
  }

  SourceType? argument(int index) => index < arguments.length ? SourceType(arguments[index], unit) : null;

  bool get isNullable => text.trimRight().endsWith('?');

  bool get isWritableSignal => name == 'WritableSignal' || name == 'ModelSignal';
  bool get isSignal => isWritableSignal || name == 'Signal' || name == 'InputSignal' || name == 'InputSignalWithTransform';

  /// The type of the elements of an iterable.
  SourceType? get element => switch (name) {
        'List' || 'Iterable' || 'Set' || 'QueryList' || 'Queue' => argument(0),
        _ => null,
      };
}

/// A member of a class.
class MemberType {
  const MemberType(this.type, {this.isMethod = false, this.isReadOnly = false});

  /// The type of the property, or the return type of the method; null when the
  /// declaration does not tell.
  final SourceType? type;
  final bool isMethod;

  /// Whether the property has no setter.
  final bool isReadOnly;
}

/// Finds the members of classes, inherited ones included.
class MemberTypes {
  const MemberTypes(this.program);
  final Program program;

  /// The instance member [name] of the class [type] names, or null when it is
  /// unknown.
  MemberType? memberOfType(SourceType type, String name) {
    final (library, info) = _classOf(type.unit, type.text) ?? (null, null);
    return library == null ? null : memberOf(library, info!, name);
  }

  /// [c], declared in [library], and its supertypes as far as they are known,
  /// most derived first.
  List<(LibraryNode, DartClassInfo)> hierarchy(LibraryNode library, DartClassInfo c) {
    final out = <(LibraryNode, DartClassInfo)>[];
    _linearize(library, c, out, {});
    return out;
  }

  /// Whether [type] names a type alias, which may stand for any type.
  bool isAlias(SourceType type) {
    final (prefix, name) = splitTypeName(type.text);
    try {
      return program.resolve(type.unit, name, prefix: prefix)?.kind == DeclarationKind.typedef;
    } on ProgramError {
      return true;
    }
  }

  /// Whether the member [name] of [c] (declared in [library]), or of the
  /// superclasses and mixins it inherits from, always has the same value: a
  /// `final` or `const` field, an enum value or a method, torn off. Null
  /// without such a member.
  bool? isImmutable(LibraryNode library, DartClassInfo c, String name, [Set<DartClassInfo>? seen]) {
    if (!(seen ??= {}).add(c)) return null;
    for (final v in c.enumValues) {
      if (v.name == name) return true;
    }
    for (final f in c.fields) {
      if (f.name == name) return f.isFinal || f.isConst;
    }
    for (final m in c.methods) {
      if (m.name == name && !m.isSetter) return m.kind == DartMethodKind.method;
    }
    for (final t in [...c.mixins.reversed, if (c.superclass != null) c.superclass!]) {
      final (unit, info) = _classOf(library, t) ?? (null, null);
      final found = unit == null ? null : isImmutable(unit, info!, name, seen);
      if (found != null) return found;
    }
    return null;
  }

  /// [isImmutable] of the members of the class [type] names.
  bool? isImmutableOf(SourceType type, String name) {
    final (library, info) = _classOf(type.unit, type.text) ?? (null, null);
    return library == null ? null : isImmutable(library, info!, name);
  }

  /// The instance member [name] of [c], declared in [library].
  MemberType? memberOf(LibraryNode library, DartClassInfo c, String name) {
    final supertypes = <(LibraryNode, DartClassInfo)>[];
    final complete = _linearize(library, c, supertypes, {});
    MemberType? found;
    var writable = !complete;
    for (final (unit, info) in supertypes) {
      for (final f in info.fields) {
        if (f.name != name || f.isStatic) continue;
        if (!f.isFinal || f.isLate && f.initializer == null) writable = true;
        found ??= MemberType(_known(info, f.type == null ? _inferred(unit, f.initializerExpression) : SourceType(f.type!, unit)));
      }
      for (final m in info.methods) {
        if (m.name != name || m.isStatic) continue;
        if (m.isSetter) {
          writable = true;
        } else {
          found ??= MemberType(_known(info, m.returnType == null ? null : SourceType(m.returnType!, unit)),
              isMethod: m.kind == DartMethodKind.method);
        }
      }
    }
    return found == null ? null : MemberType(found.type, isMethod: found.isMethod, isReadOnly: !writable);
  }

  /// [type], unless it mentions a type parameter of [c].
  static SourceType? _known(DartClassInfo c, SourceType? type) {
    if (type == null || parseTypeParameters(c.typeParameters) == null) return type;
    final names = {for (final p in parseTypeParameters(c.typeParameters)!) p.name};
    return mentionsTypeParameter(type.text, names) ? null : type;
  }

  (LibraryNode, DartClassInfo)? _classOf(LibraryNode unit, String type) {
    final (prefix, name) = splitTypeName(type);
    try {
      final decl = program.resolve(unit, name, prefix: prefix);
      final info = decl?.classInfo;
      return info == null ? null : (decl!.library, info);
    } on ProgramError {
      return null;
    }
  }

  /// Lists [c] and its supertypes, most derived first. Returns false when
  /// some of them are unknown.
  bool _linearize(
      LibraryNode unit, DartClassInfo c, List<(LibraryNode, DartClassInfo)> out, Set<DartClassInfo> seen) {
    if (!seen.add(c)) return true;
    out.add((unit, c));
    var complete = true;
    for (final t in [...c.mixins.reversed, if (c.superclass != null) c.superclass!, ...c.interfaces, ...c.onTypes]) {
      final found = _classOf(unit, t);
      complete = found != null && _linearize(found.$1, found.$2, out, seen) && complete;
    }
    return complete;
  }

  /// The type of a member initialized with [e].
  SourceType? _inferred(LibraryNode unit, ConstExpr? e) {
    switch (e) {
      case Instantiation():
        final arguments = e.typeArguments ?? '';
        final first = e.arguments.positional.firstOrNull;
        final callee = initializerCalleeOf(program, unit, e.callee);
        switch (callee) {
          case 'signal' || 'linkedSignal' || 'model' || 'model.required':
            if (arguments.isNotEmpty) return SourceType('WritableSignal$arguments', unit);
            final value = callee == 'linkedSignal' ? null : _inferred(unit, first);
            return SourceType(value == null ? 'WritableSignal' : 'WritableSignal<${value.text}>', value?.unit ?? unit);
          case 'computed' || 'input' || 'input.required':
            return SourceType('Signal$arguments', unit);
          case 'inject':
            if (arguments.isNotEmpty) return SourceType(arguments.substring(1, arguments.length - 1), unit);
            return first is Identifier || first is PropertyAccess ? SourceType(_text(unit, first!), unit) : null;
        }
        final (library, info) = _classOf(unit, e.callee) ?? (null, null);
        if (library != null) return SourceType('${e.callee}$arguments', unit);
        // `Foo.named()`.
        final dot = e.callee.lastIndexOf('.');
        if (dot > 0 && _classOf(unit, e.callee.substring(0, dot)) != null) {
          return SourceType('${e.callee.substring(0, dot)}$arguments', unit);
        }
        return info == null ? _returnType(unit, e.callee) : null;
      case ListLiteral():
        if (e.typeArgument case final argument?) return SourceType('List<${_unbracketed(argument)}>', unit);
        final element = _inferred(unit, e.elements.firstOrNull);
        return element == null ? null : SourceType('List<${element.text}>', element.unit);
      default:
        return null;
    }
  }

  SourceType? _returnType(LibraryNode unit, String callee) {
    final (prefix, name) = splitTypeName(callee);
    final Declaration? decl;
    try {
      decl = program.resolve(unit, name, prefix: prefix);
    } on ProgramError {
      return null;
    }
    if (decl == null || decl.kind != DeclarationKind.function) return null;
    for (final u in [decl.library, ...program.partsOf(decl.library)]) {
      for (final f in u.info.functions) {
        if (f.name != name || f.kind != DartMethodKind.method) continue;
        return f.returnType == null || f.typeParameters != null ? null : SourceType(f.returnType!, u);
      }
    }
    return null;
  }

  /// The type of the first parameter of the function [e] names in [unit]: a
  /// function of a library or a static method.
  SourceType? parameterOf(LibraryNode unit, ConstExpr e) {
    final path = _text(unit, e).split('.');
    SourceType? first(LibraryNode library, String? typeParameters, List<DartParameter> parameters) {
      final type = typeParameters == null ? parameters.firstOrNull?.type : null;
      return type == null ? null : SourceType(type, library);
    }

    if (e is! Identifier && e is! PropertyAccess || path.length > 3) return null;
    try {
      final decl = path.length == 1
          ? program.resolve(unit, path.single)
          : path.length == 2
              ? program.resolve(unit, path[1], prefix: path[0])
              : null;
      if (decl?.kind == DeclarationKind.function) {
        for (final u in [decl!.library, ...program.partsOf(decl.library)]) {
          for (final f in u.info.functions) {
            if (f.name == path.last && f.kind == DartMethodKind.method) return first(u, f.typeParameters, f.parameters);
          }
        }
        return null;
      }
    } on ProgramError {
      return null;
    }
    if (path.length == 1) return null;
    final (library, info) = _classOf(unit, path.sublist(0, path.length - 1).join('.')) ?? (null, null);
    if (library == null) return null;
    for (final m in info!.methods) {
      if (m.name == path.last && m.isStatic && m.kind == DartMethodKind.method) {
        return first(library, m.typeParameters, m.parameters);
      }
    }
    return null;
  }

  static String _unbracketed(String s) =>
      s.startsWith('<') && s.endsWith('>') ? s.substring(1, s.length - 1) : s;

  static String _text(LibraryNode unit, ConstExpr e) => unit.source.substring(e.offset, e.end);
}
