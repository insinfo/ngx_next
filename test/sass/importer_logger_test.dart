// Importers (filesystem, load paths, `package:` through a resolver, custom
// in-memory importers), loadedUrls, and warnings/deprecations through a
// Logger, for the Dart Sass port.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/sass/sass.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

class RecordingLogger implements Logger {
  final warnings = <({String message, bool deprecation, FileSpan? span})>[];
  final debugs = <String>[];

  @override
  void warn(String message,
          {FileSpan? span, Trace? trace, bool deprecation = false}) =>
      warnings.add((message: message, deprecation: deprecation, span: span));

  @override
  void debug(String message, SourceSpan span) => debugs.add(message);
}

class MemoryImporter extends Importer {
  final Map<String, String> files;
  MemoryImporter(this.files);

  @override
  Uri? canonicalize(Uri url) {
    if (url.scheme != 'memory') return null;
    for (var path in [url.path, '${url.path}.scss']) {
      if (files.containsKey(path)) return Uri(scheme: 'memory', path: path);
    }
    return null;
  }

  @override
  ImporterResult? load(Uri url) => ImporterResult(files[url.path]!,
      syntax: url.path.endsWith('.sass') ? Syntax.sass : Syntax.scss);
}

void main() {
  late Directory tmp;
  late String root;

  void write(String path, String contents) {
    var file = File(p.join(root, path));
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(contents);
  }

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ngx_sass_test_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('filesystem importer', () {
    test('resolves partials, index files, plain CSS and load paths', () {
      write('src/_partial.scss', r'$c: red; .partial { color: $c; }');
      write('src/dir/_index.scss', '.index { a: b }');
      write('src/plain.css', '.plain { x: y }');
      write('src/indented.sass', '.indented\n  k: v\n');
      write('lib/_shared.scss', r'@mixin shared { shared: yes; }');
      write('src/main.scss', '''
@use "partial";
@use "dir";
@use "plain";
@use "indented";
@use "shared";
@import "url-import.css";
.main { @include shared.shared; c: partial.\$c; }
''');
      var result = compileToResult(p.join(root, 'src/main.scss'),
          loadPaths: [p.join(root, 'lib')], logger: Logger.quiet);
      expect(result.css, '''
@import "url-import.css";
.partial {
  color: red;
}

.index {
  a: b;
}

.plain {
  x: y;
}

.indented {
  k: v;
}

.main {
  shared: yes;
  c: red;
}''');
      expect(
          result.loadedUrls.map((url) => p.relative(p.fromUri(url), from: root)),
          unorderedEquals([
            'src/main.scss',
            'src/_partial.scss',
            p.join('src', 'dir', '_index.scss'),
            'src/plain.css',
            'src/indented.sass',
            'lib/_shared.scss',
          ].map(p.normalize)));
    });

    test('ambiguous imports are errors', () {
      write('_a.scss', '');
      write('a.scss', '');
      write('main.scss', '@use "a";');
      expect(
          () => compileToResult(p.join(root, 'main.scss')),
          throwsA(isA<SassException>().having((e) => e.message, 'message',
              contains("It's not clear which file to import"))));
    });

    test('missing files are reported with the loading span', () {
      write('main.scss', '\n@use "missing";');
      expect(
          () => compileToResult(p.join(root, 'main.scss')),
          throwsA(isA<SassException>()
              .having((e) => e.message, 'message',
                  "Can't find stylesheet to import.")
              .having((e) => e.span.start.line, 'line', 1)
              .having((e) => e.span.sourceUrl, 'url',
                  p.toUri(p.join(root, 'main.scss')))));
    });

    test('FilesystemImporter as an explicit importer', () {
      write('styles/_theme.scss', r'$x: 1px;');
      var result = compileStringToResult(r'@use "theme"; a { b: theme.$x }',
          importers: [FilesystemImporter(p.join(root, 'styles'))]);
      expect(result.css, 'a {\n  b: 1px;\n}');
      expect(result.loadedUrls,
          [p.toUri(p.join(root, 'styles', '_theme.scss'))]);
    });
  });

  group('package: URLs', () {
    late Uri? Function(Uri) resolver;
    setUp(() {
      write('packages/ui/lib/_buttons.scss', '.btn { a: b }');
      write('packages/ui/lib/theme/_index.scss', r'$primary: teal;');
      resolver = (Uri url) {
        var segments = url.pathSegments;
        if (segments.first != 'ui') return null;
        return p.toUri(p.joinAll(
            [root, 'packages', 'ui', 'lib', ...segments.skip(1)]));
      };
    });

    test('through the packageResolver option', () {
      var result = compileStringToResult(
          '@use "package:ui/buttons"; @use "package:ui/theme"; '
          r'a { c: theme.$primary }',
          packageResolver: resolver);
      expect(result.css, '.btn {\n  a: b;\n}\n\na {\n  c: teal;\n}');
      expect(result.loadedUrls, hasLength(2));
    });

    test('through a PackageImporter', () {
      var result = compileStringToResult('@use "package:ui/buttons";',
          importers: [PackageImporter(resolver)]);
      expect(result.css, '.btn {\n  a: b;\n}');
    });

    test('unknown packages are errors', () {
      expect(
          () => compileStringToResult('@use "package:nope/x";',
              packageResolver: resolver),
          throwsA(isA<SassException>().having(
              (e) => e.message, 'message', 'Unknown package.')));
    });
  });

  group('custom importer', () {
    var importer = MemoryImporter({
      'vars.scss': r'$size: 3px;',
      'mixins.sass': '=big\n  font-size: 2em\n',
    });

    test('loads stylesheets and records loadedUrls', () {
      var result = compileStringToResult('''
@use "memory:vars";
@use "memory:mixins.sass";
a { s: vars.\$size; @include mixins.big; }
''', importers: [importer], url: Uri.parse('memory:entry.scss'));
      expect(result.css, 'a {\n  s: 3px;\n  font-size: 2em;\n}');
      expect(
          result.loadedUrls,
          unorderedEquals([
            Uri.parse('memory:entry.scss'),
            Uri.parse('memory:vars.scss'),
            Uri.parse('memory:mixins.sass'),
          ]));
    });

    test('relative loads go through the importer of the stylesheet', () {
      var nested = MemoryImporter({
        'a/main.scss': '@use "b";',
        'a/b.scss': '.b { c: d }',
      });
      var result = compileStringToResult('@use "memory:a/main.scss";',
          importers: [nested]);
      expect(result.css, '.b {\n  c: d;\n}');
    });

    test('importer errors are reported', () {
      expect(
          () => compileStringToResult('@use "memory:nothing";',
              importers: [importer]),
          throwsA(isA<SassException>()));
    });
  });

  group('logger', () {
    test('@warn and @debug', () {
      var logger = RecordingLogger();
      compileStringToResult('a { @warn "careful #{1+1}"; @debug 3px * 2; }',
          logger: logger);
      expect(logger.warnings.single.message, 'careful 2');
      expect(logger.warnings.single.deprecation, isFalse);
      expect(logger.debugs, ['6px']);
    });

    test('deprecation warnings, silencing and fatal deprecations', () {
      write('_old.scss', '.old { a: b }');
      var source = '@import "old";';
      var logger = RecordingLogger();
      var result = compileStringToResult(source,
          logger: logger, importers: [FilesystemImporter(root)]);
      expect(result.css, '.old {\n  a: b;\n}');
      expect(logger.warnings.single.deprecation, isTrue);
      expect(logger.warnings.single.message,
          contains('Sass @import rules are deprecated'));
      expect(logger.warnings.single.span!.text, '"old"');

      var silenced = RecordingLogger();
      compileStringToResult(source,
          logger: silenced,
          importers: [FilesystemImporter(root)],
          silenceDeprecations: [Deprecation.import]);
      expect(silenced.warnings, isEmpty);

      expect(
          () => compileStringToResult(source,
              logger: Logger.quiet,
              importers: [FilesystemImporter(root)],
              fatalDeprecations: [Deprecation.import]),
          throwsA(isA<SassException>().having((e) => e.message, 'message',
              contains('Sass @import rules are deprecated'))));
    });

    test('Deprecation metadata uses Version', () {
      expect(Deprecation.import.deprecatedIn, Version(1, 80, 0));
      expect(Deprecation.forVersion(Version(1, 80, 0)),
          contains(Deprecation.import));
      expect(Deprecation.fromId('global-builtin'), Deprecation.globalBuiltin);
    });

    test('repeated deprecations are limited unless verbose', () {
      var source = [for (var i = 0; i < 8; i++) '.a$i { b: lighten(red, 10%) }']
          .join('\n');
      var limited = RecordingLogger();
      compileStringToResult(source, logger: limited);
      var verbose = RecordingLogger();
      compileStringToResult(source, logger: verbose, verbose: true);
      // Each lighten() call emits a global-builtin and a color-functions
      // deprecation; without verbose each kind is capped at 5 repetitions
      // and a summary warning is added.
      expect(verbose.warnings, hasLength(16));
      expect(limited.warnings.length, lessThan(verbose.warnings.length));
    });

    test('quietDeps silences warnings from load-path dependencies', () {
      write('deps/_dep.scss', '.dep { @warn "from dep"; c: lighten(red, 1%) }');
      write('main.scss', '@use "dep"; .main { @warn "from main"; }');
      var loud = RecordingLogger();
      compileToResult(p.join(root, 'main.scss'),
          loadPaths: [p.join(root, 'deps')], logger: loud);
      var quiet = RecordingLogger();
      compileToResult(p.join(root, 'main.scss'),
          loadPaths: [p.join(root, 'deps')], logger: quiet, quietDeps: true);
      expect(loud.warnings.map((w) => w.message), contains('from dep'));
      expect(loud.warnings.where((w) => w.deprecation), isNotEmpty);
      // @warn is always shown; deprecations from dependencies are not.
      expect(quiet.warnings.where((w) => w.deprecation), isEmpty);
      expect(quiet.warnings.map((w) => w.message),
          containsAll(['from dep', 'from main']));
    });
  });
}
