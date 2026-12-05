// Port of angular/packages/forms/signals/test/node/submit.spec.ts.
import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

FormSubmitOptions<T> act<T>(Future<Object?> Function(FieldTree<T> field, SubmitDetail detail) action,
        {void Function(FieldTree<T> field, SubmitDetail detail)? onInvalid,
        IgnoreValidators ignoreValidators = IgnoreValidators.pending}) =>
    FormSubmitOptions<T>(action: action, onInvalid: onInvalid, ignoreValidators: ignoreValidators);

AsyncValidatorOptions<T, Object, Object?> pendingValidator<T>(Future<Object?> loader,
        {MapToErrorsFn<T, Object?>? onSuccess}) =>
    AsyncValidatorOptions<T, Object, Object?>(
      params: (ctx) => ctx.value() ?? '',
      factory: (p) => resource<Object?, Object>(params: (_) => p(), loader: (_) => loader),
      onSuccess: onSuccess ?? (r, ctx) => null,
      onError: (e, ctx) => null,
    );

void main() {
  group('submit', () {
    test('fails fast on invalid form', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), (name) => required(name['first']), opts());
      expect(await submit(f, act<M>((form, d) async => fail('Submit action should run not on invalid form'))), false);
      expect(errs(f['first']().errors()), [err('required', f['first'])]);
    });

    group('while pending', () {
      test('should not block', () async {
        final f =
            form(signal(''), (p) => validateAsync(p, pendingValidator<String>(Completer<Object?>().future)), opts());
        expect(f().pending(), true);
        var called = false;
        expect(
            await submit(f, act<String>((f, d) async {
              called = true;
              return null;
            })),
            true);
        expect(f().pending(), true);
        expect(called, true);
      });

      test('should retain submit errors after pending validation resolves', () async {
        final c = Completer<Object?>();
        final f = form(
            signal('foo'),
            (p) =>
                validateAsync(p, pendingValidator<String>(c.future, onSuccess: (r, ctx) => ValidationError('async'))),
            opts());
        await submit(f, act<String>((f, d) async => ValidationError('submit')));
        expect(f().errorSummary().map((e) => e.kind), ['submit']);
        c.complete(true);
        await whenStable();
        expect(f().errorSummary().map((e) => e.kind), ['submit']);
      });

      test('should resolve pending validation on subfield', () async {
        final c = Completer<Object?>();
        final f = form(signal<M>({'first': 'foo', 'last': 'bar'}), (p) {
          validateAsync(p.child<String>('first'),
              pendingValidator<String>(c.future, onSuccess: (r, ctx) => ValidationError('async')));
        }, opts());
        await submit(f, act<M>((f, d) async => ValidationError('submit')));
        expect(f().errorSummary().map((e) => e.kind), ['submit']);
        c.complete(true);
        await whenStable();
        expect(errs(f().errorSummary()), [err('submit', f), err('async', f['first'])]);
      });

      test('should resolve pending validation after successful submit', () async {
        final c = Completer<Object?>();
        final f = form(
            signal('foo'),
            (p) =>
                validateAsync(p, pendingValidator<String>(c.future, onSuccess: (r, ctx) => ValidationError('async'))),
            opts());
        await submit(f, act<String>((f, d) async => null));
        expect(f().errorSummary(), isEmpty);
        c.complete(true);
        await whenStable();
        expect(f().errorSummary().map((e) => e.kind), ['async']);
      });
    });

    test('maps error to a field', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), (name) {
        required(name['first'], when: (ctx) => ctx.valueOf(name['last']) != '');
      }, opts());
      expect(await submit(f, act<M>((field, d) async => ValidationError('lastName', fieldTree: field['last']))), false);
      expect(errs(f['last']().errors()), [err('lastName', f['last'])]);
    });

    test('maps errors to multiple fields', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), null, opts());
      expect(
          await submit(
              f,
              act<M>((field, d) async => [
                    ValidationError('firstName', fieldTree: field['first']),
                    ValidationError('lastName', fieldTree: field['last']),
                    ValidationError('lastName2', fieldTree: field['last']),
                  ])),
          false);
      expect(errs(f['first']().errors()), [err('firstName', f['first'])]);
      expect(errs(f['last']().errors()), [err('lastName', f['last']), err('lastName2', f['last'])]);
    });

    test('can read value from field state', () async {
      final initialValue = <String, Object?>{'first': 'meow', 'last': 'wuf'};
      final f = form(signal<M>(initialValue), null, opts());
      Object? seen;
      expect(
          await submit(f, act<M>((form, d) async {
            seen = form().value();
            return null;
          })),
          true);
      expect(identical(seen, initialValue), isTrue);
    });

    test('maps untargeted errors to form root', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), null, opts());
      expect(await submit(f, act<M>((field, d) async => ValidationError('custom'))), false);
      expect(errs(f().errors()), [err('custom', f)]);
    });

    test('marks the form as submitting', () async {
      final f = form(signal<M>({'first': 'meow', 'last': 'wuf'}), null, opts());
      expect(f().submitting(), false);
      final c = Completer<Object?>();
      final result = submit(f, act<M>((f, d) => c.future));
      expect(f().submitting(), true);
      c.complete(<ValidationError>[]);
      expect(await result, true);
      expect(f().submitting(), false);
    });

    test('prohibits concurrent submits', () async {
      final f = form(signal(0), null, opts());
      final c = Completer<Object?>();
      var calls = 0;
      final options = act<int>((f, d) {
        calls++;
        return c.future;
      });
      final result1 = submit(f, options);
      expect(f().submitting(), true);
      final result2 = submit(f, options);
      expect(await result2, false);
      expect(calls, 1);
      c.complete(null);
      expect(await result1, true);
      expect(f().submitting(), false);
    });

    test('marks descendants as submitting', () async {
      final f = form(
          signal<M>({
            'a': <String, Object?>{'b': 12},
          }),
          null,
          opts());
      expect(f['a']['b']().submitting(), false);
      final c = Completer<Object?>();
      final result = submit(f, act<M>((f, d) => c.future));
      expect(f['a']['b']().submitting(), true);
      c.complete(<ValidationError>[]);
      expect(await result, true);
    });

    test('marks the form and descendants as touched', () async {
      final f = form(
          signal<M>({
            'a': <String, Object?>{'b': 12},
          }),
          null,
          opts());
      expect(f().touched(), false);
      expect(await submit(f, act<M>((f, d) async => <ValidationError>[])), true);
      expect(f().touched(), true);
      expect(f['a']['b']().touched(), true);
    });

    test('works on child fields', () async {
      final f = form(signal<M>({'first': 'meow', 'last': 'wuf'}), (name) {
        required(name['first'], when: (ctx) => ctx.valueOf(name['last']) != '');
      }, opts());
      Object? rootValue;
      Object? submittedValue;
      expect(
          await submit(f.child<String>('first'), act<String>((_, d) async {
            rootValue = d.root().value();
            submittedValue = d.submitted().value();
            return ValidationError('lastName');
          })),
          false);
      expect(rootValue, {'first': 'meow', 'last': 'wuf'});
      expect(submittedValue, 'meow');
    });

    test('recovers from errors thrown by submit action', () async {
      final f = form(signal(0), null, opts());
      final c = Completer<Object?>();
      final submitFuture = submit(f, act<int>((f, d) => c.future));
      expect(f().submitting(), true);
      final error = StateError('submit failed');
      c.completeError(error);
      await expectLater(submitFuture, throwsA(same(error)));
      expect(f().submitting(), false);
    });

    test('errors are cleared on edit', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), null, opts());
      expect(
          await submit(
              f,
              act<M>((form, d) async => [
                    ValidationError('submit', fieldTree: f['first']),
                    ValidationError('submit', fieldTree: f['last']),
                  ])),
          false);
      expect(errs(f['first']().errors()), [err('submit', f['first'])]);
      expect(errs(f['last']().errors()), [err('submit', f['last'])]);
      f['first']().value.set('Hello');
      expect(f['first']().errors(), isEmpty);
      expect(errs(f['last']().errors()), [err('submit', f['last'])]);
    });

    for (final (name, rule) in <(String, void Function(SchemaPath<Object?>, LogicFn<Object?, bool>))>[
      ('disabled', (p, when) => disabled(p, when: when)),
      ('hidden', (p, when) => hidden(p, when: when)),
      ('readonly', (p, when) => readonly(p, when: when)),
    ]) {
      test('does not mark $name fields as touched', () async {
        final f = form(signal<M>({'first': '', 'last': ''}), (n) {
          rule(n['first'], (ctx) => ctx.valueOf(n['last']) == '');
        }, opts());
        expect(f['first']().touched(), false);
        await submit(f, act<M>((f, d) async => <ValidationError>[]));
        expect(f['first']().touched(), false);
        expect(f['last']().touched(), true);
        f['last']().value.set('Doe');
        expect(f['first']().touched(), false);
      });
    }

    test('calls onInvalid when form is invalid', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), (name) => required(name['first']), opts());
      FieldTree<M>? invalidField;
      SubmitDetail? invalidDetail;
      expect(
          await submit(
              f,
              act<M>((f, d) async => fail('Submit action should run not on invalid form'), onInvalid: (field, detail) {
                invalidField = field;
                invalidDetail = detail;
              })),
          false);
      expect(identical(invalidField, f), isTrue);
      expect(identical(invalidDetail!.root, f), isTrue);
      expect(identical(invalidDetail!.submitted, f), isTrue);
    });

    test('runs action on invalid form with ignoreValidators: all', () async {
      final f = form(signal<M>({'first': '', 'last': ''}), (name) => required(name['first']), opts());
      var called = false;
      expect(
          await submit(
              f,
              act<M>((f, d) async {
                called = true;
                return null;
              }, ignoreValidators: IgnoreValidators.all)),
          true);
      expect(called, true);
      expect(errs(f['first']().errors()), [err('required', f['first'])]);
    });

    test('fails with pending validators with ignoreValidators: none', () async {
      final f =
          form(signal(''), (p) => validateAsync(p, pendingValidator<String>(Completer<Object?>().future)), opts());
      var called = false;
      final submitFuture = submit(
          f,
          act<String>((f, d) async {
            called = true;
            return null;
          }, ignoreValidators: IgnoreValidators.none));
      expect(f().submitting(), false);
      expect(called, false);
      expect(await submitFuture, false);
    });

    test('falls back to form-level submit options', () async {
      var called = false;
      final f = form(
          signal<M>({'first': '', 'last': ''}),
          (name) => required(name['first']),
          FormOptions<M>(
              injector: newInjector(),
              submission: act<M>((f, d) async {
                called = true;
                return null;
              })));
      f['first']().value.set('John');
      expect(await submit(f), true);
      expect(called, true);
    });

    test('throws when no submit options are provided', () async {
      final f = form(signal<M>({'first': ''}), null, opts());
      await expectLater(
          submit(f),
          throwsA(predicate((e) => '$e'.contains('Cannot submit form with no submit action. Specify the action when '
              'creating the form, or as an additional argument to `submit()`.'))));
    });

    test('overrides form-level submit options', () async {
      var defaultCalled = false;
      var overrideCalled = false;
      final f = form(
          signal<M>({'first': ''}),
          null,
          FormOptions<M>(
              injector: newInjector(),
              submission: act<M>((f, d) async {
                defaultCalled = true;
                return null;
              })));
      expect(
          await submit(f, act<M>((f, d) async {
            overrideCalled = true;
            return null;
          })),
          true);
      expect(defaultCalled, false);
      expect(overrideCalled, true);
    });

    test('uses the submitted field as the contextual field for options specified at submit time', () async {
      final f = form(signal<M>({'name': 'Alice'}), null, opts());
      List<Object?>? seen;
      expect(
          await submit(f.child<String>('name'), act<String>((field, d) async {
            seen = [field().value(), d.root().value(), d.submitted().value()];
            return null;
          })),
          true);
      expect(seen, [
        'Alice',
        {'name': 'Alice'},
        'Alice',
      ]);
    });

    test('uses the root field as the contextual field for options specified at form creation time', () async {
      List<Object?>? seen;
      final f = form(
          signal<M>({'name': 'Alice'}),
          null,
          FormOptions<M>(
              injector: newInjector(),
              submission: act<M>((field, d) async {
                seen = [field().value(), d.root().value(), d.submitted().value()];
                return null;
              })));
      expect(await submit(f.child<String>('name')), true);
      expect(seen, [
        {'name': 'Alice'},
        {'name': 'Alice'},
        'Alice',
      ]);
    });

    test('accepts a bare action function', () async {
      final f = form(signal<M>({'name': 'Alice'}), null, opts());
      expect(await submit(f, (FieldTree<M> field, SubmitDetail d) async => null), true);
    });
  });
}
