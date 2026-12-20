// The official suite of less.js 4.9.1 (`packages/less/test/index.js` and
// `less-test.js`), over its fixtures (`packages/test-data`), which are in
// `fixtures/test_data.json`. The CSS, the messages of the errors and the
// source maps have to be the same, byte by byte.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ngx_next/src/third_party/less/functions/function_registry.dart';
import 'package:ngx_next/src/third_party/less/less.dart';
import 'package:ngx_next/src/third_party/less/tree/anonymous.dart';
import 'package:ngx_next/src/third_party/less/tree/color.dart';
import 'package:ngx_next/src/third_party/less/tree/dimension.dart';
import 'package:test/test.dart';

/// The directory of the fixtures, which are not in the disk.
const String _root = '/less/packages/test-data/';

const String _needsPlugin = 'loads a plugin with @plugin, which is JavaScript';
const String _needsJsPlugin = 'compiled with a plugin of the API of less.js, which is JavaScript';
const String _needsJavaScript = 'evaluates inline JavaScript';

/// The cases of the suite that this compiler cannot pass, and why.
const Map<String, String> _notApplicable = {
  'tests-config/3rd-party/bootstrap4': 'bootstrap-less-port $_needsPlugin',
  'tests-config/filemanagerPlugin/filemanager': _needsJsPlugin,
  'tests-config/js-type-errors/js-type-error': _needsJavaScript,
  'tests-error/eval/javascript-undefined-var': _needsJavaScript,
  'tests-config/postProcessorPlugin/postProcessor': _needsJsPlugin,
  'tests-config/preProcessorPlugin/preProcessor': _needsJsPlugin,
  'tests-config/visitorPlugin/visitor': _needsJsPlugin,
  'tests-error/eval/functions-1': _needsPlugin,
  'tests-error/eval/functions-10-keyword': _needsPlugin,
  'tests-error/eval/functions-11-operation': _needsPlugin,
  'tests-error/eval/functions-12-quoted': _needsPlugin,
  'tests-error/eval/functions-13-selector': _needsPlugin,
  'tests-error/eval/functions-14-url': _needsPlugin,
  'tests-error/eval/functions-15-value': _needsPlugin,
  'tests-error/eval/functions-3-assignment': _needsPlugin,
  'tests-error/eval/functions-4-call': _needsPlugin,
  'tests-error/eval/functions-5-color': _needsPlugin,
  'tests-error/eval/functions-6-condition': _needsPlugin,
  'tests-error/eval/functions-7-dimension': _needsPlugin,
  'tests-error/eval/functions-8-element': _needsPlugin,
  'tests-error/eval/functions-9-expression': _needsPlugin,
  'tests-error/eval/plugin-1': _needsPlugin,
  'tests-error/eval/plugin-2': _needsPlugin,
  'tests-error/eval/plugin-3': _needsPlugin,
  'tests-error/eval/root-func-undefined-2': _needsPlugin,
  'tests-unit/import/import': _needsPlugin,
  'tests-unit/import/import-remote': 'imports files of an HTTP server, as the Angular CLI cannot either',
  'tests-unit/javascript/javascript': _needsJavaScript,
  'tests-unit/plugin-module/plugin-module': _needsPlugin,
  'tests-unit/plugin-preeval/plugin-preeval': _needsPlugin,
  'tests-unit/plugin/plugin': _needsPlugin,
};

LessOptions _options(
  String filename, {
  List<String> paths = const [],
  int math = LessMath.parensDivision,
  bool strictUnits = false,
  int rewriteUrls = RewriteUrls.off,
  String rootpath = '',
  String urlArgs = '',
  bool compress = false,
  String? dumpLineNumbers,
  bool strictImports = false,
  bool processImports = true,
  bool javascriptEnabled = false,
  Map<String, String>? globalVars,
  Map<String, String>? modifyVars,
  String? banner,
  SourceMapOptions? sourceMap,
}) =>
    LessOptions(
      filename: filename,
      paths: [...paths, _dirname(filename)],
      math: math,
      strictUnits: strictUnits,
      rewriteUrls: rewriteUrls,
      rootpath: rootpath,
      urlArgs: urlArgs,
      compress: compress,
      dumpLineNumbers: dumpLineNumbers,
      strictImports: strictImports,
      processImports: processImports,
      javascriptEnabled: javascriptEnabled,
      globalVars: globalVars,
      modifyVars: modifyVars,
      banner: banner,
      sourceMap: sourceMap,
    );

/// The options of the case [name]: those of its `styles.config.cjs`.
LessOptions _optionsOf(String name) {
  final file = '$_root$name.less';
  final directory = _dirname(name);
  SourceMapOptions sourceMap({
    String? url,
    String? basepath,
    String rootpath = 'testweb/',
    bool outputSourceFiles = false,
    bool disableAnnotation = false,
  }) =>
      SourceMapOptions(
          url: url,
          basepath: basepath,
          rootpath: rootpath,
          outputFilename: '$name.css',
          outputSourceFiles: outputSourceFiles,
          disableAnnotation: disableAnnotation);

  switch (directory) {
    case 'tests-error/eval' || 'tests-error/parse' || 'tests-config/js-type-errors':
      return _options(file, math: LessMath.parens, strictUnits: true, javascriptEnabled: true);
    case 'tests-config/no-js-errors':
      return _options(file, math: LessMath.parens, strictUnits: true);
    case 'tests-config/at-rules-compressed' || 'tests-config/at-rules-compressed-evaluation':
      return _options(file, compress: true);
    case 'tests-config/compression':
      return _options(file, math: LessMath.parens, compress: true);
    case 'tests-config/debug/all' || 'tests-config/debug/comments' || 'tests-config/debug/mediaquery':
      return _options(file, math: LessMath.parens, dumpLineNumbers: directory.split('/').last);
    case 'tests-config/globalVars':
      return _options(file, globalVars: _vars(name), banner: '/**\n  * Test\n  */\n');
    case 'tests-config/modifyVars':
      return _options(file, modifyVars: _vars(name));
    case 'tests-config/include-path' || 'tests-config/include-path-string':
      return _options(file, paths: const ['${_root}data/']);
    case 'tests-config/math-always' || 'tests-config/units/no-strict':
      return _options(file, math: LessMath.always);
    case 'tests-config/units/strict':
      return _options(file, math: LessMath.always, strictUnits: true);
    case 'tests-config/math-strict':
      return _options(file, math: LessMath.parens);
    case 'tests-config/process-imports':
      return _options(file, processImports: false);
    case 'tests-config/rewrite-urls-all':
      return _options(file, rewriteUrls: RewriteUrls.all);
    case 'tests-config/rewrite-urls-local':
      return _options(file, rewriteUrls: RewriteUrls.local);
    case 'tests-config/rootpath-escape-interpolation':
      return _options(file, rewriteUrls: RewriteUrls.all, rootpath: 'http://example.com/a(b) c/');
    case 'tests-config/rootpath-rewrite-urls-all':
      return _options(file, rewriteUrls: RewriteUrls.all, rootpath: 'http://example.com/assets/css/');
    case 'tests-config/rootpath-rewrite-urls-local':
      return _options(file, rewriteUrls: RewriteUrls.local, rootpath: 'http://example.com/assets/css/');
    case 'tests-config/static-urls':
      return _options(file, math: LessMath.parens, rootpath: 'folder (1)/');
    case 'tests-config/strict-imports':
      return _options(file, strictImports: true);
    case 'tests-config/url-args':
      return _options(file, urlArgs: '424242');
    case 'tests-config/sourcemaps':
      return _options(file,
          math: LessMath.parens, strictUnits: true, globalVars: const {'@my-color': 'red'}, sourceMap: sourceMap());
    case 'tests-config/sourcemaps/comprehensive' || 'tests-config/sourcemaps/url-interpolation':
      return _options(file, math: LessMath.parens, strictUnits: true, sourceMap: const SourceMapOptions());
    case 'tests-config/sourcemaps-basepath':
      return _options(file, sourceMap: sourceMap(basepath: _root + directory));
    case 'tests-config/sourcemaps-disable-annotation':
      return _options(file, math: LessMath.parens, strictUnits: true, sourceMap: sourceMap(disableAnnotation: true));
    case 'tests-config/sourcemaps-empty':
      return _options(file,
          math: LessMath.parens, strictUnits: true, sourceMap: const SourceMapOptions(isFileInline: true));
    case 'tests-config/sourcemaps-include-source':
      return _options(file, sourceMap: sourceMap(outputSourceFiles: true));
    case 'tests-config/sourcemaps-rootpath':
      return _options(file, sourceMap: sourceMap(rootpath: 'https://example.com/less/'));
    case 'tests-config/sourcemaps-url':
      return _options(file, sourceMap: sourceMap(url: '../custom-path/sourcemaps-url.map'));
    case 'tests-config/sourcemaps-variable-selector':
      return _options(file, math: LessMath.parens, strictUnits: true, sourceMap: sourceMap());
    case 'tests-unit/javascript':
      return _options(file, javascriptEnabled: true);
  }
  // The suite does not look for the configuration in the directories above.
  return _options(file);
}

late final Map<String, Object?> _data =
    jsonDecode(File('test/third_party/less/fixtures/test_data.json').readAsStringSync()) as Map<String, Object?>;
late final Map<String, String> _files = (_data['files'] as Map<String, Object?>).cast();

Map<String, String> _vars(String name) => (jsonDecode(_files['$name.json']!) as Map<String, Object?>).cast();

String _dirname(String path) => path.substring(0, path.lastIndexOf('/'));

class _Files implements LessFiles {
  static String? _key(String path) => path.startsWith(_root) ? path.substring(_root.length) : null;

  @override
  String? readText(String path) => _files[_key(path)];

  @override
  Uint8List? readBytes(String path) {
    final text = readText(path);
    if (text != null) return utf8.encode(text);
    final bytes = (_data['binaryFiles'] as Map<String, Object?>)[_key(path)];
    return bytes == null ? null : base64.decode(bytes as String);
  }

  @override
  String canonicalize(String path) => path;

  @override
  String? requireResolve(String specifier) {
    final path = 'node_modules/$specifier';
    return _files.containsKey(path) ? _root + path : null;
  }

  @override
  String? resolveImport(String path, String currentDirectory) => null;
}

class _Logger implements LessLogger {
  final List<String> warnings = [];

  @override
  void warn(String message) => warnings.add(message);

  @override
  void info(String message) {}
}

LessResult _render(String name) => render(_files['$name.less']!, _optionsOf(name), files: _Files());

/// The placeholders of the expected files.
String _replace(String text, String name) {
  var path = '$_root${_dirname(name)}/';
  if (name.startsWith('tests-config/debug/')) path = '${_root}tests-config/debug/';
  String escape(String path) => path.replaceAllMapped(RegExp(r'[.:/\\]'), (m) => '\\${m[0]}');
  return text
      .replaceAll('{path}', path)
      .replaceAll('{node}', '')
      .replaceAll('{/node}', '')
      .replaceAll('{pathhref}', '')
      .replaceAll('{404status}', '')
      .replaceAll('{pathrel}', path.substring(_root.length))
      .replaceAll('{pathesc}', escape(path))
      .replaceAll('{pathimport}', '${path}import/')
      .replaceAll('{pathimportesc}', escape('${path}import/'))
      .replaceAll('\r\n', '\n');
}

void _test(String name, void Function() body) => test(name, body, skip: _notApplicable[name]);

void main() {
  final names = [
    for (final file in _files.keys)
      if (file.endsWith('.less')) file.substring(0, file.length - 5)
  ];
  List<String> inDirectories(bool Function(String directory) test) => [
        for (final name in names)
          if (test(_dirname(name))) name
      ];

  setUpAll(() {
    globalFunctionRegistry
      ..add('add', (call, args) => Dimension((args[0] as Dimension).number + (args[1] as Dimension).number))
      ..add('increment', (call, args) => Dimension((args[0] as Dimension).number + 1))
      ..add('_color', (call, args) => args[0]!.value == 'evil red' ? Color.hex('600') : null)
      ..add('ext', (call, args) => Anonymous('file'));
  });

  group('CSS of', () {
    final isCase = RegExp(r'^(tests-config|tests-unit)/[^/]+$|^tests-config/(debug|units)/[^/]+$');
    const others = {
      'tests-config/sourcemaps',
      'tests-config/sourcemaps-empty',
      'tests-config/sourcemaps-disable-annotation',
      'tests-config/sourcemaps-variable-selector',
      'tests-config/js-type-errors',
      'tests-config/no-js-errors',
    };
    for (final name in inDirectories((directory) => isCase.hasMatch(directory) && !others.contains(directory))) {
      final expected = _files['$name.css'];
      if (expected == null) continue;
      _test(name, () => expect(_render(name).css, _replace(expected, name)));
    }
    // Its files are not in the fixtures.
    _test('tests-config/3rd-party/bootstrap4', () {});

    test('tests-unit/import/import, without its plugin', () {
      const name = 'tests-unit/import/import';
      globalFunctionRegistry.add('pi-anon', (call, args) => Anonymous('3.141592653589793'));
      final input = _files['$name.less']!.replaceFirst('@plugin "../../plugin/plugin-simple";', '');
      expect(render(input, _optionsOf(name), files: _Files()).css, _files['$name.css']);
    });
    test('tests-config/root-registry/root', () {
      expect(_render('tests-config/root-registry/root').css, '@charset "utf-8";\n');
    });
  });

  group('Error of', () {
    const directories = {
      'tests-error/eval',
      'tests-error/parse',
      'tests-config/js-type-errors',
      'tests-config/no-js-errors',
    };
    for (final name in inDirectories(directories.contains)) {
      final expected = _files['$name.txt'];
      if (expected == null) continue;
      _test(
          name,
          () => expect(() => _render(name),
              throwsA(isA<LessError>().having((e) => e.toString(), 'toString()', _replace(expected, name)))));
    }
  });

  group('Source map of', () {
    const directories = {
      'tests-config/sourcemaps',
      'tests-config/sourcemaps/comprehensive',
      'tests-config/sourcemaps/url-interpolation',
      'tests-config/sourcemaps-url',
      'tests-config/sourcemaps-rootpath',
      'tests-config/sourcemaps-basepath',
      'tests-config/sourcemaps-include-source',
    };
    for (final name in inDirectories(directories.contains)) {
      _test(name, () {
        final result = _render(name);
        final annotation = RegExp(r'/\*# sourceMappingURL=\S+ \*/$');
        expect(result.css, contains(annotation));
        // The suite does not compare the CSS of all of these: the annotation of
        // some is not up to date.
        final css = _files['$name.css'];
        if (css != null) expect(result.css.replaceFirst(annotation, ''), css.replaceFirst(annotation, ''));
        final expected = _replace(_files['expected/sourcemaps/${name.split('/').last}.json']!, name);
        expect(jsonEncode(jsonDecode(result.map!.toJson())), jsonEncode(jsonDecode(expected)));
      });
    }

    for (final set in const ['sourcemaps-disable-annotation', 'sourcemaps-variable-selector']) {
      _test('tests-config/$set/basic', () {
        final result = _render('tests-config/$set/basic');
        expect(RegExp(r'/\*# sourceMappingURL=.+\.css\.map \*/$').hasMatch(result.css),
            set == 'sourcemaps-variable-selector');
        expect(result.map!.toJson(), _files['expected/$set/basic.json']);
      });
    }

    for (final name in inDirectories((directory) => directory == 'tests-config/sourcemaps-empty')) {
      _test(name, () {
        final result = _render(name);
        expect(result.css, '');
        expect(result.map, isNull);
      });
    }
  });

  test('without options', () => expect(render('', const LessOptions()).css, ''));

  test('disablePluginRule', () {
    expect(
        () => render('@plugin "../../plugin/some_plugin";', const LessOptions(disablePluginRule: true)),
        throwsA(isA<LessError>().having(
            (e) => e.message, 'message', '@plugin statements are not allowed when disablePluginRule is set to true')));
  });

  group('Warning:', () {
    const bareVariable = 'A bare @variable in an at-rule prelude is deprecated';
    const numericName = 'Variable names beginning with a number are deprecated';
    const dashName = 'dash-only variable names @- and @{-} are deprecated';
    const dashMixin = 'dash-only mixin names .-() and #-() are deprecated';
    const charset = 'Dynamic @charset interpolation is deprecated';
    const defaults = LessOptions();
    const cases = <(String, String, LessOptions, String, int)>[
      ('bare @var in an at-rule prelude warns', '@bar: x;\n@foo @bar { a: b }', defaults, bareVariable, 1),
      ('@var inside […] is top-level and warns', '@v: x;\n@foo bar[@v] { a: b }', defaults, bareVariable, 1),
      (
        '@var inside (…) is a declaration value: no warning',
        '@v: 1px;\n@foo (x: @v) { a: b }',
        defaults,
        bareVariable,
        0
      ),
      (
        'bare lookup in a @media prelude warns',
        '@m: { q: ~"(min-width: 1px)"; };\n@media @m[q] { a: b }',
        defaults,
        bareVariable,
        1
      ),
      (
        'bare lookup in an at-rule name warns',
        '@m: { n: fade; };\n@keyframes @m[n] { from { a: b } }',
        defaults,
        bareVariable,
        1
      ),
      (
        'bare lookup in an unknown at-rule prelude warns',
        '@m: { s: ~"(display: grid)"; };\n@supports @m[s] { a: b }',
        defaults,
        bareVariable,
        1
      ),
      (
        'bare chained lookup warns once',
        '@m: { @n: { k: base; } };\n@layer @m[@n][k] { a: b }',
        defaults,
        bareVariable,
        1
      ),
      (
        'interpolated lookup in a prelude does not warn',
        '@m: { q: ~"(min-width: 1px)"; };\n@media @{m[q]} { a: b }',
        defaults,
        bareVariable,
        0
      ),
      (
        'interpolated lookup in an at-rule name does not warn',
        '@m: { n: fade; };\n@keyframes @{m[n]} { from { a: b } }',
        defaults,
        bareVariable,
        0
      ),
      (
        'numeric-leading variable names warn, including @{...}',
        '@1: name;\n.@{1} { value: name }',
        defaults,
        numericName,
        2
      ),
      (
        'valid identifier-leading variable names do not warn',
        '@foo-1: name;\n.@{foo-1} { value: @foo-1 }',
        defaults,
        numericName,
        0
      ),
      (
        'dash-only variable definitions and ordinary references warn',
        '@-: name;\n.a { value: @- }',
        defaults,
        dashName,
        2
      ),
      ('dash-only variable interpolation warns', '@-: name;\n.@{-} { value: name }', defaults, dashName, 2),
      (
        'hyphen-led variable names remain valid without warning',
        '@-foo: name;\n.a { value: @-foo }',
        defaults,
        dashName,
        0
      ),
      ('numeric-leading variable property names warn', '@1: prop;\n.a { @{1}: value }', defaults, numericName, 2),
      ('dash-only variable property names warn', '@-: prop;\n.a { @{-}: value }', defaults, dashName, 2),
      ('numeric-leading variable calls warn', '@1: { value: yes; }\n.a { @1(); }', defaults, numericName, 2),
      ('dash-only variable calls warn', '@-: { value: yes; }\n.a { @-(); }', defaults, dashName, 2),
      ('dash-only mixin definitions and calls warn', '.-() { value: yes }\n.a { .-() }', defaults, dashMixin, 2),
      ('hash dash-only mixin definitions and calls warn', '#-() { value: yes }\n.a { #-() }', defaults, dashMixin, 2),
      (
        'hyphen-led mixin names remain valid without warning',
        '.-foo() { value: yes }\n.a { .-foo() }',
        defaults,
        dashMixin,
        0
      ),
      ('dynamic @charset interpolation warns', '@encoding: 8;\n@charset "UTF-@{encoding}";', defaults, charset, 1),
      ('static @charset does not warn', '@charset "UTF-8";', defaults, charset, 0),
      (
        'inline JavaScript (backtick) is deprecated',
        '@x: `1 + 1`;\n.a { w: @x }',
        LessOptions(javascriptEnabled: true),
        'Inline JavaScript evaluation',
        1
      ),
      (
        'whitespace before mixin-call parens is deprecated',
        '.m() { a: b }\n.a { .m () }',
        defaults,
        'Whitespace between a mixin name and parentheses',
        1
      ),
      (
        'mixin call without parens is deprecated',
        '.m() { a: b }\n.a { .m }',
        defaults,
        'Calling a mixin without parentheses is deprecated',
        1
      ),
      ('the ./ operator is deprecated', '.a { w: 2px ./ 1 }', defaults, './ operator is deprecated', 1),
      (
        'targeting complex selectors with :extend warns',
        '.b .c { x: y }\n.a:extend(.b .c) { }',
        defaults,
        'Targeting complex selectors',
        1
      ),
      ('an :extend with no matches warns', '.a:extend(.zzz) { }', defaults, "extend ' .zzz' has no matches", 1),
      (
        'the compress option is deprecated',
        '.a { b: c }',
        LessOptions(compress: true),
        'compress option has been deprecated',
        1
      ),
      (
        'the @plugin directive is deprecated',
        '@plugin "less-plugin-nonexistent-xyz";\n.a { b: c }',
        defaults,
        '@plugin directive is deprecated',
        1
      ),
    ];
    for (final (label, source, options, message, count) in cases) {
      test(label, () {
        final logger = _Logger();
        try {
          render(source, options, files: _Files(), logger: logger);
        } on LessError {
          // Some cases throw after emitting the warning, which is what is tested.
        }
        expect(logger.warnings.where((warning) => warning.contains(message)), hasLength(count));
      });
    }
  });
}
