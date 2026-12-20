// URIs that name no file, and files that include themselves, are reported (by
// ngx or by Dart) and do not stop the build.
import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import '../e2e/fixture_support.dart';

const _core = "import 'package:ngx_next/core.dart';\n";

BuildStats _build(Map<String, String> files) {
  final dir = setUpPackage(files);
  addTearDown(() => dir.deleteSync(recursive: true));
  return Builder(BuildOptions(root: dir, dirs: const ['lib'], printDiagnostics: false)).build();
}

void main() {
  const urls = ['http://[', '%zz', 'a.html?x', 'a#b.html', 'http://x/a.html', 'file://host/a.html', 'a%2Fb.html'];

  test('of templates and styles', () {
    for (final url in urls) {
      for (final (argument, kind) in [("templateUrl: '$url'", 'template'), ("template: '', styleUrl: '$url'", 'style')]) {
        final stats = _build({'lib/a.dart': "$_core@Component(selector: 'a-cmp', $argument)\nclass A {}\n"});
        expect([for (final d in stats.diagnostics) '${d.code} ${d.message}'], ["NG2008 Could not read $kind '$url' of A"]);
      }
    }
  });

  test('of directives', () {
    for (final url in urls) {
      final stats = _build({
        'lib/a.dart': "${_core}import '$url';\nexport '$url';\npart '$url';\n"
            "@Component(selector: 'a-cmp', template: '')\nclass A {}\n",
      });
      expect(stats.diagnostics, isEmpty, reason: url);
      expect(stats.compiledLibraries, 1, reason: url);
    }
  });

  test('a library that is its own part', () {
    const component = "@Component(selector: 'a-cmp', template: '', imports: [B])\nclass A {}\n";
    for (final files in [
      {'lib/a.dart': "${_core}part 'a.dart';\n$component\n@Directive(selector: '[b]')\nclass B {}\n"},
      {
        'lib/a.dart': "${_core}part 'b.dart';\n$component",
        'lib/b.dart': "part of 'a.dart';\npart 'a.dart';\n@Directive(selector: '[b]')\nclass B {}\n",
      },
    ]) {
      final stats = _build(files);
      expect([for (final d in stats.diagnostics) d.code], ['NG8113'], reason: 'B is found, and not used');
    }
  });
}
