// The persistent build cache (`.dart_tool/ngx/build_cache.bin`): a build in
// a new Builder (a new `ngx build` process) only recompiles what changed
// since the last build, and its outputs and diagnostics are identical to a
// fresh full build.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/compiler/styles/style_options.dart';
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

/// Imports a library that does not exist yet (an error diagnostic).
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

const _styled = """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-styled', templateUrl: 'styled.html', styleUrls: ['styled.css'])
class StyledComponent {}
""";

/// A template with an unknown element: a diagnostic located in the file.
const _styledHtml = '<p class="x">styled</p>\n<no-such-element></no-such-element>\n';

const _styledCss = '.x { color: red; }\n';

/// A component of another package (a dependency, not a source).
const _dep = """
import 'package:ngx_next/core.dart';

@Component(selector: 'dep-widget', template: '<b>dep</b>')
class DepWidget {
  String label() {
    return 'x';
  }
}
""";

const _usesDep = """
import 'package:ngx_next/core.dart';
import 'package:dep/dep.dart';

@Component(selector: 'app-uses-dep', imports: [DepWidget], template: '<dep-widget></dep-widget>')
class UsesDepComponent {}
""";

Directory _setUpPackage() {
  final dir = setUpPackage({
    'lib/child.dart': _child,
    'lib/child.html': _childHtml,
    'lib/leaf.dart': _leaf,
    'lib/util.dart': _util,
    'lib/util_part.dart': _utilPart,
    'lib/app.dart': _app,
    'lib/waiting.dart': _waiting,
    'lib/styled.dart': _styled,
    'lib/styled.html': _styledHtml,
    'lib/styled.css': _styledCss,
    'lib/uses_dep.dart': _usesDep,
    'dep/lib/dep.dart': _dep,
  });
  final config = File('${dir.path}/.dart_tool/package_config.json');
  final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  (json['packages']! as List<Object?>)
      .add({'name': 'dep', 'rootUri': '../dep/', 'packageUri': 'lib/', 'languageVersion': '3.6'});
  config.writeAsStringSync(jsonEncode(json));
  return dir;
}

const _allSources = [
  'app.dart',
  'child.dart',
  'leaf.dart',
  'styled.dart',
  'uses_dep.dart',
  'util.dart',
  'util_part.dart',
  'waiting.dart',
];

void main() {
  late Directory dir;
  String path(String rel) => File('${dir.path}/$rel').path;
  List<String> names(List<String> paths) => [for (final p in paths) p.split(Platform.pathSeparator).last]..sort();
  void edit(String rel, String Function(String) change) {
    final f = File(path(rel));
    f.writeAsStringSync(change(f.readAsStringSync()));
  }

  File cacheFile() => File(path('.dart_tool/ngx/build_cache.bin'));

  BuildOptions options({bool useCache = true, Map<String, List<String>> translations = const {}, bool external = false}) =>
      BuildOptions(
          root: dir,
          dirs: const ['lib'],
          printDiagnostics: false,
          useCache: useCache,
          translations: translations,
          externalRuntimeStyles: external);

  /// A build in a new builder (as a new `ngx build` process).
  BuildStats build({bool useCache = true}) => Builder(options(useCache: useCache)).build();

  List<String> printed(BuildStats stats) => [for (final d in stats.diagnostics) d.toString()];

  /// Checks that [cached] (a cached build that just ran) left the outputs
  /// and reported the diagnostics of a fresh full build.
  void expectFullBuildResult(BuildStats cached) {
    final full = build(useCache: false);
    expect(full.writtenPaths, isEmpty, reason: 'the cached build wrote the outputs of a full build');
    expect(full.deletedPaths, isEmpty, reason: 'the cached build removed the stale outputs');
    expect(printed(cached), printed(full));
    expect([for (final d in cached.diagnostics) (d.library.uri, d.code, d.offset, d.end, d.filePath, d.fileText)],
        [for (final d in full.diagnostics) (d.library.uri, d.code, d.offset, d.end, d.filePath, d.fileText)]);
    expect(cached.translationDiagnostics, full.translationDiagnostics);
    expect(cached.compiledLibraries, full.compiledLibraries);
    expect(cached.errors, full.errors);
    expect(cached.warnings, full.warnings);
  }

  setUp(() => dir = _setUpPackage());
  tearDown(() => dir.deleteSync(recursive: true));

  test('a build writes the cache; a no-op build in a new builder compiles nothing', () {
    final first = build();
    expect(names(first.recompiledPaths), _allSources);
    expect(first.diagnostics, isNotEmpty, reason: 'LaterComponent is unresolved; styled.html has an unknown element');
    expect(cacheFile().existsSync(), isTrue);

    final noop = build();
    expect(noop.recompiledPaths, isEmpty);
    expect(noop.writtenPaths, isEmpty);
    expect(noop.compiledLibraries, first.compiledLibraries);
    expect(noop.unchangedFiles, first.compiledLibraries);
    expect(printed(noop), printed(first), reason: 'same diagnostics, in the same order');
    expect([for (final d in noop.diagnostics) d.code], [for (final d in first.diagnostics) d.code]);
    expect(noop.diagnostics.where((d) => d.filePath != null), isNotEmpty,
        reason: 'a diagnostic located in a template file is restored with its text');
    expect(noop.scannedFiles, lessThan(first.scannedFiles), reason: 'only libraries with diagnostics are loaded');
    expectFullBuildResult(noop);
  });

  test('a second build() of the same builder reconciles with the disk', () {
    final builder = Builder(options());
    builder.build();
    expect(builder.build().recompiledPaths, isEmpty);
    edit('lib/leaf.dart', (s) => s.replaceFirst('<i>leaf</i>', '<i>leaf 2</i>'));
    final stats = builder.build();
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart']);
    expectFullBuildResult(stats);
  });

  test('editing a source recompiles it and its importers', () {
    build();
    edit('lib/leaf.dart', (s) => s.replaceFirst('<i>leaf</i>', '<i>leaf 2</i>'));
    final stats = build();
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart']);
    expect(names(stats.writtenPaths), ['leaf.ngx.dart']);
    expectFullBuildResult(stats);
  });

  test('a body-only edit recompiles only the edited library (cached shapes)', () {
    build();
    edit('lib/util.dart', (s) => s.replaceFirst("'hello '", "'hi '"));
    final stats = build();
    expect(names(stats.recompiledPaths), ['util.dart']);
    expectFullBuildResult(stats);
  });

  test('an API edit recompiles the dependents (cached graph)', () {
    build();
    edit('lib/util.dart', (s) => s.replaceFirst('String greet(String name)', 'String greet(Object name)'));
    final stats = build();
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart', 'util.dart']);
    expectFullBuildResult(stats);
  });

  test('part edits: body-only, then signature', () {
    build();
    edit('lib/util_part.dart', (s) => s.replaceFirst('x * 2', 'x + x'));
    expect(names(build().recompiledPaths), ['util.dart', 'util_part.dart']);
    edit('lib/util_part.dart', (s) => s.replaceFirst('int twice(int x)', 'num twice(num x)'));
    final stats = build();
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart', 'util.dart', 'util_part.dart']);
    expectFullBuildResult(stats);
  });

  test('creating a missing import recompiles the libraries importing it', () {
    expect(build().errors, greaterThan(0));
    File(path('lib/later.dart')).writeAsStringSync(_later);
    final stats = build();
    expect(names(stats.recompiledPaths), ['later.dart', 'waiting.dart']);
    expect(names(stats.writtenPaths), ['later.ngx.dart', 'waiting.ngx.dart']);
    expect(stats.diagnostics.where((d) => d.library.uri.path.endsWith('waiting.dart')), isEmpty);
    expectFullBuildResult(stats);
  });

  test('deleting a source removes its generated library', () {
    build();
    File(path('lib/leaf.dart')).deleteSync();
    final stats = build();
    expect(names(stats.deletedPaths), ['leaf.ngx.dart']);
    expect(File(path('lib/leaf.ngx.dart')).existsSync(), isFalse);
    expect(names(stats.recompiledPaths), ['app.dart'], reason: 'app imported it');
    expectFullBuildResult(stats);
  });

  test('a template edit recompiles the libraries that read it', () {
    build();
    edit('lib/child.html', (s) => s.replaceFirst('select="h1"', 'select="h2"'));
    final stats = build();
    expect(names(stats.recompiledPaths), ['app.dart', 'child.dart']);
    expect(names(stats.writtenPaths), ['app.ngx.dart', 'child.ngx.dart']);
    expectFullBuildResult(stats);
  });

  test('a stylesheet edit recompiles its component', () {
    build();
    edit('lib/styled.css', (s) => s.replaceFirst('red', 'blue'));
    final stats = build();
    expect(names(stats.recompiledPaths), ['styled.dart']);
    expect(names(stats.writtenPaths), ['styled.ngx.dart']);
    expectFullBuildResult(stats);
  });

  test('fixing a template file updates its diagnostics', () {
    final first = build();
    expect(first.diagnostics.where((d) => d.filePath != null), isNotEmpty);
    edit('lib/styled.html', (s) => s.replaceFirst('<no-such-element></no-such-element>', ''));
    final stats = build();
    expect(names(stats.recompiledPaths), ['styled.dart']);
    expect(stats.diagnostics.where((d) => d.filePath != null), isEmpty);
    expectFullBuildResult(stats);
  });

  test('edits of a package dependency', () {
    build();
    edit('dep/lib/dep.dart', (s) => s.replaceFirst("'x'", "'y'"));
    expect(build().recompiledPaths, isEmpty, reason: 'a body edit of a dependency changes no output');
    edit('dep/lib/dep.dart', (s) => s.replaceFirst('<b>dep</b>', '<i>dep</i>'));
    final stats = build();
    expect(names(stats.recompiledPaths), ['uses_dep.dart']);
    expectFullBuildResult(stats);
  });

  test('a touched but unchanged file recompiles nothing', () {
    build();
    final future = DateTime.now().add(const Duration(minutes: 5));
    File(path('lib/util.dart')).setLastModifiedSync(future);
    File(path('lib/child.html')).setLastModifiedSync(future);
    final stats = build();
    expect(stats.recompiledPaths, isEmpty);
    expect(build().recompiledPaths, isEmpty);
  });

  test('a same-size edit keeping a racily clean modification time is detected', () {
    build();
    // Recorded with a modification time after the cache was written: racy.
    final util = File(path('lib/util.dart'));
    final future = DateTime.now().add(const Duration(minutes: 5));
    util.setLastModifiedSync(future);
    expect(build().recompiledPaths, isEmpty);
    final recorded = util.lastModifiedSync();
    edit('lib/util.dart', (s) => s.replaceFirst("'hello '", "'hallo '"));
    util.setLastModifiedSync(recorded);
    final stats = build();
    expect(names(stats.recompiledPaths), ['util.dart']);
    expectFullBuildResult(stats);
  });

  test('a deleted or edited generated file is regenerated', () {
    build();
    final leaf = File(path('lib/leaf.ngx.dart'));
    final content = leaf.readAsStringSync();
    leaf.deleteSync();
    var stats = build();
    expect(names(stats.recompiledPaths), ['leaf.dart']);
    expect(leaf.readAsStringSync(), content);
    // A same-size hand edit.
    leaf.writeAsStringSync(content.replaceFirst('leaf', 'LEAF'));
    stats = build();
    expect(names(stats.writtenPaths), ['leaf.ngx.dart']);
    expect(leaf.readAsStringSync(), content);
    expectFullBuildResult(stats);
  });

  test('a stale generated library of a source without annotations is removed', () {
    build();
    final stale = File(path('lib/util.ngx.dart'))
      ..writeAsStringSync('// GENERATED CODE - DO NOT MODIFY BY HAND.\n// stale\n');
    final stats = build();
    expect(names(stats.deletedPaths), ['util.ngx.dart']);
    expect(stale.existsSync(), isFalse);
  });

  test('a corrupt, truncated or foreign cache is ignored', () {
    final first = build();
    final bytes = cacheFile().readAsBytesSync();
    for (final corrupt in <Uint8List>[
      Uint8List.fromList(utf8.encode('not a cache')),
      Uint8List.sublistView(bytes, 0, bytes.length ~/ 2),
      // Another format version.
      Uint8List.fromList(bytes)..[4] ^= 0xFF,
      // Another key (e.g. another compiler).
      Uint8List.fromList(bytes)..[8] ^= 0xFF,
      Uint8List(0),
    ]) {
      cacheFile().writeAsBytesSync(corrupt);
      final stats = build();
      expect(names(stats.recompiledPaths), _allSources);
      expect(printed(stats), printed(first));
      expect(cacheFile().readAsBytesSync(), isNot(corrupt), reason: 'replaced by a valid cache');
      expect(build().recompiledPaths, isEmpty);
    }
  });

  test('an option change rebuilds everything', () {
    build();
    expect(names(Builder(options(external: true)).build().recompiledPaths), _allSources);
    expect(Builder(options(external: true)).build().recompiledPaths, isEmpty);
    expect(names(build().recompiledPaths), _allSources);
  });

  test('a translation change rebuilds everything', () {
    final translation = File(path('fr.json'))..writeAsStringSync('{"locale": "fr", "translations": {"a": "A"}}');
    BuildStats translated() => Builder(options(translations: {
          'fr': ['fr.json']
        })).build();
    build();
    expect(names(translated().recompiledPaths), _allSources);
    expect(translated().recompiledPaths, isEmpty);
    translation.writeAsStringSync('{"locale": "fr", "translations": {"a": "B"}}');
    expect(names(translated().recompiledPaths), _allSources);
  });

  test('a package configuration change rebuilds everything', () {
    build();
    final config = File(path('.dart_tool/package_config.json'));
    final json = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
    (json['packages']! as List<Object?>)
        .add({'name': 'other', 'rootUri': '../other/', 'packageUri': 'lib/', 'languageVersion': '3.6'});
    config.writeAsStringSync(jsonEncode(json));
    expect(names(build().recompiledPaths), _allSources);
    // Rewritten with the same content (as `dart pub get` does): kept.
    config.writeAsStringSync(jsonEncode(json));
    expect(build().recompiledPaths, isEmpty);
  });

  test('a cached build then watched changes use the cached graph', () async {
    build();
    final builder = Builder(options());
    expect(builder.build().recompiledPaths, isEmpty);
    // app and leaf were not loaded by this builder: the cached graph knows
    // they import util.
    edit('lib/util.dart', (s) => s.replaceFirst('String greet(String name)', 'String greet(Object name)'));
    var stats = builder.build(changedPaths: {path('lib/util.dart')});
    expect(names(stats.recompiledPaths), ['app.dart', 'leaf.dart', 'util.dart']);
    edit('lib/child.html', (s) => s.replaceFirst('select="h1"', 'select="h2"'));
    stats = builder.build(changedPaths: {path('lib/child.html')});
    expect(names(stats.recompiledPaths), ['app.dart', 'child.dart']);
    expectFullBuildResult(stats);
    // The watch builds update the cache right after returning.
    await Future<void>.delayed(Duration.zero);
    expect(build().recompiledPaths, isEmpty);
  });

  test('useCache: false neither reads nor writes the cache', () {
    build(useCache: false);
    expect(cacheFile().existsSync(), isFalse);
    build();
    expect(names(build(useCache: false).recompiledPaths), _allSources);
  });

  test('deleteCache removes the cache (ngx clean)', () {
    build();
    expect(Builder.deleteCache(dir), isTrue);
    expect(cacheFile().existsSync(), isFalse);
    expect(Builder.deleteCache(dir), isFalse);
    expect(names(build().recompiledPaths), _allSources);
  });

  group('Sass stylesheets', () {
    // Components styled by Sass stylesheets loading partials (relative, from
    // node_modules), a component following the sass_builder `.css` rule, an
    // inline style in inlineStyleLanguage, and a global stylesheet.
    late Directory sass;
    String spath(String rel) => File('${sass.path}/$rel').path;
    void write(String rel, String contents) => File(spath(rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(contents);
    String generated(String rel) => File(spath(rel)).readAsStringSync();

    String component(String name, String styles) => """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-$name', template: '$name', $styles)
class ${name.toUpperCase()}Component {}
""";

    setUp(() {
      sass = setUpPackage({
        'lib/a.dart': component('a', "styleUrl: 'a.scss'"),
        'lib/b.dart': component('b', "styleUrl: 'b.scss'"),
        'lib/c.dart': component('c', "styleUrl: 'c.scss'"),
        'lib/d.dart': component('d', "styleUrls: ['d.css']"),
        'lib/e.dart': component('e', "styles: [r'@use \"shared/colors\"; .e { color: colors.\$main; }']"),
        'lib/a.scss': "@use 'shared/colors';\n.a { color: colors.\$main; }\n",
        'lib/b.scss': "@use 'shared/sizes';\n.b { width: sizes.\$w; }\n",
        'lib/c.scss': "@use 'theme';\n.c { color: theme.\$accent; }\n",
        'lib/d.scss': '.d { color: green; }\n',
        'lib/shared/_colors.scss': r'$main: red;',
        'lib/shared/_sizes.scss': r'$w: 1px;',
        'node_modules/theme/package.json': '{"name":"theme","exports":{".":{"sass":"./_index.scss"}}}',
        'node_modules/theme/_index.scss': r'$accent: purple;',
        'node_modules/theme/_alt.scss': r'$accent: orange;',
        'web/styles.scss': "@use '../lib/shared/colors';\nbody { color: colors.\$main; }\n",
        'web/_partial.scss': '.p { a: b; }',
      });
    });
    tearDown(() => sass.deleteSync(recursive: true));

    BuildOptions sassOptions({bool useCache = true, StyleLanguage inline = StyleLanguage.scss, List<String> includePaths = const []}) =>
        BuildOptions(
            root: sass,
            dirs: const ['lib', 'web'],
            printDiagnostics: false,
            useCache: useCache,
            styles: StyleOptions(inlineStyleLanguage: inline, includePaths: includePaths, sassPath: ''));

    /// A build in a new builder (as a new `ngx build` process).
    BuildStats sassBuild({StyleLanguage inline = StyleLanguage.scss, List<String> includePaths = const []}) =>
        Builder(sassOptions(inline: inline, includePaths: includePaths)).build();

    /// Checks that [cached] left the outputs of a fresh full build.
    void expectFullSassBuildResult(BuildStats cached) {
      final full = Builder(sassOptions(useCache: false)).build();
      expect(full.writtenPaths, isEmpty, reason: 'the cached build wrote the outputs of a full build');
      expect(full.deletedPaths, isEmpty);
      expect(printed(cached), printed(full));
      expect([for (final d in cached.styleDiagnostics) d.toString()], [for (final d in full.styleDiagnostics) d.toString()]);
      expect(cached.errors, full.errors);
      expect(cached.warnings, full.warnings);
    }

    const sassSources = ['a.dart', 'b.dart', 'c.dart', 'd.dart', 'e.dart'];

    test('a no-op build in a new builder compiles no component nor global stylesheet', () {
      final first = sassBuild();
      expect(first.errors, 0, reason: '${first.diagnostics} ${first.styleDiagnostics}');
      expect(names(first.recompiledPaths), sassSources);
      expect(names(first.compiledStylesheets), ['styles.scss']);
      expect(generated('lib/c.ngx.dart'), contains('color: purple;'));
      expect(generated('lib/d.ngx.dart'), contains('color: green;'));
      expect(generated('web/styles.css'), contains('color: red;'));

      final noop = sassBuild();
      expect(noop.recompiledPaths, isEmpty);
      expect(noop.compiledStylesheets, isEmpty);
      expect(noop.writtenPaths, isEmpty);
      expect(noop.unchangedFiles, first.writtenFiles);
      expectFullSassBuildResult(noop);
    });

    test('editing a partial recompiles only its users (components and global stylesheets)', () {
      sassBuild();
      write('lib/shared/_colors.scss', r'$main: blue;');
      final stats = sassBuild();
      expect(names(stats.recompiledPaths), ['a.dart', 'e.dart']);
      expect(names(stats.compiledStylesheets), ['styles.scss']);
      expect(names(stats.writtenPaths), ['a.ngx.dart', 'e.ngx.dart', 'styles.css']);
      expect(generated('lib/a.ngx.dart'), contains('color: blue;'));
      expect(generated('web/styles.css'), contains('color: blue;'));
      write('lib/shared/_sizes.scss', r'$w: 2px;');
      final sizes = sassBuild();
      expect(names(sizes.recompiledPaths), ['b.dart']);
      expect(sizes.compiledStylesheets, isEmpty);
      expectFullSassBuildResult(sizes);
    });

    test('creating a missing resolution candidate invalidates the stylesheets that probed it', () {
      sassBuild();
      // A partial next to c.scss shadows the node_modules package.
      write('lib/_theme.scss', r'$accent: teal;');
      final shadowed = sassBuild();
      expect(names(shadowed.recompiledPaths), ['c.dart']);
      expect(generated('lib/c.ngx.dart'), contains('color: teal;'));
      expectFullSassBuildResult(shadowed);
      // An index file of a directory candidate of a failed load.
      write('lib/b.scss', "@use 'later';\n.b { width: later.\$w; }\n");
      final broken = sassBuild();
      expect(names(broken.recompiledPaths), ['b.dart']);
      expect(broken.errors, 1);
      write('lib/later/_index.scss', r'$w: 9px;');
      final fixed = sassBuild();
      expect(names(fixed.recompiledPaths), ['b.dart']);
      expect(fixed.errors, 0);
      expect(generated('lib/b.ngx.dart'), contains('width: 9px;'));
      expectFullSassBuildResult(fixed);
    });

    test('a package.json edit invalidates the stylesheets that resolved through it', () {
      sassBuild();
      write('node_modules/theme/package.json', '{"name":"theme","exports":{".":{"sass":"./_alt.scss"}}}');
      final stats = sassBuild();
      expect(names(stats.recompiledPaths), ['c.dart']);
      expect(generated('lib/c.ngx.dart'), contains('color: orange;'));
      expectFullSassBuildResult(stats);
    });

    test('sass_builder rule: creating the real .css recompiles the component', () {
      sassBuild();
      write('lib/d.css', '.d { color: black; }\n');
      final stats = sassBuild();
      expect(names(stats.recompiledPaths), ['d.dart']);
      expect(generated('lib/d.ngx.dart'), contains('color: black;'));
      expectFullSassBuildResult(stats);
    });

    test('global stylesheets: a deleted output is regenerated, a deleted stylesheet removes its output', () {
      sassBuild();
      File(spath('web/styles.css')).deleteSync();
      final regenerated = sassBuild();
      expect(names(regenerated.compiledStylesheets), ['styles.scss']);
      expect(names(regenerated.writtenPaths), ['styles.css']);
      File(spath('web/styles.scss')).deleteSync();
      final removed = sassBuild();
      expect(names(removed.deletedPaths), ['styles.css']);
      expect(File(spath('web/styles.css')).existsSync(), isFalse);
      expectFullSassBuildResult(removed);
    });

    test('style options are part of the cache key', () {
      sassBuild();
      expect(names(sassBuild(inline: StyleLanguage.css).recompiledPaths), sassSources);
      expect(sassBuild(inline: StyleLanguage.css).recompiledPaths, isEmpty);
      expect(names(sassBuild(includePaths: ['lib/shared']).recompiledPaths), sassSources);
      expect(sassBuild(includePaths: ['lib/shared']).recompiledPaths, isEmpty);
    });
  });
}
