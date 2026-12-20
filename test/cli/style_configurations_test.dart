// Stylesheet optimization and source map options: ngx.json (angular.json
// `optimization` / `sourceMap` shapes), configurations (`-c`), command line
// overrides, the cache key, and what builds write for each (generated code,
// global stylesheets and their `.css.map` files, removal and `ngx clean`).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/paths.dart' show joinPath;
import 'package:ngx_next/src/cli/project_config.dart';
import 'package:ngx_next/src/compiler/styles/style_options.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';

void main() {
  group('loadStyleOptions', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('ngx_style_config_'));
    tearDown(() => dir.deleteSync(recursive: true));

    void config(Object json) => File('${dir.path}/ngx.json').writeAsStringSync(jsonEncode(json));
    StyleOptions load({List<String> configurations = const [], bool? optimization, bool? sourceMap}) =>
        loadStyleOptions(dir.path, configurations: configurations, optimization: optimization, sourceMap: sourceMap);
    (bool, bool, bool, bool, bool, bool, bool) flags(StyleOptions o) => (
          o.minify,
          o.removeSpecialComments,
          o.inlineCritical,
          o.sourceMap,
          o.sourceMapHidden,
          o.sourceMapVendor,
          o.sourcesContent,
        );

    test('defaults: nothing optimized or mapped (the CLI defaults optimization to true)', () {
      expect(flags(load()), (false, false, false, false, false, false, true));
    });

    test('built-in production and development configurations', () {
      expect(flags(load(configurations: ['production'])), (true, true, true, false, false, false, true));
      expect(flags(load(configurations: ['development'])), (false, false, false, true, false, false, true));
    });

    test('object forms are normalized like the CLI (normalizeOptimization / normalizeSourceMaps)', () {
      config({
        'optimization': {
          'scripts': true,
          'styles': {'minify': true, 'inlineCritical': false},
          'fonts': true,
        },
        'sourceMap': {'scripts': true, 'styles': true, 'hidden': true, 'vendor': true, 'sourcesContent': false},
      });
      expect(flags(load()), (true, false, false, true, true, true, false));
      config({
        'optimization': {'styles': true},
        'sourceMap': {'styles': true},
      });
      expect(flags(load()), (true, true, true, true, false, false, true));
      config({
        'optimization': {'scripts': true},
        'sourceMap': {'scripts': true},
      });
      expect(flags(load()), (false, false, false, false, false, false, true));
    });

    test('configurations apply in order over ngx.json, flags over everything', () {
      config({
        'inlineStyleLanguage': 'scss',
        'sourceMap': {'styles': true, 'hidden': true},
        'configurations': {
          // Replaces the built-in one.
          'production': {
            'optimization': {
              'styles': {'minify': true}
            },
          },
          'local': {'inlineStyleLanguage': 'sass'},
        },
      });
      final production = load(configurations: ['production']);
      expect(flags(production), (true, false, false, true, true, false, true));
      expect(production.inlineStyleLanguage, StyleLanguage.scss);
      final both = load(configurations: ['production', 'local']);
      expect(both.inlineStyleLanguage, StyleLanguage.sass);
      expect(both.minify, isTrue);
      // The built-in development configuration is still there.
      expect(flags(load(configurations: ['production', 'development'])), (false, false, false, true, false, false, true));
      expect(flags(load(configurations: ['development'], optimization: true, sourceMap: false)),
          (true, true, true, false, false, false, true));
      expect(parseConfigurations(['production,local', ' development ']), ['production', 'local', 'development']);
    });

    test('invalid configurations are rejected', () {
      expect(() => load(configurations: ['staging']), throwsFormatException);
      for (final bad in [
        {'optimization': 'yes'},
        {'optimization': {'styles': 1}},
        {'optimization': {'styles': {'minfy': true}}},
        {'optimization': {'css': true}},
        {'sourceMap': {'hidden': 'true'}},
        {'sourceMap': {'map': true}},
        {'browserslist': 1},
        {'browserslist': ['last versions']},
        {'configurations': []},
        {'configurations': {'production': true}},
      ]) {
        config(bad);
        expect(() => load(configurations: bad.containsKey('configurations') ? ['production'] : []), throwsFormatException,
            reason: jsonEncode(bad));
      }
    });

    test('browserslist', () {
      expect('${load().targets}', 'chrome119, edge119, firefox119, ios17, safari17');
      config({
        'browserslist': ['chrome >= 100', 'ios_saf 15.4'],
        'configurations': {
          'modern': {'browserslist': <String>[]},
          'one': {'browserslist': 'safari 16'},
        },
      });
      expect('${load().targets}', 'chrome100, ios15.4');
      expect('${load(configurations: ['modern']).targets}', '');
      expect('${load(configurations: ['one']).targets}', 'safari16');
      // Else the configuration of browserslist.
      config({});
      File('${dir.path}/.browserslistrc').writeAsStringSync('last 2 Chrome versions\nsafari 18.0\n');
      expect('${load().targets}', matches(r'^chrome1\d\d, safari18$'));
      File('${dir.path}/.browserslistrc').writeAsStringSync('last versions\n');
      expect(load, throwsFormatException);
    });

    test('every option is part of the cache key', () {
      final base = StyleOptions(sassPath: '');
      final keys = {
        base.cacheKey,
        base.copyWith(minify: true).cacheKey,
        base.copyWith(removeSpecialComments: true).cacheKey,
        base.copyWith(inlineCritical: true).cacheKey,
        base.copyWith(sourceMap: true).cacheKey,
        base.copyWith(sourceMapHidden: true).cacheKey,
        base.copyWith(sourceMapVendor: true).cacheKey,
        base.copyWith(sourcesContent: false).cacheKey,
        base.copyWith(targets: CssTargets(const {})).cacheKey,
      };
      expect(keys, hasLength(9));
    });
  });

  group('builds', () {
    late Directory app;
    String read(String rel) => File('${app.path}/$rel').readAsStringSync();
    bool exists(String rel) => File('${app.path}/$rel').existsSync();

    setUp(() {
      app = setUpPackage({
        'lib/a.dart': """
import 'package:ngx_next/core.dart';

@Component(selector: 'app-a', template: '<p>a</p>', styleUrl: 'a.scss', styles: ['p { color: #ff0000 }'])
class AComponent {}
""",
        'lib/a.scss': "@use 'colors';\n.a {\n  color: colors.\$main;\n}\n",
        'lib/_colors.scss': '\$main: #ff0000;\n',
        'web/styles.scss': "/*! License */\n@use '../lib/colors';\nbody { color: colors.\$main; }\n",
      });
    });
    tearDown(() => app.deleteSync(recursive: true));

    BuildStats build(List<String> configurations, {bool useCache = true}) => Builder(BuildOptions(
          root: app,
          dirs: const ['lib', 'web'],
          printDiagnostics: false,
          useCache: useCache,
          styles: loadStyleOptions(app.path, configurations: configurations),
        )).build();

    test('each configuration, then back: outputs, maps and their removal; no-op builds', () {
      final base = build([]);
      expect(base.errors, 0);
      final baseCode = read('lib/a.ngx.dart');
      final baseCss = read('web/styles.css');
      expect(baseCss, endsWith('body {\n  color: #ff0000;\n}\n'));
      expect(baseCode, contains(r"styles: ['.a[_ngcontent-%COMP%] {\n  color: #ff0000;\n}', 'p[_ngcontent-%COMP%] { color: #ff0000 }']"));

      final production = build(['production']);
      expect(production.errors, 0);
      expect(read('lib/a.ngx.dart'), contains(r"styles: ['.a[_ngcontent-%COMP%]{color:red}', 'p[_ngcontent-%COMP%]{color:red}']"));
      expect(read('web/styles.css'), endsWith(' Compiled by ngx from styles.scss. */\nbody{color:red}\n'));
      expect(exists('web/styles.css.map'), isFalse);

      final development = build(['development']);
      expect(development.errors, 0);
      final code = read('lib/a.ngx.dart');
      final inline = RegExp(r'sourceMappingURL=data:application/json;base64,([A-Za-z0-9+/=]+)').allMatches(code).toList();
      expect(inline, hasLength(2));
      final componentMap = jsonDecode(utf8.decode(base64.decode(inline[0][1]!))) as Map<String, Object?>;
      expect(componentMap['sources'], ['lib/a.scss', 'lib/_colors.scss']);
      final inlineMap = jsonDecode(utf8.decode(base64.decode(inline[1][1]!))) as Map<String, Object?>;
      expect(inlineMap['sources'], ['lib/a.dart?class=AComponent&order=0']);
      expect(code, isNot(contains(app.path)), reason: 'no absolute paths in generated code');
      expect(read('web/styles.css'), endsWith(' Compiled by ngx from styles.scss. */\n/* web/styles.scss */\n'
          '/*! License */\nbody {\n  color: #ff0000;\n}\n/*# sourceMappingURL=styles.css.map */\n'));
      final map = jsonDecode(read('web/styles.css.map')) as Map<String, Object?>;
      expect(map['sources'], ['web/styles.scss', 'lib/_colors.scss']);
      // One line down for the generated marker, one for the file comment.
      expect((map['mappings']! as String).startsWith(';;'), isTrue);
      expect(read('web/styles.css.map'), isNot(contains(app.path)));

      // A no-op build in a new builder writes nothing and keeps the map.
      final noop = build(['development']);
      expect(noop.writtenPaths, isEmpty);
      expect(noop.recompiledPaths, isEmpty);
      expect(noop.compiledStylesheets, isEmpty);
      // An edited map is rewritten.
      File('${app.path}/web/styles.css.map').writeAsStringSync('{}');
      expect(build(['development']).writtenPaths, [joinPath(app.path, 'web/styles.css.map')]);

      // Back to no configuration: the outputs of the first build, the map removed.
      final again = build([]);
      expect(again.deletedPaths, [joinPath(app.path, 'web/styles.css.map')]);
      expect(read('lib/a.ngx.dart'), baseCode);
      expect(read('web/styles.css'), baseCss);
    });

    test('hidden source maps: the map file without the comment; no component maps', () {
      File('${app.path}/ngx.json').writeAsStringSync(jsonEncode({
        'sourceMap': {'styles': true, 'hidden': true},
      }));
      expect(build([]).errors, 0);
      expect(read('web/styles.css'), isNot(contains('sourceMappingURL')));
      expect(exists('web/styles.css.map'), isTrue);
      expect(read('lib/a.ngx.dart'), isNot(contains('sourceMappingURL')));
    });

    test('a deleted global stylesheet removes its CSS and map', () {
      build(['development']);
      File('${app.path}/web/styles.scss').deleteSync();
      final stats = build(['development']);
      expect(stats.deletedPaths.toSet(),
          {joinPath(app.path, 'web/styles.css'), joinPath(app.path, 'web/styles.css.map')});
    });

    test('ngx clean removes the generated CSS and its map', () async {
      build(['development']);
      expect(exists('web/styles.css.map'), isTrue);
      // Not the package's: left alone.
      File('${app.path}/.dart_tool/other/x.ngx.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync('// GENERATED CODE - DO NOT MODIFY BY HAND.\n');
      final r = await Process.run(Platform.resolvedExecutable, ['run', 'bin/ngx.dart', 'clean', '--root', app.path]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect(exists('web/styles.css'), isFalse);
      expect(exists('web/styles.css.map'), isFalse);
      expect(exists('lib/a.ngx.dart'), isFalse);
      expect(exists('.dart_tool/other/x.ngx.dart'), isTrue);

      // The command line: -c and the --[no-]source-map / --[no-]optimization flags.
      final dev = await Process.run(Platform.resolvedExecutable,
          ['run', 'bin/ngx.dart', 'build', '--root', app.path, '-c', 'development', '--optimization', '--no-cache']);
      expect(dev.exitCode, 0, reason: '${dev.stderr}');
      // `--optimization` also removes the legal comments of global stylesheets (removeSpecialComments).
      expect(read('web/styles.css'), endsWith('*/\nbody{color:red}\n/*# sourceMappingURL=styles.css.map */\n'));
      final unknown = await Process.run(
          Platform.resolvedExecutable, ['run', 'bin/ngx.dart', 'build', '--root', app.path, '--configuration=staging']);
      expect(unknown.exitCode, 64);
      expect(unknown.stderr, contains('Unknown configuration "staging"'));
    }, timeout: const Timeout(Duration(minutes: 3)));
  });
}
