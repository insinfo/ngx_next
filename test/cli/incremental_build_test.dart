// Incremental builds (`Builder.build(changedPaths:)`, used by `ngx watch` and
// `ngx serve`): only the libraries a change can affect are recompiled, and
// the result is identical to a full build.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';

const _child = """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-child', templateUrl: 'child.html')
class ChildComponent {}
""";

const _childHtml = '<header><ng-content select="h1"></ng-content></header><ng-content></ng-content>\n';

const _leaf = """
import 'package:ngx_next/core.dart';
import 'util.dart';

@Component(selector: 'app-leaf', template: '<i>leaf</i>')
class LeafComponent {
  String label() {
    return greet('leaf');
  }
}
""";

/// A plain library every component of the app reaches.
const _util = """
part 'util_part.dart';

String greet(String name) {
  return 'hello ' + name;
}
""";

const _utilPart = """
part of 'util.dart';

int twice(int x) {
  return x * 2;
}
""";

const _app = """
import 'package:ngx_next/core.dart';
import 'child.dart';
import 'leaf.dart';

@Component(
  selector: 'app-root',
  imports: [ChildComponent, LeafComponent],
  template: '<app-child><h1>Title</h1><p>body</p></app-child><app-leaf></app-leaf>',
)
class AppComponent {}
""";

const _other = """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-other', template: '<b>other</b>')
class OtherComponent {}
""";

/// Imports a library that does not exist yet.
const _waiting = """
import 'package:ngx_next/core.dart';
import 'later.dart';

@Component(selector: 'app-waiting', imports: [LaterComponent], template: '<app-later></app-later>')
class WaitingComponent {}
""";

const _later = """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-later', template: 'later')
class LaterComponent {}
""";

Directory _setUpPackage() => setUpPackage({
      'lib/child.dart': _child,
      'lib/child.html': _childHtml,
      'lib/leaf.dart': _leaf,
      'lib/util.dart': _util,
      'lib/util_part.dart': _utilPart,
      'lib/app.dart': _app,
      'lib/other.dart': _other,
      'lib/waiting.dart': _waiting,
    });

void main() {
  late Directory dir;
  late Builder builder;
  String path(String rel) => File('${dir.path}/$rel').path;
  List<String> names(List<String> paths) => [for (final p in paths) p.split(Platform.pathSeparator).last]..sort();
  void edit(String rel, String Function(String) change) {
    final f = File(path(rel));
    f.writeAsStringSync(change(f.readAsStringSync()));
  }

  /// Generated outputs of a fresh full build, by file name.
  Map<String, String> fullBuildOutputs() {
    final b = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false, useCache: false));
    final stats = b.build();
    expect(stats.writtenFiles, 0, reason: 'incremental outputs equal a full build: ${stats.writtenPaths}');
    return {
      for (final f in Directory(path('lib')).listSync())
        if (f.path.endsWith('.ngx.dart')) f.path.split(Platform.pathSeparator).last: (f as File).readAsStringSync(),
    };
  }

  setUp(() {
    dir = _setUpPackage();
    builder = Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a full build compiles every library', () {
    final stats = builder.build();
    expect(names(stats.recompiledPaths),
        ['app.dart', 'child.dart', 'leaf.dart', 'other.dart', 'util.dart', 'util_part.dart', 'waiting.dart']);
    expect(stats.compiledLibraries, 5);
    expect(stats.diagnostics.map((d) => d.code), isNotEmpty, reason: 'LaterComponent is unresolved');
  });

  test('an edit recompiles the library and its importers only', () {
    builder.build();
    edit('lib/leaf.dart', (s) => s.replaceFirst('<i>leaf</i>', '<i>leaf 2</i>'));
    final stats = builder.build(changedPaths: {path('lib/leaf.dart')});
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart']);
    expect(names(stats.writtenPaths), ['leaf.ngx.dart']);
    expect(stats.compiledLibraries, 5, reason: 'the other outputs are reused');
    expect(File(path('lib/leaf.ngx.dart')).readAsStringSync(), contains('leaf 2'));
    fullBuildOutputs();
  });

  test('a no-op incremental build recompiles nothing', () {
    final first = builder.build();
    final stats = builder.build(changedPaths: {});
    expect(stats.recompiledPaths, isEmpty);
    expect(stats.compiledLibraries, 5);
    expect(stats.diagnostics.map((d) => d.code), first.diagnostics.map((d) => d.code), reason: 'diagnostics are kept');
  });

  test('a template change recompiles the libraries that read it', () {
    builder.build();
    edit('lib/child.html', (s) => s.replaceFirst('select="h1"', 'select="h2"'));
    final stats = builder.build(changedPaths: {path('lib/child.html')});
    // The parent reads the child's ng-content selectors to project its content.
    expect(names(stats.recompiledPaths), ['app.dart', 'child.dart']);
    expect(names(stats.writtenPaths), ['app.ngx.dart', 'child.ngx.dart']);
    fullBuildOutputs();
  });

  test('changed paths and the root may be spelled in any way', () {
    builder = Builder(BuildOptions(root: Directory('${dir.path}/lib/..'), dirs: const ['lib'], printDiagnostics: false));
    builder.build();
    edit('lib/child.html', (s) => s.replaceFirst('select="h1"', 'select="h2"'));
    final stats = builder.build(changedPaths: {'${dir.path}/./lib//child.html'});
    expect(names(stats.recompiledPaths), ['app.dart', 'child.dart']);
    fullBuildOutputs();
  });

  test('creating a missing import recompiles the libraries importing it', () {
    final first = builder.build();
    expect(first.errors, greaterThan(0));
    File(path('lib/later.dart')).writeAsStringSync(_later);
    final stats = builder.build(changedPaths: {path('lib/later.dart')});
    expect(names(stats.recompiledPaths), ['later.dart', 'waiting.dart']);
    expect(stats.errors, 0, reason: '${stats.diagnostics}');
    expect(names(stats.writtenPaths), ['later.ngx.dart', 'waiting.ngx.dart']);
    fullBuildOutputs();
  });

  group('onlyViewsChanged', () {
    /// Applies [change] to [rel] and builds.
    bool changed(String rel, String from, String to) {
      edit(rel, (s) {
        expect(s, contains(from));
        return s.replaceFirst(from, to);
      });
      return builder.build(changedPaths: {path(rel)}).onlyViewsChanged;
    }

    setUp(() => expect(builder.build().onlyViewsChanged, isFalse, reason: 'there is no previous build'));

    test('is true for templates and styles', () {
      expect(changed('lib/leaf.dart', '<i>leaf</i>', '<b>leaf</b>'), isTrue);
      expect(changed('lib/leaf.dart', "'<b>leaf</b>'", "'''\n<u>leaf</u>\n'''"), isTrue);
      expect(changed('lib/child.html', 'select="h1"', 'select="h2"'), isTrue);
      expect(changed('lib/other.dart', "template: '<b>other</b>'", "styles: ['b {}'], template: ''"), isFalse,
          reason: 'a new argument');
      expect(changed('lib/other.dart', 'b {}', 'i {}'), isTrue);
    });

    test('is false for anything else', () {
      expect(changed('lib/leaf.dart', "greet('leaf')", "greet('tree')"), isFalse);
      expect(changed('lib/leaf.dart', 'app-leaf', 'app-tree'), isFalse);
      expect(changed('lib/app.dart', '[ChildComponent, LeafComponent]', '[LeafComponent, ChildComponent]'), isFalse);
      expect(changed('lib/util.dart', 'hello', 'bye'), isFalse);
      expect(changed('lib/leaf.dart', '@Component', '// A comment.\n@Component'), isFalse);
    });

    test('is false when a view and something else change together', () {
      edit('lib/leaf.dart', (s) => s.replaceFirst('<i>leaf</i>', '<b>leaf</b>'));
      edit('lib/util.dart', (s) => s.replaceFirst('hello', 'bye'));
      expect(builder.build(changedPaths: {path('lib/leaf.dart'), path('lib/util.dart')}).onlyViewsChanged, isFalse);
    });

    test('is false for new, deleted and broken libraries', () {
      File(path('lib/later.dart')).writeAsStringSync(_later);
      expect(builder.build(changedPaths: {path('lib/later.dart')}).onlyViewsChanged, isFalse);
      File(path('lib/later.dart')).deleteSync();
      expect(builder.build(changedPaths: {path('lib/later.dart')}).onlyViewsChanged, isFalse);
      expect(changed('lib/leaf.dart', 'class LeafComponent {', 'class LeafComponent {{{'), isFalse);
    });
  });

  test('diagnostics of reused libraries are reported again', () {
    Iterable<String?> otherCodes(BuildStats stats) =>
        [for (final d in stats.diagnostics) if (d.library.uri.path.endsWith('other.dart')) d.code];
    builder.build();
    edit('lib/other.dart', (s) => s.replaceFirst('<b>other</b>', '<no-such-element></no-such-element>'));
    final broken = builder.build(changedPaths: {path('lib/other.dart')});
    expect(otherCodes(broken), ['NG8001']);
    edit('lib/leaf.dart', (s) => s.replaceFirst('<i>leaf</i>', '<i>leaf 2</i>'));
    final unrelated = builder.build(changedPaths: {path('lib/leaf.dart')});
    expect(names(unrelated.recompiledPaths), ['app.dart', 'leaf.dart']);
    expect(otherCodes(unrelated), ['NG8001']);
    edit('lib/other.dart', (s) => s.replaceFirst('<no-such-element></no-such-element>', '<b>other</b>'));
    final fixed = builder.build(changedPaths: {path('lib/other.dart')});
    expect(otherCodes(fixed), isEmpty);
  });

  group('a component imported through a generated library', () {
    const importer = """
import 'package:ngx_next/core.dart';
import 'leaf.ngx.dart';

@Component(selector: 'app-via', imports: [LeafComponent], template: '<app-leaf></app-leaf>')
class ViaComponent {}
""";

    test('is found before the library is generated', () {
      File(path('lib/via.dart')).writeAsStringSync(importer);
      File(path('lib/waiting.dart')).deleteSync();
      expect(File(path('lib/leaf.ngx.dart')).existsSync(), isFalse);
      final stats = builder.build();
      expect(stats.errors, 0, reason: '${stats.diagnostics}');
      fullBuildOutputs();
    });

    test('is compiled again when the source changes', () {
      File(path('lib/via.dart')).writeAsStringSync(importer);
      builder.build();
      edit('lib/leaf.dart', (s) => s.replaceFirst("selector: 'app-leaf'", "selector: 'app-leaf-2'"));
      final stats = builder.build(changedPaths: {path('lib/leaf.dart')});
      expect(names(stats.recompiledPaths), containsAll(['leaf.dart', 'via.dart']));
      expect([
        for (final d in stats.diagnostics)
          if (d.library.uri.path.endsWith('via.dart')) d.code
      ], ['NG8001', 'NG8113']);
    });
  });

  test('deleting a source removes its generated library', () {
    builder.build();
    expect(File(path('lib/other.ngx.dart')).existsSync(), isTrue);
    File(path('lib/other.dart')).deleteSync();
    final stats = builder.build(changedPaths: {path('lib/other.dart')});
    expect(stats.recompiledPaths, isEmpty);
    expect(names(stats.deletedPaths), ['other.ngx.dart']);
    expect(File(path('lib/other.ngx.dart')).existsSync(), isFalse);
    expect(stats.compiledLibraries, 4);
  });

  test('removing all annotations removes the generated library', () {
    builder.build();
    File(path('lib/leaf.dart')).writeAsStringSync('class LeafComponent {}\n');
    final stats = builder.build(changedPaths: {path('lib/leaf.dart')});
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart']);
    expect(names(stats.deletedPaths), ['leaf.ngx.dart']);
    expect(stats.diagnostics, isNotEmpty, reason: 'LeafComponent is no longer a component');
  });

  group('semantic dependencies', () {
    test('a body edit recompiles only the edited library', () {
      builder.build();
      edit('lib/util.dart', (s) => s.replaceFirst("'hello '", "'hi '"));
      final stats = builder.build(changedPaths: {path('lib/util.dart')});
      expect(names(stats.recompiledPaths), ['util.dart']);
      expect(stats.writtenPaths, isEmpty);
      fullBuildOutputs();
    });

    test('a body edit in a component recompiles only its library', () {
      builder.build();
      edit('lib/leaf.dart', (s) => s.replaceFirst("greet('leaf')", "greet('leaf') + '!'"));
      final stats = builder.build(changedPaths: {path('lib/leaf.dart')});
      expect(names(stats.recompiledPaths), ['leaf.dart']);
      fullBuildOutputs();
    });

    test('a signature edit recompiles the dependents', () {
      builder.build();
      edit('lib/util.dart', (s) => s.replaceFirst('String greet(String name)', 'String greet(Object name)'));
      final stats = builder.build(changedPaths: {path('lib/util.dart')});
      expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart', 'util.dart']);
      fullBuildOutputs();
    });

    test('a new top-level declaration recompiles the dependents', () {
      builder.build();
      edit('lib/util.dart', (s) => '$s\nconst String extra = "x";\n');
      final stats = builder.build(changedPaths: {path('lib/util.dart')});
      expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart', 'util.dart']);
    });

    test('a body edit in a part recompiles its library only', () {
      builder.build();
      edit('lib/util_part.dart', (s) => s.replaceFirst('x * 2', 'x + x'));
      final stats = builder.build(changedPaths: {path('lib/util_part.dart')});
      expect(names(stats.recompiledPaths), ['util.dart', 'util_part.dart']);
      edit('lib/util_part.dart', (s) => s.replaceFirst('int twice(int x)', 'num twice(num x)'));
      final changed = builder.build(changedPaths: {path('lib/util_part.dart')});
      expect(names(changed.recompiledPaths), ['app.dart', 'leaf.dart', 'util.dart', 'util_part.dart']);
      fullBuildOutputs();
    });

    test('after a body-only edit, later edits still see the new library', () {
      builder.build();
      edit('lib/util.dart', (s) => s.replaceFirst("'hello '", "'hi '"));
      builder.build(changedPaths: {path('lib/util.dart')});
      // The dependents' namespaces were refreshed: a later change that
      // recompiles them resolves the current declarations.
      edit('lib/leaf.dart', (s) => s.replaceFirst('<i>leaf</i>', '<i>{{ label() }}</i>'));
      final stats = builder.build(changedPaths: {path('lib/leaf.dart')});
      expect([for (final d in stats.diagnostics) if (d.library.uri.path.endsWith('leaf.dart')) d], isEmpty);
      expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart']);
      expect(File(path('lib/leaf.ngx.dart')).readAsStringSync(), contains('label()'));
      fullBuildOutputs();
    });
  });

  group('Sass stylesheets', () {
    late Directory sassDir;
    late Builder sassBuilder;
    String spath(String rel) => File('${sassDir.path}/$rel').path;
    void write(String rel, String content) => File(spath(rel))
      ..createSync(recursive: true)
      ..writeAsStringSync(content);

    setUp(() {
      sassDir = setUpPackage({
        'lib/a.dart': """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-a', template: 'a', styleUrl: 'a.scss')
class AComponent {}
""",
        'lib/b.dart': """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-b', template: 'b', styleUrl: 'b.scss')
class BComponent {}
""",
        'lib/c.dart': """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-c', template: 'c', styleUrls: ['c.css'])
class CComponent {}
""",
        'lib/a.scss': "@use 'shared/colors';\n.a { color: colors.\$main; }\n",
        'lib/b.scss': "@use 'shared/sizes';\n.b { width: sizes.\$w; }\n",
        'lib/c.scss': '.c { color: green; }\n',
        'lib/shared/_colors.scss': r'$main: red;',
        'lib/shared/_sizes.scss': r'$w: 1px;',
      });
      sassBuilder = Builder(BuildOptions(root: sassDir, dirs: const ['lib'], printDiagnostics: false));
    });
    tearDown(() => sassDir.deleteSync(recursive: true));

    test('editing a partial recompiles exactly the components using it', () {
      expect(sassBuilder.build().errors, 0);
      write('lib/shared/_colors.scss', r'$main: blue;');
      final stats = sassBuilder.build(changedPaths: {spath('lib/shared/_colors.scss')});
      expect(names(stats.recompiledPaths), ['a.dart']);
      expect(names(stats.writtenPaths), ['a.ngx.dart']);
      expect(File(spath('lib/a.ngx.dart')).readAsStringSync(), contains('color: blue;'));
    });

    test('an unchanged stylesheet keeps its CSS when its library recompiles', () {
      sassBuilder.build();
      File(spath('lib/a.dart')).writeAsStringSync(
          File(spath('lib/a.dart')).readAsStringSync().replaceFirst("template: 'a'", "template: 'a2'"));
      final stats = sassBuilder.build(changedPaths: {spath('lib/a.dart')});
      expect(names(stats.recompiledPaths), ['a.dart']);
      expect(File(spath('lib/a.ngx.dart')).readAsStringSync(), contains('color: red;'));
    });

    test('creating a missing partial fixes the components that failed to load it', () {
      write('lib/b.scss', "@use 'later';\n.b { width: later.\$w; }\n");
      final broken = sassBuilder.build(changedPaths: {spath('lib/b.scss')});
      expect(broken.errors, 1);
      write('lib/_later.scss', r'$w: 9px;');
      final fixed = sassBuilder.build(changedPaths: {spath('lib/_later.scss')});
      expect(names(fixed.recompiledPaths), ['b.dart']);
      expect(fixed.errors, 0);
      expect(File(spath('lib/b.ngx.dart')).readAsStringSync(), contains('width: 9px;'));
    });

    test('Less: editing or creating an imported file recompiles the components using it', () {
      write('lib/a.dart', File(spath('lib/a.dart')).readAsStringSync().replaceFirst('a.scss', 'a.less'));
      write('lib/a.less', "@import 'shared/colors';\n.a { color: @main; }\n");
      write('lib/shared/colors.less', '@main: red;');
      expect(sassBuilder.build().errors, 0);
      write('lib/shared/colors.less', '@main: blue;');
      final edited = sassBuilder.build(changedPaths: {spath('lib/shared/colors.less')});
      expect(names(edited.recompiledPaths), ['a.dart']);
      expect(File(spath('lib/a.ngx.dart')).readAsStringSync(), contains('color: blue;'));
      write('lib/a.less', "@import 'later';\n.a { color: @main; }\n");
      expect(sassBuilder.build(changedPaths: {spath('lib/a.less')}).errors, 1);
      write('lib/later.less', '@main: navy;');
      final fixed = sassBuilder.build(changedPaths: {spath('lib/later.less')});
      expect(fixed.errors, 0);
      expect(names(fixed.recompiledPaths), ['a.dart']);
      expect(File(spath('lib/a.ngx.dart')).readAsStringSync(), contains('color: navy;'));
    });

    test('sass_builder rule: editing the .scss or creating the real .css recompiles the component', () {
      sassBuilder.build();
      expect(File(spath('lib/c.ngx.dart')).readAsStringSync(), contains('color: green;'));
      write('lib/c.scss', '.c { color: olive; }\n');
      final edited = sassBuilder.build(changedPaths: {spath('lib/c.scss')});
      expect(names(edited.recompiledPaths), ['c.dart']);
      expect(File(spath('lib/c.ngx.dart')).readAsStringSync(), contains('color: olive;'));
      write('lib/c.css', '.c { color: navy; }');
      final created = sassBuilder.build(changedPaths: {spath('lib/c.css')});
      expect(names(created.recompiledPaths), ['c.dart']);
      expect(File(spath('lib/c.ngx.dart')).readAsStringSync(), contains('navy'));
    });
  });
}
