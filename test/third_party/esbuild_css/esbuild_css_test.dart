import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/compiler/styles/browser_targets.dart';
import 'package:ngx_next/src/third_party/esbuild_css/log.dart';
import 'package:ngx_next/src/third_party/esbuild_css/minify.dart';
import 'package:ngx_next/src/third_party/esbuild_css/parser.dart';
import 'package:ngx_next/src/third_party/esbuild_css/printer.dart';
import 'package:ngx_next/src/third_party/esbuild_css/source_map.dart';
import 'package:ngx_next/src/third_party/path/path.dart' as p;
import 'package:test/test.dart';

const _fixtures = 'test/third_party/esbuild_css/fixtures';

List<Map<String, Object?>> _load(String name) =>
    (jsonDecode(File('$_fixtures/$name').readAsStringSync()) as List<Object?>)
        .cast<Map<String, Object?>>();

/// Prints [css] like esbuild's `css_parser_test.go` harness.
String _print(String css,
    {required bool mangle,
    required bool minify,
    int unsupportedFeatures = 0,
    Map<int, int> prefixes = const {}}) {
  final ast = parseCss(
      Log(),
      css,
      ParserOptions(
          minifySyntax: mangle,
          minifyWhitespace: minify,
          unsupportedFeatures: unsupportedFeatures,
          prefixes: prefixes));
  final printer = CssPrinter(PrinterOptions(
      minifyWhitespace: minify,
      asciiOnly: false,
      legalComments: LegalComments.inline));
  printer.printAst(ast.rules, ast.importRecords, ast.symbols);
  return printer.css;
}

/// A structural comparison: both stylesheets parse to the same rules once
/// pretty-printed without syntax mangling (whitespace and comments aside).
String _structure(String css) => _print(css, mangle: false, minify: false);

void main() {
  group('esbuild css_parser_test.go expectations', () {
    // Extracted from esbuild v0.28.2 `internal/css_parser/css_parser_test.go`
    // (MIT): every expectPrinted/Mangle/Minify/MangleMinify case. Cases for
    // CSS modules are not ported.
    for (final c in _load('css_parser_test_cases.json')) {
      final kind = c['kind']! as String;
      final input = c['input']! as String;
      test('${c['test']} $kind ${jsonEncode(input)}', () {
        final mangle = kind.contains('Mangle');
        final minify = kind.endsWith('Minify');
        expect(_print(input, mangle: mangle, minify: minify), c['expected']);
      });
    }
  });

  group('esbuild css_parser_test.go expectations for older browsers', () {
    // Its expectPrintedLower* and expectPrintedWithAllPrefixes cases.
    final everyPrefix = CssTargets({for (final engine in CssEngine.values) engine: (0, 0, 0)}).prefixes;
    for (final c in _load('css_parser_test_lower_cases.json')) {
      final kind = c['kind']! as String;
      final input = c['input']! as String;
      test('${c['test']} $kind ${c['features'] ?? ''} ${jsonEncode(input)}', () {
        final prefixed = kind == 'expectPrintedWithAllPrefixes';
        expect(
            _print(input,
                mangle: kind.endsWith('Mangle'),
                minify: kind.endsWith('Minify'),
                unsupportedFeatures: prefixed
                    ? 0
                    : c['features'] == 'nesting'
                        ? CssFeature.nesting
                        : CssFeature.all,
                prefixes: prefixed ? everyPrefix : const {}),
            c['expected']);
      });
    }
  });

  group('minifyCss matches esbuild 0.28.2 --target', () {
    // Random stylesheets, with `--sourcemap=external`, and `--minify` (`min`).
    final targets = {
      'ng22': browserTargets(const ['chrome 119', 'edge 119', 'firefox 119', 'safari 17.1', 'ios_saf 17.1']),
      'mid': browserTargets(const ['chrome 88', 'firefox 80', 'safari 14', 'ios_saf 14']),
      'old': browserTargets(const ['chrome 1', 'edge 12', 'firefox 1', 'ie 8', 'ios_saf 3', 'opera 10', 'safari 1']),
    };
    for (final c in _load('lower_goldens.json')) {
      final input = c['input']! as String;
      targets.forEach((name, targets) {
        for (final mode in ['plain', 'min']) {
          test('${c['name']} $name $mode', () {
            final expected = c['$name.$mode']! as Map;
            final minify = mode == 'min';
            final result = minifyCss(
                input,
                CssMinifyOptions(
                    minifySyntax: minify,
                    minifyWhitespace: minify,
                    targets: targets,
                    sourceMap: true,
                    fileComment: 'in/${c['name']}.css'));
            expect(result.css.trimRight(), expected['css']);
            expect(result.mappings, expected['mappings']);
            expect(result.names, expected['names']);
          });
        }
        test('${c['name']} $name is found by LoweringFilter', () {
          String print(CssTargets? targets) => minifyCss(
                  input, CssMinifyOptions(minifySyntax: false, minifyWhitespace: false, targets: targets))
              .css;
          if (print(targets) != print(null)) expect(LoweringFilter(targets).matches(input), isTrue);
        });
      });
    }
  });

  group('bundleCss matches esbuild 0.28.2 --bundle', () {
    // Random import graphs, bundled by esbuild 0.28.2 with
    // `--sourcemap=external --legal-comments=eof`, and `--minify` (`min`).
    // The mappings are left out of the cases with media conditions: esbuild
    // maps them to offsets of the wrong file (see `importConditionsLoc`).
    for (final c in _load('bundle_goldens.json')) {
      for (final mode in ['plain', 'min']) {
        test('${c['name']} $mode', () {
          final contents = (c['files']! as Map).cast<String, String>();
          final expected = c[mode]! as Map;
          final files = <String, CssFile>{};
          CssFile load(String path) => files[path] ??= CssFile(
                contents[path]!,
                comment: path,
                packagePath: path.startsWith('node_modules/') ? path.substring('node_modules/'.length) : '',
                resolveImport: (url, start, end) =>
                    url.contains('//') ? null : load(p.posix.normalize(p.posix.join(p.posix.dirname(path), url))),
              );
          final minify = mode == 'min';
          final bundle = bundleCss(
              load('a.css'), CssBundleOptions(minifySyntax: minify, minifyWhitespace: minify, sourceMap: true));
          expect(bundle.css, expected['css']);
          if (!expected.containsKey('mappings')) return;
          expect(bundle.mappings, expected['mappings']);
          expect(bundle.names, expected['names']);
          expect([
            for (final (file, _) in bundle.sources) files.keys.firstWhere((path) => identical(files[path], file)),
          ], expected['sources']);
        });
      }
    }
  });

  group('minifyCss matches esbuild 0.28.2 --bundle --minify', () {
    // Generated with esbuild 0.28.2 (`buildSync` with bundle, minify,
    // target esnext, external `*`): see benchmark/README.md.
    for (final c in _load('minify_goldens.json')) {
      final input = c['input']! as String;
      test(c['name'], () {
        final result = minifyCss(input);
        expect(result.css, c['expected']);

        // Minifying is idempotent.
        expect(minifyCss(result.css).css, result.css);
      });
    }
  });

  group('whitespace-only minification keeps the structure', () {
    for (final c in _load('minify_goldens.json')) {
      final input = c['input']! as String;
      test(c['name'], () {
        final minified = minifyCss(
                input,
                const CssMinifyOptions(
                    minifySyntax: false, legalComments: LegalComments.inline))
            .css;
        expect(_structure(minified), _structure(input));
      });
    }
  });

  group('legal comments', () {
    const css = '/*! first */ a { color: red } /*! first */ /* plain */';

    test('end of file (component styles)', () {
      expect(minifyCss(css).css, 'a{color:red}\n/*! first */\n');
    });

    test('inline (global styles without removeSpecialComments)', () {
      expect(
          minifyCss(css,
                  const CssMinifyOptions(legalComments: LegalComments.inline))
              .css,
          // The top-level duplicate remover drops the first copy.
          'a{color:red}/*! first */\n');
    });

    test('none', () {
      expect(
          minifyCss(css,
                  const CssMinifyOptions(legalComments: LegalComments.none))
              .css,
          'a{color:red}\n');
    });

    test('third-party stylesheets get a bundled license block', () {
      expect(
          minifyCss(
                  '/*! Bootstrap v5 */ a { color: red }',
                  const CssMinifyOptions(
                      isThirdParty: true,
                      sourcePath: 'bootstrap/dist/css/bootstrap.css'))
              .css,
          'a{color:red}\n'
          '/*! Bundled license information:\n'
          '\n'
          'bootstrap/dist/css/bootstrap.css:\n'
          '  (*! Bootstrap v5 *)\n'
          '*/\n');
    });
  });

  group('source maps', () {
    List<Mapping> decode(String mappings) => InputSourceMap.parse(jsonEncode({
          'version': 3,
          'sources': ['in.css'],
          'names': <String>[],
          'mappings': mappings,
        }))!
            .mappings;

    test('map minified output back to the input', () {
      const input = '.a {\n  color: red;\n}\n\n.b .c {\n  opacity: 0.50;\n}\n';
      final result = minifyCss(input, const CssMinifyOptions(sourceMap: true));
      expect(result.css, '.a{color:red}.b .c{opacity:.5}\n');
      final mappings = decode(result.mappings!);

      (int, int)? at(String needle, [int from = 0]) {
        final column = result.css.indexOf(needle, from);
        final m = mappings.lastWhere((m) => m.generatedColumn <= column);
        return (m.originalLine, m.originalColumn);
      }

      expect(at('.a'), (0, 0));
      expect(at('color'), (1, 2));
      expect(at('.b'), (4, 0));
      expect(at('.c'), (4, 3));
      expect(at('opacity'), (5, 2));
      expect(at('.5'), (5, 11));
    });

    test('compose with an input source map', () {
      // The input is "a{color:red}" generated from line 7 of "src.scss".
      final input = InputSourceMap.parse(jsonEncode({
        'version': 3,
        'sources': ['src.scss'],
        'sourcesContent': ['...'],
        'names': <String>[],
        'mappings': 'AAMA,EACE',
      }))!;
      final result = minifyCss('a {\n  color: red;\n}\n',
          CssMinifyOptions(sourceMap: true, inputSourceMap: input));
      final mappings = decode(result.mappings!);
      expect(mappings.first.originalLine, 6);
    });

    test('generated columns count UTF-16 code units', () {
      final result = minifyCss(
          'a::before { content: "\u{1F600}" }\nb { color: red }',
          const CssMinifyOptions(sourceMap: true, asciiOnly: false));
      final mappings = decode(result.mappings!);
      final b = result.css.indexOf('b{');
      expect(mappings.any((m) => m.generatedColumn == b && m.originalLine == 1),
          isTrue);
    });

    // Expectations of esbuild 0.28.2 (`buildSync` with bundle, external
    // `*`, `sourcemap: 'external'`, sourcefile `x.css`).
    const prefixed = '@charset "utf-8";\n@import "a.css";\n@layer x;\na { color: red }\n';
    test('not minified: the bundler file comment; mappings shifted past the prefix', () {
      final dev = minifyCss(
          prefixed,
          const CssMinifyOptions(
              minifySyntax: false, minifyWhitespace: false, sourceMap: true, fileComment: 'x.css'));
      expect(dev.css, '@charset "UTF-8";\n@import "a.css";\n\n/* x.css */\n@layer x;\na {\n  color: red;\n}\n');
      expect(dev.mappings, ';;;;AAEA;AACA;AAAI,SAAO;AAAI;');
      final legal = minifyCss(
          '/*! L */\n.a {\n  color: #ff0000;\n}\n\n.b .c { margin: 0 0 0 0 }\n',
          const CssMinifyOptions(
              minifySyntax: false, minifyWhitespace: false, sourceMap: true, fileComment: 'x.css'));
      expect(legal.css, '/* x.css */\n.a {\n  color: #ff0000;\n}\n.b .c {\n  margin: 0 0 0 0;\n}\n/*! L */\n');
      expect(legal.mappings, ';AACA,CAAC;AACC,SAAO;AACT;AAEA,CAAC,EAAE,CAAC;AAAI,UAAQ,EAAE,EAAE,EAAE;AAAE;');
      final empty = minifyCss(
          '', const CssMinifyOptions(minifySyntax: false, minifyWhitespace: false, sourceMap: true, fileComment: 'x.css'));
      expect((empty.css, empty.mappings), ('/* x.css */\n', ''));
    });

    test('minified: mappings shifted by the columns of the prefix', () {
      final min = minifyCss(prefixed, const CssMinifyOptions(sourceMap: true, fileComment: 'x.css'));
      expect(min.css, '@charset "UTF-8";@import"a.css";@layer x;a{color:red}\n');
      expect(min.mappings, 'gCAEA,SACA,EAAI,MAAO,GAAI');
    });

    test('the sourceMappingURL comment loads an input map', () {
      String? requested;
      final result = minifyCss(
          'a {\n  color: red;\n}\n/*# sourceMappingURL=a.css.map */\n',
          CssMinifyOptions(
              sourceMap: true,
              loadSourceMap: (url) {
                requested = url;
                return InputSourceMap.parse(jsonEncode({
                  'version': 3,
                  'sources': ['a.scss'],
                  'names': <String>[],
                  'mappings': 'AAAA;EAAE',
                }));
              }));
      expect(requested, 'a.css.map');
      expect(result.inputSourceMap!.sources, ['a.scss']);
      expect(result.css, 'a{color:red}\n');
    });

    test('sourceMapJson', () {
      expect(
          sourceMapJson(
              sources: ['a.scss'],
              sourcesContent: ['x'],
              mappings: 'AAAA',
              ignoreList: [0]),
          '{\n  "version": 3,\n  "sources": ["a.scss"],\n'
          '  "sourcesContent": ["x"],\n  "mappings": "AAAA",\n'
          '  "names": [],\n  "x_google_ignoreList": [0]\n}\n');
    });
  });
}
