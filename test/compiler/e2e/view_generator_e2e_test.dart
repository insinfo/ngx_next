// End-to-end: compiles a fixture application with the ngx builder (no
// build_runner, no analyzer), runs it in a separate Dart process with the
// server renderer and checks the rendered HTML across change detection.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

/// Copies the fixture package to a temp dir with a package config that
/// resolves `ngx_next` (and its dependencies) to this package.
Directory _setUpFixture() {
  final root = Directory.current;
  final tmp = Directory.systemTemp.createTempSync('ngx_e2e_');
  final src = Directory('${root.path}/test/compiler/e2e/fixture');
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    if (f.path.endsWith('.ngx.dart')) continue;
    final rel = f.path.substring(src.path.length + 1);
    File('${tmp.path}/$rel')
      ..createSync(recursive: true)
      ..writeAsStringSync(f.readAsStringSync());
  }
  final own = jsonDecode(File('${root.path}/.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
  final configDir = Uri.directory('${root.path}/.dart_tool/');
  final packages = <Map<String, Object?>>[];
  for (final p in (own['packages']! as List<Object?>).cast<Map<String, Object?>>()) {
    final rootUri = configDir.resolve(p['rootUri']! as String);
    packages.add({...p, 'rootUri': rootUri.toString()});
  }
  packages.add({'name': 'fixture', 'rootUri': '../', 'packageUri': 'lib/', 'languageVersion': '3.6'});
  File('${tmp.path}/.dart_tool/package_config.json')
    ..createSync(recursive: true)
    ..writeAsStringSync(jsonEncode({'configVersion': 2, 'packages': packages}));
  return tmp;
}

void main() {
  late Directory dir;
  late List<String> out;

  setUpAll(() async {
    dir = _setUpFixture();
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors (see stderr)');
    final generated = Directory('${dir.path}/lib').listSync().map((f) => f.path).toList();
    expect(stats.compiledLibraries, 2, reason: '$stats\nfiles: $generated');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) {
      final gen = File('${dir.path}/lib/app.ngx.dart');
      final listing = dir.listSync(recursive: true).map((f) => f.path).join('\n');
      fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\nfiles:\n$listing\n'
          '${File('${dir.path}/.dart_tool/package_config.json').readAsStringSync()}\n'
          '${gen.existsSync() ? gen.readAsStringSync() : ''}');
    }
    out = (run.stdout as String).split(RegExp(r'---\r?\n'));
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  test('first render', () {
    final html = out[0];
    expect(html, contains('<h1 '));
    expect(html, contains('title="Hello"'));
    expect(html, contains('class="big"'));
    expect(html, contains('style="width: 10px;"'));
    expect(html, contains('>HELLO!</h1>'));
    expect(html, contains('role="note"'));
    expect(html, contains('class="hl"'));
    expect(html, contains('>Total 2</p>'));
    expect(html, contains('<span id="user"'));
    expect(html, contains('>Ann</span>'));
    expect(html, contains('>0:a</li>'));
    expect(html, contains('data-last="yes"'));
    expect(html, contains('>1:b</li>'));
    expect(html, contains('>A</b>'));
    expect(html, matches(RegExp(r'<header _ngcontent-c\w+=""><h2 card-title=""')));
    expect(html, matches(RegExp(r'<section[^>]*><p[^>]*>body Hello</p></section>')));
    expect(html, matches(RegExp(r'<footer _ngcontent-c\w+="">no footer<!---->')));
    expect(html, contains('>Clicks: 1</button>'));
    expect(html, contains('<em _ngcontent'));
    expect(html, contains('>Hello</em>'));
    expect(html, contains('>n1</i>'));
    expect(html, contains('>ctx-value</i>'));
    expect(html, contains('>star</div>'));
  });

  test('embedded views resolve tokens from their embedded injector', () {
    expect(out[0], contains('hi from embedded|NodeInjector'));
  });

  test('ComponentRef.setInput reports unknown inputs in dev mode', () {
    expect(out[0], contains("NG0303: Can't set value of the 'nope' input"));
  });

  test('security-sensitive bindings are sanitized', () {
    final html = out[0];
    expect(html, contains('<b>ok</b><img src="x">'));
    expect(html, isNot(contains('onerror')));
    expect(html, isNot(contains('bad()')));
    expect(html, contains('href="unsafe:javascript:alert(1)"'));
  });

  test('update after state changes', () {
    final html = out[1];
    expect(html, contains('title="Bye"'));
    expect(html, isNot(contains('class="big"')));
    expect(html, isNot(contains('width')));
    expect(html, contains('>BYE!</h1>'));
    expect(html, contains('>Total 0</p>'));
    expect(html, contains('<span'));
    expect(html, contains('>anon</span>'));
    expect(html, contains('>none</li>'));
    expect(html, isNot(contains('0:a')));
    expect(html, contains('>B</b>'));
    expect(html, isNot(contains('ctx-value')));
    expect(html, isNot(contains('star')));
    expect(html, contains('body Bye'));
  });

  test('component styles are scoped and registered once', () {
    final head = out[2];
    expect(head, contains('<style'));
    expect(head, matches(RegExp(r'h1\[_ngcontent-c[0-9a-z]+\]')));
  });

  test('incremental builds pick up template edits', () {
    final builder = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'], printDiagnostics: false));
    final first = builder.build();
    expect(first.errors, 0);
    expect(first.writtenFiles, 0, reason: 'outputs are up to date');
    final app = File('${dir.path}/lib/app.dart');
    final original = app.readAsStringSync();
    // The checkout may use CRLF line endings (git autocrlf on Windows).
    final anchor = "template: '''${original.contains('\r\n') ? '\r\n' : '\n'}";
    expect(original, contains(anchor));
    try {
      app.writeAsStringSync(original.replaceFirst(anchor, '$anchor<no-such-element></no-such-element>\n'));
      final broken = builder.build(changedPaths: {app.path});
      expect(broken.diagnostics.map((d) => d.code), contains('NG8001'));
      app.writeAsStringSync(original.replaceFirst(anchor, '$anchor<b>new</b>\n'));
      final edited = builder.build(changedPaths: {app.path});
      expect(edited.errors, 0, reason: '${edited.diagnostics}');
      expect(edited.writtenPaths, [endsWith('app.ngx.dart')]);
      expect(File(edited.writtenPaths.single).readAsStringSync(), contains("'new'"));
    } finally {
      app.writeAsStringSync(original);
    }
    final restored = builder.build(changedPaths: {app.path});
    expect(restored.errors, 0);
    expect(restored.writtenPaths, hasLength(1));
  });
}
