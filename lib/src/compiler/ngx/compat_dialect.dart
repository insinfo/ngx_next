// The AngularDart dialect of the ngx compiler: rules for classes annotated
// with the annotations of the AngularDart compatibility layer
// (`package:ngx_next/compat/ngdart/angular.dart`), following ngcompiler
// 3.0.0-dev.3 (BSD license, see lib/src/compat/LICENSE) and its package:web
// fork ngx_compiler 9.0.0-dev.2.
//
// The dialect is selected per class by the library declaring its annotation
// ([MetadataExtractor.isCompatLibrary]); Angular-dialect and
// AngularDart-dialect components compile to the same definitions and use
// each other.
library;

import '../dart_scanner/dart_scanner.dart';
import 'program.dart';

/// Whether [lib] (or the library owning the part [lib]) imports [dartUri]
/// with [prefix] in a way that makes [name] visible.
bool _importsDart(LibraryNode lib, String dartUri, String? prefix, String name) {
  final owner = lib.partOwner ?? lib;
  for (final d in owner.info.directives) {
    if (d.kind != DartDirectiveKind.import || d.uri != dartUri || d.prefix != prefix) continue;
    if (d.show.isNotEmpty && !d.show.contains(name)) continue;
    if (d.hide.contains(name)) continue;
    return true;
  }
  return false;
}

/// Splits `p.Name<...>?` into its prefix and name (type arguments and `?`
/// dropped).
(String?, String) splitTypeName(String type) {
  var t = type.trim();
  if (t.endsWith('?')) t = t.substring(0, t.length - 1).trim();
  final lt = t.indexOf('<');
  if (lt >= 0) t = t.substring(0, lt).trim();
  final dot = t.indexOf('.');
  if (dot < 0) return (null, t);
  return (t.substring(0, dot), t.substring(dot + 1));
}

/// The type argument of `List<X>` / `Iterable<X>` (null for other types).
String? iterableElementType(String type) {
  var t = type.trim();
  if (t.endsWith('?')) t = t.substring(0, t.length - 1).trim();
  final m = RegExp(r'^(?:List|Iterable)\s*<(.*)>$').firstMatch(t);
  return m?.group(1)?.trim();
}

/// Whether [type] (source text, in the scope of [lib]) is a DOM element
/// type: `Element` or a `...Element` class of `dart:html` / `dart:svg`
/// (ngdart) or `package:web` (ngx_dart), such as `HtmlElement`,
/// `DivElement` or `HTMLInputElement`. ngcompiler's `isElementType`
/// (find_components.dart) checks assignability to `Element`; without an
/// analyzer the element classes are recognized by name and declaring
/// library.
bool isDomElementType(Program program, LibraryNode lib, String? type) {
  if (type == null) return false;
  final (prefix, name) = splitTypeName(type);
  if (name != 'Element' && !(name.endsWith('Element') && name.length > 'Element'.length)) return false;
  final Declaration? decl;
  try {
    decl = program.resolve(lib, name, prefix: prefix);
  } on ProgramError {
    return false;
  }
  if (decl != null) {
    final uri = decl.library.uri;
    return uri.scheme == 'package' && uri.pathSegments.first == 'web';
  }
  return _importsDart(lib, 'dart:html', prefix, name) || _importsDart(lib, 'dart:svg', prefix, name);
}

/// Whether [type] is one of the element types AngularDart injects as the
/// host element: `Element` and `HtmlElement` of `dart:html` (ngcompiler
/// `provider_parser.dart`), `Element` and `HTMLElement` of `package:web`
/// (ngx_compiler `identifiers.dart`). Other element types are looked up in
/// the injectors (and fail with "No provider", as in AngularDart).
bool isHostElementType(Program program, LibraryNode lib, String? type) {
  if (type == null) return false;
  final (_, name) = splitTypeName(type);
  if (name != 'Element' && name != 'HtmlElement' && name != 'HTMLElement') return false;
  return isDomElementType(program, lib, type);
}

/// What the providers of AngularDart metadata construct: the classes whose
/// constructors and the functions whose parameters the compiler resolves
/// (ngcompiler's `analyzer/di/providers.dart`), found by following the
/// provider expressions through const lists of other libraries.
class CompatProviderTargets {
  /// Classes created by `ClassProvider`s (or bare types), with the
  /// library whose scope names them.
  final Map<String, (LibraryNode, DartClassInfo)> classes = {};

  /// Functions of `FactoryProvider`s without `deps:` (`Declaration`s of
  /// top-level functions, or `Class.staticMethod`), with the declaring
  /// library and parameters.
  final Map<String, (LibraryNode, String, List<DartParameter>)> functions = {};

  /// Provider entries the scanner could not follow (diagnostics).
  final List<(LibraryNode, ConstExpr)> unresolved = [];
}

/// Collects the [CompatProviderTargets] of provider expressions.
class CompatProviderScanner {
  CompatProviderScanner(this.program);
  final Program program;
  final CompatProviderTargets targets = CompatProviderTargets();
  final Set<String> _visitedVariables = {};

  static const Set<String> _providerClasses = {
    'Provider', 'ClassProvider', 'ExistingProvider', 'FactoryProvider', 'ValueProvider', 'Module', //
  };

  Declaration? _resolve(LibraryNode lib, String name, String? prefix) {
    try {
      return program.resolve(lib, name, prefix: prefix);
    } on ProgramError {
      return null;
    }
  }

  bool _isCompatDi(Declaration d) {
    final uri = d.library.uri;
    return uri.scheme == 'package' &&
        uri.pathSegments.length > 2 &&
        uri.pathSegments[0] == 'ngx_next' &&
        uri.pathSegments[1] == 'src' &&
        uri.pathSegments[2] == 'compat';
  }

  /// Scans [e], an expression of [lib].
  void scan(LibraryNode lib, ConstExpr e) {
    switch (e) {
      case ListLiteral(:final elements):
        for (final el in elements) {
          scan(lib, el);
        }
      case SpreadElement(:final expression):
        scan(lib, expression);
      case Identifier(:final name, :final prefix):
        _reference(lib, e, name, prefix);
      case PropertyAccess(:final target, :final name) when target is Identifier && target.prefix == null:
        // `prefix.name` (the scanner reads `p.x` as a property access when
        // `p` is not known to be a prefix).
        if (lib.info.importPrefixes.contains(target.name) ||
            (lib.partOwner?.info.importPrefixes.contains(target.name) ?? false)) {
          _reference(lib, e, name, target.name);
        }
      case Instantiation():
        _instantiation(lib, e);
      default:
        break;
    }
  }

  void _reference(LibraryNode lib, ConstExpr e, String name, String? prefix) {
    final decl = _resolve(lib, name, prefix);
    if (decl == null) {
      targets.unresolved.add((lib, e));
      return;
    }
    switch (decl.kind) {
      case DeclarationKind.classLike:
        // A bare type: `ClassProvider(T)` (ngcompiler providers.dart).
        _addClass(decl);
      case DeclarationKind.variable:
        final key = '${decl.library.uri}#${decl.name}';
        if (!_visitedVariables.add(key)) return;
        for (final unit in [decl.library, ...program.partsOf(decl.library)]) {
          for (final v in unit.info.variables) {
            final init = v.initializerExpression;
            if (v.name == decl.name && init != null) scan(unit, init);
          }
        }
      default:
        break;
    }
  }

  void _addClass(Declaration decl) {
    final info = decl.classInfo;
    if (info == null || info.kind != DartClassKind.classDecl) return;
    targets.classes.putIfAbsent('${decl.library.uri}#${decl.name}', () => (decl.library, info));
  }

  void _instantiation(LibraryNode lib, Instantiation e) {
    // `ClassProvider(...)`, `ClassProvider.forToken(...)`, `p.ClassProvider(...)`.
    final String typeName;
    final String? prefix;
    if (e.prefix != null) {
      typeName = e.typeName;
      prefix = e.prefix;
    } else if (e.typeName.contains('.')) {
      final dot = e.typeName.indexOf('.');
      prefix = e.typeName.substring(0, dot);
      typeName = e.typeName.substring(dot + 1);
    } else {
      typeName = e.typeName;
      prefix = null;
    }
    final decl = _resolve(lib, typeName, prefix);
    final isProvide = typeName == 'provide' && decl != null && _isCompatDi(decl);
    if (decl == null || (!isProvide && (!_providerClasses.contains(typeName) || !_isCompatDi(decl)))) return;
    final args = e.arguments;
    final named = args.named;
    final positional = args.positional;
    switch (isProvide ? 'Provider' : typeName) {
      case 'Module':
        for (final k in const ['include', 'provide']) {
          final v = named[k];
          if (v != null) scan(lib, v);
        }
      case 'ClassProvider':
        final useClass = named['useClass'];
        if (useClass != null) {
          _typeTarget(lib, useClass);
        } else if (positional.isNotEmpty && e.constructorName == null) {
          _typeTarget(lib, positional.first);
        }
      case 'FactoryProvider':
        if (positional.length > 1 && named['deps'] == null) _functionTarget(lib, positional[1]);
      case 'Provider':
        final useClass = named['useClass'];
        final useFactory = named['useFactory'];
        if (useClass != null) {
          _typeTarget(lib, useClass);
        } else if (useFactory != null) {
          if (named['deps'] == null) _functionTarget(lib, useFactory);
        } else if (named['useValue'] == null && named['useExisting'] == null && positional.isNotEmpty) {
          _typeTarget(lib, positional.first);
        }
      default:
        break;
    }
  }

  void _typeTarget(LibraryNode lib, ConstExpr e) {
    final (name, prefix) = switch (e) {
      Identifier(:final name, :final prefix) => (name, prefix),
      PropertyAccess(target: Identifier(name: final p, prefix: null), :final name) => (name, p),
      _ => ('', null),
    };
    if (name.isEmpty) {
      targets.unresolved.add((lib, e));
      return;
    }
    final decl = _resolve(lib, name, prefix);
    if (decl == null || decl.kind != DeclarationKind.classLike) {
      // A token (OpaqueToken) as the first argument is not a class.
      if (decl == null) targets.unresolved.add((lib, e));
      return;
    }
    _addClass(decl);
  }

  void _functionTarget(LibraryNode lib, ConstExpr e) {
    switch (e) {
      case Identifier(:final name, :final prefix):
        final decl = _resolve(lib, name, prefix);
        if (decl == null || decl.kind != DeclarationKind.function) {
          targets.unresolved.add((lib, e));
          return;
        }
        for (final unit in [decl.library, ...program.partsOf(decl.library)]) {
          for (final f in unit.info.functions) {
            if (f.name == name && f.kind == DartMethodKind.method) {
              targets.functions.putIfAbsent('${decl.library.uri}#$name', () => (unit, name, f.parameters));
            }
          }
        }
      case PropertyAccess(:final target, :final name):
        // `Class.staticMethod` or `prefix.function` / `prefix.Class.staticMethod`.
        final (cls, prefix) = switch (target) {
          Identifier(:final name, :final prefix) => (name, prefix),
          _ => ('', null),
        };
        if (cls.isEmpty) {
          targets.unresolved.add((lib, e));
          return;
        }
        final asPrefix = prefix == null &&
            (lib.info.importPrefixes.contains(cls) || (lib.partOwner?.info.importPrefixes.contains(cls) ?? false));
        if (asPrefix) {
          _functionTarget(lib, Identifier(name, cls, e.offset, e.end));
          return;
        }
        final decl = _resolve(lib, cls, prefix);
        final info = decl?.classInfo;
        if (decl == null || info == null) {
          targets.unresolved.add((lib, e));
          return;
        }
        for (final m in info.methods) {
          if (m.name == name && m.isStatic && m.kind == DartMethodKind.method) {
            final unit = _unitOf(decl.library, info);
            targets.functions.putIfAbsent('${decl.library.uri}#$cls.$name', () => (unit, '$cls.$name', m.parameters));
          }
        }
      default:
        // A closure or another expression: called with `deps:` or without
        // arguments at run time.
        break;
    }
  }

  /// The unit (library or part) declaring [info].
  LibraryNode _unitOf(LibraryNode library, DartClassInfo info) {
    for (final unit in [library, ...program.partsOf(library)]) {
      if (unit.info.classes.contains(info)) return unit;
    }
    return library;
  }

  /// The unit (library or part) declaring the class [info] of [library].
  LibraryNode unitOfClass(LibraryNode library, DartClassInfo info) => _unitOf(library, info);
}
