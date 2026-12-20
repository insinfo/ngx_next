// NGX2339: templates reading members that do not exist, as far as the
// declarations tell for certain. Whatever Dart may accept is not reported.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/paths.dart' show joinPath;
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

const _models = '''
import 'package:ngx_next/core.dart';

class Entity {
  int id = 0;
}

class Address {
  String city = '';
}

class User extends Entity {
  String name = '';
  Address? address;
  List<User> friends = [];
  Map<String, User> byName = {};
  final score = signal<Address>(Address());
  User best() => this;
  static String table = 'users';
  set password(String v) {}
}

User loadUser() => User();
''';

String _component(String template, {String members = '', String declarations = '', String imports = '', String heritage = ''}) => '''
import 'package:ngx_next/core.dart';
import 'models.dart';
$imports
$declarations
@Component(selector: 'app-root', template: r"""$template""")
class App $heritage {
  String title = '';
  User user = User();
  User? maybe;
  List<User> users = [];
  final current = signal<User>(User());
  final inferred = User();
  final loaded = loadUser();
  void save(Object? value) {}
  Object? apply(Object? Function(dynamic) f) => null;
  $members
}
''';

Directory _package(Map<String, String> files) {
  final dir = setUpPackage({'lib/models.dart': _models, ...files});
  addTearDown(() => dir.deleteSync(recursive: true));
  return dir;
}

BuildStats _build(Directory dir) =>
    Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();

List<String> _check(Map<String, String> files) => [
      for (final d in _build(_package(files)).diagnostics)
        '${d.code} ${(d.fileText ?? d.library.source).substring(d.offset, d.end)}: ${d.message}'
    ];

void main() {
  group('reports', () {
    const cases = {
      '{{ titel }}': ('titel', 'App'),
      '{{ this.titel }}': ('titel', 'App'),
      '<p [title]="titel"></p>': ('titel', 'App'),
      '<p (click)="sav(1)"></p>': ('sav', 'App'),
      '<p (click)="titel = 1"></p>': ('titel', 'App'),
      '@if (titel) { a }': ('titel', 'App'),
      '@for (u of users; track titel) { {{ u.id }} }': ('titel', 'App'),
      '{{ apply((x) => titel) }}': ('titel', 'App'),
      '{{ user.nme }}': ('nme', 'User'),
      '{{ user.table }}': ('table', 'User'),
      '{{ maybe?.nme }}': ('nme', 'User'),
      '{{ maybe!.nme }}': ('nme', 'User'),
      '{{ user.address?.town }}': ('town', 'Address'),
      '{{ user.best().nme }}': ('nme', 'User'),
      '{{ user.score().town }}': ('town', 'Address'),
      '{{ current().nme }}': ('nme', 'User'),
      '{{ current.foo }}': ('foo', null),
      '{{ inferred.nme }}': ('nme', 'User'),
      '{{ loaded.nme }}': ('nme', 'User'),
      '{{ users[0].nme }}': ('nme', 'User'),
      "{{ user.byName['a']!.nme }}": ('nme', 'User'),
      '@for (u of users; track u.id) { {{ u.nme }} }': ('nme', 'User'),
      '@for (u of users; track u.id) { @for (f of u.friends; track f.id) { {{ f.nme }} } }': ('nme', 'User'),
      '@let u = current(); {{ u.nme }}': ('nme', 'User'),
      '@if (maybe; as u) { {{ u.nme }} }': ('nme', 'User'),
      '<p (click)="user.nme = \'\'"></p>': ('nme', 'User'),
    };
    cases.forEach((template, expected) {
      final (name, type) = expected;
      test(template, () {
        final found = _check({'lib/app.dart': _component(template)});
        if (type == null) {
          // The type of `signal(...)` is not a declared one.
          expect(found, isEmpty);
        } else {
          expect(found, ["NGX2339 $name: Property '$name' does not exist on type '$type'."]);
        }
      });
    });

    test('in host bindings', () {
      expect(_check({
        'lib/dir.dart': '''
import 'package:ngx_next/core.dart';

@Directive(selector: '[dir]', host: {'[title]': 'titel', '(click)': 'go()'})
class Dir {
  String title = '';
}
''',
      }), [
        "NGX2339 go: Dir host: Property 'go' does not exist on type 'Dir'.",
        "NGX2339 titel: Dir host: Property 'titel' does not exist on type 'Dir'.",
      ]);
    });

    test('in host bindings, wherever they are written', () {
      const missing = "Dir host: Property 'titel' does not exist on type 'Dir'.";
      expect(_check({
        'lib/base.dart': '''
import 'package:ngx_next/core.dart';

@Directive(host: {'[id]': 'titel'})
abstract class Base {}
''',
        'lib/dir.dart': r'''
import 'package:ngx_next/core.dart';
import 'base.dart';

const width = 'titel';

@Directive(host: {'[lang]': 'title + titel'})
abstract class Local extends Base {}

@Directive(selector: '[dir]', host: {
  '[title]': '"\u00e9\$" + titel',
  '[attr.a]': 'title +' ' titel',
  '[style.width]': width,
  '(click)': 'title = ',
  '[valu]': 'title',
})
class Dir extends Local {
  String title = '';

  @HostListener('focus', ['titel'])
  void focus(Object? value) {}
}
''',
      }).where((d) => d.contains(': Dir host: ')).map((d) => d.replaceAll(RegExp(r'\n[^]*class '), ' ')).toSet(), {
        'NGX2339 @HostListener(\'focus\', [\'titel\']): $missing',
        // Of another library, whose changes may not compile this one again.
        "NGX2339 @Directive(selector: '[dir]', host: { Dir: $missing",
        'NGX2339 titel: $missing',
        'NGX2339 width: $missing',
        'NG8000 title = : Dir host: Parser Error: Unexpected end of expression: title =  at the end of the expression '
            '[title = ] in package:fixture/dir.dart#Dir@0:0',
        "NG8002 '[valu]': Dir host: Can't bind to 'valu' since it isn't a known property of 'ng-directive'.",
      });
    });

    test('members of a declared signal', () {
      expect(_check({'lib/app.dart': _component('{{ count.valeu }}', members: 'final Signal<int> count = signal(1);')}),
          ["NGX2339 valeu: Property 'valeu' does not exist on type 'Signal<int>'."]);
    });
  });

  // Dart accepts (or is the one to tell about) all of these.
  group('does not report', () {
    final cases = <String, Map<String, String>>{
      'inherited, mixed in and implicit members': {
        'lib/app.dart': _component(
          '{{ id }}{{ mixed }}{{ user.id }}{{ user.hashCode }}{{ runtimeType }}{{ toString() }}<p (click)="user.password = title"></p>',
          declarations: "mixin Mixed {\n  String mixed = '';\n}\n",
          heritage: 'extends Entity with Mixed',
        ),
      },
      'locals, references and arrow function parameters': {
        'lib/app.dart': _component(
          '<input #box>{{ box }}@for (title of users; track title.name; let i = \$index) { {{ title.name }}{{ i }}{{ \$last }} }'
          '{{ apply((user) => user.anything) }}<p (click)="save(\$event)"></p>{{ \$any(user).nme }}',
        ),
      },
      'extensions of the library, of an import and of an export': {
        'lib/ext.dart': "import 'models.dart';\nextension on Never {}\nextension Shout on User {\n  String get loud => name.toUpperCase();\n}\n",
        'lib/barrel.dart': "export 'ext.dart';\n",
        'lib/app.dart': _component(
          '{{ user.loud }}{{ user.quiet }}{{ extra }}',
          imports: "import 'barrel.dart';",
          declarations: 'extension Quiet on User {\n  String get quiet => name;\n}\nextension AppX on App {\n  int get extra => 1;\n}\n',
        ),
      },
      'extensions through a prefix': {
        'lib/ext.dart': "extension Any<T> on T {\n  T get self => this;\n}\n",
        'lib/app.dart': _component('{{ user.self.name }}{{ self.title }}', imports: "import 'ext.dart' as ext;"),
      },
      'dynamic, functions, records, type parameters and typedefs': {
        'lib/app.dart': _component(
          '{{ any.foo }}{{ record.first }}{{ alias.name }}{{ box.value.name }}{{ injected.foo }}',
          imports: "import 'dart:async';",
          declarations: 'typedef Alias = User;\nclass Box<User> {\n  Box(this.value);\n  User value;\n}\n',
          members: 'dynamic any = User();\n  ({int first, int second}) record = (first: 1, second: 2);\n'
              '  Alias alias = User();\n  Box<dynamic> box = Box(1);\n  final injected = inject(User);\n',
        ),
      },
      'static methods that look like constructors': {
        'lib/app.dart': _component(
          '{{ made.city }}',
          declarations: 'class Factory {\n  static Address make() => Address();\n}\n',
          members: 'final made = Factory.make();',
        ),
      },
      'the type an overridden member gives': {
        'lib/app.dart': _component(
          '{{ item.anything }}',
          declarations: 'abstract class Base {\n  dynamic get item;\n}\n',
          heritage: 'extends Base',
          members: '@override\n  final item = User();',
        ),
      },
      'the type an interface refines': {
        'lib/app.dart': _component(
          '{{ holder.entity.name }}',
          declarations: 'class A {\n  Entity get entity => User();\n}\nabstract interface class B {\n  User get entity;\n}\n'
              'abstract class C implements A, B {}\nclass D implements C {\n  @override\n  User get entity => User();\n}\n',
          members: 'C holder = D();',
        ),
      },
      'enums and extension types': {
        'lib/app.dart': _component(
          '{{ color.index }}{{ color.name }}{{ meters.value }}{{ meters.twice }}',
          declarations: 'enum Color { red }\nextension type Meters(int value) {\n  int get twice => value * 2;\n}\n',
          members: 'Color color = Color.red;\n  Meters meters = Meters(1);',
        ),
      },
      'members of the types of dart:core': {
        'lib/app.dart': _component('{{ title.length }}{{ users.length }}{{ users.isEmpty }}{{ user.byName.length }}'),
      },
      'supertypes of dart:': {
        'lib/app.dart': _component(
          '{{ items.length }}{{ items.first }}',
          imports: "import 'dart:collection';",
          declarations: 'class Items extends ListBase<int> {\n  @override\n  int length = 1;\n  @override\n'
              '  int operator [](int i) => i;\n  @override\n  void operator []=(int i, int v) {}\n}\n',
          members: 'Items items = Items();',
        ),
      },
      'classes a conditional import replaces': {
        'lib/stub.dart': 'class Platform {}\n',
        'lib/real.dart': "class Platform {\n  String get name => 'vm';\n}\n",
        'lib/platform.dart': "export 'stub.dart' if (dart.library.io) 'real.dart';\n",
        'bin/main.dart': "import 'package:fixture/app.ngx.dart';\nvoid main() => print(App);\n",
        'lib/app.dart': _component('{{ platform.name }}',
            imports: "import 'platform.dart';", members: 'Platform platform = Platform();'),
      },
      'the type a template guard gives': {
        'lib/guard.dart': r'''
import 'package:ngx_next/core.dart';
import 'models.dart';

@Directive(selector: '[isUser]')
class IsUser {
  IsUser(TemplateRef<Object?> template, ViewContainerRef container) {
    container.createEmbeddedView(template, null);
  }
  @Input()
  Entity? isUser;
  static User ngTemplateGuard_isUser(IsUser dir, Entity? value) => value as User;
}
''',
        'lib/app.dart': _component('<p *isUser="entity">{{ entity.name }}</p>',
                imports: "import 'guard.dart';", members: 'Entity entity = User();')
            .replaceFirst("selector: 'app-root',", "selector: 'app-root', imports: [IsUser],"),
      },
      // These do not compile, or not for sure: Dart tells.
      'unknown supertypes': {
        'lib/app.dart': _component('{{ foo }}', heritage: 'extends Missing'),
      },
      'missing imports': {
        'lib/app.dart': _component('{{ user.foo }}', imports: "import 'missing.dart';"),
      },
      'noSuchMethod': {
        'lib/app.dart': _component('{{ mock.foo }}',
            declarations: 'class Mock {\n  @override\n  dynamic noSuchMethod(Invocation i) => 1;\n}\n',
            members: 'Mock mock = Mock();'),
      },
      'sources with syntax errors': {
        'lib/app.dart': _component('{{ foo }}', members: 'String foo() => ; } int x = ('),
      },
    };
    const notCompiling = {'unknown supertypes', 'missing imports', 'noSuchMethod', 'sources with syntax errors'};
    cases.forEach((name, files) {
      test(name, () async {
        final dir = _package(files);
        expect([for (final d in _build(dir).diagnostics) if (d.code == 'NGX2339') d.message], isEmpty);
        if (notCompiling.contains(name)) return;
        if (name == 'classes a conditional import replaces') {
          // The analyzer reads the default library, the compiler the other one.
          final result =
              await Process.run(Platform.resolvedExecutable, ['bin/main.dart'], workingDirectory: dir.path);
          expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
          return;
        }
        // Dart accepts the generated code: it was right not to report.
        final result = await Process.run(Platform.resolvedExecutable, ['analyze', '--no-fatal-warnings', 'lib'],
            workingDirectory: dir.path);
        expect(result.stdout, isNot(contains('error -')));
        expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      });
    });

    test('once the member is declared', () {
      final dir = _package({'lib/app.dart': _component('{{ user.nick }}')});
      final builder = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false));
      expect(builder.build().diagnostics.map((d) => d.code), ['NGX2339']);
      final models = File('${dir.path}/lib/models.dart');
      models.writeAsStringSync(_models.replaceFirst("String name = '';", "String name = '';\n  String nick = '';"));
      expect(builder.build(changedPaths: {models.path}).diagnostics, isEmpty);
      models.writeAsStringSync('$_models\nextension Nick on User {\n  String get nick => name;\n}\n');
      expect(builder.build(changedPaths: {models.path}).diagnostics, isEmpty);
      models.writeAsStringSync(_models);
      expect(builder.build(changedPaths: {models.path}).diagnostics.map((d) => d.code), ['NGX2339']);
    });
  });

  // The component does not import the library that changes: what an
  // incremental build does not recompile would keep a stale diagnostic.
  group('follows the libraries reached indirectly:', () {
    const models = '''
import 'address.dart';
import 'entity.dart';
import 'helpers.dart';

class User extends Entity {
  Address? address = makeAddress();
}
''';
    const files = {
      'lib/address.dart': "class Address {\n  String city = '';\n}\n",
      'lib/entity.dart': 'class Entity {\n  int id = 0;\n}\n',
      'lib/helpers.dart': "import 'address.dart';\n\nAddress makeAddress() {\n  return Address();\n}\n",
      'lib/models.dart': models,
      'lib/other.dart': "import 'package:ngx_next/core.dart';\n\n"
          "@Component(selector: 'app-other', template: '')\nclass Other {}\n",
    };
    String app(String template) => "import 'package:ngx_next/core.dart';\nimport 'models.dart';\n\n"
        "@Component(selector: 'app-root', template: '$template')\nclass App {\n  User user = User();\n}\n";

    // The library edited, the edit, and the libraries that reach it.
    final cases = {
      'the type of a member': (
        '{{ user.address?.town }}',
        'lib/address.dart',
        (String s) => s.replaceFirst("city = '';", "city = '';\n  String town = '';"),
        ['address.dart', 'app.dart', 'helpers.dart', 'models.dart'],
      ),
      'a supertype': (
        '{{ user.key }}',
        'lib/entity.dart',
        (String s) => s.replaceFirst('id = 0;', 'id = 0;\n  int key = 0;'),
        ['app.dart', 'entity.dart', 'models.dart'],
      ),
      'an extension': (
        '{{ user.label }}',
        'lib/helpers.dart',
        (String s) => "$s\nextension Label<T> on T {\n  String get label => '';\n}\n",
        ['app.dart', 'helpers.dart', 'models.dart'],
      ),
    };
    List<String?> codes(BuildStats stats) => [for (final d in stats.diagnostics) d.code];
    List<String> recompiled(BuildStats stats) =>
        [for (final p in stats.recompiledPaths) p.split(Platform.pathSeparator).last]..sort();

    cases.forEach((name, value) {
      final (template, path, edit, reaching) = value;
      late Directory dir;
      late File file;
      late String original;
      Builder newBuilder() => Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false));
      setUp(() {
        dir = _package({...files, 'lib/app.dart': app(template)});
        file = File(joinPath(dir.path, path));
        original = file.readAsStringSync();
      });

      test('$name, with the paths changed (ngx watch)', () async {
        final builder = newBuilder();
        expect(codes(builder.build()), ['NGX2339']);
        for (var i = 0; i < 2; i++) {
          file.writeAsStringSync(edit(original));
          final added = builder.build(changedPaths: {file.path});
          expect(codes(added), isEmpty);
          expect(recompiled(added), reaching);
          file.writeAsStringSync(original);
          final removed = builder.build(changedPaths: {file.path});
          expect(codes(removed), ['NGX2339']);
          expect(recompiled(removed), reaching);
        }
        // The watch mode writes the cache after the build.
        await Future<void>.delayed(Duration.zero);
        final next = newBuilder().build();
        expect(codes(next), ['NGX2339']);
        expect(recompiled(next), isEmpty);
      });

      test('$name, from the cache on disk (the next ngx build)', () {
        expect(codes(newBuilder().build()), ['NGX2339']);
        for (var i = 0; i < 2; i++) {
          file.writeAsStringSync(edit(original));
          final added = newBuilder().build();
          expect(codes(added), isEmpty);
          expect(recompiled(added), reaching);
          file.writeAsStringSync(original);
          final removed = newBuilder().build();
          expect(codes(removed), ['NGX2339']);
          expect(recompiled(removed), reaching);
        }
      });
    });

    test('an edit of a function body recompiles its library only', () {
      final dir = _package({...files, 'lib/app.dart': app('{{ user.address?.town }}')});
      final builder = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false))..build();
      final helpers = File(joinPath(dir.path, 'lib/helpers.dart'));
      helpers.writeAsStringSync(helpers.readAsStringSync().replaceFirst('Address();', "Address()..city = 'a';"));
      final stats = builder.build(changedPaths: {helpers.path});
      expect(recompiled(stats), ['helpers.dart']);
      expect(codes(stats), ['NGX2339']);
    });
  });
}
