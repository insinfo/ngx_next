import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:test/test.dart';

DartClassInfo single(String src) {
  final lib = scanDartLibrary(src);
  expect(lib.errors, isEmpty, reason: '${lib.errors}');
  return lib.classes.single;
}

void main() {
  group('class declarations', () {
    test('plain class with extends/with/implements and generics', () {
      final c = single(r'''
class Foo<T extends Comparable<T>, U> extends Base<Map<String, List<T>>>
    with M1, M2<U> implements I1, I2<T> {}
''');
      expect(c.kind, DartClassKind.classDecl);
      expect(c.name, 'Foo');
      expect(c.typeParameters, '<T extends Comparable<T>, U>');
      expect(c.superclass, 'Base<Map<String, List<T>>>');
      expect(c.mixins, ['M1', 'M2<U>']);
      expect(c.interfaces, ['I1', 'I2<T>']);
    });

    test('all class modifiers', () {
      final lib = scanDartLibrary(r'''
abstract class A {}
base class B {}
final class C {}
sealed class D {}
interface class E {}
mixin class F {}
abstract base class G {}
abstract interface class H {}
abstract final class I {}
abstract mixin class J {}
base mixin class K {}
''');
      expect(lib.errors, isEmpty);
      final byName = {for (final c in lib.classes) c.name: c};
      expect(byName['A']!.isAbstract, isTrue);
      expect(byName['B']!.isBase, isTrue);
      expect(byName['C']!.isFinal, isTrue);
      expect(byName['D']!.isSealed, isTrue);
      expect(byName['E']!.isInterface, isTrue);
      expect(byName['F']!.isMixinClass, isTrue);
      expect(byName['G']!.modifiers, ['abstract', 'base']);
      expect(byName['H']!.modifiers, ['abstract', 'interface']);
      expect(byName['I']!.modifiers, ['abstract', 'final']);
      expect(byName['J']!.isMixinClass && byName['J']!.isAbstract, isTrue);
      expect(byName['K']!.modifiers, ['base', 'mixin']);
      expect(
          lib.classes.every((c) => c.kind == DartClassKind.classDecl), isTrue);
    });

    test('mixin declarations with on clause', () {
      final lib = scanDartLibrary(r'''
mixin M<T> on A, B<T> implements C { void m() {} }
base mixin N {}
''');
      expect(lib.errors, isEmpty);
      final m = lib.classes[0];
      expect(m.kind, DartClassKind.mixinDecl);
      expect(m.onTypes, ['A', 'B<T>']);
      expect(m.interfaces, ['C']);
      expect(m.methods.single.name, 'm');
      expect(lib.classes[1].modifiers, ['base']);
      expect(lib.classes[1].isMixin, isTrue);
    });

    test('mixin application class', () {
      final c = single('class A = B with C, D implements E;');
      expect(c.kind, DartClassKind.mixinApplication);
      expect(c.superclass, 'B');
      expect(c.mixins, ['C', 'D']);
      expect(c.interfaces, ['E']);
    });

    test('enhanced enum with values, constructor and members', () {
      final c = single(r'''
enum Color with Mx implements Comparable<Color> {
  @deprecated red('r', 1),
  green.named(code: 2),
  blue<int>('b', 3),
  ;

  const Color(this.label, this.code);
  const Color.named({required this.code}) : label = 'g';
  final String label;
  final int code;
  @override
  int compareTo(Color other) => code - other.code;
  static Color get first => red;
}
''');
      expect(c.isEnum, isTrue);
      expect(c.enumValues.map((v) => v.name), ['red', 'green', 'blue']);
      expect(c.enumValues[0].annotations.single.name, 'deprecated');
      expect((c.enumValues[0].arguments!.positional[0] as StringLiteral).value,
          'r');
      expect(c.enumValues[1].constructorName, 'named');
      expect((c.enumValues[1].arguments!.named['code'] as IntLiteral).value, 2);
      expect(c.enumValues[2].typeArguments, '<int>');
      expect(c.constructors.map((k) => k.name), [null, 'named']);
      expect(c.fields.map((f) => f.name), ['label', 'code']);
      expect(c.methods.map((m) => m.name), ['compareTo', 'first']);
      expect(c.methods[1].isGetter && c.methods[1].isStatic, isTrue);
    });

    test('simple enum with trailing comma', () {
      final c = single('enum E { a, b, c, }');
      expect(c.enumValues.map((v) => v.name), ['a', 'b', 'c']);
    });

    test('extension type with representation and implements', () {
      final c = single(r'''
extension type const UserId._(int value) implements int {
  factory UserId(int v) => UserId._(v);
  bool get isValid => value > 0;
}
''');
      expect(c.kind, DartClassKind.extensionTypeDecl);
      expect(c.name, 'UserId');
      expect(c.representationType, 'int');
      expect(c.representationName, 'value');
      expect(c.interfaces, ['int']);
      expect(c.constructors.first.name, '_');
      expect(c.constructors.first.isConst, isTrue);
      expect(c.constructors[1].isFactory, isTrue);
      expect(c.methods.single.name, 'isValid');
    });

    test('named and unnamed extensions', () {
      final lib = scanDartLibrary(r'''
extension StringX<T> on List<T> { int get twice => length * 2; }
extension on String { bool get blank => trim().isEmpty; }
''');
      expect(lib.errors, isEmpty);
      expect(lib.classes[0].kind, DartClassKind.extensionDecl);
      expect(lib.classes[0].name, 'StringX');
      expect(lib.classes[0].onTypes, ['List<T>']);
      expect(lib.classes[1].name, '');
      expect(lib.classes[1].onTypes, ['String']);
      expect(lib.classes[1].methods.single.name, 'blank');
    });

    test('class offsets, name offset, body offsets and doc comment', () {
      const src = '/// The widget.\n@Component(selector: "w")\n'
          'class Widget { int x = 0; }\n';
      final c = single(src);
      expect(c.docComment, '/// The widget.');
      expect(src.substring(c.offset, c.end),
          startsWith('@Component(selector: "w")'));
      expect(src.substring(c.offset, c.end), endsWith('}'));
      expect(src.substring(c.nameOffset, c.nameOffset + 6), 'Widget');
      expect(src[c.bodyOffset], '{');
      expect(src[c.bodyEnd - 1], '}');
    });

    test('doc comment between annotation and class', () {
      final c = single('@Injectable()\n/** Service. */\nclass S {}');
      expect(c.docComment, '/** Service. */');
    });

    test('class bodies with nasty contents are skipped correctly', () {
      final lib = scanDartLibrary(r'''
class A {
  void f() {
    var s = '}}}';
    var t = "${'{'}";
    /* } */ // }
    var m = {'a': [1, 2, {3}]};
    var r = (1, b: 2);
    switch (r) { case (int a, b: var b) when a > b: break; }
  }
  int g() => [1, 2].fold(0, (a, b) => a + b);
}
class B {}
''');
      expect(lib.errors, isEmpty);
      expect(lib.classes.map((c) => c.name), ['A', 'B']);
      expect(lib.classes[0].methods.map((m) => m.name), ['f', 'g']);
    });

    test('top-level functions, getters, setters, variables and typedefs', () {
      final lib = scanDartLibrary(r'''
void main(List<String> args) async {}
int get answer => 42;
set answer(int v) {}
final x = 1, y = 2;
const String greeting = 'hi';
late final Map<String, int> cache;
external int nativeThing();
typedef Callback = void Function(int);
typedef void OldStyle<T>(T value);
typedef Pair<T> = (T, T);
(int, String) recordFn() => (1, 'a');
''');
      expect(lib.errors, isEmpty);
      expect(lib.functions.map((f) => f.name),
          ['main', 'answer', 'answer', 'nativeThing', 'recordFn']);
      expect(lib.functions[0].asyncModifier, 'async');
      expect(lib.functions[1].isGetter, isTrue);
      expect(lib.functions[2].isSetter, isTrue);
      expect(lib.functions[3].isExternal, isTrue);
      expect(lib.functions[4].returnType, '(int, String)');
      expect(lib.variables.map((v) => v.name), ['x', 'y', 'greeting', 'cache']);
      expect(lib.variables[2].isConst, isTrue);
      expect(lib.variables[3].isLateFinal, isTrue);
      expect(lib.variables[3].type, 'Map<String, int>');
      expect(lib.typedefs.map((t) => t.name), ['Callback', 'OldStyle', 'Pair']);
      expect(lib.typedefs[2].typeParameters, '<T>');
    });

    test('classesAnnotatedWith helper', () {
      final lib = scanDartLibrary(r'''
@Component(selector: 'a') class A {}
@Directive(selector: '[b]') class B {}
@Pipe('c') class C {}
@Injectable() class D {}
class E {}
''');
      expect(
          lib.classesAnnotatedWith({
            'Component',
            'Directive',
            'Pipe',
            'Injectable'
          }).map((c) => c.name),
          ['A', 'B', 'C', 'D']);
    });
  });
}
