// Which names in the body of a class are a member's.
import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:ngx_next/src/language_service/member_usages.dart';
import 'package:test/test.dart';

/// Checks the usages of the member `x` in [members]: those written `X` there;
/// the others of `x` are something else.
void check(String members) {
  final marked = 'class C {\n  int x = 0;\n$members\n}\n';
  final source = marked.replaceAll(RegExp(r'\bX\b'), 'x');
  final expected = {for (final m in RegExp(r'\bX\b').allMatches(marked)) m.start};
  final found = memberUsages(source, scanDartLibrary(source).classes.single, 'x');
  String show(Set<int> offsets) {
    var text = source;
    for (final o in [...offsets]..sort((a, b) => b - a)) {
      text = text.replaceRange(o, o + 1, 'X');
    }
    return text;
  }

  expect(show(found), show(expected));
}

void main() {
  test('reads, writes and calls', () {
    check('void f() { X = X + 1; X++; this.X = g(X); super.X; a.x; a?.x; a..x = 1; this..X = 2; #x; }');
    check('int get g => X; set g(int v) { X = v; }');
    check('late final y = X, z = () => X;');
    check('@Foo(X) void f() {}');
  });

  test('interpolations', () {
    check(r"""String f() => '$X ${X} ${a.x} ${g(x: X, y: '${X + 1}')} \$x x $xy';""");
    check(r"""String f(int x) => '$x ${x} ${this.X} ${() { return x; }()}';""");
    check(r"""String f() => r'$x ${x}' '''$X''' "${[for (final x in X) '$x'].join()}";""");
  });

  test('labels are not usages, conditions and maps are', () {
    check('void f() { g(x: 1, y: X); g(a ? X : X); h([a ? X : b, X]); m({X: X, X: 1}); }');
  });

  test('parameters', () {
    check('void f(int x) { x = 1; this.X = x; } void g() { X; }');
    check('void f({int x = 0, int? y}) => x; void g([x]) { x; } void h(void x(int a)) { x(1); }');
    check('void f(void Function(int x) g, {int y = X}) { X; }');
    check('C(this.X) { X; } C.a(int x) : X = x, y = x { x; } C.b({this.X = 1, int z = X}) : y = {X: 1} { X; }');
    check('factory C.c(int x) => C(x); void f(a) { X; }');
  });

  test('functions', () {
    check('void f() { g((x) => x + X2, X); g((x) { x; }, X); g((a, {x}) async { x; }); g(<T>(T x) sync* { x; }); X; }');
    check('void f() { int h(int x) => x; X; void k(x) { x; } X; }');
    check('void f() { x(); void x() { x(); } x; } void g() { X; }');
    check('void f() { x(1); int x<T>(int a) => a; }');
    check('Object f() { return (x) { return x; }; } Object g() { return X; }');
    check('void f() { final int Function(int x) g = h; X; }');
  });

  test('local variables shadow the whole of their block', () {
    check('void f() { { var x = 1; x; } X; if (a) { int? x; x; } else { X; } X; }');
    check('void f() { final a = 1, x = a; x; g(() => x); this.X; }');
    check('void f() { late List<Map<int, int>>? x; x; } void g() { p.Foo<int>? x; x; } void h() { (int, int) x = y; x; }');
    check('void f() { await X; return X; } void g() { int Function(int)? x; x; } void h() { @a const x = 1; x; }');
    check('void f() { X < y; a < b; X = 1; y = X, z; }');
  });

  test('loops', () {
    check('void f() { for (var x = 0; x < 1; x++) x; X; for (final x in this.X) { x; } X; for (final a in X) X; }');
    check('void f() async { await for (final int x in s) { x; } X; for (x in y) {} }'.replaceFirst('(x in y)', '(X in y)'));
    check('void f() { for (final (a, x) in y) { x; } X; while (X > 1) { X; } do { X; } while (X); }');
    check('final y = [for (final x in X) x, X, for (var i = X; i < X; i++) X]; final z = {for (final x in X) x: x, X: X};');
  });

  test('patterns', () {
    check('void f() { final (a, x) = y; x; } void g() { var [x, ...] = y; x; } void h() { final P(:x) = y; x; }');
    check('void f() { final P(x: a) = y; X; } void g() { (X, b) = (b, X); }');
    check('void f() { if (y case final x when x > 1) { x; } else { X; } X; if (y case P(x: int a)) { X; } }');
    check('void f() { if (y case [int x, _]) x; X; }');
    check('final y = [if (X case final x) x else X, if (X) X else X];');
    check('void f() { switch (X) { case P(:final x): x; case 1: X; default: X; } X; }');
    check('int f() => switch (X) { P(:var x) when x > 1 => x, [int x] => x, _ => X };');
    check('void f() { switch (y) { case 1: int x = 1; x; case 2: X; } }');
  });

  test('exceptions and labels', () {
    check('void f() { try { X; } on E catch (x) { x; } catch (e, x) { x; } finally { X; } X; }');
    check('void f() { l: for (final x in y) { x; continue l; } X; }');
  });

  test('broken code', () {
    check('void f() { X; if ( }');
    check('void f() { X; final = ; X');
    check(r"void f() { X; '${X }");
  });
}
