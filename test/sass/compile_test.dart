// Tests for the Dart Sass port (lib/src/third_party/sass) through the
// compiler-side facade: syntaxes, modules, @extend, built-in modules,
// output styles, charset and source maps. The exhaustive conformance check
// is tool/sass_spec.dart (needs a sass-spec checkout).
@TestOn('vm')
library;

import 'package:ngx_next/src/sass/sass.dart';
import 'package:test/test.dart';

String css(String source, {Syntax syntax = Syntax.scss, Importer? importer}) =>
    compileStringToResult(source,
            syntax: syntax, importer: importer, logger: Logger.quiet)
        .css;

/// An importer that serves stylesheets from a map of `memory:` URLs.
class MemoryImporter extends Importer {
  final Map<String, String> files;
  final loads = <Uri>[];
  MemoryImporter(this.files);

  @override
  Uri? canonicalize(Uri url) {
    if (url.scheme != 'memory' && url.scheme != '') return null;
    var path = url.path;
    for (var candidate in [
      path,
      '$path.scss',
      '_$path.scss',
      if (path.contains('/'))
        path.replaceFirstMapped(RegExp(r'([^/]+)$'), (m) => '_${m[1]}.scss'),
    ]) {
      if (files.containsKey(candidate)) return Uri.parse('memory:$candidate');
    }
    return null;
  }

  @override
  ImporterResult? load(Uri url) {
    loads.add(url);
    var contents = files[url.path];
    if (contents == null) return null;
    return ImporterResult(contents,
        syntax: url.path.endsWith('.sass') ? Syntax.sass : Syntax.scss);
  }
}

void main() {
  group('syntaxes', () {
    test('SCSS with nesting, variables, mixins and control flow', () {
      expect(css(r'''
$sizes: (s: 1px, m: 2px);
@mixin pad($v) { padding: $v; }
.a {
  @each $name, $size in $sizes {
    &-#{$name} { @include pad($size * 2); }
  }
  @if 1 + 1 == 2 { b: yes; } @else { b: no; }
  @for $i from 1 through 2 { .i#{$i} { w: $i * 10%; } }
}
'''), '''
.a-s {
  padding: 2px;
}
.a-m {
  padding: 4px;
}
.a {
  b: yes;
}
.a .i1 {
  w: 10%;
}
.a .i2 {
  w: 20%;
}'''
          .trimLeft());
    });

    test('indented syntax', () {
      expect(
          css('''
=m(\$x)
  color: \$x
.a
  +m(red)
  .b
    c: d
''', syntax: Syntax.sass),
          '.a {\n  color: red;\n}\n.a .b {\n  c: d;\n}');
    });

    test('plain CSS accepts CSS and rejects Sass features', () {
      expect(css('a { b: c; --x: { y } }', syntax: Syntax.css),
          'a {\n  b: c;\n  --x: { y } ;\n}');
      expect(
          () => css(r'$x: 1; a { b: $x }', syntax: Syntax.css),
          throwsA(isA<SassFormatException>().having((e) => e.message,
              'message', contains('Sass variables aren\'t allowed'))));
    });

    test('comments and @charset/BOM handling', () {
      expect(css('/* loud */ // silent\na { b: c }'), '/* loud */\na {\n  b: c;\n}');
      var nonAscii = 'a { content: "é" }';
      expect(compileStringToResult(nonAscii).css, startsWith('@charset "UTF-8";\n'));
      expect(compileStringToResult(nonAscii, style: OutputStyle.compressed).css,
          startsWith('﻿'));
      expect(compileStringToResult(nonAscii, charset: false).css,
          startsWith('a {'));
    });
  });

  group('output styles', () {
    test('compressed', () {
      var result = compileStringToResult(
          '.a { color: #ff0000; margin: 0px 1px; } .b { x: 1.50; } @media (min-width: 1px) { .c { d: e } }',
          style: OutputStyle.compressed);
      expect(result.css, '.a{color:red;margin:0px 1px}.b{x:1.5}'
          '@media(min-width: 1px){.c{d:e}}');
    });

    test('expanded is the default', () {
      expect(css('a{b:c}'), 'a {\n  b: c;\n}');
    });
  });

  group('module system', () {
    var importer = MemoryImporter({
      '_config.scss': r'''
$primary: blue !default;
$radius: 2px !default;
@function double($x) { @return $x * 2; }
@mixin box { border-radius: $radius; }
''',
      '_lib.scss': r'''
@forward "config" show $primary, double, box;
@forward "extra" as extra-*;
''',
      '_extra.scss': r'$value: 42; @mixin note { content: "extra"; }',
      '_with_css.scss': '.from-module { a: b }',
    });

    test('@use with configuration and namespaces', () {
      expect(
          css(r'''
@use "config" with ($primary: red, $radius: 5px);
.a { color: config.$primary; w: config.double(3px); @include config.box; }
''', importer: importer),
          '.a {\n  color: red;\n  w: 6px;\n  border-radius: 5px;\n}');
    });

    test('@forward with show and prefix', () {
      expect(
          css(r'''
@use "lib";
.a { c: lib.$primary; v: lib.$extra-value; @include lib.extra-note; }
''', importer: importer),
          '.a {\n  c: blue;\n  v: 42;\n  content: "extra";\n}');
      expect(
          () => css(r'@use "lib"; a { b: lib.$radius }', importer: importer),
          throwsA(isA<SassException>()
              .having((e) => e.message, 'message', 'Undefined variable.')));
    });

    test('@use emits CSS once and sass:meta.load-css nests it', () {
      expect(
          css(r'''
@use "sass:meta";
@use "with_css";
.wrap { @include meta.load-css("with_css"); }
''', importer: importer),
          '.from-module {\n  a: b;\n}\n\n.wrap .from-module {\n  a: b;\n}');
    });

    test('a module configured twice is an error', () {
      expect(
          () => css(r'''
@use "config";
@use "config" as c2 with ($primary: red);
''', importer: importer),
          throwsA(isA<SassException>()));
    });
  });

  group('@extend', () {
    test('extends selectors and placeholders', () {
      expect(
          css('''
%message { border: 1px; }
.success { @extend %message; color: green; }
.error { @extend .base; }
.base:hover { x: y; }
'''),
          '.success {\n  border: 1px;\n}\n\n.success {\n  color: green;\n}\n\n'
          '.base:hover, .error:hover {\n  x: y;\n}');
    });

    test('extending across media queries is an error', () {
      expect(
          () => css('.a { x: y } @media screen { .b { @extend .a; } }'),
          throwsA(isA<SassException>().having((e) => e.message, 'message',
              contains('@extend'))));
    });

    test('missing extend target is an error unless !optional', () {
      expect(() => css('.a { @extend .missing; }'),
          throwsA(isA<SassException>()));
      expect(css('.a { @extend .missing !optional; x: y }'),
          '.a {\n  x: y;\n}');
    });
  });

  group('built-in modules', () {
    test('sass:math', () {
      expect(
          css(r'''
@use "sass:math";
a {
  div: math.div(10px, 4);
  round: math.round(2.5);
  clamp: math.clamp(0, 12, 10);
  pi: math.$pi;
  unit: math.unit(3em);
  pow: math.pow(2, 10);
  calc: calc(100% - 10px);
}
'''),
          'a {\n  div: 2.5px;\n  round: 3;\n  clamp: 10;\n'
          '  pi: 3.1415926536;\n  unit: "em";\n  pow: 1024;\n'
          '  calc: calc(100% - 10px);\n}');
    });

    test('sass:string, sass:list and sass:map', () {
      expect(
          css(r'''
@use "sass:string";
@use "sass:list";
@use "sass:map";
$m: (a: 1, b: (c: 2));
a {
  s: string.to-upper-case(string.slice("hello", 2, 4));
  i: string.index("abc", "c");
  l: list.nth(1px 2px 3px, -1);
  j: list.join((1, 2), (3,), $separator: space);
  g: map.get($m, b, c);
  k: map.keys(map.deep-merge($m, (b: (d: 3))));
  h: map.has-key($m, z);
}
'''),
          'a {\n  s: "ELL";\n  i: 3;\n  l: 3px;\n  j: 1 2 3;\n  g: 2;\n'
          '  k: a, b;\n  h: false;\n}');
    });

    test('sass:selector and sass:meta', () {
      expect(
          css(r'''
@use "sass:selector";
@use "sass:meta";
@function f($x) { @return $x + 1; }
a {
  n: selector.nest(".a", "&:hover");
  u: selector.unify("a", ".b");
  t: meta.type-of(1px);
  c: meta.call(meta.get-function("f"), 1);
  e: meta.function-exists("f");
  i: meta.inspect((a: 1));
}
'''),
          'a {\n  n: .a:hover;\n  u: a.b;\n  t: number;\n  c: 2;\n  e: true;\n'
          '  i: (a: 1);\n}');
    });

    test('sass:color with legacy and modern color spaces', () {
      expect(
          css(r'''
@use "sass:color";
a {
  adjust: color.adjust(#336699, $lightness: 10%);
  scale: color.scale(red, $lightness: -50%);
  mix: color.mix(red, blue);
  oklch: color.to-space(#ff8800, oklch);
  analogous: color.to-space(lch(50% none none), lab);
  channel: color.channel(hsl(120deg 50% 50%), "hue");
  gamut: color.to-gamut(oklch(90% 0.4 30deg), $space: srgb, $method: clip);
  in-gamut: color.is-in-gamut(color(display-p3 1 0 0), $space: srgb);
  lab: lab(50% 10 20);
}
'''),
          'a {\n'
          '  adjust: rgb(25%, 50%, 75%);\n'
          '  scale: rgb(50%, 0%, 0%);\n'
          '  mix: rgb(50%, 0%, 50%);\n'
          '  oklch: oklch(74.4202472464% 0.1811707894 56.4584548228deg);\n'
          '  analogous: lab(50% none none);\n'
          '  channel: 120deg;\n'
          '  gamut: oklch(62.7955363921% 0.2576833038 29.2338802796deg);\n'
          '  in-gamut: false;\n'
          '  lab: lab(50% 10 20);\n'
          '}');
    });
  });

  group('errors', () {
    test('format errors carry a span', () {
      try {
        css('a {\n  b: c\n  d: e;\n');
        fail('should have thrown');
      } on SassFormatException catch (e) {
        expect(e.message, 'expected ";".');
        expect(e.span.start.line, 2);
        expect(e.span.start.column, 3);
        expect(e.span.sourceUrl, isNull);
      }
    });

    test('runtime errors carry a span and a Sass stack trace', () {
      try {
        css(r'''
@function f($x) { @return $x + 1px; }
a { b: f(1em); }
''');
        fail('should have thrown');
      } on SassException catch (e) {
        expect(e, isA<SassRuntimeException>());
        expect(e.message, '1em and 1px have incompatible units.');
        expect(e.span.text, r'$x + 1px');
        expect(e.span.start.line, 0);
        expect(e.sassStackTrace.frames.map((f) => f.member),
            ['f()', 'root stylesheet']);
      }
    });

    test('toString uses ASCII or Unicode glyphs and no colors', () {
      var previous = sassAsciiGlyphs;
      addTearDown(() => sassAsciiGlyphs = previous);
      SassException error() {
        try {
          css(r'a { b: $x; }');
        } on SassException catch (e) {
          return e;
        }
        throw StateError('no error');
      }

      sassAsciiGlyphs = true;
      expect(
          error().toString(),
          'Error: Undefined variable.\n'
          '  ,\n'
          '1 | a { b: \$x; }\n'
          '  |        ^^\n'
          "  '\n"
          '  - 1:8  root stylesheet');
      sassAsciiGlyphs = false;
      expect(error().toString(), contains('╵'));
      expect(error().toString(), isNot(contains('\u001b[')));
      expect(error().toString(color: true), contains('\u001b['));
    });

    test('@error', () {
      expect(
          () => css('a { @error "custom #{1 + 1}"; }'),
          throwsA(isA<SassException>()
              .having((e) => e.message, 'message', '"custom 2"')));
    });
  });

  group('source maps', () {
    test('maps output to the input', () {
      var result = compileStringToResult('a {\n  b: c;\n}',
          url: Uri.parse('file:///project/input.scss'), sourceMap: true);
      var map = result.sourceMap!;
      expect(map.urls, ['file:///project/input.scss']);
      var json = map.toJson(includeSourceContents: true);
      expect(json['version'], 3);
      expect(json['sourcesContent'], ['a {\n  b: c;\n}']);
      expect(json['mappings'], isNotEmpty);
    });

    test('is null unless requested', () {
      expect(compileStringToResult('a {b: c}').sourceMap, isNull);
    });
  });

  group('custom functions', () {
    test('Callable.function with the Value API', () {
      var result = compileStringToResult(r'''
a { b: str-split("a,b,c", ","); c: twice(3px); d: with-default(); }
''', functions: [
        Callable.function('str-split', r'$string, $divider: " "', (args) {
          var string = args[0].assertString('string').text;
          var divider = args[1].assertString('divider').text;
          return SassList(
              string.split(divider).map((part) => SassString(part)),
              ListSeparator.comma);
        }),
        Callable.function('twice', r'$n', (args) {
          var n = args[0].assertNumber('n');
          return SassNumber(n.value * 2, n.numeratorUnits.single);
        }),
        Callable.function('with-default', r'$x: null', (args) {
          return args[0] == sassNull ? SassColor.rgb(0, 128, 0) : args[0];
        }),
      ]);
      expect(result.css, 'a {\n  b: "a", "b", "c";\n  c: 6px;\n  d: green;\n}');
    });

    test('errors thrown by custom functions are reported with a span', () {
      expect(
          () => compileStringToResult('a { b: fail(1); }', functions: [
                Callable.function('fail', r'$x', (args) {
                  args[0].assertString('x');
                  return sassNull;
                }),
              ]),
          throwsA(isA<SassException>().having(
              (e) => e.message, 'message', r'$x: 1 is not a string.')));
    });
  });
}
