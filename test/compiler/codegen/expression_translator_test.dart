import 'package:ngx_next/src/compiler/codegen/expression_translator.dart';
import 'package:ngx_next/src/compiler/expression_parser/expression_parser.dart' as e;
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:ngx_next/src/core/view/js_semantics.dart';
import 'package:test/test.dart';

class _Scope implements ExpressionScope {
  final Map<String, String> locals = {'item': 'v.item', r'$index': 'v.index'};
  final Map<String, String> types = {'open': 'bool', 'count': 'int'};
  final List<String> errors = [];
  final List<String> pipes = [];

  @override
  String get contextExpr => 'ctx';
  @override
  String? get eventVar => r'$event';

  @override
  String? get eventReceiver => eventVar;
  @override
  String? memberType(String name) => types[name];
  @override
  String? resolveLocal(String name) => locals[name];
  @override
  String pipe(String name, String valueCode, List<String> argCodes, e.AST ast) {
    pipes.add(name);
    return '_pipe${pipes.length - 1}($valueCode${argCodes.map((a) => ', $a').join()})';
  }

  final List<String> pure = [];
  @override
  String pureFunction(List<String> argCodes, String Function(List<String> params) build) {
    final params = [for (var i = 0; i < argCodes.length; i++) 'a$i'];
    pure.add('(${params.join(', ')}) => ${build(params)}');
    return '_pf${pure.length - 1}(${argCodes.join(', ')})';
  }

  @override
  String constantLiteral(String code) => angularDart ? 'const $code' : pureFunction(const [], (_) => code);

  @override
  void error(String message, e.AST ast) => errors.add(message);
  @override
  void privateMember(e.ASTWithName ast, String name) => errors.add('private $name');

  /// AngularDart dialect (`$pipe` calls, exports).
  bool dart = false;
  final Set<String> exports = {};
  @override
  bool get angularDart => dart;
  @override
  String? resolveExport(String name) => exports.contains(name) ? name : null;

  @override
  String? staticMember(String name) => null;
  final Set<String> methods = {};
  @override
  String? methodTearOff(String name) => methods.contains(name) ? '_to_$name' : null;

  /// Narrowed path keys (non-null).
  final Set<String> narrowed = {};
  @override
  bool get narrows => narrowed.isNotEmpty;
  @override
  String? localKey(String name) => locals.containsKey(name) ? 'local:$name' : null;
  @override
  String? narrow(String key, String code) => narrowed.contains(key) ? '$code!' : null;
  @override
  String withSourceSpan(String code, int start, int end) => code;
}

e.AST _ast(String src) => _parser.parseBinding(src, _span(src), 0);

final _parser = e.Parser(e.Lexer());
ParseSourceSpan _span(String s) {
  final f = ParseSourceFile(s, 'test');
  return ParseSourceSpan(ParseLocation(f, 0, 0, 0), ParseLocation(f, s.length, 0, s.length));
}

String binding(String src, [_Scope? scope]) =>
    ExpressionTranslator(scope ?? _Scope()).value(_parser.parseBinding(src, _span(src), 0));
String cond(String src) => ExpressionTranslator(_Scope()).condition(_parser.parseBinding(src, _span(src), 0));
List<String> action(String src, [_Scope? scope]) =>
    ExpressionTranslator(scope ?? _Scope()).statements(_parser.parseAction(src, _span(src), 0));

void main() {
  group('values', () {
    test('implicit receiver and locals', () {
      expect(binding('title'), 'ctx.title');
      expect(binding('item.name'), 'v.item.name');
      expect(binding(r'$index + 1'), '(v.index + 1)');
      expect(binding('user?.address?.city'), 'ctx.user?.address?.city');
      expect(binding('map[key]'), 'ctx.map[ctx.key]');
      expect(binding('list?.[0]'), 'ctx.list?[0]');
    });
    test('signals and calls', () {
      expect(binding('count()'), 'ctx.count()');
      expect(binding('fmt(a, "x")'), "ctx.fmt(ctx.a, 'x')");
      expect(binding('fn?.()'), 'ctx.fn?.call()');
    });
    test('literals', () {
      expect(binding("'it\\'s \$5'"), r"'it\'s \$5'");
      // Created once per view: not shared between views, nor unmodifiable.
      final constants = _Scope();
      expect(binding('[1, 2.5, null, true]', constants), '_pf0()');
      expect(binding('[1, [2]]', constants), '_pf1()');
      expect(binding('{}', constants), '_pf2()');
      expect(constants.pure, ['() => [1, 2.5, null, true]', '() => [1, [2]]', '() => <String, Object?>{}']);
      final s = _Scope();
      expect(binding("{a: 1, 'b-c': x}", s), '_pf0(ctx.x)');
      expect(s.pure, ["(a0) => {'a': 1, 'b-c': a0}"]);
      final s2 = _Scope();
      expect(binding('[a, [1], b]', s2), '_pf0(ctx.a, ctx.b)');
      expect(s2.pure, ['(a0, a1) => [a0, [1], a1]']);
      // Actions create fresh literals.
      expect(action('save([a])'), ['ctx.save([ctx.a]);']);
    });
    test('operators', () {
      expect(binding('a === b'), '(ctx.a == ctx.b)');
      expect(binding('a !== b'), '(ctx.a != ctx.b)');
      expect(binding('a ?? "d"'), "(ctx.a ?? 'd')");
      expect(binding('a ** 2'), 'ngx.pow(ctx.a, 2)');
      expect(binding('a ? b : c'), '(ngx.truthy(ctx.a) ? ctx.b : ctx.c)');
      expect(binding('open ? b : c'), '(ctx.open ? ctx.b : ctx.c)');
      expect(binding('-a'), '(-ctx.a)');
      expect(binding('typeof a'), 'ngx.jsTypeof(ctx.a)');
    });
    test('JS value semantics of || and &&', () {
      expect(binding("name || 'Anonymous'"), "(switch (ctx.name) { final \$\$t0 when ngx.truthy(\$\$t0) => \$\$t0, _ => 'Anonymous' })");
      expect(binding('open && open'), '(ctx.open && ctx.open)');
    });
    test(r'$any and non-null', () {
      expect(binding(r'$any(x).foo'), '(ctx.x as dynamic).foo');
      expect(binding('x!.y'), 'ctx.x!.y');
    });
    test('pipes', () {
      final s = _Scope();
      expect(binding("d | date:'short':tz", s), "_pipe0(ctx.d, 'short', ctx.tz)");
      expect(s.pipes, ['date']);
    });
    test('template literals and arrow functions', () {
      expect(binding(r'`Hi ${name}!`'), r"'Hi ${ctx.name}!'");
      // A binding keeps its function; an action creates it.
      final s = _Scope();
      expect(binding('items.filter(i => i.ok)', s), 'ctx.items.filter(_pf0())');
      expect(s.pure, ['() => (i) => i.ok']);
    });
    test('literals with spreads', () {
      final s = _Scope();
      expect(binding('[...items, 1, b]', s), '_pf0(ctx.items, ctx.b)');
      expect(binding('{...items, k: b}', s), '_pf1(ctx.items, ctx.b)');
      expect(s.pure, ['(a0, a1) => [...a0, 1, a1]', "(a0, a1) => <String, Object?>{...a0, 'k': a1}"]);
    });
  });

  group('conditions', () {
    test('truthiness only where needed', () {
      expect(cond('items.length'), 'ngx.truthy(ctx.items.length)');
      expect(cond('open'), 'ctx.open');
      expect(cond('!user'), '!ngx.truthy(ctx.user)');
      expect(cond('a && b > 1'), '(ngx.truthy(ctx.a) && (ctx.b > 1))');
      expect(cond('list.isEmpty'), 'ctx.list.isEmpty');
    });
  });

  group('actions', () {
    test('assignments and chains', () {
      expect(action(r'name = $event'), [r'ctx.name = $event;']);
      expect(action('count = count + 1; save()'), ['ctx.count = (ctx.count + 1);', 'ctx.save();']);
      expect(action('count++'), ['ctx.count++;']);
      expect(action('obj[k] = 1'), ['ctx.obj[ctx.k] = 1;']);
    });
    test('writing to template variables is an error', () {
      final s = _Scope();
      action('item = 1', s);
      expect(s.errors.single, contains('read-only'));
    });
  });

  group('narrowing (template guards)', () {
    _Scope narrowed(Set<String> keys) => _Scope()..narrowed.addAll(keys);

    test('narrowed references are read with !', () {
      final s = narrowed({'ctx.user', 'local:item.owner'});
      expect(binding('user.name', s), 'ctx.user!.name');
      expect(binding('user', s), 'ctx.user!');
      expect(binding('item.owner.name', s), 'v.item.owner!.name');
      expect(binding('this.user.name', s), 'ctx.user!.name');
      expect(binding('other.name', s), 'ctx.other.name');
    });

    test('reads checked for null keep their semantics', () {
      final s = narrowed({'ctx.user'});
      expect(binding('user?.name', s), 'ctx.user?.name');
      expect(binding('user ?? fallback', s), '(ctx.user ?? ctx.fallback)');
      expect(binding('user == null', s), '(ctx.user == null)');
      expect(binding('user!.name', s), 'ctx.user!.name');
      expect(binding('user?.[0]', s), 'ctx.user?[0]');
    });

    test('arrow function parameters and calls are not narrowed', () {
      final s = narrowed({'ctx.user'});
      expect(binding('list.map((user) => user)', s), 'ctx.list.map(_pf0())');
      expect(s.pure, ['() => (user) => user']);
      expect(binding('load().user.name', s), 'ctx.load().user.name');
    });

    test('operands are narrowed by the ones before them', () {
      expect(binding("user ? user.name : ''"), "(ngx.truthy(ctx.user) ? ctx.user!.name : '')");
      expect(binding("user == null ? '' : user.name"), "((ctx.user == null) ? '' : ctx.user!.name)");
      expect(cond('user && user.ok'), '(ngx.truthy(ctx.user) && ngx.truthy(ctx.user!.ok))');
      expect(cond('!user || user.ok'), '(!ngx.truthy(ctx.user) || ngx.truthy(ctx.user!.ok))');
      expect(cond('user || user.ok'), '(ngx.truthy(ctx.user) || ngx.truthy(ctx.user.ok))');
      expect(binding("a?.b ? a.b.c : a.d"), '(ngx.truthy(ctx.a?.b) ? ctx.a!.b!.c : ctx.a.d)');
      expect(binding("user ? user?.name : ''"), "(ngx.truthy(ctx.user) ? ctx.user?.name : '')");
      expect(binding("item ? item.name : ''"), "(ngx.truthy(v.item) ? v.item!.name : '')");
      // A function runs later; it narrows its own body.
      final s = _Scope();
      binding('user && list.map((x) => user.name)', s);
      binding("list.map((x) => user ? user.name : '')", s);
      expect(s.pure, ['() => (x) => ctx.user.name', "() => (x) => (ngx.truthy(ctx.user) ? ctx.user!.name : '')"]);
    });

    Set<String> truthy(String src) => ExpressionTranslator(_Scope()).whenTruthy(_ast(src));
    Set<String> falsy(String src) => ExpressionTranslator(_Scope()).whenFalsy(_ast(src));

    test('paths non-null where the guard is truthy', () {
      expect(truthy('user'), {'ctx.user'});
      expect(truthy('user.address.city'), {'ctx.user.address.city'});
      expect(truthy('user?.address'), {'ctx.user.address', 'ctx.user'});
      expect(truthy('user?.address.city'), {'ctx.user.address.city', 'ctx.user'});
      expect(truthy('a && b'), {'ctx.a', 'ctx.b'});
      expect(truthy('a?.x || a?.y'), {'ctx.a'});
      expect(truthy('user != null'), {'ctx.user'});
      expect(truthy('null !== user'), {'ctx.user'});
      expect(truthy("kind === 'a'"), {'ctx.kind'});
      expect(truthy('!(user == null)'), {'ctx.user'});
      expect(truthy('item'), {'local:item'});
      expect(truthy('user == other'), isEmpty);
      expect(truthy('load()'), isEmpty);
      expect(truthy('items.length > 0'), isEmpty);
    });

    test('paths non-null in the cases of a @switch', () {
      final translator = ExpressionTranslator(_Scope());
      expect(translator.whenEqual(_ast('user?.kind'), _ast("'a'")), {'ctx.user.kind', 'ctx.user'});
      expect(translator.whenEqual(_ast('user'), _ast('null')), isEmpty);
      expect(translator.whenEqual(_ast('user'), _ast('other')), isEmpty);
      expect(translator.whenDifferent(_ast('user'), _ast('null')), {'ctx.user'});
      expect(translator.whenDifferent(_ast('kind'), _ast("'a'")), isEmpty);
    });

    test('paths non-null where the guard is falsy', () {
      expect(falsy('user == null'), {'ctx.user'});
      expect(falsy('!user'), {'ctx.user'});
      expect(falsy('a == null || b == null'), {'ctx.a', 'ctx.b'});
      expect(falsy('user'), isEmpty);
    });
  });

  group('runtime JS semantics', () {
    test('truthy', () {
      expect([truthy(0), truthy(''), truthy(null), truthy(double.nan), truthy(false)], everyElement(isFalse));
      expect([truthy(1), truthy('a'), truthy(const []), truthy(true)], everyElement(isTrue));
    });
  });
}
