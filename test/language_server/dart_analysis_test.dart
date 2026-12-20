// References and renames in arbitrary Dart code, with the Dart analysis server
// of the SDK running the tests.
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:ngx_next/src/language_server/dart_analysis.dart';
import 'package:ngx_next/src/language_server/uri.dart';
import 'package:ngx_next/src/language_service/api.dart';
import 'package:ngx_next/src/language_service/language_service.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';
import 'support/lsp_test_client.dart';

const _files = {
  'pubspec.yaml': 'name: fixture\nenvironment:\n  sdk: ^3.6.0\ndependencies:\n  ngx_next: any\n',
  'lib/counter.dart': r"""
import 'package:ngx_next/core.dart';

@Component(selector: 'my-counter', template: '{{ total }}')
class Counter {
  int total = 0;
}

class Other {
  int total = 0;
}
""",
  'lib/use.dart': r"""
import 'counter.dart';

Counter make() => Counter();

int sum(List<Counter> counters, Other other, dynamic any) {
  make().total = 1;
  final first = counters.first;
  return first.total + other.total + (any.total as int);
}
""",
};

void main() {
  late Directory dir;
  late LspTestClient client;

  setUp(() => dir = setUpPackage(_files));
  tearDown(() async {
    await client.close();
    dir.deleteSync(recursive: true);
  });

  String text(String name) => _files[name]!;
  (int, int) position(String source, String needle, int delta) {
    final at = source.indexOf(needle) + delta;
    final before = source.substring(0, at);
    return ('\n'.allMatches(before).length, at - (before.lastIndexOf('\n') + 1));
  }

  Future<Object?> at(String method, String name, String needle, {Map<String, Object?> params = const {}}) {
    final (line, character) = position(text(name), needle, 0);
    return client.request(method, {
      'textDocument': {'uri': pathToUri('${dir.path}/$name')},
      'position': {'line': line, 'character': character},
      ...params,
    }, const Duration(minutes: 3));
  }

  test('a member is found and renamed in the Dart code naming it', () async {
    client = LspTestClient.inMemory(factory: NgxLanguageServiceImpl.new, usesDartSdk: true);
    await client.initialize(workspaceFolders: [dir.path]);
    final counter = '${dir.path}/lib/counter.dart', use = '${dir.path}/lib/use.dart';
    client.didOpen(counter, text('lib/counter.dart'), languageId: 'dart');

    Set<String> places(Iterable<Object?> ranges, String source) => {
          for (final range in ranges)
            source.split('\n')[((range! as Map)['start'] as Map)['line'] as int].trim(),
        };

    // The server may take longer to start than references wait for.
    var found = <Object?>[];
    for (var i = 0; i < 8 && found.isEmpty; i++) {
      final references = await at('textDocument/references', 'lib/counter.dart', 'total }}') as List;
      found = [
        for (final r in references.cast<Map<String, Object?>>())
          if ((r['uri']! as String).endsWith('use.dart')) r['range'],
      ];
    }
    expect(found, hasLength(2));
    expect(places(found, text('lib/use.dart')), {'make().total = 1;', 'return first.total + other.total + (any.total as int);'});

    // The text of the editor counts, saved or not.
    final edited = '\n\n${text('lib/use.dart')}';
    client.didOpen(use, edited, languageId: 'dart');
    final edit = await at('textDocument/rename', 'lib/counter.dart', 'total }}', params: {'newName': 'sum'}) as Map;
    final changes = [
      for (final change in (edit['documentChanges'] as List).cast<Map<String, Object?>>())
        if (((change['textDocument']! as Map)['uri'] as String).endsWith('use.dart'))
          ...(change['edits']! as List).cast<Map<String, Object?>>(),
    ];
    final lines = edited.split('\n');
    expect([
      for (final change in changes)
        () {
          final start = (change['range']! as Map)['start'] as Map;
          return '${lines[start['line'] as int].substring(0, start['character'] as int).trim()}${change['newText']}';
        }(),
    ], unorderedEquals(['make().sum', 'return first.sum']));
    // What a `dynamic` receiver names is not known.
    final warning = (client.notifications('window/showMessage').single['params']! as Map)['message'] as String;
    expect(warning, allOf(contains('lib/use.dart:10'), isNot(contains(', '))));

    await client.shutdownAndExit();
    expect(await client.exitCode, 0);
  });

  test('it is stopped when it is not used, and started again', () async {
    client = LspTestClient.inMemory();
    final server = DartAnalysisServer.forProject(dir.path, idleTime: Duration.zero)!;
    addTearDown(server.dispose);
    final (line, character) = position(text('lib/use.dart'), 'total = 1', 0);
    final place = LsLocation('${dir.path}/lib/use.dart', LsRange(LsPosition(line, character), LsPosition(line, character)));
    for (var i = 0; i < 2; i++) {
      final found = await server.definitionsOf([place], const Duration(minutes: 2));
      expect(found.single!.single.path, realPath('${dir.path}/lib/counter.dart'));
      expect(found.single!.single.range.start.line, 4);
      await server.process?.exitCode;
      expect(server.process, isNull);
    }
  });
}
