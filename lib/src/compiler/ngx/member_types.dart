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

  /// The instance member [name] of [c], declared in [library].
  MemberType? memberOf(LibraryNode library, DartClassInfo c, String name) {
    final hierarchy = <(LibraryNode, DartClassInfo)>[];
    final complete = _linearize(library, c, hierarchy, {});
    MemberType? found;
    var writable = !complete;
    for (final (unit, info) in hierarchy) {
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

  static String _unbracketed(String s) =>
      s.startsWith('<') && s.endsWith('>') ? s.substring(1, s.length - 1) : s;

  static String _text(LibraryNode unit, ConstExpr e) => unit.source.substring(e.offset, e.end);
}
