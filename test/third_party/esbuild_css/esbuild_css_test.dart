import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/third_party/esbuild_css/log.dart';
import 'package:ngx_next/src/third_party/esbuild_css/minify.dart';
import 'package:ngx_next/src/third_party/esbuild_css/parser.dart';
import 'package:ngx_next/src/third_party/esbuild_css/printer.dart';
import 'package:ngx_next/src/third_party/esbuild_css/source_map.dart';
import 'package:test/test.dart';

const _fixtures = 'test/third_party/esbuild_css/fixtures';

List<Map<String, Object?>> _load(String name) =>
    (jsonDecode(File('$_fixtures/$name').readAsStringSync()) as List<Object?>)
        .cast<Map<String, Object?>>();

/// Prints [css] like esbuild's `css_parser_test.go` harness.
String _print(String css, {required bool mangle, required bool minify}) {
  final ast = parseCss(Log(), css,
      ParserOptions(minifySyntax: mangle, minifyWhitespace: minify));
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
    // lowering, prefixing and CSS modules are not ported.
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
