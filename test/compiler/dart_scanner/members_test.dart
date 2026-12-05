import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:test/test.dart';

DartClassInfo cls(String src) {
  final lib = scanDartLibrary(src);
  expect(lib.errors, isEmpty, reason: '${lib.errors}');
  return lib.classes.single;
}

void main() {
  group('fields', () {
    test('signal-style inputs, outputs, model, queries and inject', () {
      final c = cls(r'''
@Component(selector: 'user-card', template: '')
class UserCard {
  final name = input<String>('x', alias: 'n');
  final age = input.required<int>();
  final user = inject(UserService);
  final api = inject(api_lib.Client, optional: true);
  final changed = output<String>();
  final value = model(0);
  final header = viewChild<ElementRef>('header');
  final items = contentChildren(ItemDirective, descendants: true);
  final count = signal<int>(0);
  late final doubled = computed(() => count() * 2);
}
''');
      final f = {for (final x in c.fields) x.name: x};
      expect(f['name']!.initializerCallee, 'input');
      expect(f['name']!.initializerTypeArgs, '<String>');
      expect(f['name']!.initializerArguments!.positional.single.toValue(), 'x');
      expect(f['name']!.initializerArguments!.named['alias']!.toValue(), 'n');
      expect(f['name']!.type, isNull);
      expect(f['name']!.isFinal, isTrue);
      expect(f['age']!.initializerCallee, 'input.required');
      expect(f['age']!.initializerTypeArgs, '<int>');
      expect(f['user']!.initializerCallee, 'inject');
      expect(
          (f['user']!.initializerArguments!.positional.single as Identifier)
              .name,
          'UserService');
      final api = f['api']!.initializerArguments!.positional.single;
      // `lower.Upper` is treated as an import prefix even without imports.
      expect(api, isA<Identifier>());
      expect((api as Identifier).prefix, 'api_lib');
      expect(api.qualifiedName, 'api_lib.Client');
      expect(f['changed']!.initializerCallee, 'output');
      expect(f['value']!.initializerCallee, 'model');
      expect(f['header']!.initializerCallee, 'viewChild');
      expect(f['header']!.initializerTypeArgs, '<ElementRef>');
      expect(f['items']!.initializerArguments!.named['descendants']!.toValue(),
          isTrue);
      expect(f['count']!.initializerCallee, 'signal');
      expect(f['doubled']!.initializerCallee, 'computed');
      expect(f['doubled']!.isLateFinal, isTrue);
      expect(f['doubled']!.initializerArguments!.positional.single,
          isA<RawExpr>());
    });

    test('initializer callee only for a single invocation', () {
      final c = cls(r'''
class A {
  final a = foo().bar();
  final b = x + y(1);
  final c = Duration(seconds: 1);
  final d = const Foo<int>.named();
  final e = 42;
  final f = Directory.systemTemp.createTempSync('x');
}
''');
      final f = {for (final x in c.fields) x.name: x};
      expect(f['a']!.initializerCallee, isNull);
      expect(f['a']!.initializer, 'foo().bar()');
      expect(f['b']!.initializerCallee, isNull);
      expect(f['c']!.initializerCallee, 'Duration');
      expect(f['d']!.initializerCallee, 'Foo.named');
      expect(f['d']!.initializerTypeArgs, '<int>');
      expect(f['e']!.initializerCallee, isNull);
      expect((f['e']!.initializerExpression as IntLiteral).value, 42);
      expect(f['f']!.initializerCallee, 'Directory.systemTemp.createTempSync');
    });

    test('modifiers, multiple declarators and types', () {
      final c = cls(r'''
class A {
  static const int a = 1, b = 2;
  late String c;
  late final int d;
  covariant num e = 0;
  var f;
  external int g;
  final Map<String, List<int>>? h = null;
  void Function(int)? onChange;
  final void Function() _cb = _noop;
  (int, String) rec = (1, 'a');
  ({int x, int y})? named;
  List<int> i = <int>[1, 2], j = [];
  Map<String, int> k = <String, int>{'a': 1}, l = {};
  int m = a < b ? 1 : 2, n = 3;
  final o = foo<int, String>(1), p = 2;
}
''');
      final f = {for (final x in c.fields) x.name: x};
      expect(c.fields.map((x) => x.name).toList(), [
        'a',
        'b',
        'c',
        'd',
        'e',
        'f',
        'g',
        'h',
        'onChange',
        '_cb',
        'rec',
        'named',
        'i',
        'j',
        'k',
        'l',
        'm',
        'n',
        'o',
        'p',
      ]);
      expect(f['a']!.isStatic && f['a']!.isConst, isTrue);
      expect(f['b']!.initializer, '2');
      expect(f['b']!.type, 'int');
      expect(f['c']!.isLate, isTrue);
      expect(f['d']!.isLateFinal, isTrue);
      expect(f['e']!.isCovariant, isTrue);
      expect(f['f']!.type, isNull);
      expect(f['g']!.isExternal, isTrue);
      expect(f['h']!.type, 'Map<String, List<int>>?');
      expect(f['onChange']!.type, 'void Function(int)?');
      expect(f['_cb']!.type, 'void Function()');
      expect(f['rec']!.type, '(int, String)');
      expect(f['named']!.type, '({int x, int y})?');
      expect(f['j']!.initializer, '[]');
      expect(f['l']!.initializer, '{}');
      expect(f['m']!.initializer, 'a < b ? 1 : 2');
      expect(f['o']!.initializerCallee, 'foo');
      expect(f['o']!.initializerTypeArgs, '<int, String>');
      expect(f['p']!.initializer, '2');
    });

    test('field offsets and doc comments', () {
      const src = 'class A {\n  /// Count.\n  @Input() int count = 0;\n}';
      final f = cls(src).fields.single;
      expect(f.docComment, '/// Count.');
      expect(src.substring(f.offset, f.end), '@Input() int count = 0;');
      expect(src.substring(f.nameOffset, f.nameOffset + 5), 'count');
    });
  });

  group('constructors', () {
    test('DI constructor with parameter annotations', () {
      final c = cls(r'''
@Component(selector: 'x')
class X {
  X(
    this._http,
    @Inject(API_URL) String url,
    @Optional() Logger? logger,
    @Self() @Host() Parent parent,
    @SkipSelf() api.Client client,
    @Attribute('title') String? title,
    List<int>? numbers,
    void Function(int) callback,
    (int, String) pair,
  );
}
''');
      final k = c.unnamedConstructor!;
      final p = k.parameters;
      expect(p.map((e) => e.name), [
        '_http',
        'url',
        'logger',
        'parent',
        'client',
        'title',
        'numbers',
        'callback',
        'pair',
      ]);
      expect(p[0].isInitializingFormal, isTrue);
      expect(p[0].type, isNull);
      expect(p[1].annotation('Inject')!.arguments!.positional.single,
          isA<Identifier>());
      expect(p[1].type, 'String');
      expect(p[2].hasAnnotation('Optional'), isTrue);
      expect(p[2].type, 'Logger?');
      expect(p[3].annotations.map((a) => a.name), ['Self', 'Host']);
      expect(p[4].type, 'api.Client');
      expect(
          p[5].annotation('Attribute')!.arguments!.positional.single.toValue(),
          'title');
      expect(p[6].type, 'List<int>?');
      expect(p[7].type, 'void Function(int)');
      expect(p[8].type, '(int, String)');
      expect(p.every((e) => e.isPositional && e.isRequired), isTrue);
    });

    test('named, const, factory, redirecting and super params', () {
      final c = cls(r'''
class Y extends Base {
  const Y({required this.a, int b = 2, super.key}) : assert(a > 0), super();
  Y.named([this.a = 1, String? s]) : this(a: a);
  factory Y.create(int x) = _YImpl;
  factory Y.fromJson(Map<String, dynamic> json) => Y(a: json['a'] as int);
  Y.init(int v) : a = v, _m = {'k': v} { print(v); }
  external Y.ext();
  final int a;
}
''');
      final ks = c.constructors;
      expect(ks.map((k) => k.name),
          [null, 'named', 'create', 'fromJson', 'init', 'ext']);
      expect(ks[0].isConst, isTrue);
      final p0 = ks[0].parameters;
      expect(p0[0].isNamed && p0[0].isRequired && p0[0].isInitializingFormal,
          isTrue);
      expect(p0[1].isRequired, isFalse);
      expect(p0[1].defaultValue, '2');
      expect(p0[2].isSuperFormal, isTrue);
      expect(ks[0].initializers, 'assert(a > 0), super()');
      expect(ks[1].parameters[0].isOptionalPositional, isTrue);
      expect(ks[1].parameters[0].defaultValue, '1');
      expect(ks[1].redirect, 'this');
      expect(ks[2].isFactory, isTrue);
      expect(ks[2].redirect, '_YImpl');
      expect(ks[3].isFactory, isTrue);
      expect(ks[4].initializers, "a = v, _m = {'k': v}");
      expect(ks[5].isExternal, isTrue);
      expect(c.fields.single.name, 'a');
    });

    test('old-style function-typed parameters', () {
      final c = cls(r'''
class Z {
  Z(void onEvent(String e), this.cb(int x)?, {int compare<T>(T a, T b)?});
}
''');
      final p = c.constructors.single.parameters;
      expect(p[0].name, 'onEvent');
      expect(p[0].type, 'void Function(String e)');
      expect(p[1].name, 'cb');
      expect(p[1].isInitializingFormal, isTrue);
      expect(p[1].type, 'Function(int x)?');
      expect(p[2].name, 'compare');
      expect(p[2].type, 'int Function<T>(T a, T b)?');
    });

    test('closure in initializer list is not taken for the body', () {
      final c = cls(r'''
class W {
  W() : _f = (int x) { return x; }, _g = 1 { init(); }
  W.b(int x) : _v = ((x + 1) << 2) { init(); }
  W.c() : _p = p! { }
  void after() {}
}
''');
      expect(c.constructors.map((k) => k.name), [null, 'b', 'c']);
      expect(c.methods.single.name, 'after');
    });
  });

  group('methods', () {
    test('kinds, modifiers, return types and type parameters', () {
      final c = cls(r'''
abstract class M {
  void plain();
  static int count() => 0;
  Future<void> load() async {}
  Stream<int> ticks() async* {}
  Iterable<int> range() sync* {}
  T first<T extends Object>(List<T> xs) => xs.first;
  int get size;
  set size(int v);
  bool operator ==(Object other) => true;
  int operator [](int i) => i;
  void operator []=(int i, int v) {}
  M operator -() => this;
  external void ext();
  get untyped => 1;
  Map<String, List<int>>? get nested => null;
  Object? get(Object key) => null;
  void set(String k, int v) {}
}
''');
      final m = c.methods;
      expect(m.map((x) => x.name).toList(), [
        'plain',
        'count',
        'load',
        'ticks',
        'range',
        'first',
        'size',
        'size',
        '==',
        '[]',
        '[]=',
        '-',
        'ext',
        'untyped',
        'nested',
        'get',
        'set',
      ]);
      expect(m[0].isAbstract, isTrue);
      expect(m[1].isStatic, isTrue);
      expect(m[2].asyncModifier, 'async');
      expect(m[3].asyncModifier, 'async*');
      expect(m[4].asyncModifier, 'sync*');
      expect(m[5].typeParameters, '<T extends Object>');
      expect(m[5].returnType, 'T');
      expect(m[6].isGetter && m[6].isAbstract, isTrue);
      expect(m[7].isSetter, isTrue);
      expect(m[7].parameters.single.name, 'v');
      expect(m[8].isOperator, isTrue);
      expect(m[10].parameters, hasLength(2));
      expect(m[12].isExternal && !m[12].isAbstract, isTrue);
      expect(m[13].returnType, isNull);
      expect(m[13].isGetter, isTrue);
      expect(m[14].returnType, 'Map<String, List<int>>?');
      expect(m[15].kind, DartMethodKind.method);
      expect(m[16].kind, DartMethodKind.method);
    });

    test('parameters of methods', () {
      final c = cls(r'''
class P {
  void f(int a, [String? b = 'x', List<int> c = const [1, 2]]) {}
  void g({required int a, Map<String, int> m = const <String, int>{}, covariant num n = 0}) {}
  void h(final int a, var b, @Deprecated('x') int c) {}
}
''');
      final f = c.method('f')!.parameters;
      expect(f[0].isRequired && f[0].isPositional, isTrue);
      expect(f[1].isOptionalPositional, isTrue);
      expect(f[1].defaultValue, "'x'");
      expect(f[2].defaultValue, 'const [1, 2]');
      final g = c.method('g')!.parameters;
      expect(g.map((p) => p.name), ['a', 'm', 'n']);
      expect(g[0].isRequired && g[0].isNamed, isTrue);
      expect(g[1].type, 'Map<String, int>');
      expect(g[1].defaultValue, 'const <String, int>{}');
      expect(g[2].isCovariant, isTrue);
      final h = c.method('h')!.parameters;
      expect(h[0].isFinal, isTrue);
      expect(h[1].type, isNull);
      expect(h[2].annotation('Deprecated'), isNotNull);
    });

    test('method offsets cover annotations and body', () {
      const src = 'class A {\n  @HostListener(\'click\')\n'
          '  void onClick() { x(); }\n}';
      final m = cls(src).methods.single;
      expect(src.substring(m.offset, m.end),
          "@HostListener('click')\n  void onClick() { x(); }");
    });

    test('built-in identifiers used as member names', () {
      final c = cls(r'''
class B {
  int late = 0;
  void static() {}
  int get external => 1;
  final required = 1;
  void covariant(int on) {}
  int operator = 0;
}
''');
      expect(c.fields.map((f) => f.name), ['late', 'required', 'operator']);
      expect(c.methods.map((m) => m.name), ['static', 'external', 'covariant']);
    });
  });
}
