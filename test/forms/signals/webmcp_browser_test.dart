// Port of angular/packages/forms/signals/test/web/webmcp.spec.ts.
@TestOn('browser')
library;

import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/forms/signals/webmcp/tokens.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import '../../core/webmcp/webmcp_mock.dart';

Matcher _failsWith(String message) => throwsA(predicate((Object e) => '$e'.contains(message), 'contains "$message"'));

void main() {
  registerTestBedHooks(setUp, tearDown);

  late ModelContextMock modelContext;
  setUp(() => modelContext = installWebMcpMock());
  tearDown(uninstallWebMcpMock);

  Future<void> createForm(
    Map<String, Object?> model,
    String tool, {
    SchemaFn<Map<String, Object?>>? schema,
    FormSubmitOptions<Map<String, Object?>>? submission,
    WritableSignal<Map<String, Object?>>? signalModel,
  }) {
    TestBed.runInInjectionContext(() => form<Map<String, Object?>>(
        signalModel ?? signal(model),
        schema,
        FormOptions(
            submission: submission,
            experimentalWebMcpTool: WebMcpToolOptions(name: tool, description: 'A test form tool'))));
    return TestBed.inject<ApplicationRef>(ApplicationRef).whenStable();
  }

  group('with provideExperimentalWebMcpForms()', () {
    setUp(() => TestBed.configureTestingModule(providers: [provideExperimentalWebMcpForms()]));

    test('infers the schema and registers the form as a tool', () async {
      await createForm({
        'name': 'John',
        'age': 30,
        'isActive': true,
        'hobbies': ['reading', 'coding'],
        'address': {'city': 'Sunnyvale', 'zip': 94089},
      }, 'testFormTool');
      final tool = modelContext.tool('testFormTool');
      expect(tool['description'], 'A test form tool');
      expect(tool['annotations'], {'readOnlyHint': false, 'untrustedContentHint': false, 'debugging': false});
      expect(tool['inputSchema'], {
        'type': 'object',
        'properties': {
          'name': {'type': 'string'},
          'age': {'type': 'number'},
          'isActive': {'type': 'boolean'},
          'hobbies': {
            'type': 'array',
            'items': {'type': 'string'}
          },
          'address': {
            'type': 'object',
            'properties': {
              'city': {'type': 'string'},
              'zip': {'type': 'number'}
            },
            'required': <Object?>[],
            'additionalProperties': false,
          },
        },
        'required': <Object?>[],
        'additionalProperties': false,
      });
    });

    test('infers the required validators', () async {
      await createForm({
        'name': 'John',
        'age': 30,
        'address': {'city': 'Sunnyvale', 'zip': 94089},
      }, 'requiredTestTool', schema: (p) {
        required(p['name']);
        required(p['address']['city']);
      });
      final schema = modelContext.tool('requiredTestTool')['inputSchema']! as Map<String, Object?>;
      expect(schema['required'], ['name']);
      expect(((schema['properties']! as Map)['address'] as Map)['required'], ['city']);
    });

    test('fills out and submits the form', () async {
      final model = signal<Map<String, Object?>>({'name': '', 'age': 0});
      var submitted = 0;
      await createForm(const {}, 'tool', signalModel: model, submission: FormSubmitOptions(action: (_, __) async {
        submitted++;
        return null;
      }));
      final result = await modelContext.executeTool('tool', {'name': 'Alice', 'age': 25});
      expect(model(), {'name': 'Alice', 'age': 25});
      expect(submitted, 1);
      expect(result, {'success': true});
    });

    test('returns the errors of the validation', () async {
      await createForm({
        'name': {'first': ''}
      }, 'tool',
          schema: (p) => required(p['name']['first'], message: 'First name is required'),
          submission: FormSubmitOptions(action: (_, __) async => null));
      expect(
          await modelContext.executeTool('tool', {
            'name': {'first': ''}
          }),
          {
            'success': false,
            'errors': ['name.first: First name is required']
          });
    });

    test('returns the errors of the submit action', () async {
      await createForm({'name': ''}, 'tool',
          submission: FormSubmitOptions(
              action: (_, __) async => ValidationError('submit-failed', message: 'Database write failed')));
      expect(await modelContext.executeTool('tool', {'name': ''}), {
        'success': false,
        'errors': ['Database write failed']
      });
    });

    test('fails if the submit action throws', () async {
      await createForm({'name': ''}, 'tool',
          submission: FormSubmitOptions(action: (_, __) async => throw StateError('Database connection lost')));
      await expectLater(modelContext.executeTool('tool', {'name': ''}), _failsWith('Database connection lost'));
    });

    for (final (kind, value) in [('null', null), ('an empty list', <String>[]), ('an unsupported type', #symbol)]) {
      test('fails if the schema cannot be inferred from $kind', () async {
        final register = TestBed.inject<RegisterWebMcpForm>(REGISTER_WEBMCP_FORM);
        final registered = TestBed.runInInjectionContext(() => register(
            form<Map<String, Object?>>(signal({'value': value})),
            const WebMcpToolOptions(name: 'tool', description: 'A tool')));
        final failure = expectLater(registered, _failsWith('Could not accurately infer WebMCP schema'));
        TestBed.inject<ApplicationRef>(ApplicationRef).tick();
        await failure;
        expect(modelContext.toolNames, isEmpty);
      });
    }

    test('does not read the model while the form is created', () async {
      var ready = false;
      final model = linkedSignal<Map<String, Object?>>(() => ready ? {'id': 'a'} : throw StateError('not ready'));
      TestBed.runInInjectionContext(() => form<Map<String, Object?>>(model, null,
          const FormOptions(experimentalWebMcpTool: WebMcpToolOptions(name: 'tool', description: 'A tool'))));
      ready = true;
      await TestBed.inject<ApplicationRef>(ApplicationRef).whenStable();
      expect(modelContext.toolNames, ['tool']);
    });
  });

  test('fails if the form is a tool without provideExperimentalWebMcpForms()', () {
    expect(() => createForm({'name': ''}, 'orphanTool'), _failsWith('Cannot register form "orphanTool"'));
  });
}
