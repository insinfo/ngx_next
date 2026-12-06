// Regenerates test/compiler/styles/fixtures/shadow_css_minified.json: the
// esbuild port's output (minified, and the development output) for the
// minifier's golden inputs and for Angular-specific selectors, with what
// `encapsulateStyle` of @angular/compiler makes of it. Run from the ngx_next
// checkout:
//
//   dart run tool/esbuild_css/shadow_css_fixture.dart <dir of the @angular/compiler npm package> [--node <path>]
import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/third_party/esbuild_css/minify.dart';

const angularInputs = [
  ':host { display: block; }',
  ':host(.active) > .item:hover, :host-context(.dark) .x { color: rgb(255, 0, 0) }',
  ':host ::ng-deep .inner { margin: 0px 0px 0px 0px }',
  '::ng-deep body .x { padding: 0 }',
  ':host-context(.a, .b) { color: blue }',
  '@media (min-width: 100px) { :host .a + .b ~ .c { color: #ff0000 } }',
  '@supports (display: grid) { .grid > * { display: grid } }',
  '@keyframes spin { from { transform: rotate(0deg) } to { transform: rotate(360deg) } }',
  '.a::before { content: "a, b { }"; }',
  '.list li:not(.x):nth-child(2n+1) { color: red }',
  ':where(.a, .b) :is(.c, .d) { color: red }',
  '[dir="rtl"] .x[data-a=\'b c\'] { color: red }',
  '@layer base { .a { color: red } }',
  '@container (min-width: 400px) { .card { display: flex } }',
  '.a { & .b { color: red } &:hover { color: blue } }',
  '@font-face { font-family: "X"; src: url(x.woff2) format("woff2"); unicode-range: U+0000-00FF; }',
  '.a > .b ~ .c + .d .e { color: red }',
  ':host:hover { color: red }',
  ':host(:not(.x)) .y { color: red }',
  '@scope (.card) to (.content) { img { border: 1px solid black } }',
  '@page :first { margin: 1in }',
  '.x { --foo: { a: b }; color: var(--foo, red) }',
];

const _script = r'''
const [compiler, input, output] = process.argv.slice(2);
import(require('path').resolve(compiler, 'fesm2022/compiler.mjs')).then(({encapsulateStyle, VERSION}) => {
  const fs = require('fs');
  const cases = JSON.parse(fs.readFileSync(input, 'utf8'));
  fs.writeFileSync(output, JSON.stringify(cases.map((c) => ({...c, expected: encapsulateStyle(c.input)})), null, 1) + '\n');
  console.log(`@angular/compiler ${VERSION.full}: ${cases.length} cases`);
});
''';

void main(List<String> args) {
  final nodeIndex = args.indexOf('--node');
  final node = nodeIndex >= 0 ? args[nodeIndex + 1] : 'node';
  final sources = <String, String>{};
  for (final c in (jsonDecode(File('test/third_party/esbuild_css/fixtures/minify_goldens.json').readAsStringSync())
          as List<Object?>)
      .cast<Map<String, Object?>>()) {
    sources[c['name']! as String] = c['input']! as String;
  }
  for (var i = 0; i < angularInputs.length; i++) {
    sources['angular ${i + 1}'] = angularInputs[i];
  }
  final cases = [
    for (final MapEntry(key: name, value: source) in sources.entries) ...[
      {'name': '$name (minified)', 'input': minifyCss(source).css},
      {
        'name': '$name (development)',
        'input': minifyCss(source, const CssMinifyOptions(minifySyntax: false, minifyWhitespace: false, fileComment: 'lib/x.scss')).css,
      },
    ],
  ];
  final tmp = Directory.systemTemp.createTempSync('ngx_shadow_fixture_');
  try {
    final input = File('${tmp.path}/in.json')..writeAsStringSync(jsonEncode(cases));
    final script = File('${tmp.path}/encapsulate.cjs')..writeAsStringSync(_script);
    final r = Process.runSync(
        node, [script.path, File(args.first).absolute.path, input.path, 'test/compiler/styles/fixtures/shadow_css_minified.json']);
    stdout.write(r.stdout);
    stderr.write(r.stderr);
    exitCode = r.exitCode;
  } finally {
    tmp.deleteSync(recursive: true);
  }
}
