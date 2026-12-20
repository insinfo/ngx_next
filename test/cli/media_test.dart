// Builds whose stylesheets reference files with `url()`: their copies in
// `web/media/`, across builds, and `ngx clean`.
@TestOn('vm')
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:ngx_next/src/cli/media.dart';
import 'package:ngx_next/src/cli/paths.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';

const _app = """
import 'package:ngx_next/core.dart';

@Component(
  selector: 'app-root',
  template: '<p>app</p>',
  styleUrl: 'app.css',
  styles: ['p { background: url(img/icon.svg) }'],
)
class AppComponent {}
""";

void main() {
  late Directory dir;

  String path(String rel) => joinPath(dir.path, rel);
  File file(String rel) => File(path(rel));
  void write(String rel, String contents) => file(rel)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(contents);
  List<String> media() {
    final dir = Directory(path('web/media'));
    if (!dir.existsSync()) return const [];
    return [for (final f in dir.listSync()) toPosixPath(f.path).split('/').last]..sort();
  }

  String generated() => file('lib/app.ngx.dart').readAsStringSync();
  Builder builder() => Builder(BuildOptions(root: dir, printDiagnostics: false));

  setUp(() {
    dir = setUpPackage({
      'lib/app.dart': _app,
      'lib/app.css': 'h1 { background: url("img/a.png") }',
      'lib/img/a.png': 'png',
      'lib/img/icon.svg': '<svg/>',
    });
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('are copied, kept up to date and removed', () {
    write('web/index.html', '');
    write('web/media/hero.png', 'mine');
    write('web/media/hero-ABCDEFGH.png', 'mine');
    const own = ['hero-ABCDEFGH.png', 'hero.png'];
    expect(builder().build().warnings, 0);
    expect(media(), ['a-PVIPRHR2.png', ...own, 'icon-YOVI65JH.svg']);
    expect(file('web/media/a-PVIPRHR2.png').readAsStringSync(), 'png');
    expect(generated(), allOf(contains('./media/a-PVIPRHR2.png'), contains('./media/icon-YOVI65JH.svg')));

    // A new process, from the build cache: nothing is compiled, and a copy
    // that was removed is written again.
    file('web/media/a-PVIPRHR2.png').deleteSync();
    final b = builder();
    expect(b.build().recompiledPaths, isEmpty);
    expect(media(), ['a-PVIPRHR2.png', ...own, 'icon-YOVI65JH.svg']);

    // A changed file has another name, and the former copy is removed.
    write('lib/img/a.png', 'woff2');
    final changed = b.build(changedPaths: {path('lib/img/a.png')});
    expect(changed.recompiledPaths, [path('lib/app.dart')]);
    expect(media(), ['a-3KIEXZKG.png', ...own, 'icon-YOVI65JH.svg']);
    expect(generated(), contains('./media/a-3KIEXZKG.png'));

    // A missing one is reported until it exists.
    file('lib/img/a.png').deleteSync();
    final missing = builder().build();
    expect(missing.diagnostics.single.message, startsWith('Could not resolve "img/a.png"'));
    expect(toPosixPath(missing.diagnostics.single.filePath!), endsWith('lib/app.css'));
    expect(media(), [...own, 'icon-YOVI65JH.svg']);
    write('lib/img/a.png', 'png');
    final found = builder().build();
    expect((found.warnings, found.recompiledPaths.length), (0, 1));

    expect(cleanMedia(dir.path), 2);
    expect(media(), own);
    expect(file(mediaManifest).existsSync(), isFalse);
  });

  test('of global stylesheets', () {
    write('web/css/site.scss', "body { background: url('../../lib/img/a.png') }");
    builder().build();
    expect(file('web/css/site.css').readAsStringSync(), contains('url("../media/a-PVIPRHR2.png")'));
    expect(media(), ['a-PVIPRHR2.png', 'icon-YOVI65JH.svg']);
    write('lib/app.css', '');
    write('lib/app.dart', _app.replaceFirst(RegExp(r"  styles: .*\n"), ''));
    expect(builder().build().compiledStylesheets, isEmpty);
    expect(media(), ['a-PVIPRHR2.png']);
    write('web/css/site.scss', 'body { color: red }');
    builder().build();
    expect(Directory(path('web/media')).existsSync(), isFalse);
  });

  test('are embedded in the stylesheets of a library', () {
    builder().build();
    expect(generated(), contains('data:image/png,png'));
    expect(Directory(path('web')).existsSync(), isFalse);
    // Which can become an application.
    write('web/index.html', '');
    expect(builder().build().recompiledPaths, hasLength(1));
    expect(generated(), isNot(contains('data:')));
    expect(media(), ['a-PVIPRHR2.png', 'icon-YOVI65JH.svg']);
  });
}
