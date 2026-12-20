// Port of angular/packages/core/test/webmcp/{declare_tool,provide_tools}_spec.ts.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/router.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import '../after_render/components.ngx.dart';
import 'webmcp_mock.dart';

class _TestService {}

WebMcpToolDescriptor _tool(WebMcpToolExecute execute, {String name = 'testTool'}) => WebMcpToolDescriptor(
      name: name,
      description: 'A test tool',
      inputSchema: const {'type': 'object', 'properties': <String, Object?>{}},
      execute: execute,
    );

void main() {
  registerTestBedHooks(setUp, tearDown);

  late ModelContextMock modelContext;
  setUp(() => modelContext = installWebMcpMock());
  tearDown(uninstallWebMcpMock);

  group('declareExperimentalWebMcpTool', () {
    late EnvironmentInjector injector;
    setUp(() => injector = Injector.create(providers: const []));

    test('registers a tool', () async {
      Map<String, Object?>? received;
      await declareExperimentalWebMcpTool(
          WebMcpToolDescriptor(
            name: 'testTool',
            title: 'Test',
            description: 'A test tool',
            inputSchema: const {
              'type': 'object',
              'properties': {
                'arg': {'type': 'string'}
              },
            },
            annotations: const WebMcpToolAnnotations(readOnlyHint: true),
            execute: (args, client) {
              received = args;
              return {
                'content': [
                  {'type': 'text', 'text': 'Hello!'}
                ]
              };
            },
          ),
          injector);
      expect(modelContext.tool('testTool'), {
        'name': 'testTool',
        'title': 'Test',
        'description': 'A test tool',
        'inputSchema': {
          'type': 'object',
          'properties': {
            'arg': {'type': 'string'}
          },
        },
        'annotations': {'readOnlyHint': true},
      });

      final result = await modelContext.executeTool('testTool', {
        'arg': 'foo',
        'list': [
          1,
          {'a': 1.5}
        ],
      });
      expect(received, {
        'arg': 'foo',
        'list': [
          1,
          {'a': 1.5}
        ],
      });
      expect((received!['list']! as List<Object?>).last, isA<Map<String, Object?>>());
      expect(result, {
        'content': [
          {'type': 'text', 'text': 'Hello!'}
        ]
      });
    });

    test('fails if the tool is already registered', () async {
      await declareExperimentalWebMcpTool(_tool((_, __) => null), injector);
      await expectLater(declareExperimentalWebMcpTool(_tool((_, __) => null), injector),
          throwsA(predicate((Object e) => '$e'.contains('already registered'))));
    });

    test('unregisters the tool when its injector is destroyed', () async {
      await declareExperimentalWebMcpTool(_tool((_, __) => null), injector);
      expect(modelContext.toolNames, ['testTool']);
      injector.destroy();
      expect(modelContext.toolNames, isEmpty);
    });

    test('uses the current injection context without an injector', () async {
      await runInInjectionContext(injector, () => declareExperimentalWebMcpTool(_tool((_, __) => null)));
      expect(modelContext.toolNames, ['testTool']);
      injector.destroy();
      expect(modelContext.toolNames, isEmpty);
    });

    test('fails outside an injection context without an injector', () async {
      await expectLater(declareExperimentalWebMcpTool(_tool((_, __) => null)),
          throwsA(isA<StateError>().having((e) => e.message, 'message', contains('NG0203'))));
      expect(modelContext.toolNames, isEmpty);
    });

    test('does nothing without WebMCP', () async {
      uninstallWebMcpMock();
      await declareExperimentalWebMcpTool(_tool((_, __) => null));
      // DOM clobbering.
      final form = web.document.createElement('form')..id = 'modelContext';
      (web.document as JSObject)['modelContext'] = form;
      await declareExperimentalWebMcpTool(_tool((_, __) => null));
    });

    test('aborts the signal of the tool when the injector is destroyed', () async {
      late WebMcpClient client;
      await declareExperimentalWebMcpTool(_tool((_, c) {
        client = c;
        return null;
      }), injector);
      await modelContext.executeTool('testTool');
      expect(client.signal.aborted, isFalse);
      injector.destroy();
      expect(client.signal.aborted, isTrue);
    });

    test('aborts the signal of the tool when the signal of the client aborts', () async {
      late WebMcpClient client;
      await declareExperimentalWebMcpTool(_tool((_, c) {
        client = c;
        return null;
      }), injector);
      final controller = web.AbortController();
      await modelContext.executeTool('testTool', const {}, controller.signal);
      expect(client.signal.aborted, isFalse);
      controller.abort();
      expect(client.signal.aborted, isTrue);
    });

    test('executes the tool in an injection context', () async {
      final injector = Injector.create(providers: [FactoryProvider(_TestService, _TestService.new)]);
      _TestService? service;
      await declareExperimentalWebMcpTool(_tool((_, __) {
        service = inject<_TestService>(_TestService);
        return null;
      }), injector);
      await modelContext.executeTool('testTool');
      expect(service, isNotNull);
    });

    test('reports the error of the tool to the client', () async {
      await declareExperimentalWebMcpTool(_tool((_, __) => throw StateError('tool failed')), injector);
      await expectLater(modelContext.executeTool('testTool'),
          throwsA(predicate((Object e) => '$e'.contains('tool failed'))));
    });
  });

  group('provideExperimentalWebMcpTools', () {
    test('registers the tools until the injector is destroyed', () async {
      var executed = 0;
      final injector = createEnvironmentInjector([
        provideExperimentalWebMcpTools([_tool((_, __) => executed++)])
      ], TestBed.inject<EnvironmentInjector>(EnvironmentInjector));
      expect(modelContext.toolNames, ['testTool']);
      await modelContext.executeTool('testTool');
      expect(executed, 1);
      injector.destroy();
      expect(modelContext.toolNames, isEmpty);
    });

    test('works with route providers', () async {
      TestBed.configureTestingModule(providers: [
        provideRouter([
          Route(path: 'test', component: HookCmpNgDef, providers: [
            provideExperimentalWebMcpTools([_tool((_, __) => null, name: 'routeTool')]),
          ]),
        ], [
          withAutoCleanupInjectors()
        ]),
      ]);
      final router = TestBed.inject<Router>(Router);
      await TestBed.createComponent(HookCmpNgDef).whenStable();
      expect(modelContext.toolNames, isEmpty);
      await router.navigateByUrl('/test');
      expect(modelContext.toolNames, ['routeTool']);
      await router.navigateByUrl('/');
      expect(modelContext.toolNames, isEmpty);
    });
  });
}
