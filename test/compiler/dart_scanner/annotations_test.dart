import 'package:ngx_next/src/compiler/dart_scanner/dart_scanner.dart';
import 'package:test/test.dart';

DartAnnotation classAnnotation(String src, [int index = 0]) {
  final lib = scanDartLibrary(src);
  expect(lib.errors, isEmpty, reason: '${lib.errors}');
  return lib.classes.single.annotations[index];
}

void main() {
  group('annotations', () {
    test('full @Component with multi-line template and styles', () {
      const src = '''
import 'package:ngx_next/core.dart';

@Component(
  selector: 'my-app',
  template: """
    <h1>{{title}}</h1>
    <button (click)="onClick(\\\$event)">Go</button>
  """,
  styles: ['h1 { color: red; }', ':host { display: block; }'],
  directives: [NgIf, NgFor, coreDirectives],
  providers: [ClassProvider(Logger, useClass: ConsoleLogger)],
  changeDetection: ChangeDetectionStrategy.onPush,
  encapsulation: ViewEncapsulation.none,
  exportAs: 'app',
  standalone: true,
)
class AppComponent {}
''';
      final a = classAnnotation(src);
      expect(a.name, 'Component');
      expect(a.prefix, isNull);
      final args = a.arguments!;
      expect(args.positional, isEmpty);
      expect((a['selector'] as StringLiteral).value, 'my-app');
      final template = a['template'] as StringLiteral;
      expect(template.isMultiline, isTrue);
      expect(template.value,
          '    <h1>{{title}}</h1>\n    <button (click)="onClick(\$event)">Go</button>\n  ');
      expect(template.isInterpolated, isFalse);
      final styles = a['styles'] as ListLiteral;
      expect(styles.toValue(),
          ['h1 { color: red; }', ':host { display: block; }']);
      final directives = a['directives'] as ListLiteral;
      expect(directives.elements.map((e) => (e as Identifier).name),
          ['NgIf', 'NgFor', 'coreDirectives']);
      final provider =
          (a['providers'] as ListLiteral).elements.single as Instantiation;
      expect(provider.typeName, 'ClassProvider');
      expect(
          (provider.arguments.positional.single as Identifier).name, 'Logger');
      expect((provider.arguments.named['useClass'] as Identifier).name,
          'ConsoleLogger');
      final cd = a['changeDetection'] as PropertyAccess;
      expect(cd.dottedName, 'ChangeDetectionStrategy.onPush');
      expect(cd.name, 'onPush');
      expect((cd.target as Identifier).name, 'ChangeDetectionStrategy');
      expect((a['encapsulation'] as PropertyAccess).dottedName,
          'ViewEncapsulation.none');
      expect((a['standalone'] as BoolLiteral).value, isTrue);
      // Offsets point into the source.
      expect(
          src.substring(cd.offset, cd.end), 'ChangeDetectionStrategy.onPush');
      expect(src.substring(a.offset, a.offset + 10), '@Component');
    });

    test('prefixed annotation and prefixed values', () {
      final a = classAnnotation(r'''
import 'package:ngx_next/core.dart' as ng;
@ng.Component(selector: 'x', changeDetection: ng.ChangeDetectionStrategy.onPush,
    directives: [ng.NgIf])
class A {}
''');
      expect(a.prefix, 'ng');
      expect(a.name, 'Component');
      expect(a.qualifiedName, 'ng.Component');
      final cd = a['changeDetection'] as PropertyAccess;
      expect(cd.dottedName, 'ng.ChangeDetectionStrategy.onPush');
      expect((cd.target as Identifier).prefix, 'ng');
      final ngIf = (a['directives'] as ListLiteral).elements.single;
      expect(ngIf, isA<Identifier>());
      expect((ngIf as Identifier).prefix, 'ng');
    });

    test('prefix heuristic without import (part files)', () {
      final lib = scanDartLibrary(
          "part of 'x.dart';\n@ng.Directive(selector: '[a]') class A {}");
      final a = lib.classes.single.annotations.single;
      expect(a.prefix, 'ng');
      expect(a.name, 'Directive');
    });

    test('named constructor annotations and annotations without args', () {
      final lib = scanDartLibrary(r'''
@Foo.bar(1)
@override
@deprecated
@JsonKey<int>(name: 'x')
class A {}
''');
      final anns = lib.classes.single.annotations;
      expect(anns[0].name, 'Foo');
      expect(anns[0].constructorName, 'bar');
      expect((anns[0].arguments!.positional.single as IntLiteral).value, 1);
      expect(anns[1].name, 'override');
      expect(anns[1].arguments, isNull);
      expect(anns[2].name, 'deprecated');
      expect(anns[3].typeArguments, '<int>');
    });

    test('string escapes are decoded', () {
      final a = classAnnotation(r'''
@X('a\nb\t\'q\' \$event \\ \x41 B \u{1F600} \r\v\f\b\z')
class A {}
''');
      final v = (a.arguments!.positional.single as StringLiteral).value;
      expect(v, "a\nb\t'q' \$event \\ A B \u{1F600} \r\v\f\bz");
    });

    test('adjacent strings concatenate; raw strings are verbatim', () {
      final a = classAnnotation(r'''
@X('a' "b"
   r'\n$c' """
d""")
class A {}
''');
      final s = a.arguments!.positional.single as StringLiteral;
      expect(s.value, r'ab\n$cd');
      expect(s.isRaw, isFalse);
      expect(s.isMultiline, isTrue);
    });

    test('interpolated strings keep parts and raw source', () {
      final a = classAnnotation(r'''
@X('Hello $name and ${user.first + "!"} done')
class A {}
''');
      final s = a.arguments!.positional.single as StringLiteral;
      expect(s.isInterpolated, isTrue);
      expect(s.toValue(), isNull);
      expect(s.parts.map((p) => p.isExpression),
          [false, true, false, true, false]);
      expect(s.parts.map((p) => p.value),
          ['Hello ', 'name', ' and ', 'user.first + "!"', ' done']);
      expect(s.value, r'Hello $name and ${user.first + "!"} done');
      expect(s.source, r"""'Hello $name and ${user.first + "!"} done'""");
    });

    test('numbers, negatives, null and bools', () {
      final a = classAnnotation(r'''
@X(1, -2, 0xFF, 1_000, 1.5, -2.5e3, null, true, false)
class A {}
''');
      expect(a.arguments!.positional.map((e) => e.toValue()),
          [1, -2, 255, 1000, 1.5, -2500.0, null, true, false]);
    });

    test('maps, sets, typed and const collections, spreads', () {
      final a = classAnnotation(r'''
@X(
  host: {'(click)': 'onClick(\$event)', '[class.active]': 'active'},
  set: <String>{'a', 'b'},
  empty: {},
  typed: const <Type>[A, B,],
  spread: [...base, ...?maybe, C],
  cond: [if (x) A else B],
)
class A {}
''');
      final host = a['host'] as MapLiteral;
      expect(host.toValue(),
          {'(click)': r'onClick($event)', '[class.active]': 'active'});
      expect((host['(click)'] as StringLiteral).value, r'onClick($event)');
      final set = a['set'] as SetLiteral;
      expect(set.typeArgument, '<String>');
      expect(set.toValue(), {'a', 'b'});
      expect(a['empty'], isA<MapLiteral>());
      final typed = a['typed'] as ListLiteral;
      expect(typed.isConst, isTrue);
      expect(typed.typeArgument, '<Type>');
      expect(typed.elements, hasLength(2));
      final spread = a['spread'] as ListLiteral;
      expect(spread.elements[0], isA<SpreadElement>());
      expect((spread.elements[1] as SpreadElement).isNullAware, isTrue);
      expect((spread.elements[2] as Identifier).name, 'C');
      expect((a['cond'] as ListLiteral).elements.single, isA<RawExpr>());
    });

    test('nested instantiations with const/new and named constructors', () {
      final a = classAnnotation(r'''
@NgModule(providers: [
  const Provider(Foo, useFactory: createFoo, deps: [Bar]),
  FactoryProvider.forToken(token, makeIt),
  new ValueProvider<int>(Token<int>('n'), 42),
  p.Thing.named(),
])
class A {}
''');
      final list =
          (a['providers'] as ListLiteral).elements.cast<Instantiation>();
      expect(list[0].isConst, isTrue);
      expect(list[0].typeName, 'Provider');
      expect((list[0].arguments.named['useFactory'] as Identifier).name,
          'createFoo');
      expect(list[1].typeName, 'FactoryProvider');
      expect(list[1].constructorName, 'forToken');
      expect(list[2].isNew, isTrue);
      expect(list[2].typeArguments, '<int>');
      final tok = list[2].arguments.positional[0] as Instantiation;
      expect(tok.callee, 'Token');
      expect(tok.typeArguments, '<int>');
      expect(list[3].prefix, 'p');
      expect(list[3].constructorName, 'named');
    });

    test('generic function reference and raw fallback', () {
      final a = classAnnotation(r'''
@X(f: foo<int>, g: a ? b : c, h: 1 + 2, i: (x) => x, j: (('paren')))
class A {}
''');
      expect(a['f'], isA<FunctionReference>());
      expect((a['f'] as FunctionReference).typeArguments, '<int>');
      expect((a['g'] as RawExpr).source, 'a ? b : c');
      expect((a['h'] as RawExpr).source, '1 + 2');
      expect(a['i'], isA<RawExpr>());
      expect((a['j'] as StringLiteral).value, 'paren');
    });

    test('@HostListener and @Input / @Output on members', () {
      final lib = scanDartLibrary(r'''
@Directive(selector: '[tip]')
class Tip {
  @Input('tipText') String text = '';
  @Input() set disabled(bool v) {}
  @Output('changed') Stream<int> get onChange => _c.stream;
  @HostListener('window:resize', [r'$event'])
  void onResize(Event e) {}
  @HostListener('click', ['\$event.target'])
  void onClick(Element t) {}
  @HostBinding('class.active') bool active = false;
}
''');
      expect(lib.errors, isEmpty);
      final c = lib.classes.single;
      expect(
          c.fields[0]
              .annotation('Input')!
              .arguments!
              .positional
              .single
              .toValue(),
          'tipText');
      expect(c.methods[0].isSetter, isTrue);
      expect(c.methods[0].hasAnnotation('Input'), isTrue);
      expect(c.methods[1].isGetter, isTrue);
      expect(
          (c.methods[1].annotation('Output')!.arguments!.positional.single
                  as StringLiteral)
              .value,
          'changed');
      final hl = c.methods[2].annotation('HostListener')!;
      expect(hl.arguments!.positional[0].toValue(), 'window:resize');
      expect(hl.arguments!.positional[1].toValue(), [r'$event']);
      expect(
          c.methods[3]
              .annotation('HostListener')!
              .arguments!
              .positional[1]
              .toValue(),
          [r'$event.target']);
      expect(c.fields[1].annotation('HostBinding'), isNotNull);
    });

    test('annotation followed by record return type', () {
      final lib = scanDartLibrary(r'''
class A {
  @override (int, int) get pair => (1, 2);
  @Foo() (String, int)? maybe() => null;
}
''');
      expect(lib.errors, isEmpty);
      final m = lib.classes.single.methods;
      expect(m[0].annotations.single.arguments, isNull);
      expect(m[0].returnType, '(int, int)');
      expect(m[1].annotations.single.arguments, isNotNull);
      expect(m[1].returnType, '(String, int)?');
    });

    test('toString of expressions is readable', () {
      final a = classAnnotation(
          "@X(a: [1, 'b'], c: Foo.bar(x: true), d: {'k': null})\nclass A {}");
      expect(
          a.toString(), "@X(a: [1, 'b'], c: Foo.bar(x: true), d: {'k': null})");
    });
  });

  group('mightContainAngularAnnotations', () {
    test('detects annotations, prefixed or not', () {
      expect(
          mightContainAngularAnnotations('@Component(selector: "a")'), isTrue);
      expect(mightContainAngularAnnotations('@ng.Injectable()'), isTrue);
      expect(mightContainAngularAnnotations('@Pipe("x")'), isTrue);
      expect(mightContainAngularAnnotations('@NgModule()'), isTrue);
      expect(mightContainAngularAnnotations('@Directive()'), isTrue);
    });

    test('rejects files without them', () {
      expect(mightContainAngularAnnotations('@override\nvoid f() {}'), isFalse);
      expect(mightContainAngularAnnotations('@ComponentFactory() class X {}'),
          isFalse);
      expect(mightContainAngularAnnotations('class Component {}'), isFalse);
      expect(mightContainAngularAnnotations(''), isFalse);
    });

    test('custom names', () {
      expect(mightContainAngularAnnotations('@Foo()', names: ['Foo']), isTrue);
    });
  });
}
