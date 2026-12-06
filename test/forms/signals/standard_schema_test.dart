// Port of angular/packages/forms/signals/test/node/api/validators/
// standard_schema.spec.ts. Zod is replaced by a small hand-written
// StandardSchemaV1 implementation; the typing-only specs are omitted.
import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

/// `z.object({key: z.string().min(n), ...})`, optionally async.
class MinLengths implements StandardSchemaV1<Object?> {
  MinLengths(this.mins, {this.isAsync = false});
  final Map<String, int> mins;
  final bool isAsync;

  @override
  FutureOr<StandardSchemaResult<Object?>> validate(Object? value) {
    final issues = <StandardSchemaIssue>[
      for (final e in mins.entries)
        if (((value as Map)[e.key] as String).length < e.value)
          StandardSchemaIssue('Too small: expected string to have >=${e.value} characters', [e.key]),
    ];
    final result =
        issues.isEmpty ? StandardSchemaResult<Object?>.success(value) : StandardSchemaResult<Object?>.failure(issues);
    return isAsync ? Future.value(result) : result;
  }
}

List<String?> issueMessages(List<ValidationError> errors) => [
      for (final e in errors)
        if (e is StandardSchemaValidationError) e.issue.message else 'unexpected ${e.kind}',
    ];

void main() {
  group('standard schema integration', () {
    test('should perform sync validation using a standard schema', () {
      final f = form(signal<M>({'first': '', 'last': ''}),
          (p) => validateStandardSchema(p, MinLengths({'first': 2, 'last': 3})), opts());
      expect(issueMessages(f['first']().errors()), ['Too small: expected string to have >=2 characters']);
      expect(issueMessages(f['last']().errors()), ['Too small: expected string to have >=3 characters']);
      expect(f['first']().errors().single.kind, 'standardSchema');
    });

    test('should perform async validation using a standard schema', () async {
      final f = form(signal<M>({'first': '', 'last': ''}),
          (p) => validateStandardSchema(p, MinLengths({'first': 2, 'last': 3}, isAsync: true)), opts());
      expect(f['first']().errors(), isEmpty);
      expect(f().pending(), isTrue);
      await whenStable();
      expect(issueMessages(f['first']().errors()), ['Too small: expected string to have >=2 characters']);
      expect(issueMessages(f['last']().errors()), ['Too small: expected string to have >=3 characters']);
    });

    test('should set the error message from the schema issue', () {
      final f = form(signal<M>({'first': ''}), (p) => validateStandardSchema(p, MinLengths({'first': 2})), opts());
      expect(f['first']().errors().single.message, 'Too small: expected string to have >=2 characters');
    });

    test('should support reactive schema using signal and computed', () {
      final min = signal(2);
      final schemaSignal = computed<StandardSchemaV1<Object?>>(() => MinLengths({'first': min()}));
      final f = form(signal<M>({'first': 'ab'}), (p) => validateStandardSchema(p, schemaSignal), opts());
      expect(f['first']().errors(), isEmpty);
      min.set(3);
      expect(issueMessages(f['first']().errors()), ['Too small: expected string to have >=3 characters']);
    });

    test('should support reactive schema using LogicFn with field context, and null to skip', () {
      final f = form(signal<M>({'first': 'a', 'strict': true}), (p) {
        validateStandardSchema<M>(
            p, (FieldContext<M> ctx) => ctx.valueOf(p['strict']) == true ? MinLengths({'first': 2}) : null);
      }, opts());
      expect(f['first']().errors(), hasLength(1));
      f['strict']().value.set(false);
      expect(f['first']().errors(), isEmpty);
    });

    test('should support an async validator alongside validateStandardSchema', () async {
      // The async validator's resource is created while the managed metadata
      // of a child field materializes inside a resource params function:
      // this must not throw NG0992.
      final model = signal<M>({'first': 'a'});
      late FieldTree<M> f;
      expect(() {
        f = form(model, (p) {
          validateStandardSchema(p, MinLengths({'first': 2}));
          validateAsync(
              p.child<String>('first'),
              AsyncValidatorOptions<String, String, bool>(
                params: (ctx) => ctx.value(),
                factory: (params) => resource<bool?, String>(params: (_) => params(), loader: (_) async => false),
                onSuccess: (ok, ctx) => ok ? null : ValidationError('server'),
                onError: (e, ctx) => null,
              ));
        }, opts());
      }, returnsNormally);
      await whenStable();
      // Async validation only runs once the field is valid synchronously.
      expect(f['first']().errors().map((e) => e.kind), ['standardSchema']);
      model.set({'first': 'ab'});
      await whenStable();
      expect(f['first']().errors().map((e) => e.kind), ['server']);
    });
  });
}
