// End-to-end tests of the LSP server over an in-memory connection, with a
// fake NgxLanguageService (see support/fake_language_service.dart).
import 'dart:io';

import 'package:ngx_next/src/language_server/json_rpc.dart';
import 'package:ngx_next/src/language_server/options.dart';
import 'package:ngx_next/src/language_server/uri.dart';
import 'package:ngx_next/src/language_service/api.dart';
import 'package:test/test.dart';

import 'support/fake_language_service.dart';
import 'support/lsp_test_client.dart';

const componentSource = '''
import 'package:ngx_next/core.dart';
@Component(selector: 'app-root', template: '<p [unknownProp]="title">{{ title }}</p>')
class App { String title = 'hi'; }
''';

void main() {
  late Directory tmp;
  late LspTestClient client;

  setUp(() {
    FakeNgxLanguageService.instances.clear();
    tmp = Directory.systemTemp.createTempSync('ngx_ls_test_');
  });

  tearDown(() async {
    await client.close();
    tmp.deleteSync(recursive: true);
  });

  FakeNgxLanguageService serviceFor(Directory package) =>
      FakeNgxLanguageService.instances.singleWhere((s) => s.packageRoot == package.path);

  group('lifecycle', () {
    test('initialize announces capabilities, then registers file watchers', () async {
      client = LspTestClient.inMemory();
      final result = await client.initialize(workspaceFolders: [tmp.path]);
      final caps = result['capabilities']! as Map<String, Object?>;
      expect(caps['positionEncoding'], 'utf-16');
      expect(caps['textDocumentSync'], containsPair('change', 2));
      expect(caps['completionProvider'], {
        'resolveProvider': true,
        'triggerCharacters': ['<', '.', '*', '[', '(', r'$', '|', '@'],
      });
      for (final provider in [
        'hoverProvider',
        'definitionProvider',
        'typeDefinitionProvider',
        'referencesProvider',
        'foldingRangeProvider',
        'selectionRangeProvider',
        'documentSymbolProvider',
        'linkedEditingRangeProvider',
        'inlayHintProvider',
      ]) {
        expect(caps[provider], isTrue, reason: provider);
      }
      expect(caps['renameProvider'], {'prepareProvider': true});
      expect(caps['signatureHelpProvider'], containsPair('triggerCharacters', ['(', ',']));
      expect(caps['codeActionProvider'], {
        'codeActionKinds': ['quickfix', 'refactor'],
        'resolveProvider': true,
      });
      expect(caps['codeLensProvider'], {'resolveProvider': true});
      final legend = (caps['semanticTokensProvider']! as Map)['legend'] as Map;
      expect(legend['tokenTypes'], contains('property'));
      expect(result['serverInfo'], containsPair('name', 'ngx-language-server'));

      await pumpEventQueue();
      final registration = client.serverRequests.single;
      expect(registration['method'], 'client/registerCapability');
      final watchers = ((((registration['params']! as Map)['registrations'] as List).single as Map)['registerOptions']
          as Map)['watchers'] as List;
      expect(watchers.map((w) => (w as Map)['globPattern']), contains('**/pubspec.yaml'));
    });

    test('rejects requests before initialize, a second initialize and requests after shutdown', () async {
      client = LspTestClient.inMemory();
      await expectLater(
        client.request('textDocument/hover', {'textDocument': textDocument('/x.dart'), 'position': pos(0, 0)}),
        throwsA(isA<ResponseError>().having((e) => e.code, 'code', ErrorCodes.serverNotInitialized)),
      );
      await client.initialize();
      await expectLater(
        client.request('initialize', {'capabilities': <String, Object?>{}}),
        throwsA(isA<ResponseError>().having((e) => e.code, 'code', ErrorCodes.invalidRequest)),
      );
      await expectLater(
        client.request('unknown/method'),
        throwsA(isA<ResponseError>().having((e) => e.code, 'code', ErrorCodes.methodNotFound)),
      );
      expect(await client.request('shutdown'), isNull);
      await expectLater(
        client.request('textDocument/hover', {'textDocument': textDocument('/x.dart'), 'position': pos(0, 0)}),
        throwsA(isA<ResponseError>().having((e) => e.code, 'code', ErrorCodes.invalidRequest)),
      );
      client.notify('exit');
      expect(await client.exitCode, 0);
    });

    test('exit without shutdown exits with 1', () async {
      client = LspTestClient.inMemory();
      await client.initialize();
      client.notify('exit');
      expect(await client.exitCode, 1);
    });
  });

  group('documents and diagnostics', () {
    test('didOpen publishes diagnostics with the document version', () async {
      final pkg = createPackage(tmp, 'app', {'lib/app.dart': componentSource});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [pkg.path]);
      final path = pathIn(pkg, 'lib/app.dart');
      client.didOpen(path, componentSource, version: 3);
      final published = await client.diagnosticsFor(pathToUri(path));
      expect(published['version'], 3);
      final diagnostic = (published['diagnostics']! as List).single as Map;
      expect(diagnostic, {
        'range': range(1, 48, 1, 59),
        'severity': 1,
        'code': 'NG8002',
        'source': 'ngx',
        'message': "Can't bind to 'unknownProp'.",
      });
      expect(serviceFor(pkg).log, contains('openFile $path'));
      expect(client.notifications('ngx/projectLoadingStart'), hasLength(1));
      expect(client.notifications('ngx/projectLoadingFinish'), hasLength(1));
    });

    test('incremental changes are debounced into one diagnostics run', () async {
      final pkg = createPackage(tmp, 'app', {});
      client = LspTestClient.inMemory(
        options: const LanguageServerOptions(diagnosticsDelay: Duration(milliseconds: 80)),
      );
      await client.initialize(workspaceFolders: [pkg.path]);
      final path = pathIn(pkg, 'lib/app.html');
      final uri = pathToUri(path);
      client.didOpen(path, '<p>unknownProp</p>');
      for (var v = 2; v <= 5; v++) {
        client.notify('textDocument/didChange', {
          'textDocument': {'uri': uri, 'version': v},
          'contentChanges': [
            {'range': range(0, 3, 0, 3), 'text': 'x'},
          ],
        });
      }
      final published = await client.diagnosticsFor(uri);
      expect(published['version'], 5);
      final service = serviceFor(pkg);
      expect(service.text(path), '<p>xxxxunknownProp</p>');
      expect(service.log.where((l) => l.startsWith('getDiagnostics')), hasLength(1));
      final d = (published['diagnostics']! as List).single as Map;
      expect(d['range'], range(0, 7, 0, 18));
    });

    test('a Dart change rechecks every open file of the project, a template only itself', () async {
      final pkg = createPackage(tmp, 'app', {});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [pkg.path]);
      final dart = pathIn(pkg, 'lib/app.dart');
      final html = pathIn(pkg, 'lib/app.html');
      client
        ..didOpen(dart, componentSource)
        ..didOpen(html, '<p></p>');
      await client.diagnosticsFor(pathToUri(dart));
      await client.diagnosticsFor(pathToUri(html));
      client.clearNotifications();

      client.notify('textDocument/didChange', {
        'textDocument': {'uri': pathToUri(html), 'version': 2},
        'contentChanges': [
          {'text': '<p>unusedThing</p>'},
        ],
      });
      final htmlDiags = await client.diagnosticsFor(pathToUri(html));
      expect(((htmlDiags['diagnostics']! as List).single as Map)['severity'], 2);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(client.notifications('textDocument/publishDiagnostics').where((n) =>
          (n['params']! as Map)['uri'] == pathToUri(dart)), hasLength(1), reason: 'only the initial report');

      client.notify('textDocument/didChange', {
        'textDocument': {'uri': pathToUri(dart), 'version': 2},
        'contentChanges': [
          {'text': '@Component() class App {}'},
        ],
      });
      final dartDiags = await client.diagnosticsFor(pathToUri(dart));
      expect(dartDiags['diagnostics'], isEmpty);
      await client.diagnosticsFor(pathToUri(html));
    });

    test('suppressed codes are not published; didClose clears diagnostics', () async {
      final pkg = createPackage(tmp, 'app', {});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [pkg.path], initializationOptions: {
        'suppressDiagnosticCodes': ['NG8103'],
      });
      final path = pathIn(pkg, 'lib/a.html');
      final uri = pathToUri(path);
      client.didOpen(path, 'unusedThing unknownProp');
      final published = await client.diagnosticsFor(uri);
      expect((published['diagnostics']! as List).map((d) => (d as Map)['code']), ['NG8002']);

      client.notify('textDocument/didClose', {'textDocument': textDocument(path)});
      final cleared = await client.diagnosticsFor(uri);
      expect(cleared['diagnostics'], isEmpty);
      expect(serviceFor(pkg).log, contains('closeFile $path'));
    });

    test('packages that do not use ngx_next get no language service', () async {
      final plain = createPackage(tmp, 'plain', {}, usesNgx: false);
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [plain.path]);
      final path = pathIn(plain, 'lib/a.dart');
      client.didOpen(path, componentSource);
      final hover = await client.request('textDocument/hover', {
        'textDocument': textDocument(path),
        'position': pos(2, 8),
      });
      expect(hover, isNull);
      expect(FakeNgxLanguageService.instances, isEmpty);
      expect(await client.request('ngx/isInNgxProject', {'textDocument': textDocument(path)}), isFalse);
    });

    test('multi-root: one language service per package', () async {
      final a = createPackage(tmp, 'a', {});
      final b = createPackage(tmp, 'b', {});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [a.path, b.path]);
      client
        ..didOpen(pathIn(a, 'lib/x.html'), 'unknownProp')
        ..didOpen(pathIn(b, 'web/nested/y.html'), 'ok');
      await client.diagnosticsFor(pathToUri(pathIn(a, 'lib/x.html')));
      await client.diagnosticsFor(pathToUri(pathIn(b, 'web/nested/y.html')));
      expect(FakeNgxLanguageService.instances.map((s) => s.packageRoot), unorderedEquals([a.path, b.path]));
      expect(serviceFor(a).isOpen(pathIn(a, 'lib/x.html')), isTrue);
      expect(serviceFor(b).isOpen(pathIn(b, 'web/nested/y.html')), isTrue);
      expect(serviceFor(a).isOpen(pathIn(b, 'web/nested/y.html')), isFalse);
    });
  });

  group('language features', () {
    late Directory pkg;
    late String path;

    Future<void> open(String text, {Map<String, Object?> capabilities = vscodeCapabilities}) async {
      pkg = createPackage(tmp, 'app', {});
      path = pathIn(pkg, 'lib/app.html');
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [pkg.path], capabilities: capabilities);
      client.didOpen(path, text);
    }

    Map<String, Object?> at(int line, int character) => {'textDocument': textDocument(path), 'position': pos(line, character)};

    test('completion defers documentation to completionItem/resolve', () async {
      await open('<p>{{ }}</p>');
      final list = await client.request('textDocument/completion', at(0, 6)) as Map<String, Object?>;
      expect(list['isIncomplete'], isFalse);
      final items = (list['items']! as List).cast<Map<String, Object?>>();
      expect(items.map((i) => i['label']), ['title', 'onClick', '@if', 'x-card']);
      final title = items[0];
      expect(title['kind'], 10);
      expect(title['detail'], 'String');
      expect(title.containsKey('documentation'), isFalse);
      expect(items[1]['kind'], 2);
      expect(items[2], containsPair('insertTextFormat', 2));
      expect(items[2]['insertText'], r'@if (${1:condition}) {$0}');

      final card = items[3];
      expect(card['textEdit'], {'range': range(0, 6, 0, 6), 'newText': 'x-card'});
      expect(card['additionalTextEdits'], [
        {'range': range(0, 0, 0, 0), 'newText': '<!-- local -->'},
      ]);
      final command = card['command']! as Map;
      expect(command['command'], 'ngx.applyCompletionCodeAction');
      final edit = (command['arguments']! as List).single as Map;
      final change = (edit['documentChanges']! as List).single as Map;
      expect((change['textDocument']! as Map)['uri'], pathToUri(pathIn(pkg, 'lib/app.dart')));

      final resolved = await client.request('completionItem/resolve', title) as Map<String, Object?>;
      expect(resolved['documentation'], {'kind': 'markdown', 'value': 'The **title**.'});
      expect(resolved['label'], 'title');
    });

    test('completion without snippet or resolve support', () async {
      await open('x', capabilities: const {});
      final list = await client.request('textDocument/completion', at(0, 0)) as Map<String, Object?>;
      final items = (list['items']! as List).cast<Map<String, Object?>>();
      expect(items[0]['documentation'], {'kind': 'markdown', 'value': 'The **title**.'});
      expect(items[2]['insertText'], '@if (condition) {}');
      expect(items[2].containsKey('insertTextFormat'), isFalse);
      expect((items[3]['command']! as Map)['arguments'], [
        {
          'changes': {
            pathToUri(pathIn(pkg, 'lib/app.dart')): [
              {'range': range(0, 0, 0, 0), 'newText': '// remote\n'},
            ],
          },
        },
      ]);
    });

    test('hover positions are UTF-16 and clamped to the line', () async {
      await open('<p title="😀">{{ name }}</p>\nshort');
      // '😀' is two UTF-16 code units: `name` starts at column 17.
      final hover = await client.request('textDocument/hover', at(0, 18)) as Map<String, Object?>;
      expect(hover['contents'], {'kind': 'markdown', 'value': '```dart\nname\n```'});
      expect(hover['range'], range(0, 17, 0, 21));
      // Column past the end of line 1 is clamped to its end.
      final clamped = await client.request('textDocument/hover', at(1, 400)) as Map<String, Object?>;
      expect(clamped['range'], range(1, 0, 1, 5));
      expect(serviceFor(pkg).log, contains('getQuickInfo $path 1:5'));
      expect(await client.request('textDocument/hover', at(0, 2)), isNotNull);
    });

    test('definition, type definition and references', () async {
      await open('String name;\n{{ name }} {{ name }}');
      final defs = await client.request('textDocument/definition', at(1, 4));
      expect(defs, [
        {'uri': pathToUri(path), 'range': range(0, 7, 0, 11)},
      ]);
      final typeDefs = await client.request('textDocument/typeDefinition', at(1, 4));
      expect(typeDefs, [
        {'uri': pathToUri(path), 'range': range(0, 0, 0, 6)},
      ]);
      final refs = await client.request('textDocument/references', {
        ...at(1, 4),
        'context': {'includeDeclaration': true},
      }) as List;
      expect(refs, hasLength(3));
      final withoutDeclaration = await client.request('textDocument/references', {
        ...at(1, 4),
        'context': {'includeDeclaration': false},
      }) as List;
      expect(withoutDeclaration.map((l) => (l as Map)['range']), [range(1, 3, 1, 7), range(1, 14, 1, 18)]);
      expect(await client.request('textDocument/definition', at(1, 0)), isNull);
    });

    test('prepareRename and rename produce versioned document changes', () async {
      await open('{{ name }}\n{{ name }}');
      final other = pathIn(pkg, 'lib/other.html');
      client.didOpen(other, '<b>{{ name }}</b>', version: 7);
      expect(await client.request('textDocument/prepareRename', at(0, 4)), {
        'range': range(0, 3, 0, 7),
        'placeholder': 'name',
      });
      final edit = await client.request('textDocument/rename', {...at(0, 4), 'newName': 'label'}) as Map;
      final changes = (edit['documentChanges']! as List).cast<Map<String, Object?>>();
      final byUri = {for (final c in changes) (c['textDocument']! as Map)['uri']: c};
      expect((byUri[pathToUri(path)]!['textDocument']! as Map)['version'], 1);
      expect(byUri[pathToUri(path)]!['edits'], [
        {'range': range(0, 3, 0, 7), 'newText': 'label'},
        {'range': range(1, 3, 1, 7), 'newText': 'label'},
      ]);
      expect((byUri[pathToUri(other)]!['textDocument']! as Map)['version'], 7);
      await expectLater(
        client.request('textDocument/rename', {...at(0, 4), 'newName': ''}),
        throwsA(isA<ResponseError>().having((e) => e.code, 'code', ErrorCodes.invalidParams)),
      );
    });

    test('rename tells the user which Dart code it does not cover', () async {
      await open('{{ name }}');
      await client.request('textDocument/prepareRename', at(0, 4));
      final service = FakeNgxLanguageService.instances.single;
      service.otherUsages = LsPossibleUsages('name', const [], [
        for (var i = 0; i < 7; i++) LsLocation('${service.packageRoot}/test/a.dart', LsRange(LsPosition(i, 0), LsPosition(i, 4))),
      ]);
      await client.request('textDocument/rename', {...at(0, 4), 'newName': 'label'});
      final message = client.notifications('window/showMessage').single['params']! as Map;
      expect(message['type'], 2);
      expect(message['message'], allOf(contains('"label"'), contains('test/a.dart:1, '), contains('a.dart:5 and 2 more')));
    });

    test('code actions carry diagnostics and honor context.only', () async {
      await open('<p [unknownProp]="x"></p>');
      final diagnostic = {'range': range(0, 4, 0, 15), 'code': 'NG8002', 'message': 'x', 'severity': 1};
      final actions = await client.request('textDocument/codeAction', {
        'textDocument': textDocument(path),
        'range': range(0, 4, 0, 15),
        'context': {
          'diagnostics': [diagnostic],
        },
      }) as List;
      expect(actions.map((a) => (a as Map)['kind']), ['quickfix', 'refactor.extract']);
      final fix = actions.first as Map;
      expect(fix['title'], 'Remove unknownProp');
      expect(fix['diagnostics'], [diagnostic]);
      expect(serviceFor(pkg).log.last, 'getCodeActions $path [0:4-0:15] NG8002');

      final onlyRefactor = await client.request('textDocument/codeAction', {
        'textDocument': textDocument(path),
        'range': range(0, 0, 0, 0),
        'context': {
          'diagnostics': <Object>[],
          'only': ['refactor'],
        },
      }) as List;
      expect(onlyRefactor.map((a) => (a as Map)['title']), ['Extract to component']);
    });

    test('folding ranges, semantic tokens, symbols, signature help', () async {
      await open('@if (a) {\n  x\n}');
      expect(await client.request('textDocument/foldingRange', {'textDocument': textDocument(path)}), [
        {'startLine': 0, 'endLine': 2},
      ]);

      final tokens = await client.request('textDocument/semanticTokens/full', {'textDocument': textDocument(path)});
      // property+readonly kept, customThing dropped, variable+readonly kept
      // with its deltas re-based on the previous kept token.
      expect(tokens, {
        'data': [0, 0, 3, 9, 4, 1, 2, 5, 8, 4],
      });

      final symbols = await client.request('textDocument/documentSymbol', {'textDocument': textDocument(path)}) as List;
      final app = symbols.single as Map;
      expect(app['name'], 'App');
      expect(app['kind'], 5);
      expect(app['selectionRange'], app['range']);
      expect((app['children']! as List).single, containsPair('kind', 23));

      final help = await client.request('textDocument/signatureHelp', at(0, 5)) as Map;
      expect(help['activeParameter'], 1);
      expect(((help['signatures']! as List).single as Map)['parameters'], [
        {
          'label': [7, 16],
        },
        {
          'label': [18, 28],
        },
      ]);
    });

    test('flat document symbols for clients without hierarchy support', () async {
      await open('x', capabilities: const {});
      final symbols = await client.request('textDocument/documentSymbol', {'textDocument': textDocument(path)}) as List;
      expect(symbols.map((s) => ((s as Map)['name'], s['containerName'])), [('App', null), ('@if', 'App')]);
    });

    test('selection ranges are chained innermost first', () async {
      await open('<p>{{ name }}</p>\n');
      final result = await client.request('textDocument/selectionRange', {
        'textDocument': textDocument(path),
        'positions': [pos(0, 7), pos(1, 0)],
      }) as List;
      final first = result[0] as Map;
      expect(first['range'], range(0, 6, 0, 10));
      final parent = first['parent']! as Map;
      expect(parent['range'], range(0, 0, 0, 1000));
      expect((parent['parent']! as Map)['range'], range(0, 0, 1, 0));
      // No ranges at the position: an empty range there.
      expect(result[1], {'range': range(1, 0, 1, 0)});
    });

    test('linked editing ranges and inlay hints', () async {
      await open('<div>x</div>');
      expect(await client.request('textDocument/linkedEditingRange', at(0, 2)), {
        'ranges': [range(0, 1, 0, 4), range(0, 8, 0, 11)],
        'wordPattern': r'[-_.:\w$]+',
      });
      expect(await client.request('textDocument/linkedEditingRange', at(0, 5)), isNull);
      final hints = await client.request('textDocument/inlayHint', {
        'textDocument': textDocument(path),
        'range': range(0, 0, 0, 12),
      }) as List;
      expect(hints, [
        {'position': pos(0, 0), 'label': ': String', 'kind': 1, 'paddingLeft': true},
        {'position': pos(0, 0), 'label': 'value:', 'kind': 2, 'paddingRight': true},
      ]);
    });

    test('ngx/... template requests and the "Go to component" code lens', () async {
      await open('<p></p>');
      final component = pathIn(pkg, 'lib/app.dart');
      File(component)
        ..createSync(recursive: true)
        ..writeAsStringSync(componentSource);
      final components = await client.request('ngx/getComponentsWithTemplateFile', {'textDocument': textDocument(path)});
      expect(components, [
        {'uri': pathToUri(component), 'range': range(2, 6, 2, 9)},
      ]);
      final template = await client.request('ngx/getTemplateLocationForComponent', {
        'textDocument': textDocument(component),
        'position': pos(2, 7),
      });
      expect(template, {'uri': pathToUri(path), 'range': range(0, 0, 0, 0)});
      expect(await client.request('ngx/isInNgxProject', {'textDocument': textDocument(path)}), isTrue);

      final lenses = await client.request('textDocument/codeLens', {'textDocument': textDocument(path)}) as List;
      final resolved = await client.request('codeLens/resolve', lenses.single) as Map;
      expect(resolved['command'], {'command': 'ngx.goToComponentWithTemplateFile', 'title': 'Go to component'});
    });

    test('a request cancelled before it runs is answered with RequestCancelled', () async {
      await open('{{ name }}');
      await client.request('textDocument/hover', at(0, 4)); // project is loaded
      final id = client.nextId();
      final response = client.requestRaw('textDocument/hover', at(0, 4), id);
      client.notify(r'$/cancelRequest', {'id': id});
      final error = (await response)['error']! as Map;
      expect(error['code'], ErrorCodes.requestCancelled);
      expect(serviceFor(pkg).log.where((l) => l.startsWith('getQuickInfo')), hasLength(1));
    });
  });

  group('workspace', () {
    test('on-disk changes reach every project; open files are left to the editor', () async {
      final pkg = createPackage(tmp, 'app', {'lib/a.html': 'unknownProp', 'lib/b.html': ''});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [pkg.path]);
      final a = pathIn(pkg, 'lib/a.html');
      final b = pathIn(pkg, 'lib/b.html');
      client.didOpen(a, 'unknownProp');
      await client.diagnosticsFor(pathToUri(a));
      client.notify('workspace/didChangeWatchedFiles', {
        'changes': [
          {'uri': pathToUri(a), 'type': 2},
          {'uri': pathToUri(b), 'type': 2},
          {'uri': pathToUri(pathIn(pkg, 'README.md')), 'type': 2},
        ],
      });
      await client.diagnosticsFor(pathToUri(a));
      final log = serviceFor(pkg).log;
      expect(log, contains('fileChangedOnDisk $b'));
      expect(log, isNot(contains('fileChangedOnDisk $a')));
      expect(log.where((l) => l.contains('README')), isEmpty);
    });

    test('a pubspec.yaml change recreates the project and reopens its documents', () async {
      final pkg = createPackage(tmp, 'app', {});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [pkg.path]);
      final a = pathIn(pkg, 'lib/a.html');
      client.didOpen(a, 'unknownProp');
      await client.diagnosticsFor(pathToUri(a));
      client.notify('workspace/didChangeWatchedFiles', {
        'changes': [
          {'uri': pathToUri(pathIn(pkg, 'pubspec.yaml')), 'type': 2},
        ],
      });
      await client.diagnosticsFor(pathToUri(a));
      expect(FakeNgxLanguageService.instances, hasLength(2));
      expect(FakeNgxLanguageService.instances.last.isOpen(a), isTrue);

      // The package drops ngx_next: its documents leave the language service.
      File(pathIn(pkg, 'pubspec.yaml')).writeAsStringSync('name: app\n');
      client.notify('workspace/didChangeWatchedFiles', {
        'changes': [
          {'uri': pathToUri(pathIn(pkg, 'pubspec.yaml')), 'type': 2},
        ],
      });
      final cleared = await client.diagnosticsFor(pathToUri(a));
      expect(cleared['diagnostics'], isEmpty);
      expect(FakeNgxLanguageService.instances, hasLength(2));
    });

    test('removing a workspace folder disposes its idle projects', () async {
      final a = createPackage(tmp, 'a', {'lib/x.html': ''});
      client = LspTestClient.inMemory();
      await client.initialize(workspaceFolders: [a.path]);
      await client.request('textDocument/hover', {
        'textDocument': textDocument(pathIn(a, 'lib/x.html')),
        'position': pos(0, 0),
      });
      expect(FakeNgxLanguageService.instances, hasLength(1));
      client.notify('workspace/didChangeWorkspaceFolders', {
        'event': {
          'added': <Object>[],
          'removed': [
            {'uri': pathToUri(a.path), 'name': 'a'},
          ],
        },
      });
      await client.request('textDocument/hover', {
        'textDocument': textDocument(pathIn(a, 'lib/x.html')),
        'position': pos(0, 0),
      });
      // The next request had to create a new service.
      expect(FakeNgxLanguageService.instances, hasLength(2));
    });
  });
}
