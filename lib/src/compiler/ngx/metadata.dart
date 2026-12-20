// Extraction of directive/component/pipe/injectable metadata from scanned
// Dart classes. Mirrors ngtsc's annotations/directive, component, pipe and
// injectable handlers (and ng-analyze's analyzer/directive.rs, component.rs,
// input_output.rs, host_binding.rs, queries.rs) for Dart sources.
import '../core.dart';
import '../dart_scanner/dart_scanner.dart';
import '../directive_matching.dart';
import 'compat_dialect.dart';
import 'initializer_checks.dart';
import 'member_types.dart';
import 'program.dart';

/// A diagnostic attached to a source location.
class NgxDiagnostic {
  NgxDiagnostic(this.library, this.offset, this.end, this.message,
      {this.isError = true, this.code, this.filePath, this.fileText});

  final LibraryNode library;
  final int offset;
  final int end;
  final String message;
  final bool isError;
  final String? code;

  /// For diagnostics in external resources (templateUrl, styleUrls): the
  /// file and its text; [offset]/[end] are then relative to [fileText].
  final String? filePath;
  final String? fileText;

  ({int line, int column}) get location {
    final src = fileText ?? library.source;
    var line = 1;
    var lineStart = 0;
    final limit = offset < src.length ? offset : src.length;
    for (var i = 0; i < limit; i++) {
      if (src.codeUnitAt(i) == 10) {
        line++;
        lineStart = i + 1;
      }
    }
    return (line: line, column: limit - lineStart + 1);
  }

  @override
  String toString() {
    final loc = location;
    return '${filePath ?? library.path}:${loc.line}:${loc.column}: ${isError ? 'error' : 'warning'}'
        '${code == null ? '' : ' $code'}: $message';
  }
}

enum InputKind { field, setter, signal, model }

/// Kinds of Angular template guards (`TemplateGuardMeta.type`).
enum TemplateGuardKind {
  /// `ngTemplateGuard_x = 'binding'`: the bound expression itself narrows
  /// the template (NgIf: rendered only while the expression is truthy).
  binding,

  /// `ngTemplateGuard_x(dir, value)`: the guard's return type is the type
  /// the bound expression has in the template (TypeScript's `value is X`).
  invocation,
}

/// A directive's `static ngTemplateContextGuard(dir, ctx)`: its return type
/// is the type of the context of the `<ng-template>` the directive is on
/// (TypeScript's `ctx is NgForOfContext<T>` type predicate). Generated views
/// call it with the directive instance and the view's context, and read the
/// template variables from the result.
class ContextGuardMeta {
  ContextGuardMeta(this.returnType, this.nonNullMembers);

  /// Return type source text (in the directive library's scope).
  final String? returnType;

  /// Members of the context type declared `NonNullInTemplate<X>`, non-null
  /// while the template renders (Angular's `Exclude<T, null | ...>` in
  /// NgIf's guard): generated views read them with `!`.
  final Set<String> nonNullMembers;
}

/// Where the types written in a superclass (or mixin) of a directive are
/// source text: the library of the superclass, whose type parameters stand
/// for the arguments its subclass gives them.
class InheritedTypeScope {
  InheritedTypeScope(this.unit, this.parameters, this.arguments, this.argumentScope);
  final LibraryNode unit;
  final List<String> parameters;

  /// The type arguments of [parameters], source text in [argumentScope];
  /// missing for a raw type.
  final List<String> arguments;

  /// The scope of the subclass, null for the directive itself.
  final InheritedTypeScope? argumentScope;

  /// [type] in the scope of the directive. [rewrite] maps the text of a type
  /// written in a library, except for the names it gets as the second
  /// argument (type parameters → their replacement), to the directive's.
  String resolve(String type, String Function(LibraryNode unit, String text, Map<String, String> names) rewrite) =>
      rewrite(unit, type, {
        for (var i = 0; i < parameters.length; i++)
          parameters[i]: i >= arguments.length
              ? 'dynamic'
              : argumentScope == null
                  ? arguments[i]
                  : argumentScope!.resolve(arguments[i], rewrite),
      });

  /// [type] with the type parameters replaced, the other names as written.
  String expand(String type) => resolve(type, (_, text, names) => substituteTypeParameters(text, names));
}

/// One parameter of a directive's type constructor.
class TypeCtorInput {
  TypeCtorInput(this.input, this.type, {this.boundType, this.scope});
  final InputMeta input;

  /// The input's write type (mentions type parameters of the class).
  final String type;

  /// Where [type] is written, when the input is inherited.
  final InheritedTypeScope? scope;

  /// For an input typed by a type parameter whose bound mentions other type
  /// parameters: that bound (nullable). The same expression is given as a
  /// second witness of this type so the other parameters are inferred.
  final String? boundType;

  /// Name of the type constructor parameter.
  String get parameter => input.classPropertyName;
  String get boundParameter => '${input.classPropertyName}\$bound';
}

class InputMeta {
  InputMeta({
    required this.classPropertyName,
    required this.bindingPropertyName,
    required this.kind,
    this.required = false,
    this.type,
    this.transformSource,
    this.transformUnit,
    this.transformParameter,
    this.transformInputType,
    this.typeScope,
  });

  final String classPropertyName;
  final String bindingPropertyName;
  final InputKind kind;
  final bool required;

  /// Declared Dart type of the field / setter parameter / signal type arg.
  final String? type;

  /// Source text of a `transform:` function, if any.
  final String? transformSource;

  /// The library (or part) [transformSource] is source of: that of the class
  /// declaring the input, which may be a superclass of another library.
  final LibraryNode? transformUnit;

  /// The type of the parameter of the `transform:` function of an annotation,
  /// when it is known.
  final SourceType? transformParameter;

  /// Write type of an input with transform (`input.withTransform<T, W>`).
  final String? transformInputType;

  /// Where [type] and [transformInputType] are written, for an input declared
  /// by a superclass; null for the directive itself.
  final InheritedTypeScope? typeScope;

  bool get isSignal => kind == InputKind.signal || kind == InputKind.model;

  /// Whether writing the input applies the `transform:` of its annotation.
  /// (Signal inputs apply their own.)
  bool get hasDecoratorTransform => !isSignal && transformSource != null;

  /// Suffix, after the class name, of the generated constant holding the
  /// `transform:` function: `FooNgTransform$disabled`. The function itself
  /// may only be named in the library of the directive.
  String get transformConstant => 'NgTransform\$$classPropertyName';
}

enum OutputKind {
  emitterRef,
  model,
  stream,

  /// An `OutputRef` or a `Stream`: the declaration does not tell.
  unknown,
}

class OutputMeta {
  OutputMeta({required this.classPropertyName, required this.bindingPropertyName, required this.kind, this.eventType});
  final String classPropertyName;
  final String bindingPropertyName;
  final OutputKind kind;
  final String? eventType;
}

/// Where a host binding or listener is declared: an entry of `host:` or an
/// annotation of a member.
class HostSource {
  const HostSource(this.unit, this.keyStart, this.keyEnd, this.start, this.end);

  /// The library (or part) declaring it, which may be that of a superclass.
  final LibraryNode unit;

  /// The range of its name, and that of its expression.
  final int keyStart;
  final int keyEnd;
  final int start;
  final int end;
}

class HostMeta {
  final Map<String, String> attributes = {};

  /// `[prop]` / `[attr.x]` / `[class.x]` / `[style.x]` binding → expression.
  final Map<String, String> properties = {};

  /// `(event)` → handler expression.
  final Map<String, String> listeners = {};

  /// Where the [properties] and the [listeners] are declared.
  final Map<String, HostSource> propertySources = {};
  final Map<String, HostSource> listenerSources = {};
}

class QueryMeta {
  QueryMeta({
    required this.unit,
    required this.propertyName,
    required this.predicate,
    required this.first,
    required this.descendants,
    required this.isSignal,
    this.read,
    this.isStatic = false,
    this.required = false,
    this.emitDistinctChangesOnly = true,
    this.memberType,
  });

  /// The library (or part) of the class declaring the query: the locator and
  /// the `read` token are source of it.
  final LibraryNode unit;
  final String propertyName;

  /// Declared type of the member a decorator query assigns (field type or
  /// setter parameter type), possibly of a superclass or mixin.
  final String? memberType;

  /// Either a list of template reference names or a type (source text).
  final Object predicate;
  final bool first;
  final bool descendants;
  final bool isSignal;
  final String? read;
  final bool isStatic;
  final bool required;
  final bool emitDistinctChangesOnly;
}

/// A dependency of a constructor parameter.
class DependencyMeta {
  DependencyMeta({
    required this.token,
    this.unit,
    required this.name,
    this.isNamed = false,
    this.optional = false,
    this.self = false,
    this.skipSelf = false,
    this.host = false,
    this.attributeName,
    this.compatKind,
    this.tokenValue = false,
  });

  /// Source text of the token (type name or `@Inject(TOKEN)` expression).
  final String token;

  /// The library (or part) [token] is source of, when it is not the one of
  /// the constructor: the type of a `super.x` parameter is written in the
  /// library of the superclass.
  final LibraryNode? unit;
  final String name;
  final bool isNamed;
  final bool optional;
  final bool self;
  final bool skipSelf;
  final bool host;

  /// For `@Attribute('x')`.
  final String? attributeName;

  /// AngularDart dialect: how the dependency is resolved when its token is
  /// not looked up as is (see [CompatDependencyKind]).
  final CompatDependencyKind? compatKind;

  /// AngularDart dialect: the dependency is injected with an `@Inject(token)`
  /// (or token annotation) whose value may be the `List<T>` of a
  /// `MultiToken` (a `List<Object?>` in ngx_next injectors), see
  /// `multiValue`.
  final bool tokenValue;
}

/// AngularDart dependencies resolved by the compiler (ngcompiler's
/// `provider_parser.dart` built-in tokens).
/// Whether [type] (a type or a token expression of [lib]) names the
/// AngularDart `Injector` (`package:ngx_next/src/compat/core/di.dart`).
bool _isCompatInjector(Program program, LibraryNode lib, String? type) {
  if (type == null) return false;
  final (prefix, name) = splitTypeName(type.endsWith('?') ? type.substring(0, type.length - 1) : type);
  if (name != 'Injector') return false;
  final Declaration? decl;
  try {
    decl = program.resolve(lib, name, prefix: prefix);
  } on ProgramError {
    return false;
  }
  return decl != null &&
      MetadataExtractor.isCompatLibrary(decl.library.uri) &&
      decl.library.uri.path.endsWith('/compat/core/di.dart');
}

enum CompatDependencyKind {
  /// A parameter typed `Element` / `HtmlElement` (`dart:html`) or
  /// `Element` / `HTMLElement` (`package:web`): the host element.
  hostElement,

  /// A parameter typed `ComponentLoader`: a loader creating components next
  /// to the host element (its view container).
  componentLoader,

  /// A dependency on the AngularDart `Injector` (its type, or
  /// `@Inject(Injector)`): the ngx_next injector, seen as an AngularDart
  /// one.
  injector,
}

abstract class ClassMeta {
  /// [unit] is the file declaring the class: its library, or one of the
  /// library's parts.
  ClassMeta(LibraryNode unit, this.classInfo)
      : library = unit.partOwner ?? unit,
        sourceUnit = unit;

  /// The library declaring the class (the owner of a part): generated code
  /// is emitted for it and imports it.
  final LibraryNode library;

  /// The file containing the class: offsets of [classInfo] and of its
  /// annotation arguments are relative to its source, and relative
  /// resource URLs (templateUrl, styleUrls) resolve against its path.
  final LibraryNode sourceUnit;
  final DartClassInfo classInfo;
  String get name => classInfo.name;

  /// Whether the class declares type parameters.
  bool get isGeneric => classInfo.typeParameters != null;

  /// The class as a type in generated code. A generic class is referenced
  /// through the `<Name>NgType` typedef its generated library declares (see
  /// [instantiatedTypeArguments]): its bounds may name types only its own
  /// library imports.
  ///
  /// The bounds of a class such as `Foo<T extends Comparable<T>>` have no
  /// instantiation an alias (or an instance) may have: the raw type names it.
  String get typeName => isGeneric && regularTypeArguments == null ? '${name}NgType' : name;

  /// The type arguments an instance is created with when nothing gives them,
  /// for a class whose [instantiatedTypeArguments] do not respect its bounds
  /// (`T extends Comparable<T>`), or null for the others.
  late final String? regularTypeArguments = regularBoundedArguments(classInfo.typeParameters);

  /// Type arguments of the class instantiated to bounds, as Dart does for a
  /// raw type (`<T, U extends Iterable<T>>` gives `<dynamic,
  /// Iterable<dynamic>>`), so generated code names the type explicitly
  /// (`strict-raw-types`). Null for a non-generic class.
  late final String? instantiatedTypeArguments = instantiateToBounds(classInfo.typeParameters);

  /// Constructor dependencies, or null when the class can't be constructed
  /// by DI (no unnamed generative constructor).
  List<DependencyMeta>? deps;
}

/// An entry of AngularDart's `directiveTypes:`, such as
/// `Typed<Foo<String>>(on: 'ref')` or `Typed<Foo>.of([#T])`: the type
/// arguments of a generic directive of the template.
class DirectiveTypeMeta {
  DirectiveTypeMeta(this.directive, this.typeArguments, this.on, this.offset, this.end);
  final Declaration directive;

  /// `<String, T>`, in the scope of the component's library and class, or
  /// null for a raw type.
  final String? typeArguments;

  /// The template reference of the elements it applies to (null: all).
  final String? on;

  /// Where the entry is written.
  final int offset, end;

  bool types(DirectiveMeta meta) {
    if (directive.name != meta.name) return false;
    LibraryNode root(LibraryNode l) => l.partOwner ?? l;
    return root(directive.library).uri == root(meta.library).uri;
  }
}

class DirectiveMeta extends ClassMeta {
  DirectiveMeta(super.library, super.classInfo, {required this.isComponent});

  final bool isComponent;

  /// Whether the class is annotated with the AngularDart annotations of
  /// `package:ngx_next/compat/ngdart/angular.dart` (the AngularDart dialect,
  /// see `compat_dialect.dart`).
  bool isCompat = false;

  /// AngularDart `visibility: Visibility.all` (the default, `local`, hides
  /// the directive from the injectors of other views).
  bool visibilityAll = false;

  /// The instance methods of the class, its superclasses and mixins, by
  /// name: whether the method has positional parameters, and the type of the
  /// first one (when it is declared in the class's library). The AngularDart
  /// dialect calls a method named by an event handler (`(click)="onClick"`,
  /// a tear-off), with `$event` (cast to that type) when it has positional
  /// parameters (ngcompiler's `rewriteTearOff`).
  final Map<String, ({bool takesEvent, String? eventType})> instanceMethods = {};

  /// The fields and getters of the class, its superclasses and mixins that
  /// hold a signal, as far as their declarations tell.
  final Set<String> signalMembers = {};

  /// The fields and getters of the class, its superclasses and mixins.
  final Set<String> readableMembers = {};
  String? selector;
  List<String> exportAs = const [];
  final List<InputMeta> inputs = [];
  final List<OutputMeta> outputs = [];
  final HostMeta host = HostMeta();
  final List<QueryMeta> viewQueries = [];
  final List<QueryMeta> contentQueries = [];

  /// Source text of `providers: [...]`.
  String? providersSource;

  /// The `providers:` expression (AngularDart dialect: scanned for the
  /// classes and functions whose factories are generated).
  ConstExpr? providersExpr;

  /// The `hostDirectives:` of the class, after those inherited from its
  /// annotated superclasses (Angular's `ɵɵHostDirectivesFeature`, inherited
  /// by `ɵɵInheritDefinitionFeature`). See `host_directives.dart`.
  final List<HostDirectiveConfig> hostDirectives = [];

  /// Implemented lifecycle interfaces (OnInit, DoCheck...).
  final Set<String> lifecycle = {};

  /// Whether the class declares `ngControlCreate` (Angular's
  /// `ɵngControlCreate`, which installs `ɵɵControlFeature`): a control
  /// directive gets the `ngControlCreate`/`ngControlUpdate` hooks on elements
  /// binding `[formField]`, `[formControl]`, `formControlName` or `ngModel`.
  bool isControlDirective = false;

  /// The pass-through input of a control directive (Angular's
  /// `ControlDirectiveHost<'formField'>` type argument), declared as
  /// `static const ngControlPassThroughInput = 'formField';`.
  String? controlPassThroughInput;

  /// Whether the control directive declares `ngControlUpdate` (Angular's
  /// optional `ɵngControlUpdate`).
  bool hasControlUpdate = false;

  /// The directive's `static ngTemplateContextGuard` (Angular's
  /// `hasNgTemplateContextGuard`), or null. Generated views read the
  /// variables of the `<ng-template>` the directive is on through it, typed.
  ContextGuardMeta? contextGuard;

  /// Template guards (Angular's `ngTemplateGuards`): input binding name →
  /// kind, from `static const ngTemplateGuard_<input> = 'binding';` or a
  /// `static ngTemplateGuard_<input>(dir, value)` method.
  final Map<String, TemplateGuardKind> templateGuards = {};

  /// Inputs whose write type mentions a type parameter of the class, with
  /// that type (source text in the directive library's scope): the
  /// parameters of the directive's type constructor (Angular's inline type
  /// constructor, `TcbDirectiveCtorOp`). Empty for non-generic classes.
  late final List<TypeCtorInput> typeCtorInputs = _typeCtorInputs();

  /// Whether generated views infer the type arguments of this generic class
  /// from the inputs bound on each element (see [typeCtorInputs]), or give
  /// it those of an AngularDart `directiveTypes:` (see [DirectiveTypeMeta]).
  bool get hasTypeCtor => typeCtorInputs.isNotEmpty || isCompat && isGeneric;

  /// Whether the type constructor can be called with the inputs [bindings]:
  /// some give it a type and, as Dart finds none for an unconstrained
  /// `T extends Comparable<T>`, they give every such parameter one.
  bool infersTypeArgumentsFrom(Set<String> bindings) {
    if (!hasTypeCtor) return false;
    final bound = [for (final i in typeCtorInputs) if (bindings.contains(i.input.bindingPropertyName)) i];
    if (bound.isEmpty) return false;
    final regular = regularTypeArguments;
    if (regular == null) return true;
    final arguments = splitTypeArguments(regular.substring(1, regular.length - 1));
    for (final (index, parameter) in parseTypeParameters(classInfo.typeParameters)!.indexed) {
      if (arguments[index] != 'Never') continue;
      bool constrains(TypeCtorInput i) => mentionsTypeParameter(i.scope?.expand(i.type) ?? i.type, {parameter.name});
      if (!bound.any(constrains)) return false;
    }
    return true;
  }

  List<TypeCtorInput> _typeCtorInputs() {
    final params = parseTypeParameters(classInfo.typeParameters);
    if (params == null || params.isEmpty) return const [];
    final names = {for (final p in params) p.name};
    final bounds = {for (final p in params) p.name: p.bound};
    final out = <TypeCtorInput>[];
    final seen = <String>{};
    for (final i in inputs) {
      if (!seen.add(i.classPropertyName)) continue;
      final type = inputWriteType(i);
      final scope = i.typeScope;
      // An inherited type names the type parameters of the superclass.
      final own = type == null || scope == null ? type : scope.expand(type);
      if (type == null || !mentionsTypeParameter(own!, names)) continue;
      // Dart 3.6 does not infer a type parameter from the bound of another
      // one (`inference-using-bounds` is Dart 3.7), as TypeScript does from
      // Angular's `U & NgIterable<T>`: an input typed by a type parameter
      // whose bound mentions other parameters also constrains them through
      // that bound.
      var param = own.trim();
      final nullable = param.endsWith('?');
      if (nullable) param = param.substring(0, param.length - 1).trim();
      final bound = bounds[param];
      out.add(
          TypeCtorInput(i, type, scope: scope, boundType: bound != null && mentionsTypeParameter(bound, names) ? '$bound?' : null));
    }
    return out;
  }

  /// The type a binding writes to input [i] (source text in the scope of
  /// the declaring library), or null when unknown: the field type, the
  /// setter parameter type, the value type of a signal input or model, or
  /// the transform's input type.
  String? inputWriteType(InputMeta i) {
    if (i.isSignal) {
      if (i.transformSource != null) return i.transformInputType;
      if (i.type != null) return i.type;
      // `final x = input<T>(...)` without type arguments: the declared
      // `InputSignal<T>` / `InputSignalWithTransform<T, W>` / `ModelSignal<T>`.
      for (final f in classInfo.fields) {
        if (f.name != i.classPropertyName || f.isStatic) continue;
        final declared = f.type;
        if (declared == null) return null;
        final lt = declared.indexOf('<');
        if (lt < 0 || !declared.trimRight().endsWith('>')) return null;
        final base = declared.substring(0, lt).split('.').last.trim();
        final args = splitTypeArguments(declared.substring(lt + 1, declared.trimRight().length - 1));
        if (base == 'InputSignalWithTransform') return args.length == 2 ? args[1] : null;
        if (base == 'InputSignal' || base == 'ModelSignal') return args.length == 1 ? args.first : null;
        return null;
      }
      return null;
    }
    // The parameter type of a decorator `transform`: see
    // [InputMeta.transformParameter]. A constant function, it does not tell
    // the type arguments of the class.
    if (i.transformSource != null) return null;
    if (i.type != null) return i.type;
    // Decorator-level `inputs: [...]`: the member's declared type.
    for (final f in classInfo.fields) {
      if (f.name == i.classPropertyName && !f.isStatic) return f.type;
    }
    for (final m in classInfo.methods) {
      if (m.name == i.classPropertyName && !m.isStatic && m.isSetter && m.parameters.isNotEmpty) {
        return m.parameters.first.type;
      }
    }
    return null;
  }

  /// Whether the value of [i] can be read back: not a setter alone.
  bool isReadable(InputMeta i) => i.kind != InputKind.setter || readableMembers.contains(i.classPropertyName);

  InputMeta? inputByBinding(String name) {
    for (final i in inputs) {
      if (i.bindingPropertyName == name) return i;
    }
    return null;
  }

  OutputMeta? outputByBinding(String name) {
    for (final o in outputs) {
      if (o.bindingPropertyName == name) return o;
    }
    return null;
  }

  /// This directive as applied by a host exposing only [inputs] and
  /// [outputs] (public name to exposed name): its metadata with the other
  /// inputs and outputs removed and the exposed ones renamed.
  DirectiveMeta exposing(Map<String, String> inputs, Map<String, String> outputs) {
    final m = DirectiveMeta(sourceUnit, classInfo, isComponent: isComponent)
      ..isCompat = isCompat
      ..visibilityAll = visibilityAll
      ..selector = selector
      ..exportAs = exportAs
      ..providersSource = providersSource
      ..providersExpr = providersExpr
      ..isControlDirective = isControlDirective
      ..controlPassThroughInput = controlPassThroughInput
      ..hasControlUpdate = hasControlUpdate
      ..contextGuard = contextGuard
      ..deps = deps;
    m.instanceMethods.addAll(instanceMethods);
    m.signalMembers.addAll(signalMembers);
    m.host
      ..attributes.addAll(host.attributes)
      ..properties.addAll(host.properties)
      ..listeners.addAll(host.listeners)
      ..propertySources.addAll(host.propertySources)
      ..listenerSources.addAll(host.listenerSources);
    m.viewQueries.addAll(viewQueries);
    m.contentQueries.addAll(contentQueries);
    m.hostDirectives.addAll(hostDirectives);
    m.lifecycle.addAll(lifecycle);
    for (final i in this.inputs) {
      final name = inputs[i.bindingPropertyName];
      if (name == null) continue;
      m.inputs.add(InputMeta(
        classPropertyName: i.classPropertyName,
        bindingPropertyName: name,
        kind: i.kind,
        required: i.required,
        type: i.type,
        transformSource: i.transformSource,
        transformUnit: i.transformUnit,
        transformParameter: i.transformParameter,
        transformInputType: i.transformInputType,
        typeScope: i.typeScope,
      ));
      if (templateGuards[i.bindingPropertyName] case final guard?) m.templateGuards[name] = guard;
    }
    for (final o in this.outputs) {
      final name = outputs[o.bindingPropertyName];
      if (name == null) continue;
      m.outputs.add(OutputMeta(
          classPropertyName: o.classPropertyName, bindingPropertyName: name, kind: o.kind, eventType: o.eventType));
    }
    return m;
  }
}

/// An entry of `hostDirectives: [...]`: `Dir` or `HostDirective(Dir, inputs:
/// [...], outputs: [...])`.
class HostDirectiveConfig {
  HostDirectiveConfig(this.unit, this.expr, this.directive, this.inputs, this.outputs, {this.listedBy});

  /// The expression of the directive's annotation, with its file, naming the
  /// constant list the entry is in; null when the annotation has the entry.
  final (LibraryNode, ConstExpr)? listedBy;

  /// The file declaring the entry: [directive] resolves in its scope.
  final LibraryNode unit;

  /// The whole entry, where diagnostics are reported.
  final ConstExpr expr;

  /// The directive class.
  final ConstExpr directive;

  /// Public name → exposed name.
  final Map<String, String> inputs;
  final Map<String, String> outputs;
}

/// `ViewEncapsulation` of a component, as declared in its metadata.
enum Encapsulation { emulated, none, shadowDom, experimentalIsolatedShadowDom }

class ComponentMeta extends DirectiveMeta {
  ComponentMeta(LibraryNode library, DartClassInfo classInfo) : super(library, classInfo, isComponent: true);

  String? template;

  /// Offset of the template string literal in the Dart source (for mapping
  /// template diagnostics back), or null for templateUrl.
  int? templateOffset;

  /// End offset of the template string literal(s) in the Dart source (see
  /// [templateOffset]).
  int? templateEnd;
  String? templateUrl;
  final List<String> styles = [];

  /// Offset of the string literal of each of [styles] in the Dart source
  /// (for mapping stylesheet diagnostics back), null for other constants.
  final List<int?> styleOffsets = [];
  final List<String> styleUrls = [];
  List<ConstExpr> imports = const [];

  /// Offset of the `imports` list in [sourceUnit].
  int? importsOffset;

  /// AngularDart `directiveTypes: [...]`.
  final List<DirectiveTypeMeta> directiveTypes = [];

  /// The type arguments [directiveTypes] gives to [directive] on an element
  /// with the template references [references], or null (ngcompiler's
  /// `CompileView.lookupTypeArgumentsOf`): an entry naming one of the
  /// references first, else the first one for every element.
  String? explicitTypeArguments(DirectiveMeta directive, Iterable<String> references) {
    if (directiveTypes.isEmpty) return null;
    final entries = directiveTypes.where((t) => t.types(directive));
    final entry = entries.where((t) => t.on != null && references.contains(t.on)).firstOrNull ??
        entries.where((t) => t.on == null).firstOrNull;
    if (entry == null) return null;
    return entry.typeArguments ?? directive.regularTypeArguments ?? '';
  }

  /// AngularDart `exports: [...]`: identifiers usable in the template.
  List<ConstExpr> exports = const [];
  String? viewProvidersSource;

  /// The `viewProviders:` expression (see [DirectiveMeta.providersExpr]).
  ConstExpr? viewProvidersExpr;

  /// Source of `animations: [...]`, copied into the definition.
  String? animationsSource;

  /// The names of the triggers of `animations:`, its own and the inherited
  /// ones, as far as they are constants.
  final List<String> animationTriggers = [];

  /// Whether the names of some triggers are not known.
  bool hasDynamicAnimations = false;

  /// The nearest annotated superclass declaring `animations:`, with its
  /// library.
  (LibraryNode, String)? animatedSuperclass;
  bool onPush = false;
  Encapsulation encapsulation = Encapsulation.emulated;
  bool preserveWhitespaces = false;

  /// The `schemas: [...]` allowing unknown elements and properties.
  List<SchemaMetadata> schemas = const [];
}

class PipeMeta extends ClassMeta {
  PipeMeta(super.library, super.classInfo, this.pipeName, {required this.pure});
  final String pipeName;
  final bool pure;
}

class InjectableMeta extends ClassMeta {
  InjectableMeta(super.library, super.classInfo, this.providedIn, {this.isCompat = false});
  final String? providedIn;

  /// An AngularDart `@Injectable()`: provided nowhere, its constructor is
  /// registered for `ClassProvider`s.
  final bool isCompat;

  /// Source text of `useFactory:`, `useExisting:`, `useValue:` or
  /// `useClass:` (at most one), with its kind.
  String? useSource;
  String? useKind;
}

/// Everything annotated in one library.
class LibraryMeta {
  LibraryMeta(this.library);
  final LibraryNode library;
  final List<DirectiveMeta> directives = [];
  final List<PipeMeta> pipes = [];
  final List<InjectableMeta> injectables = [];

  /// AngularDart `@GenerateInjector` variables.
  final List<InjectorMeta> injectors = [];
  final List<NgxDiagnostic> diagnostics = [];

  bool get isEmpty => directives.isEmpty && pipes.isEmpty && injectables.isEmpty && injectors.isEmpty;

  /// Whether the library declares AngularDart-dialect components or
  /// injectors (it then gets a `.template.dart` library).
  bool get hasCompatOutputs => injectors.isNotEmpty || directives.any((d) => d.isCompat && d.isComponent);
}

/// An AngularDart `@GenerateInjector([...]) final InjectorFactory x = ...;`
/// top-level variable: generates `x$Injector`.
class InjectorMeta {
  InjectorMeta(this.unit, this.variable, this.providers, this.providersSource);
  final LibraryNode unit;
  final DartTopLevelVariable variable;
  String get name => variable.name;

  /// The providers / modules list expression.
  final ConstExpr providers;
  final String providersSource;
}

/// A `template` element name in a CSS selector.
final RegExp _templateElementSelector = RegExp(r'(^|[\s,>+~(])template(?![\w-])');

const Set<String> _lifecycleInterfaces = {
  'OnInit', 'OnChanges', 'DoCheck', 'AfterContentInit', 'AfterContentChecked', //
  'AfterViewInit', 'AfterViewChecked', 'OnDestroy', //
  // AngularDart (`AfterChanges` is `AfterChangesHook` of the core).
  'AfterChanges', 'AfterChangesHook',
};

/// Extracts metadata from [lib]. Annotation names are matched after
/// resolving them through the library's imports to `package:ngx_next`
/// (so a user class named `Component` is not mistaken for ours).
class MetadataExtractor {
  MetadataExtractor(this.program, {this.eagerByDefault = false});
  final Program program;

  /// Whether a component without `changeDetection` is eager instead of OnPush
  /// (the `defaultChangeDetection` option of ngx.json).
  final bool eagerByDefault;

  static const String _frameworkPackage = 'ngx_next';

  bool _isFrameworkAnnotation(LibraryNode lib, DartAnnotation a, String name) {
    if (a.name != name) return false;
    final decl = program.resolve(lib, a.name, prefix: a.prefix);
    if (decl == null) return false;
    final uri = decl.library.uri;
    return uri.scheme == 'package' && uri.pathSegments.first == _frameworkPackage;
  }

  /// Whether [a] names a top-level constant created by the AngularDart
  /// `OpaqueToken` / `MultiToken` constructors.
  bool _isTokenConstant(LibraryNode lib, DartAnnotation a) {
    Declaration? decl;
    try {
      decl = program.resolve(lib, a.name, prefix: a.prefix);
    } on ProgramError {
      return false;
    }
    if (decl == null || decl.kind != DeclarationKind.variable) return false;
    for (final v in decl.library.info.variables) {
      if (v.name != a.name || !v.isConst) continue;
      final callee = v.initializerCallee ?? v.type?.split('<').first.trim();
      if (callee == null) return false;
      final parts = callee.split('.');
      // `OpaqueToken(...)`, `ng.OpaqueToken(...)`, `OpaqueToken<T>(...)`.
      final name = parts.length > 1 && !_startsUpper(parts.first) ? parts[1] : parts.first;
      final prefix = parts.length > 1 && !_startsUpper(parts.first) ? parts.first : null;
      if (name != 'OpaqueToken' && name != 'MultiToken') return false;
      Declaration? cls;
      try {
        cls = program.resolve(decl.library, name, prefix: prefix);
      } on ProgramError {
        return false;
      }
      return cls != null && isCompatLibrary(cls.library.uri);
    }
    return false;
  }

  static bool _startsUpper(String s) => s.isNotEmpty && s[0].toUpperCase() == s[0] && s[0].toLowerCase() != s[0];

  /// Whether [a] is declared by the AngularDart compatibility layer
  /// (`package:ngx_next/src/compat/...`): the class it annotates compiles
  /// with AngularDart semantics.
  bool _isCompatAnnotation(LibraryNode lib, DartAnnotation a) {
    final decl = program.resolve(lib, a.name, prefix: a.prefix);
    if (decl == null) return false;
    return isCompatLibrary(decl.library.uri);
  }

  /// Whether [uri] is a library of this package.
  static bool isFrameworkLibrary(Uri uri) =>
      uri.scheme == 'package' && uri.pathSegments.isNotEmpty && uri.pathSegments.first == _frameworkPackage;

  /// Whether [uri] is a library of the AngularDart compatibility layer.
  static bool isCompatLibrary(Uri uri) =>
      uri.scheme == 'package' &&
      uri.pathSegments.length > 2 &&
      uri.pathSegments[0] == _frameworkPackage &&
      uri.pathSegments[1] == 'src' &&
      uri.pathSegments[2] == 'compat';

  DartAnnotation? _find(LibraryNode lib, List<DartAnnotation> annotations, String name) {
    for (final a in annotations) {
      if (_isFrameworkAnnotation(lib, a, name)) return a;
    }
    return null;
  }

  /// The annotations of which a class can have only one.
  static const _primaryAnnotations = ['Component', 'Directive', 'Pipe'];

  /// The annotations of the classes created by dependency injection.
  static const _injectableAnnotations = ['Injectable', 'Service'];

  LibraryMeta extract(LibraryNode library) {
    final meta = LibraryMeta(library);
    _extractUnit(library, meta);
    for (final part in program.partsOf(library)) {
      _extractUnit(part, meta);
    }
    return meta;
  }

  /// Extracts the classes of [lib], the library itself or one of its parts
  /// (names resolve in the library's scope, offsets are [lib]'s).
  void _extractUnit(LibraryNode lib, LibraryMeta meta) {
    for (final c in lib.info.classes) {
      if (c.kind != DartClassKind.classDecl) {
        _reportNotAClass(lib, c, meta);
        continue;
      }
      final cmp = _find(lib, c.annotations, 'Component');
      final dir = cmp == null ? _find(lib, c.annotations, 'Directive') : null;
      final pipe = _find(lib, c.annotations, 'Pipe');
      final inj = _find(lib, c.annotations, 'Injectable');
      if ([for (final a in c.annotations) if (_primaryAnnotations.any((n) => _isFrameworkAnnotation(lib, a, n))) a]
          case [_, final second, ...]) {
        meta.diagnostics.add(NgxDiagnostic(lib, second.offset, second.end, 'Two incompatible decorators on class ${c.name}',
            code: 'NG1006'));
      }
      if (_find(lib, c.annotations, 'Service') case final service?) {
        for (final a in c.annotations) {
          if ([..._primaryAnnotations, 'Injectable'].any((n) => _isFrameworkAnnotation(lib, a, n))) {
            meta.diagnostics.add(NgxDiagnostic(
                lib, a.offset, a.end, 'Cannot apply more than one Angular decorator on an @Service class.',
                code: 'NG1006'));
          }
        }
        meta.injectables.add(_service(lib, c, service, meta));
        continue;
      }
      if (cmp != null) {
        meta.directives.add(_component(lib, c, cmp, meta));
      } else if (dir != null) {
        final m = DirectiveMeta(lib, c, isComponent: false)..isCompat = _isCompatAnnotation(lib, dir);
        meta.directives.add(_directive(lib, c, dir, meta, m));
      }
      if (pipe != null) meta.pipes.add(_pipe(lib, c, pipe, meta));
      if (inj != null && _isCompatAnnotation(lib, inj)) {
        // AngularDart's `@Injectable()` provides nothing (ngdart
        // `di_arguments.dart`): its factory is registered for providers.
        meta.injectables.add(InjectableMeta(lib, c, null, isCompat: true)..deps = _deps(lib, c, meta, compat: true));
      } else if (inj != null) {
        final providedIn = _namedString(lib, inj.arguments, 'providedIn', meta: meta, defaultValue: 'root', nullable: true);
        final m = InjectableMeta(lib, c, providedIn);
        m.deps = _deps(lib, c, meta);
        for (final kind in const ['useFactory', 'useExisting', 'useValue', 'useClass']) {
          final e = inj.arguments?.named[kind];
          if (e == null) continue;
          if (m.useKind != null) {
            meta.diagnostics.add(NgxDiagnostic(lib, e.offset, e.end,
                '@Injectable() accepts only one of useFactory, useExisting, useValue and useClass'));
            continue;
          }
          m
            ..useKind = kind
            ..useSource = _exported(lib, e, meta, c.name, kind);
        }
        meta.injectables.add(m);
      }
    }
    _checkInitializers(lib, meta.diagnostics);
    for (final v in lib.info.variables) {
      final a = _find(lib, v.annotations, 'GenerateInjector');
      if (a == null) continue;
      final args = a.arguments;
      final list = args != null && args.positional.isNotEmpty ? args.positional.first : null;
      if (list == null) {
        meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, '@GenerateInjector requires a list of providers'));
        continue;
      }
      meta.injectors.add(InjectorMeta(lib, v, list, _exported(lib, list, meta, v.name, 'providers')));
    }
  }

  /// The `@Service` class [c] (port of ngtsc's `ServiceDecoratorHandler`).
  InjectableMeta _service(LibraryNode lib, DartClassInfo c, DartAnnotation annotation, LibraryMeta meta) {
    final args = annotation.arguments?.named ?? const <String, ConstExpr>{};
    var provided = true;
    switch (args['autoProvided']) {
      case null:
        break;
      case BoolLiteral(:final value):
        provided = value;
      case final e:
        meta.diagnostics
            .add(NgxDiagnostic(lib, e.offset, e.end, '`autoProvided` property must be a boolean literal', code: 'NG1010'));
    }
    final m = InjectableMeta(lib, c, provided ? 'root' : null);
    // Dart classes do not inherit constructors.
    if (c.constructors.any((k) => k.name == null && k.parameters.isNotEmpty)) {
      meta.diagnostics.add(NgxDiagnostic(lib, c.nameOffset, c.nameOffset + c.name.length,
          '@Service class cannot use constructor dependency injection. Use the `inject` function instead.',
          code: 'NG2028'));
      return m..deps = const [];
    }
    final factory = args['factory'];
    if (factory == null || factory is NullLiteral) {
      m.deps = _deps(lib, c, meta);
    } else {
      m
        ..deps = const []
        ..useKind = 'useFactory'
        ..useSource = _exported(lib, factory, meta, c.name, 'factory');
    }
    return m;
  }

  /// Reports the annotations of [c], a declaration ngx generates nothing for.
  /// (TypeScript only accepts decorators on classes.)
  void _reportNotAClass(LibraryNode lib, DartClassInfo c, LibraryMeta meta) {
    for (final a in c.annotations) {
      if (!_injectableAnnotations.contains(a.name) && !_primaryAnnotations.contains(a.name)) continue;
      if (!_isFrameworkAnnotation(lib, a, a.name)) continue;
      final what = switch (c.kind) {
        DartClassKind.enumDecl => 'the enum',
        DartClassKind.mixinDecl => 'the mixin',
        DartClassKind.extensionTypeDecl => 'the extension type',
        DartClassKind.extensionDecl => 'the extension',
        _ => 'the mixin application',
      };
      final advice = c.kind == DartClassKind.mixinApplication
          ? "Declare it with a body: 'class ${c.name} extends ${c.superclass} with ${c.mixins.join(', ')} {}'."
          : 'Only classes can have it.';
      meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end,
          "@${a.name} has no effect on $what${c.name.isEmpty ? '' : " '${c.name}'"}. $advice",
          isError: false, code: 'NGX0006'));
    }
  }

  /// Adds to [diagnostics] the misuses of the initializer functions in
  /// [library] and its parts (see `initializer_checks.dart`).
  void checkInitializers(LibraryNode library, List<NgxDiagnostic> diagnostics) {
    _checkInitializers(library, diagnostics);
    for (final part in program.partsOf(library)) {
      _checkInitializers(part, diagnostics);
    }
  }

  void _checkInitializers(LibraryNode lib, List<NgxDiagnostic> diagnostics) {
    if (isFrameworkLibrary(lib.uri)) return;
    bool isApi(String name) {
      try {
        final decl = program.resolve(lib, name);
        return decl != null && isFrameworkLibrary(decl.library.uri);
      } on ProgramError {
        return false;
      }
    }

    void report(InitializerProblem p, String code) =>
        diagnostics.add(NgxDiagnostic(lib, p.start, p.end, p.message, code: code));
    bool isDirective(DartClassInfo c) =>
        _find(lib, c.annotations, 'Component') != null || _find(lib, c.annotations, 'Directive') != null;
    for (final p in checkInitializerUsage(lib.source, lib.info.classes, isApi: isApi, isDirective: isDirective)) {
      report(p, 'NG8110');
    }
    for (final c in lib.info.classes) {
      for (final p in checkRequiredInitializerReads(lib.source, c, isApi: isApi)) {
        report(p, 'NG8118');
      }
    }
  }

  /// Ports of the member checks of ngtsc's `directive/src/shared.ts` and
  /// `initializer_function_access.ts`, on the members declared by [c]
  /// itself. (The annotations of both accessors of a property are legal:
  /// Dart has no equivalent of NG1012.)
  void _checkMembers(LibraryNode lib, DartClassInfo c, DartArguments? args, String annotation, LibraryMeta meta) {
    void error(int start, int end, String code, String message) =>
        meta.diagnostics.add(NgxDiagnostic(lib, start, end, message, code: code));

    Set<String> declared(String list) => {
          if (args?.named[list] case final names?)
            for (final (unit, s, _) in _listElements(lib, names) ?? const <(LibraryNode, ConstExpr, ConstExpr)>[])
              if (_constantString(unit, s, 0) case final value?) _splitBinding(value).$1,
        };
    final metaInputs = declared('inputs');
    final metaOutputs = declared('outputs');
    final inputs = <String, String>{};
    final outputs = <String, String>{};

    void bind(Map<String, String> bindings, String what, String name, String member, int start, int end) {
      final first = bindings[name];
      if (first != null && first != member) {
        error(start, end, 'NG1054', "$what '$name' is bound to both '$first' and '$member'.");
      }
      bindings[name] = member;
    }

    String alias(DartAnnotation a, String name) => switch (a.arguments?.positional.firstOrNull) {
          null || NullLiteral() => name,
          final e => _string(lib, e, null, '') ?? name,
        };

    void member(List<DartAnnotation> annotations, String name, int start, int end,
        {required bool isStatic, String? callee, DartArguments? arguments}) {
      final base = callee?.split('.').first;
      final isInput = base == 'input' || base == 'model';
      final isOutput = base == 'output' || base == 'outputFromStream' || base == 'model';
      final isQuery = base != null && _queryFunctions.contains(base);
      DartAnnotation? query;
      for (final a in annotations) {
        final isFieldInput = _isFrameworkAnnotation(lib, a, 'Input');
        final isFieldOutput = !isFieldInput && _isFrameworkAnnotation(lib, a, 'Output');
        if (isFieldInput) {
          if (isInput) {
            error(a.offset, a.end, 'NG1050',
                'Using @Input with a ${base == 'input' ? 'signal' : 'model'} input is not allowed.');
          } else {
            bind(inputs, 'Input', alias(a, name), name, start, end);
          }
        } else if (isFieldOutput) {
          if (isOutput) {
            error(a.offset, a.end, 'NG1050',
                'Using @Output with ${base == 'model' ? 'a model input' : '"output()"'} is not allowed.');
          } else {
            bind(outputs, 'Output', alias(a, name), name, start, end);
          }
        } else if (_queryAnnotations.any((q) => _isFrameworkAnnotation(lib, a, q))) {
          if (isQuery) {
            error(a.offset, a.end, 'NG1050', 'Using @${a.name} with a signal-based query is not allowed.');
          } else if (query != null) {
            error(a.offset, a.end, 'NG1006', 'Cannot combine multiple query decorators.');
          } else if (annotations.any((i) => _isFrameworkAnnotation(lib, i, 'Input'))) {
            error(a.offset, a.end, 'NG1006', 'Cannot combine @Input decorators with query decorators');
          }
          query = a;
        } else {
          continue;
        }
        if (isStatic) {
          error(
              start,
              end,
              'NG1100',
              isFieldInput
                  ? 'Input "$name" is incorrectly declared as static member of "${c.name}".'
                  : '${isFieldOutput ? 'Output' : 'Query'} is incorrectly declared on a static class member.');
        }
      }
      if (!isInput && !isOutput && !isQuery) return;
      if (isStatic) {
        error(
            start,
            end,
            'NG1100',
            isInput
                ? 'Input "$name" is incorrectly declared as static member of "${c.name}".'
                : '${isOutput ? 'Output' : 'Query'} is incorrectly declared on a static class member.');
        return;
      }
      if (name.startsWith('_')) {
        error(start, end, 'NG1053',
            'Cannot use "$base" on a class member that is declared as private. Update the class field to be public.');
      }
      final binding = _namedString(lib, arguments, 'alias') ?? name;
      if (isInput) {
        bind(inputs, 'Input', binding, name, start, end);
        if (metaInputs.contains(name)) {
          error(start, end, 'NG1051', 'Input "$name" is also declared as non-signal in @$annotation.');
        }
      }
      if (isOutput) {
        bind(outputs, 'Output', base == 'model' ? '${binding}Change' : binding, name, start, end);
        if (metaOutputs.contains(name)) {
          error(start, end, 'NG1051', 'Output "$name" is unexpectedly declared in @$annotation as well.');
        }
      }
    }

    for (final f in c.fields) {
      member(f.annotations, f.name, f.offset, f.end,
          isStatic: f.isStatic, callee: _callee(lib, f), arguments: f.initializerArguments);
    }
    for (final m in c.methods) {
      if (m.annotations.isNotEmpty) member(m.annotations, m.name, m.offset, m.end, isStatic: m.isStatic);
    }
  }

  static const _queryAnnotations = ['ViewChild', 'ViewChildren', 'ContentChild', 'ContentChildren'];
  static const _queryFunctions = {'viewChild', 'viewChildren', 'contentChild', 'contentChildren'};

  // ---------------------------------------------------------------------------

  /// The string of the argument [name], or [defaultValue] without one. An
  /// argument that is no constant string is reported to [meta] as Angular
  /// does (`selector must be a string`).
  String? _namedString(LibraryNode lib, DartArguments? args, String name,
      {LibraryMeta? meta, String? defaultValue, bool nullable = false}) {
    final e = args?.named[name];
    if (e == null) return defaultValue;
    if (e is NullLiteral && nullable) return null;
    return _string(lib, e, meta, '$name must be a string') ?? defaultValue;
  }

  /// The string [e] evaluates to; null, with [message] reported to [meta],
  /// when it is not a constant string.
  String? _string(LibraryNode lib, ConstExpr e, LibraryMeta? meta, String message) {
    final value = _constantString(lib, e, 0);
    if (value == null) meta?.diagnostics.add(NgxDiagnostic(lib, e.offset, e.end, message, code: 'NG1010'));
    return value;
  }

  /// Evaluates [e], source of [lib], as ngtsc's partial evaluator does for
  /// strings: literals, references to constants and static fields, and their
  /// interpolation and concatenation.
  String? _constantString(LibraryNode lib, ConstExpr e, int depth) {
    if (depth > 20) return null; // A cycle, which Dart reports.
    switch (e) {
      case StringLiteral():
        if (!e.isInterpolated) return e.value;
        final b = StringBuffer();
        for (final part in e.parts) {
          final value = part.isExpression ? _constantSource(lib, part.value, depth) : part.value;
          if (value == null) return null;
          b.write(value);
        }
        return b.toString();
      case RawExpr():
        return _constantSource(lib, e.source, depth);
      default:
        final (unit, value) = _constantReference(lib, e) ?? (null, null);
        return unit == null ? null : _constantString(unit, value!, depth + 1);
    }
  }

  /// [_constantString] of the source text [source]: an expression, or several
  /// joined by `+`.
  String? _constantSource(LibraryNode lib, String source, int depth) {
    if (depth > 20) return null;
    final e = scanDartLibrary('const x = [${source.trim()}];').variables.firstOrNull?.initializerExpression;
    if (e is ListLiteral && e.elements.length == 1 && e.elements.single is! RawExpr) {
      return _constantString(lib, e.elements.single, depth + 1);
    }
    final tokens = tokenize(source);
    final b = StringBuffer();
    var start = 0;
    var operands = 0;
    for (var i = 0; i <= tokens.eofIndex; i++) {
      final end = i == tokens.eofIndex;
      if (!end && TokenKind.isOpenBracket(tokens.kinds[i])) {
        if (tokens.matches[i] < 0) return null;
        i = tokens.matches[i];
        continue;
      }
      if (!end && tokens.lexeme(i) != '+') continue;
      if (end && operands == 0) return null;
      final value = _constantSource(lib, source.substring(start, end ? source.length : tokens.starts[i]), depth + 1);
      if (value == null) return null;
      b.write(value);
      operands++;
      if (!end) start = tokens.ends[i];
    }
    return b.toString();
  }

  /// The value of the constant [e] names, with the library (or part) it is
  /// source of: a top-level variable (`x`, `p.x`) or a static field (`C.x`,
  /// `p.C.x`).
  (LibraryNode, ConstExpr)? _constantReference(LibraryNode lib, ConstExpr e) {
    final List<String> names;
    switch (e) {
      case Identifier():
        names = [if (e.prefix != null) e.prefix!, e.name];
      case PropertyAccess(:final String dottedName):
        names = dottedName.split('.');
      default:
        return null;
    }
    Declaration? resolve(String name, [String? prefix]) {
      try {
        return program.resolve(lib, name, prefix: prefix);
      } on ProgramError {
        return null;
      }
    }

    var declaration = resolve(names.first);
    var next = 1;
    if (declaration == null && names.length > 1) {
      declaration = resolve(names[1], names.first);
      next = 2;
    }
    if (declaration == null) return null;
    for (final unit in [declaration.library, ...program.partsOf(declaration.library)]) {
      if (next == names.length && declaration.kind == DeclarationKind.variable) {
        for (final v in unit.info.variables) {
          if (v.name == declaration.name && v.isConst) return _valueOf(unit, v);
        }
      } else if (next == names.length - 1 && unit.info.classes.contains(declaration.classInfo)) {
        for (final f in declaration.classInfo!.fields) {
          if (f.name == names.last && f.isConst) return _valueOf(unit, f);
        }
      }
    }
    return null;
  }

  static (LibraryNode, ConstExpr)? _valueOf(LibraryNode unit, DartVariable v) {
    if (v.initializerExpression case final value?) return (unit, value);
    // `a + b`, which the scanner keeps as text.
    final text = v.initializer;
    return text == null ? null : (unit, RawExpr(text, v.offset, v.end));
  }

  String _src(LibraryNode lib, ConstExpr e) => lib.source.substring(e.offset, e.end);

  /// Source text of [e], which generated code copies (providers, input
  /// transforms, query locators, DI tokens). The generated library is a
  /// separate library, so the text may only name public declarations:
  /// NGX0002 for private members (`X._y`) and private top-level
  /// declarations of the library (a private local, such as a closure
  /// parameter, is fine).
  String _exported(LibraryNode lib, ConstExpr e, LibraryMeta meta, String className, String what) {
    final text = _src(lib, e);
    _checkExported(lib, text, e.offset, meta, className, what);
    return text;
  }

  void _checkExported(LibraryNode lib, String text, int offset, LibraryMeta meta, String className, String what,
      {LibraryNode? scope}) {
    if (!text.contains('_')) return;
    final tokens = tokenize(text);
    final declaring = scope ?? lib;
    final declarations = program.declarationsOf(declaring.partOwner ?? declaring);
    for (var i = 0; i < tokens.eofIndex; i++) {
      if (tokens.kinds[i] != TokenKind.identifier) continue;
      final name = tokens.lexeme(i);
      if (!name.startsWith('_') || name.replaceAll('_', '').isEmpty) continue;
      final member = i > 0 && tokens.lexeme(i - 1) == '.';
      if (!member && !declarations.containsKey(name)) continue;
      meta.diagnostics.add(NgxDiagnostic(lib, offset + tokens.starts[i], offset + tokens.ends[i],
          "'$name' is private to its library and cannot be used in the $what of $className: "
          'ngx generates the definition of $className in a separate library',
          code: 'NGX0002'));
    }
  }

  List<String> _stringList(LibraryNode lib, ConstExpr? e, LibraryMeta meta, String what) =>
      [for (final (value, _) in _strings(lib, e, meta, what)) value];

  /// The strings of the list [e], each with the literal of [lib] writing it
  /// (null when it is written elsewhere).
  List<(String, StringLiteral?)> _strings(LibraryNode lib, ConstExpr? e, LibraryMeta meta, String what) {
    if (e == null) return const [];
    final elements = _listElements(lib, e);
    if (elements == null) {
      meta.diagnostics.add(NgxDiagnostic(lib, e.offset, e.end, '$what must be a list literal', code: 'NG1010'));
      return const [];
    }
    final out = <(String, StringLiteral?)>[];
    for (final (unit, el, at) in elements) {
      final value = _constantString(unit, el, 0);
      if (value == null) {
        meta.diagnostics
            .add(NgxDiagnostic(lib, at.offset, at.end, '$what must be a list of string literals', code: 'NG1010'));
      } else {
        out.add((value, identical(el, at) && el is StringLiteral && !el.isInterpolated ? el : null));
      }
    }
    return out;
  }

  /// The elements of the constant list [e], source of [lib]: those of the
  /// literal, or of the constant it names, and of the lists spread in it, with
  /// the library (or part) each is source of and the expression of [lib] it
  /// comes from. Null when [e] is no such list.
  List<(LibraryNode, ConstExpr, ConstExpr)>? _listElements(LibraryNode lib, ConstExpr e, [int depth = 0]) {
    if (depth > 20) return null;
    if (e is! ListLiteral) {
      final (unit, value) = _constantReference(lib, e) ?? (null, null);
      final elements = unit == null ? null : _listElements(unit, value!, depth + 1);
      return elements == null ? null : [for (final (unit, el, _) in elements) (unit, el, e)];
    }
    final out = <(LibraryNode, ConstExpr, ConstExpr)>[];
    for (final el in e.elements) {
      final spread = el is SpreadElement ? _listElements(lib, el.expression, depth + 1) : null;
      if (spread == null) {
        out.add((lib, el, el));
      } else {
        out.addAll([for (final (unit, x, at) in spread) (unit, x, identical(unit, lib) ? at : el)]);
      }
    }
    return out;
  }

  /// Port of `collectLegacyAnimationNames`, for the `animations:` [e], source
  /// of [lib].
  void _animationTriggers(LibraryNode lib, ConstExpr e, ComponentMeta m, [int depth = 0]) {
    final elements = depth > 20 ? null : _listElements(lib, e);
    if (elements == null) {
      m.hasDynamicAnimations = true;
      return;
    }
    for (final (unit, el, _) in elements) {
      var (source, value) = (unit, el);
      for (var i = 0; i < 20 && value is! Instantiation; i++) {
        final reference = _constantReference(source, value);
        if (reference == null) break;
        (source, value) = reference;
      }
      if (value is ListLiteral) {
        _animationTriggers(source, value, m, depth + 1);
        continue;
      }
      final name = value is Instantiation && _isAnimationTrigger(source, value)
          ? value.arguments.positional.firstOrNull
          : null;
      final text = name == null ? null : _constantString(source, name, 0);
      if (text == null) {
        m.hasDynamicAnimations = true;
      } else if (!m.animationTriggers.contains(text)) {
        m.animationTriggers.add(text);
      }
    }
  }

  /// Whether [e] is `trigger(...)` of `package:ngx_next/animations.dart`.
  bool _isAnimationTrigger(LibraryNode lib, Instantiation e) {
    if (e.constructorName != null || (e.typeName != 'trigger' && e.typeName != 'AnimationTriggerMetadata')) return false;
    try {
      final declaration = program.resolve(lib, e.typeName, prefix: e.prefix);
      return declaration != null && isFrameworkLibrary(declaration.library.uri);
    } on ProgramError {
      return false;
    }
  }

  /// Port of `extractSchemas`.
  List<SchemaMetadata> _schemas(LibraryNode lib, ConstExpr list, LibraryMeta meta) {
    void error(ConstExpr at, String message) =>
        meta.diagnostics.add(NgxDiagnostic(lib, at.offset, at.end, message, code: 'NG1010'));
    if (list is! ListLiteral) {
      error(list, 'Component.schemas must be a list literal');
      return const [];
    }
    final schemas = <SchemaMetadata>[];
    for (final el in list.elements) {
      final name = el is Identifier ? el.name : null;
      final schema = switch (name) {
        'customElementsSchema' => CUSTOM_ELEMENTS_SCHEMA,
        'noErrorsSchema' => NO_ERRORS_SCHEMA,
        _ => null,
      };
      final declaration = schema == null ? null : program.resolve(lib, name!, prefix: (el as Identifier).prefix);
      if (declaration != null && isFrameworkLibrary(declaration.library.uri)) {
        schemas.add(schema!);
      } else {
        error(el, "'${_src(lib, el)}' is not a valid Component schema");
      }
    }
    return schemas;
  }

  ComponentMeta _component(LibraryNode lib, DartClassInfo c, DartAnnotation a, LibraryMeta meta) {
    final m = ComponentMeta(lib, c)..isCompat = _isCompatAnnotation(lib, a);
    _directive(lib, c, a, meta, m);
    final args = a.arguments;
    final template = args?.named['template'];
    if (template != null) {
      if (template is StringLiteral && !template.isInterpolated) {
        m.template = template.value;
        m.templateOffset = template.offset;
        m.templateEnd = template.end;
      } else {
        meta.diagnostics.add(NgxDiagnostic(lib, template.offset, template.end,
            'template must be a string literal without interpolation (use a raw string r\'\'\'...\'\'\' or escape \$)',
            code: 'NG1010'));
      }
    }
    m.templateUrl = _namedString(lib, args, 'templateUrl', meta: meta);
    if (m.template == null && m.templateUrl == null) {
      meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, 'component is missing a template', code: 'NG2001'));
    }
    for (final (value, literal) in _strings(lib, args?.named['styles'], meta, 'styles')) {
      m.styles.add(value);
      m.styleOffsets.add(literal?.offset);
    }
    m.styleUrls.addAll(_stringList(lib, args?.named['styleUrls'], meta, 'styleUrls'));
    final styleUrl = _namedString(lib, args, 'styleUrl', meta: meta);
    if (styleUrl != null) m.styleUrls.add(styleUrl);
    final imports = args?.named['imports'];
    if (imports is ListLiteral) {
      m.imports = imports.elements;
      m.importsOffset = imports.offset;
    } else if (imports != null) {
      meta.diagnostics.add(NgxDiagnostic(lib, imports.offset, imports.end, "'imports' must be a list literal"));
    }
    if (args?.named['schemas'] case final schemas?) m.schemas = _schemas(lib, schemas, meta);
    final vp = args?.named['viewProviders'];
    if (vp != null) {
      m.viewProvidersSource = _exported(lib, vp, meta, c.name, 'viewProviders');
      m.viewProvidersExpr = vp;
    }
    final animations = args?.named['animations'];
    if (animations != null) {
      m.animationsSource = _exported(lib, animations, meta, c.name, 'animations');
      _animationTriggers(lib, animations, m);
    }
    // As in Angular 22, a component without `changeDetection` is OnPush
    // (`ChangeDetectionStrategy.eager` keeps the former default), unless
    // ngx.json says otherwise; those of the AngularDart dialect are checked
    // always, as in ngdart.
    final cd = args?.named['changeDetection'];
    m.onPush = cd == null ? !m.isCompat && !eagerByDefault : _src(lib, cd).endsWith('onPush');
    final enc = args?.named['encapsulation'];
    if (enc != null) {
      final s = _src(lib, enc);
      m.encapsulation = s.endsWith('experimentalIsolatedShadowDom')
          ? Encapsulation.experimentalIsolatedShadowDom
          : s.endsWith('none')
              ? Encapsulation.none
              : s.endsWith('shadowDom')
                  ? Encapsulation.shadowDom
                  : Encapsulation.emulated;
    }
    final pw = args?.named['preserveWhitespaces'];
    if (pw is BoolLiteral) m.preserveWhitespaces = pw.value;
    if (m.isCompat) _compatComponent(lib, args, m, meta);
    return m;
  }

  /// The AngularDart parameters of `@Component` (ngdart `meta/directives.dart`,
  /// read like ngcompiler's `find_components.dart`).
  void _compatComponent(LibraryNode lib, DartArguments? args, ComponentMeta m, LibraryMeta meta) {
    // `directives:` and `pipes:` form the template scope, like `imports:`.
    final scope = <ConstExpr>[];
    for (final name in const ['directives', 'pipes']) {
      final e = args?.named[name];
      if (e == null) continue;
      if (e is ListLiteral) {
        scope.addAll(e.elements);
      } else {
        // A const list declared elsewhere (`directives: myDirectives`).
        scope.add(e);
      }
    }
    m.imports = scope;
    if (args?.named['directiveTypes'] case final types?) _directiveTypes(lib, types, m, meta);
    final exports = args?.named['exports'];
    if (exports is ListLiteral) {
      for (final el in exports.elements) {
        if (el is! Identifier && !(el is PropertyAccess && el.target is Identifier)) {
          // ngcompiler: "Item must be either a simple identifier or an
          // identifier with a library prefix" (find_components.dart).
          meta.diagnostics.add(NgxDiagnostic(lib, el.offset, el.end,
              'exports entries must be identifiers, optionally prefixed by an import prefix'));
        }
      }
      m.exports = exports.elements;
    } else if (exports != null) {
      meta.diagnostics.add(NgxDiagnostic(lib, exports.offset, exports.end, "'exports' must be a list literal"));
    }
    final pw = args?.named['preserveWhitespace'];
    if (pw is BoolLiteral) m.preserveWhitespaces = pw.value;
  }

  /// Reads `directiveTypes:` (port of ngcompiler's `TypedReader`).
  void _directiveTypes(LibraryNode lib, ConstExpr types, ComponentMeta m, LibraryMeta meta) {
    void error(ConstExpr at, String message) =>
        meta.diagnostics.add(NgxDiagnostic(lib, at.offset, at.end, message, code: 'NG1010'));
    final elements = _listElements(lib, types);
    if (elements == null) return error(types, 'directiveTypes must be a list literal');
    final parameters = {...?parseTypeParameters(m.classInfo.typeParameters)?.map((p) => p.name)};

    bool isTyped(ConstExpr e) =>
        e is Instantiation && e.typeName == 'Typed' && (e.constructorName == null || e.constructorName == 'of');

    late final String? Function(ConstExpr e) typeArgument;

    /// The type [e] (a `Typed`) gives: its name and its type arguments.
    (String, String?)? typed(Instantiation e) {
      final argument = e.typeArguments?.trim();
      final type = argument == null ? '' : argument.substring(1, argument.length - 1).trim();
      final generic = type.indexOf('<');
      final name = generic < 0 ? type : type.substring(0, generic).trim();
      if (!_typeName.hasMatch(name)) {
        error(e, 'Expected a generic type to be used as a type argument of "Typed"');
        return null;
      }
      if (e.constructorName == null) return (name, generic < 0 ? null : type.substring(generic));
      final list = e.arguments.positional.firstOrNull;
      if (list is! ListLiteral) {
        error(e, 'The type arguments of "Typed.of" must be a list literal');
        return null;
      }
      final arguments = [for (final a in list.elements) typeArgument(a)];
      return arguments.contains(null) ? null : (name, '<${arguments.join(', ')}>');
    }

    typeArgument = (e) {
      if (isTyped(e)) {
        e as Instantiation;
        if (e.arguments.named['on'] case final on?) {
          error(on, 'The "on" argument is only supported on the root "Typed" of a "Typed" expression');
          return null;
        }
        final type = typed(e);
        return type == null ? null : '${type.$1}${type.$2 ?? ''}';
      }
      final source = _src(lib, e).trim();
      if (source.startsWith('#')) {
        final symbol = source.substring(1).trim();
        if (parameters.contains(symbol)) return symbol;
        error(e, 'Attempted to flow a type parameter "$symbol", but "${m.name}" declares no such generic type parameter');
        return null;
      }
      if (e is Identifier || e is PropertyAccess || e is FunctionReference) return source;
      error(e, 'Expected a type argument of "Typed" to be a "Symbol", a "Type" or a "Typed"');
      return null;
    };

    for (final (unit, e, at) in elements) {
      if (!identical(unit, lib)) {
        // TODO(compat): entries of a constant of another library, whose types
        // the generated library may not be able to name.
        error(at, 'The entries of directiveTypes must be written in the library of ${m.name}');
        continue;
      }
      if (!isTyped(e)) {
        error(e, 'Expected an expression of type "Typed"');
        continue;
      }
      final type = typed(e as Instantiation);
      if (type == null) continue;
      final (name, typeArguments) = type;
      String? on;
      if (e.arguments.named['on'] case final ConstExpr reference when reference is! NullLiteral) {
        on = _constantString(lib, reference, 0);
        if (on == null) {
          error(reference, 'The "on" argument of "Typed" must be a string literal');
          continue;
        }
      }
      if (typeArguments != null) _checkExported(lib, _src(lib, e), e.offset, meta, m.name, 'directiveTypes');
      final dot = name.indexOf('.');
      Declaration? directive;
      try {
        directive = program.resolve(lib, name.substring(dot + 1), prefix: dot < 0 ? null : name.substring(0, dot));
      } on ProgramError {
        // Imported from two libraries: Dart reports it.
      }
      if (directive == null) {
        error(e, "Cannot resolve '$name' in directiveTypes of ${m.name}");
        continue;
      }
      m.directiveTypes.add(DirectiveTypeMeta(directive, typeArguments, on, e.offset, e.end));
    }
  }

  static final RegExp _typeName = RegExp(r'^[\w$]+(\.[\w$]+)?$');

  DirectiveMeta _directive(LibraryNode lib, DartClassInfo c, DartAnnotation a, LibraryMeta meta, DirectiveMeta m) {
    final args = a.arguments;
    m.selector = _namedString(lib, args, 'selector', meta: meta);
    // AngularDart's `<template>` is `<ng-template>` (see
    // `angular_dart_dialect.dart`): so are the element names of selectors.
    if (m.isCompat) m.selector = m.selector?.replaceAllMapped(_templateElementSelector, (x) => '${x[1]}ng-template');
    if (m.selector case final selector? when selector.isNotEmpty) {
      try {
        CssSelector.parse(selector, angularDart: m.isCompat);
      } on StateError catch (e) {
        meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, 'Invalid selector "$selector" of ${c.name}: ${e.message}',
            code: 'NG2009'));
        m.selector = null;
      }
    }
    // Without a selector the directive only applies as a host directive, or
    // is a base class.
    if (m.selector == '' && !m.isComponent) {
      meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, 'Directive ${c.name} has no selector, please add it!',
          code: 'NG2004'));
    }
    final exportAs = _namedString(lib, args, 'exportAs', meta: meta);
    if (exportAs != null) m.exportAs = exportAs.split(',').map((s) => s.trim()).toList();
    final providers = args?.named['providers'];
    if (providers != null) {
      m.providersSource = _exported(lib, providers, meta, c.name, 'providers');
      m.providersExpr = providers;
    }
    if (m.isCompat) {
      final visibility = args?.named['visibility'];
      m.visibilityAll = visibility != null && _src(lib, visibility).endsWith('all');
    }
    for (final i in c.interfaces) {
      final base = i.split('<').first.split('.').last.trim();
      if (_lifecycleInterfaces.contains(base)) m.lifecycle.add(base);
    }
    if (c.methods.any((mm) => mm.name == 'ngOnDestroy')) m.lifecycle.add('OnDestroy');
    // Control directives (port of ngtsc's `extractControlDirectiveDefinition`).
    if (c.methods.any((mm) => mm.name == 'ngControlCreate' && !mm.isStatic)) {
      m.isControlDirective = true;
      m.hasControlUpdate = c.methods.any((mm) => mm.name == 'ngControlUpdate' && !mm.isStatic);
      for (final f in c.fields) {
        if (f.name != 'ngControlPassThroughInput' || !f.isStatic) continue;
        final init = f.initializerExpression;
        if (f.isConst && init is StringLiteral && !init.isInterpolated) {
          m.controlPassThroughInput = init.value;
        } else {
          meta.diagnostics.add(NgxDiagnostic(lib, f.offset, f.end,
              'ngControlPassThroughInput must be a static const String literal',
              code: 'NGX0004'));
        }
      }
    }

    _templateGuards(lib, c, m);
    _members(lib, c, args, m, meta);
    m.deps = _deps(lib, c, meta, compat: m.isCompat);
    return m;
  }

  /// The inputs, outputs, host bindings and host directives declared by the
  /// annotation arguments [args] of a class: [m]'s own, or those of an
  /// annotated superclass, which [m] inherits (Angular's
  /// `ɵɵInheritDefinitionFeature`).
  void _annotationMembers(LibraryNode lib, DartArguments? args, DirectiveMeta m, LibraryMeta meta) {
    void checkPublic(String member, String list) {
      if (!member.startsWith('_')) return;
      final at = args!.named[list]!;
      meta.diagnostics.add(NgxDiagnostic(lib, at.offset, at.end, privateMemberMessage(member, 'the $list of ${m.name}'),
          code: 'NGX0003'));
    }

    // Decorator-level inputs/outputs: ['name', 'name: alias'].
    for (final s in _stringList(lib, args?.named['inputs'], meta, 'inputs')) {
      final (prop, alias) = _splitBinding(s);
      checkPublic(prop, 'inputs');
      m.inputs
        ..removeWhere((i) => i.classPropertyName == prop)
        ..add(InputMeta(classPropertyName: prop, bindingPropertyName: alias, kind: InputKind.field));
    }
    for (final s in _stringList(lib, args?.named['outputs'], meta, 'outputs')) {
      final (prop, alias) = _splitBinding(s);
      checkPublic(prop, 'outputs');
      m.outputs
        ..removeWhere((o) => o.classPropertyName == prop)
        ..add(OutputMeta(
            classPropertyName: prop,
            bindingPropertyName: alias,
            kind: _outputKind(MemberTypes(program).memberOf(m.sourceUnit, m.classInfo, prop)?.type?.text)));
    }
    final host = args?.named['host'];
    if (host is MapLiteral) {
      for (final e in host.entries) {
        final k = e.key;
        final v = e.value;
        final key = _constantString(lib, k, 0);
        final value = _constantString(lib, v, 0);
        if (key == null || value == null) {
          meta.diagnostics.add(NgxDiagnostic(lib, e.key.offset, e.value.end, 'host bindings must be string literals'));
          continue;
        }
        _addHost(m, key, value, HostSource(lib, k.offset, k.end, v.offset, v.end));
      }
    }
    final hostDirectives = args?.named['hostDirectives'];
    final elements = hostDirectives == null ? null : _listElements(lib, hostDirectives);
    if (elements != null) {
      for (final (unit, e, at) in elements) {
        _hostDirective(unit, e, m, meta, lib, at);
      }
    } else if (hostDirectives != null) {
      meta.diagnostics.add(NgxDiagnostic(lib, hostDirectives.offset, hostDirectives.end,
          'hostDirectives must be a list literal', code: 'NG2013'));
    }
  }

  /// An element of `hostDirectives:`, or of a constant list spread in it; it
  /// comes from the expression [at] of [atLib], the one to report.
  void _hostDirective(
      LibraryNode lib, ConstExpr e, DirectiveMeta m, LibraryMeta meta, LibraryNode atLib, ConstExpr at) {
    final listedBy = identical(e, at) ? null : (atLib, at);
    if (e is Instantiation && e.typeName.split('.').last == 'HostDirective') {
      final args = e.arguments;
      final directive = args.positional.firstOrNull;
      if (directive != null) {
        Map<String, String> exposed(String name) => {
              for (final s in _stringList(lib, args.named[name], meta, name))
                if (_splitBinding(s) case (final prop, final alias)) prop: alias,
            };
        m.hostDirectives.add(HostDirectiveConfig(lib, e, directive, exposed('inputs'), exposed('outputs'),
            listedBy: listedBy));
        return;
      }
    } else if (e is Identifier || e is PropertyAccess) {
      m.hostDirectives.add(HostDirectiveConfig(lib, e, e, const {}, const {}, listedBy: listedBy));
      return;
    }
    meta.diagnostics.add(NgxDiagnostic(atLib, at.offset, at.end,
        'Host directives must be directive classes or HostDirective(...) entries', code: 'NG2013'));
  }

  /// Port of ngtsc's `extractDirectiveGuards`: `ngTemplateContextGuard`
  /// and `ngTemplateGuard_<input>` static members.
  void _templateGuards(LibraryNode lib, DartClassInfo c, DirectiveMeta m) {
    const prefix = 'ngTemplateGuard_';
    for (final mt in c.methods) {
      if (!mt.isStatic) continue;
      if (mt.name == 'ngTemplateContextGuard' && mt.kind == DartMethodKind.method) {
        m.contextGuard = ContextGuardMeta(mt.returnType, _nonNullContextMembers(lib, mt.returnType));
      } else if (mt.name.startsWith(prefix) && mt.name.length > prefix.length) {
        final input = mt.name.substring(prefix.length);
        if (mt.kind == DartMethodKind.method) {
          m.templateGuards[input] = TemplateGuardKind.invocation;
        } else if (mt.isGetter) {
          // `static String get ngTemplateGuard_x => 'binding';`
          m.templateGuards[input] = TemplateGuardKind.binding;
        }
      }
    }
    for (final f in c.fields) {
      if (!f.isStatic || !f.name.startsWith(prefix) || f.name.length == prefix.length) continue;
      final init = f.initializerExpression;
      if (init is StringLiteral && init.value == 'binding') {
        m.templateGuards[f.name.substring(prefix.length)] = TemplateGuardKind.binding;
      }
    }
  }

  /// Members of the class-like type [type] (written in [lib]) declared with
  /// the `NonNullInTemplate<X>` marker type.
  Set<String> _nonNullContextMembers(LibraryNode lib, String? type) {
    if (type == null) return const {};
    var name = type.trim();
    if (name.endsWith('?')) name = name.substring(0, name.length - 1);
    final lt = name.indexOf('<');
    if (lt >= 0) name = name.substring(0, lt);
    final dot = name.indexOf('.');
    final decl = dot < 0
        ? program.resolve(lib, name.trim())
        : program.resolve(lib, name.substring(dot + 1).trim(), prefix: name.substring(0, dot).trim());
    final info = decl?.classInfo;
    if (info == null) return const {};
    bool marked(String? t) => t != null && RegExp(r'^(?:[A-Za-z_$][\w$]*\.)?NonNullInTemplate\s*<').hasMatch(t.trim());
    // The most derived declaration of each member tells.
    final members = <String, bool>{};
    for (final (_, c) in MemberTypes(program).hierarchy(decl!.library, info)) {
      for (final f in c.fields) {
        if (!f.isStatic) members.putIfAbsent(f.name, () => marked(f.type));
      }
      for (final g in c.methods) {
        if (!g.isStatic && g.isGetter) members.putIfAbsent(g.name, () => marked(g.returnType));
      }
    }
    return {
      for (final MapEntry(key: name, value: marked) in members.entries)
        if (marked) name,
    };
  }

  static (String, String) _splitBinding(String s) {
    final i = s.indexOf(':');
    if (i < 0) return (s.trim(), s.trim());
    return (s.substring(0, i).trim(), s.substring(i + 1).trim());
  }

  static void _addHost(DirectiveMeta m, String key, String value, HostSource source) {
    final host = m.host;
    if (key.startsWith('[') && key.endsWith(']')) {
      final name = key.substring(1, key.length - 1);
      host.properties[name] = value;
      host.propertySources[name] = source;
    } else if (key.startsWith('(') && key.endsWith(')')) {
      final name = key.substring(1, key.length - 1);
      host.listeners[name] = value;
      host.listenerSources[name] = source;
    } else {
      // The classes and styles of a superclass are kept (Angular's
      // `mergeHostAttrsAcrossInheritance`); later styles win.
      final inherited = m.isCompat || key != 'class' && key != 'style' ? null : host.attributes[key];
      host.attributes[key] = switch (inherited) {
        null => value,
        _ when key == 'style' => '$inherited;$value',
        _ => {...inherited.trim().split(_spaces), ...value.trim().split(_spaces)}.join(' '),
      };
    }
  }

  static final RegExp _spaces = RegExp(r'\s+');

  void _members(LibraryNode lib, DartClassInfo c, DartArguments? args, DirectiveMeta m, LibraryMeta meta) {
    // The member metadata of superclasses and mixins is merged, the class's
    // own members last (they override): Angular's `ɵɵInheritDefinitionFeature`
    // (inputs, outputs, host bindings and listeners, queries of decorated
    // base classes; Dart mixins are treated as base classes), AngularDart's
    // ngcompiler `_collectInheritableMetadata`.
    _inheritedMembers(lib, c, m, meta, {c});
    _annotationMembers(lib, args, m, meta);
    _ownMembers(lib, c, m, meta);
    // A binding declared again for another member is that of the most derived
    // class (Angular's `fillProperties`); two of a class are an error (NG1054).
    _keepLast(m.inputs, (i) => i.bindingPropertyName);
    _keepLast(m.outputs, (o) => o.bindingPropertyName);
    if (!m.isCompat) _checkMembers(lib, c, args, m.isComponent ? 'Component' : 'Directive', meta);
  }

  static void _keepLast<T>(List<T> list, String Function(T) key) {
    final last = <String, T>{for (final e in list) key(e): e};
    if (last.length != list.length) list.retainWhere((e) => identical(last[key(e)], e));
  }

  void _inheritedMembers(LibraryNode lib, DartClassInfo c, DirectiveMeta m, LibraryMeta meta, Set<DartClassInfo> seen,
      [InheritedTypeScope? scope]) {
    for (final t in [if (c.superclass != null) c.superclass!, ...c.mixins]) {
      final (prefix, name) = splitTypeName(t);
      Declaration? decl;
      try {
        decl = program.resolve(lib, name, prefix: prefix);
      } on ProgramError {
        decl = null;
      }
      final info = decl?.classInfo;
      if (decl == null || info == null || !seen.add(info)) continue;
      var unit = decl.library;
      for (final u in [decl.library, ...program.partsOf(decl.library)]) {
        if (u.info.classes.contains(info)) unit = u;
      }
      final inherited = InheritedTypeScope(
          unit, [for (final p in parseTypeParameters(info.typeParameters) ?? const <TypeParameter>[]) p.name],
          _typeArguments(t), scope);
      _inheritedMembers(unit, info, m, meta, seen, inherited);
      final annotation = _find(unit, info.annotations, 'Directive') ?? _find(unit, info.annotations, 'Component');
      if (annotation != null && !_isCompatAnnotation(unit, annotation)) {
        _annotationMembers(unit, annotation.arguments, m, meta);
        if (_find(unit, info.annotations, 'Component') != null) {
          if (m is ComponentMeta) {
            if (annotation.arguments?.named['animations'] case final animations?) {
              m.animatedSuperclass = (decl.library, info.name);
              _animationTriggers(unit, animations, m);
            }
          } else if (!m.isCompat && m.selector != null) {
            // Abstract directives may extend components.
            final own = m.classInfo;
            meta.diagnostics.add(NgxDiagnostic(m.sourceUnit, own.nameOffset, own.nameOffset + own.name.length,
                'Directives cannot inherit Components. Directive ${own.name} is attempting to extend component '
                '${info.name}',
                code: 'NG0903'));
          }
        }
      }
      _ownMembers(unit, info, m, meta, inherited);
    }
  }

  /// The type arguments of the type [type].
  static List<String> _typeArguments(String type) {
    final lt = type.indexOf('<');
    final end = type.lastIndexOf('>');
    return lt < 0 || end < lt ? const [] : splitTypeArguments(type.substring(lt + 1, end));
  }

  /// The types and functions giving signals.
  static final RegExp _signalType = RegExp(r'^(Writable|Model|Input)?Signal(WithTransform)?(<.*>)?$', dotAll: true);
  static final RegExp _signalFunction = RegExp(
      r'^(signal|computed|linkedSignal|toSignal|viewChildren|contentChildren|(model|viewChild|contentChild)(\.required)?'
      r'|input(\.(required|withTransform|requiredWithTransform))?)$');

  static void _signalMember(DirectiveMeta m, String name, {String? type, String? callee}) {
    final isSignal = type != null ? _signalType.hasMatch(type) : callee != null && _signalFunction.hasMatch(callee);
    isSignal ? m.signalMembers.add(name) : m.signalMembers.remove(name);
  }

  String? _callee(LibraryNode lib, DartField f) => initializerCalleeOf(program, lib, f.initializerCallee);

  /// The `@HostBinding`s of a static member: ngcompiler takes those of the
  /// class itself, not the inherited ones.
  void _staticHostBinding(
      LibraryNode lib, DirectiveMeta m, LibraryMeta meta, List<DartAnnotation> annotations, String name) {
    if (!m.isCompat) return;
    final bindings = [
      for (final a in annotations)
        if (_isFrameworkAnnotation(lib, a, 'HostBinding')) a,
    ];
    if (bindings.isNotEmpty) _memberAnnotations(lib, m, meta, bindings, name, null, isSetter: false);
  }

  /// The members declared by [c], the class of [m] or, with the [scope] of
  /// its types, one it inherits from.
  void _ownMembers(LibraryNode lib, DartClassInfo c, DirectiveMeta m, LibraryMeta meta, [InheritedTypeScope? scope]) {
    for (final f in c.fields) {
      if (f.isStatic) {
        if (scope == null) _staticHostBinding(lib, m, meta, f.annotations, f.name);
        continue;
      }
      m.readableMembers.add(f.name);
      final callee = _callee(lib, f);
      _signalMember(m, f.name, type: f.type, callee: callee);
      final typeArgs = _typeArgs(f.initializerTypeArgs);
      final initArgs = f.initializerArguments;
      switch (callee) {
        case 'input':
        case 'input.required':
        case 'input.withTransform':
        case 'input.requiredWithTransform':
          final alias = _namedString(lib, initArgs, 'alias', meta: meta) ?? f.name;
          final transform = initArgs?.named['transform'];
          _forget(m, f.name);
          m.inputs.add(InputMeta(
            classPropertyName: f.name,
            bindingPropertyName: alias,
            kind: InputKind.signal,
            required: callee!.contains('required'),
            type: typeArgs.isNotEmpty ? typeArgs.first : null,
            transformSource: transform == null ? null : _exported(lib, transform, meta, m.name, 'input transform'),
            transformInputType: typeArgs.length > 1 ? typeArgs[1] : null,
            typeScope: scope,
          ));
          continue;
        case 'model':
        case 'model.required':
          final alias = _namedString(lib, initArgs, 'alias', meta: meta) ?? f.name;
          final t = typeArgs.isNotEmpty ? typeArgs.first : null;
          _forget(m, f.name);
          m.inputs.add(InputMeta(
              classPropertyName: f.name,
              bindingPropertyName: alias,
              kind: InputKind.model,
              required: callee == 'model.required',
              type: t,
              typeScope: scope));
          m.outputs.add(OutputMeta(
              classPropertyName: f.name, bindingPropertyName: '${alias}Change', kind: OutputKind.model, eventType: t));
          continue;
        case 'output':
          _forget(m, f.name);
          m.outputs.add(OutputMeta(
              classPropertyName: f.name,
              bindingPropertyName: _namedString(lib, initArgs, 'alias', meta: meta) ?? f.name,
              kind: OutputKind.emitterRef,
              eventType: typeArgs.isNotEmpty ? typeArgs.first : null));
          continue;
        case 'outputFromStream':
          _forget(m, f.name);
          m.outputs.add(OutputMeta(classPropertyName: f.name, bindingPropertyName: f.name, kind: OutputKind.stream));
          continue;
        case 'viewChild':
        case 'viewChild.required':
        case 'viewChildren':
        case 'contentChild':
        case 'contentChild.required':
        case 'contentChildren':
          _forget(m, f.name);
          final q = _signalQuery(lib, f.name, callee!, initArgs, meta, f, m.name);
          if (q != null) (callee.startsWith('view') ? m.viewQueries : m.contentQueries).add(q);
          continue;
      }
      // `final changes = EventEmitter<int>()`: the type of the initializer.
      final inferred = callee == null ? null : '${callee.split('.').first}${f.initializerTypeArgs ?? ''}';
      _memberAnnotations(lib, m, meta, f.annotations, f.name, f.type,
          isSetter: false, initializerType: inferred, scope: scope);
    }
    // Fields and getters hide the methods of the superclasses (event
    // tear-offs, see [DirectiveMeta.instanceMethods]).
    for (final f in c.fields) {
      if (!f.isStatic) m.instanceMethods.remove(f.name);
    }
    for (final method in c.methods) {
      if (method.isStatic) {
        if (scope == null) _staticHostBinding(lib, m, meta, method.annotations, method.name);
        continue;
      }
      if (method.kind == DartMethodKind.method) {
        final positional = method.parameters.where((p) => !p.isNamed).firstOrNull;
        // The type is source text of [lib]: usable by the generated library
        // of the class's own library only.
        final sameLibrary = identical(lib.partOwner ?? lib, m.library.partOwner ?? m.library);
        m.instanceMethods[method.name] = (
          takesEvent: positional != null,
          eventType: sameLibrary && method.typeParameters == null ? positional?.type : null,
        );
      } else if (method.kind == DartMethodKind.getter) {
        m.readableMembers.add(method.name);
        m.instanceMethods.remove(method.name);
        _signalMember(m, method.name, type: method.returnType);
      }
      final isSetter = method.kind == DartMethodKind.setter;
      final type = isSetter && method.parameters.isNotEmpty ? method.parameters.first.type : method.returnType;
      _memberAnnotations(lib, m, meta, method.annotations, method.name, type,
          isSetter: isSetter, method: method, scope: scope);
    }
  }

  /// Drops the inherited bindings and queries of the member [name], which a
  /// subclass declares again.
  static void _forget(DirectiveMeta m, String name) {
    m.inputs.removeWhere((i) => i.classPropertyName == name);
    m.outputs.removeWhere((o) => o.classPropertyName == name);
    m.viewQueries.removeWhere((q) => q.propertyName == name);
    m.contentQueries.removeWhere((q) => q.propertyName == name);
  }

  static List<String> _typeArgs(String? src) {
    if (src == null) return const [];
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

  QueryMeta? _signalQuery(
      LibraryNode lib, String name, String callee, DartArguments? args, LibraryMeta meta, DartField f, String className) {
    final pred = args != null && args.positional.isNotEmpty ? args.positional.first : null;
    if (pred == null) {
      meta.diagnostics.add(NgxDiagnostic(lib, f.offset, f.end, '$callee requires a locator'));
      return null;
    }
    final Object predicate = pred is StringLiteral ? [pred.value] : _exported(lib, pred, meta, className, 'query locator');
    final read = args!.named['read'];
    final desc = args.named['descendants'];
    final isChildren = callee.endsWith('Children');
    return QueryMeta(
      unit: lib,
      propertyName: name,
      predicate: predicate,
      first: !isChildren,
      descendants: desc is BoolLiteral ? desc.value : (callee.startsWith('view') || !isChildren),
      isSignal: true,
      read: read == null ? null : _exported(lib, read, meta, className, 'query read token'),
      required: callee.endsWith('.required'),
    );
  }

  void _memberAnnotations(LibraryNode lib, DirectiveMeta m, LibraryMeta meta, List<DartAnnotation> annotations,
      String name, String? type,
      {required bool isSetter, DartMethod? method, String? initializerType, InheritedTypeScope? scope}) {
    for (final a in annotations) {
      if (name.startsWith('_')) {
        final what = const ['Input', 'Output', 'HostBinding', 'HostListener']
            .where((w) => _isFrameworkAnnotation(lib, a, w))
            .firstOrNull;
        if (what != null) {
          meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, privateMemberMessage(name, '@$what of ${m.name}'),
              code: 'NGX0003'));
          // The binding of an input or output still names it.
          if (what.startsWith('Host')) continue;
        }
      }
      if (_isFrameworkAnnotation(lib, a, 'Input')) {
        final pos = a.arguments?.positional ?? const <ConstExpr>[];
        String alias = name;
        var required = false;
        String? transform;
        SourceType? parameter;
        if (pos.isNotEmpty && pos.first is! NullLiteral) {
          alias = _string(lib, pos.first, meta, "@Input's alias must be a string") ?? name;
        }
        if (pos.length > 1 && pos[1] is BoolLiteral) required = (pos[1] as BoolLiteral).value;
        if (pos.length > 2) {
          transform = _exported(lib, pos[2], meta, m.name, 'input transform');
          parameter = MemberTypes(program).parameterOf(lib, pos[2]);
        }
        m.inputs.removeWhere((i) => i.classPropertyName == name);
        m.inputs.add(InputMeta(
            classPropertyName: name,
            bindingPropertyName: alias,
            kind: isSetter ? InputKind.setter : InputKind.field,
            required: required,
            type: type,
            transformSource: transform,
            transformUnit: lib,
            transformParameter: parameter,
            typeScope: scope));
      } else if (_isFrameworkAnnotation(lib, a, 'Output')) {
        final pos = a.arguments?.positional ?? const <ConstExpr>[];
        final alias = pos.isEmpty || pos.first is NullLiteral
            ? name
            : _string(lib, pos.first, meta, "@Output's alias must be a string") ?? name;
        final outputType = type ?? initializerType;
        m.outputs.removeWhere((o) => o.classPropertyName == name);
        m.outputs.add(OutputMeta(
            classPropertyName: name,
            bindingPropertyName: alias,
            kind: _outputKind(outputType),
            eventType: _typeArgs(outputType?.contains('<') == true
                    ? outputType!.substring(outputType.indexOf('<'))
                    : null)
                .firstOrNull));
      } else if (_isFrameworkAnnotation(lib, a, 'HostBinding')) {
        final pos = a.arguments?.positional ?? const <ConstExpr>[];
        final target = pos.isEmpty || pos.first is NullLiteral
            ? name
            : _string(lib, pos.first, meta, "@HostBinding's argument must be a string");
        if (target != null) {
          m.host.properties[target] = name;
          m.host.propertySources[target] = HostSource(lib, a.offset, a.end, a.offset, a.end);
        }
      } else if (_isFrameworkAnnotation(lib, a, 'HostListener')) {
        final pos = a.arguments?.positional ?? const <ConstExpr>[];
        if (pos.isEmpty) {
          meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, '@HostListener requires an event name'));
          continue;
        }
        final event = _string(lib, pos.first, meta, "@HostListener's event name argument must be a string");
        if (event == null) continue;
        var callArgs = pos.length > 1 ? _stringList(lib, pos[1], meta, '@HostListener args') : const <String>[];
        // AngularDart passes `$event` to a listener method taking an
        // argument when no `args` are given (ngcompiler `HostListener`).
        if (m.isCompat && pos.length == 1 && method != null) {
          final params = method.parameters.where((p) => !p.isNamed).toList();
          if (params.isNotEmpty && params.length <= 1) callArgs = const [r'$event'];
        }
        m.host.listeners[event] = '$name(${callArgs.join(', ')})';
        m.host.listenerSources[event] = HostSource(lib, a.offset, a.end, a.offset, a.end);
      } else {
        for (final q in const ['ViewChild', 'ViewChildren', 'ContentChild', 'ContentChildren']) {
          if (!_isFrameworkAnnotation(lib, a, q)) continue;
          final pos = a.arguments?.positional ?? const <ConstExpr>[];
          if (pos.isEmpty) continue;
          final pred = pos.first;
          final named = a.arguments!.named;
          final read = named['read'];
          final st = named['static'];
          final desc = named['descendants'];
          final distinct = named['emitDistinctChangesOnly'];
          final query = QueryMeta(
            unit: lib,
            propertyName: name,
            predicate: pred is StringLiteral
                ? pred.value.split(',').map((s) => s.trim()).toList()
                : _exported(lib, pred, meta, m.name, 'query locator'),
            first: !q.endsWith('Children'),
            // AngularDart's ContentChildren default to `descendants: true`
            // (ngdart meta/directives.dart).
            descendants: desc is BoolLiteral ? desc.value : (m.isCompat || q != 'ContentChildren'),
            isSignal: false,
            read: read == null ? null : _exported(lib, read, meta, m.name, 'query read token'),
            isStatic: st is BoolLiteral && st.value,
            memberType: type,
            emitDistinctChangesOnly: distinct is! BoolLiteral || distinct.value,
          );
          // A member redeclared by a subclass overrides the inherited query.
          m.viewQueries.removeWhere((x) => x.propertyName == name);
          m.contentQueries.removeWhere((x) => x.propertyName == name);
          (q.startsWith('View') ? m.viewQueries : m.contentQueries).add(query);
        }
      }
    }
  }

  static OutputKind _outputKind(String? type) => switch (type == null ? null : splitTypeName(type).$2) {
        'Stream' || 'EventEmitter' => OutputKind.stream,
        'OutputRef' || 'OutputEmitterRef' || 'ModelSignal' => OutputKind.emitterRef,
        _ => OutputKind.unknown,
      };

  PipeMeta _pipe(LibraryNode lib, DartClassInfo c, DartAnnotation a, LibraryMeta meta) {
    final pos = a.arguments?.positional ?? const <ConstExpr>[];
    var name = pos.isEmpty ? null : _string(lib, pos.first, meta, '@Pipe.name must be a string');
    name ??= _namedString(lib, a.arguments, 'name', meta: meta);
    if (name == null) {
      if (pos.isEmpty) {
        meta.diagnostics.add(NgxDiagnostic(lib, a.offset, a.end, 'Pipe ${c.name} is missing a name', code: 'NG2002'));
      }
      name = c.name;
    }
    final pure = a.arguments?.named['pure'];
    final m = PipeMeta(lib, c, name, pure: pure is! BoolLiteral || pure.value);
    if (!c.methods.any((mm) => mm.name == 'transform')) {
      meta.diagnostics.add(NgxDiagnostic(lib, c.offset, c.nameOffset + c.name.length,
          'Pipe ${c.name} must declare a transform() method'));
    }
    m.deps = _deps(lib, c, meta);
    return m;
  }

  /// Constructor DI dependencies (Angular's `getConstructorDependencies`).
  List<DependencyMeta>? _deps(LibraryNode lib, DartClassInfo c, LibraryMeta meta, {bool compat = false}) {
    DartConstructor? ctor;
    for (final k in c.constructors) {
      if (k.name == null && !k.isFactory) ctor = k;
    }
    if (ctor == null) {
      if (c.constructors.isEmpty) return const [];
      final unnamedFactory = c.constructors.where((k) => k.name == null);
      if (unnamedFactory.isNotEmpty) ctor = unnamedFactory.first;
    }
    if (ctor == null) {
      meta.diagnostics.add(NgxDiagnostic(lib, c.offset, c.nameOffset + c.name.length,
          '${c.name} needs an unnamed constructor to be created by dependency injection', code: 'NG2003'));
      return null;
    }
    return _constructorDeps(lib, c, ctor, meta, compat: compat);
  }

  /// The constructor AngularDart creates a provider class with and its
  /// dependencies (ngcompiler `analyzer/di/dependencies.dart`): the unnamed
  /// constructor (generative or factory), else the first public named one.
  /// Null when the class has no usable constructor (reported).
  (String?, List<DependencyMeta>)? compatClassDeps(LibraryNode unit, DartClassInfo c, List<NgxDiagnostic> diagnostics) {
    final meta = LibraryMeta(unit.partOwner ?? unit);
    if (c.constructors.isEmpty) {
      if (c.modifiers.contains('abstract')) {
        diagnostics.add(NgxDiagnostic(unit, c.offset, c.nameOffset + c.name.length,
            'Cannot create the abstract class ${c.name}: provide it with useClass, useFactory or useValue',
            code: 'NG2003'));
        return null;
      }
      return (null, const []);
    }
    DartConstructor? ctor;
    for (final k in c.constructors) {
      if (k.name == null) ctor = k;
    }
    if (ctor != null && !ctor.isFactory && c.modifiers.contains('abstract')) ctor = null;
    ctor ??= c.constructors.where((k) => k.name != null && !k.name!.startsWith('_')).firstOrNull;
    if (ctor == null) {
      diagnostics.add(NgxDiagnostic(unit, c.offset, c.nameOffset + c.name.length,
          '${c.name} has no public constructor to be created by dependency injection', code: 'NG2003'));
      return null;
    }
    final deps = _parameterDeps(unit, c.name, ctor.parameters, c, meta,
        compat: true, service: true, superConstructor: _superConstructor(ctor));
    diagnostics.addAll(meta.diagnostics);
    return deps == null ? null : (ctor.name, deps);
  }

  /// The dependencies of a function of a `FactoryProvider` without `deps:`
  /// (ngcompiler `analyzer/di/dependencies.dart` `parseMethodDependencies`).
  List<DependencyMeta>? compatFunctionDeps(
      LibraryNode unit, String name, List<DartParameter> parameters, List<NgxDiagnostic> diagnostics) {
    final meta = LibraryMeta(unit.partOwner ?? unit);
    final deps = _parameterDeps(unit, name, parameters, null, meta, compat: true, service: true);
    diagnostics.addAll(meta.diagnostics);
    return deps;
  }

  List<DependencyMeta>? _constructorDeps(LibraryNode lib, DartClassInfo c, DartConstructor ctor, LibraryMeta meta,
          {required bool compat}) =>
      _parameterDeps(lib, c.name, ctor.parameters, c, meta,
          compat: compat, superConstructor: _superConstructor(ctor));

  /// The superclass constructor the initializers of [ctor] call.
  static String? _superConstructor(DartConstructor ctor) => _superCall.firstMatch(ctor.initializers ?? '')?.group(1);
  static final RegExp _superCall = RegExp(r'(?<![\w$.])super\s*(?:\.\s*([\w$]+)\s*)?\(');

  /// The declared type of the parameter of the superclass's constructor
  /// [constructor] (null: the unnamed one) a `super.x` parameter [p] forwards
  /// to ([index]: its position among the positional super parameters), with
  /// the library (or part) it is written in. A type parameter of the
  /// superclass is the type argument [c] gives it.
  (String, LibraryNode)? _superParameterType(LibraryNode lib, DartClassInfo c, String? constructor, DartParameter p,
      int index, Set<DartClassInfo> seen) {
    final superclass = c.superclass;
    if (superclass == null || !seen.add(c)) return null;
    final (prefix, name) = splitTypeName(superclass);
    Declaration? decl;
    try {
      decl = program.resolve(lib, name, prefix: prefix);
    } on ProgramError {
      return null;
    }
    final sc = decl?.classInfo;
    if (decl == null || sc == null) return null;
    final ctor = sc.constructors.where((k) => k.name == constructor).firstOrNull;
    if (ctor == null) return null;
    DartParameter? target;
    if (p.isNamed) {
      target = ctor.parameters.where((q) => q.isNamed && q.name == p.name).firstOrNull;
    } else {
      final positional = ctor.parameters.where((q) => !q.isNamed).toList();
      if (index >= 0 && index < positional.length) target = positional[index];
    }
    if (target == null) return null;
    (String, LibraryNode)? found;
    if (target.type case final type?) {
      found = (type, decl.library);
    } else if (target.isInitializingFormal) {
      for (final f in sc.fields) {
        if (f.name == target.name && f.type != null) found = (f.type!, decl.library);
      }
    } else if (target.isSuperFormal) {
      final positional = ctor.parameters.where((q) => q.isSuperFormal && !q.isNamed).toList();
      found = _superParameterType(
          decl.library, sc, _superConstructor(ctor), target, positional.indexOf(target), seen);
    }
    if (found == null) return null;
    final nullable = found.$1.endsWith('?');
    final type = nullable ? found.$1.substring(0, found.$1.length - 1) : found.$1;
    final parameter = (parseTypeParameters(sc.typeParameters) ?? const <TypeParameter>[]).indexWhere((q) => q.name == type);
    if (parameter < 0) return found;
    final arguments = _typeArguments(superclass);
    if (parameter >= arguments.length) return null;
    final argument = arguments[parameter];
    return (nullable && !argument.endsWith('?') ? '$argument?' : argument, lib);
  }

  /// Whether the type [type] of a parameter of [c] is no injection token: a
  /// type parameter, a function or a record type.
  static bool _isNoToken(String type, DartClassInfo? c) {
    final t = type.endsWith('?') ? type.substring(0, type.length - 1).trimRight() : type.trim();
    if (t.startsWith('(') || t == 'void' || _functionType.hasMatch(t)) return true;
    return (parseTypeParameters(c?.typeParameters) ?? const <TypeParameter>[]).any((p) => p.name == t);
  }

  static final RegExp _functionType = RegExp(r'(?<![\w$.])Function\s*(?:<[^()]*>\s*)?\(.*\)$', dotAll: true);

  List<DependencyMeta>? _parameterDeps(
      LibraryNode lib, String ownerName, List<DartParameter> parameters, DartClassInfo? c, LibraryMeta meta,
      {required bool compat, bool service = false, String? superConstructor}) {
    final deps = <DependencyMeta>[];
    var skipPositional = false;
    for (final p in parameters) {
      String? token = p.type;
      var unit = lib;
      var injectToken = false;
      var optional = p.type != null && p.type!.endsWith('?');
      var self = false, skipSelf = false, host = false;
      var optionalAnnotation = false;
      String? attr;
      for (final a in p.annotations) {
        if (_isFrameworkAnnotation(lib, a, 'Inject')) {
          final pos = a.arguments?.positional ?? const <ConstExpr>[];
          if (pos.isNotEmpty) {
            token = _exported(lib, pos.first, meta, ownerName, 'constructor dependencies');
            injectToken = true;
          }
        } else if (_isFrameworkAnnotation(lib, a, 'Optional')) {
          optional = true;
          optionalAnnotation = true;
        } else if (_isFrameworkAnnotation(lib, a, 'Self')) {
          self = true;
        } else if (_isFrameworkAnnotation(lib, a, 'SkipSelf')) {
          skipSelf = true;
        } else if (_isFrameworkAnnotation(lib, a, 'Host')) {
          host = true;
        } else if (_isFrameworkAnnotation(lib, a, 'Attribute')) {
          final pos = a.arguments?.positional ?? const <ConstExpr>[];
          if (pos.isNotEmpty && pos.first is StringLiteral) attr = (pos.first as StringLiteral).value;
        } else if (compat && a.arguments == null && a.constructorName == null && _isTokenConstant(lib, a)) {
          // ngdart: an `OpaqueToken` / `MultiToken` constant used as an
          // annotation is `@Inject(token)`.
          token = a.prefix == null ? a.name : '${a.prefix}.${a.name}';
          _checkExported(lib, token, a.offset, meta, ownerName, 'constructor dependencies');
          injectToken = true;
        }
      }
      // ngcompiler (analyzer/di/dependencies.dart) does not inject optional
      // named parameters, nor optional positional ones without @Optional,
      // @Inject or a token annotation: they keep their default value (and
      // so do the optional positional parameters after them).
      if (compat && attr == null) {
        if (p.isNamed && !p.isRequired) continue;
        if (p.isOptionalPositional && (skipPositional || (!optionalAnnotation && !injectToken))) {
          skipPositional = true;
          continue;
        }
      }
      if (p.isInitializingFormal || p.isSuperFormal) {
        // `this.x` / `super.x`: the type comes from the field / super param.
        if (token == null && c != null && p.isInitializingFormal) {
          for (final f in c.fields) {
            if (f.name == p.name) token = f.type;
          }
        }
        if (token == null && c != null && p.isSuperFormal) {
          final positional = parameters.where((q) => q.isSuperFormal && !q.isNamed).toList();
          if (_superParameterType(lib, c, superConstructor, p, positional.indexOf(p), {}) case (final type, final library)?) {
            token = type;
            unit = library;
          }
        }
      }
      // The nullable type of a `this.x` or `super.x` makes it optional, as
      // that of any parameter.
      if (token != null && !injectToken && token.endsWith('?')) optional = true;
      if (token != null && !injectToken && _isNoToken(token, c)) token = null;
      if (token != null && !injectToken && attr == null) {
        // The type is the token: generated code names it.
        _checkExported(lib, token, p.offset, meta, ownerName, 'constructor dependencies', scope: unit);
      }
      if (token == null && attr == null) {
        if (p.defaultValue != null || (p.isNamed && !p.isRequired)) continue;
        meta.diagnostics.add(NgxDiagnostic(lib, p.offset, p.end,
            "No suitable injection token for parameter '${p.name}' of '$ownerName'. "
            'Add a type or an @Inject() annotation.',
            code: 'NG2003'));
        return null;
      }
      CompatDependencyKind? compatKind;
      if (attr == null && _isCompatInjector(program, unit, injectToken ? token : (p.type ?? token))) {
        compatKind = CompatDependencyKind.injector;
      } else if (compat && attr == null) {
        final declared = p.type ?? token;
        if (!injectToken && isHostElementType(program, unit, declared)) {
          // ngcompiler provider_parser.dart: `Element` / `HtmlElement`
          // (ngx_compiler: `Element` / `HTMLElement`) are the host element.
          compatKind = CompatDependencyKind.hostElement;
        } else if (!service && !injectToken && declared != null && splitTypeName(declared).$2 == 'ComponentLoader') {
          // A directive's loader inserts next to its element; services get
          // the application's (ngcompiler provider_parser.dart).
          final (prefix, name) = splitTypeName(declared);
          final decl = program.resolve(unit, name, prefix: prefix);
          if (decl != null && isCompatLibrary(decl.library.uri)) compatKind = CompatDependencyKind.componentLoader;
        }
      }
      if (token != null && token.endsWith('?')) token = token.substring(0, token.length - 1);
      if (token != null) {
        // The type arguments of a type; those of a token expression
        // (`const ng.InjectionToken<String>('x')`) are kept.
        final lt = token.indexOf('<');
        if (lt > 0 && token.endsWith('>')) token = token.substring(0, lt);
      }
      deps.add(DependencyMeta(
        token: token ?? 'String',
        unit: identical(unit, lib) ? null : unit,
        name: p.name,
        isNamed: p.isNamed,
        optional: optional,
        self: self,
        skipSelf: skipSelf,
        host: host,
        attributeName: attr,
        compatKind: compatKind,
        tokenValue: compat && injectToken && attr == null,
      ));
    }
    return deps;
  }
}

/// [callee], the function initializing a member of a class of [lib], without
/// the import prefix of a function of this package (`ng.input.required` is
/// `input.required`).
String? initializerCalleeOf(Program program, LibraryNode lib, String? callee) {
  final dot = callee?.indexOf('.') ?? -1;
  if (dot <= 0) return callee;
  final prefix = callee!.substring(0, dot);
  final directives = (lib.partOwner ?? lib).info.directives;
  if (!directives.any((d) => d.kind == DartDirectiveKind.import && d.prefix == prefix)) return callee;
  final rest = callee.substring(dot + 1);
  try {
    final decl = program.resolve(lib, rest.split('.').first, prefix: prefix);
    return decl != null && MetadataExtractor.isFrameworkLibrary(decl.library.uri) ? rest : callee;
  } on ProgramError {
    return callee;
  }
}

/// Instantiates a type parameter list (`<T extends B, ...>`, source text) to
/// bounds: unbounded parameters become `dynamic`, references to parameters in
/// bounds are replaced by their instantiation, and parameters in a bound
/// cycle (`T extends Comparable<T>`) by `dynamic`.
String? instantiateToBounds(String? typeParameters) => _instantiateToBounds(typeParameters, null);

/// [instantiateToBounds] with `Never`, the only type respecting every bound,
/// for the parameters of a bound cycle; null without a cycle.
String? regularBoundedArguments(String? typeParameters) {
  final cyclic = _instantiateToBounds(typeParameters, 'Never');
  return cyclic == instantiateToBounds(typeParameters) ? null : cyclic;
}

/// [cyclic] is the argument of the parameters of a bound cycle; by default
/// their bound, with `dynamic` for the parameters it names.
String? _instantiateToBounds(String? typeParameters, String? cyclic) {
  final params = parseTypeParameters(typeParameters);
  if (params == null) return null;
  final names = [for (final p in params) p.name];
  final pattern = RegExp('(?<![\\w\$.])(${names.map(RegExp.escape).join('|')})(?![\\w\$])');
  final values = <String, String>{for (final p in params) p.name: p.bound ?? 'dynamic'};
  bool refersToParams(String text) => pattern.hasMatch(text);
  // Resolve parameters whose bounds refer only to resolved ones; what is left
  // is a cycle, whose references become `dynamic`.
  final resolved = <String>{for (final e in values.entries) if (!refersToParams(e.value)) e.key};
  var progress = true;
  while (progress && resolved.length < names.length) {
    progress = false;
    for (final n in names) {
      if (resolved.contains(n)) continue;
      final refs = pattern.allMatches(values[n]!).map((m) => m.group(1)!).toSet();
      if (refs.every(resolved.contains)) {
        values[n] = values[n]!.replaceAllMapped(pattern, (m) => values[m.group(1)!]!);
        resolved.add(n);
        progress = true;
      }
    }
  }
  for (final n in names) {
    if (resolved.contains(n)) continue;
    if (cyclic != null) {
      values[n] = cyclic;
      continue;
    }
    values[n] = values[n]!.replaceAllMapped(
        pattern, (m) => resolved.contains(m.group(1)) ? values[m.group(1)!]! : 'dynamic');
  }
  return '<${names.map((n) => values[n]).join(', ')}>';
}

typedef TypeParameter = ({String name, String? bound});

/// The parameters of a type parameter list (`<T extends B, ...>`, source
/// text): names and bounds (source text), or null when the list can't be
/// split.
List<TypeParameter>? parseTypeParameters(String? typeParameters) {
  if (typeParameters == null) return null;
  final inner = typeParameters.trim();
  if (!inner.startsWith('<') || !inner.endsWith('>')) return null;
  final body = inner.substring(1, inner.length - 1);
  final params = <TypeParameter>[];
  for (var part in _splitTopLevel(body)) {
    part = part.trim();
    // Metadata on type parameters (`@A() T`) has no effect on the type.
    while (part.startsWith('@')) {
      var i = 1;
      while (i < part.length && RegExp(r'[\w$.]').hasMatch(part[i])) {
        i++;
      }
      if (i < part.length && part[i] == '(') i = _closing(part, i) + 1;
      part = part.substring(i).trim();
    }
    final m = RegExp(r'^(?:(?:in|out|inout)\s+)?([A-Za-z_$][\w$]*)(?:\s+extends\s+([\s\S]+))?$').firstMatch(part);
    if (m == null) return null;
    params.add((name: m.group(1)!, bound: m.group(2)?.trim()));
  }
  return params;
}

/// The message of `NGX0003`: [where] uses the private member [name].
String privateMemberMessage(String name, String where) =>
    "'$name' is private to its library and cannot be used in $where: ngx generates the code using it in a separate "
    'library. Make it a public member.';

/// The message of `NGX2339` (TypeScript's error 2339).
String missingMemberMessage(String name, String type) => "Property '$name' does not exist on type '$type'.";

final RegExp _typeName = RegExp(r'(?<![\w$.])[A-Za-z_$][\w$]*');
final RegExp _nullableTypeName = RegExp(r'(?<![\w$.])([A-Za-z_$][\w$]*)(\s*\?)?');

/// Whether the type [text] (source) names one of [typeParameters].
bool mentionsTypeParameter(String text, Set<String> typeParameters) {
  for (final m in _typeName.allMatches(text)) {
    if (typeParameters.contains(m.group(0))) return true;
  }
  return false;
}

/// [type] (source text) with the type parameters [names] replaced. A nullable
/// parameter (`T?`) given a nullable type stays nullable once.
String substituteTypeParameters(String type, Map<String, String> names) {
  if (names.isEmpty) return type;
  return type.replaceAllMapped(_nullableTypeName, (m) {
    final value = names[m.group(1)!];
    if (value == null) return m.group(0)!;
    final nullable = m.group(2) != null && !value.endsWith('?') && value != 'dynamic';
    return nullable ? '$value?' : value;
  });
}

/// Splits the inside of a type argument list (`A, B<C, D>`) at top-level
/// commas.
List<String> splitTypeArguments(String text) => [
      for (final p in _splitTopLevel(text))
        if (p.trim().isNotEmpty) p.trim(),
    ];

List<String> _splitTopLevel(String text) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if (c == '<' || c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == '>' || c == ')' || c == ']' || c == '}') {
      depth--;
    } else if (c == ',' && depth == 0) {
      parts.add(text.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(text.substring(start));
  return parts;
}

int _closing(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    if (text[i] == '(') depth++;
    if (text[i] == ')' && --depth == 0) return i;
  }
  return text.length - 1;
}
