// Port of angular/packages/forms/signals/test/node/api/debounce.spec.ts.
import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/field/node.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

Future<void> forever(FieldContext<Object?> c, FormAbortSignal s) => Completer<void>().future;

Future<void> timeout(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

/// Submit options whose action only observes the form (returns no errors).
FormSubmitOptions<M> action(void Function(FieldTree<M> f) fn) => FormSubmitOptions<M>(action: (f, d) async {
      fn(f);
      return null;
    });

void main() {
  group('debounce', () {
    group('by duration', () {
      test('should synchronize value immediately if non-positive', () {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 0), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.controlValue(), '1600 Amphitheatre Pkwy');
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize value after duration', () async {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 1), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.controlValue(), '1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        await timeout(5);
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('accepts a Duration', () async {
        final f =
            form(signal<M>({'street': ''}), (a) => debounce(a['street'], const Duration(milliseconds: 1)), opts());
        f['street']().controlValue.set('x');
        expect(f['street']().value(), '');
        await timeout(5);
        expect(f['street']().value(), 'x');
      });

      test('should synchronize value immediately on touch', () {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 1), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        street.markAsTouched();
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize the value before running the submit action', () async {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 500), opts());
        Object? submittedStreet;
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        await submit(f, action((form) => submittedStreet = form['street']().value()));
        expect(submittedStreet, '1600 Amphitheatre Pkwy');
      });
    });

    group('by function', () {
      test('should synchronize value immediately by default', () {
        final f = form(signal<M>({'street': ''}),
            (a) => debounce(a['street'], (FieldContext<Object?> c, FormAbortSignal s) {}), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize value immediately on touch', () {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], forever), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        street.markAsTouched();
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize value after future completes', () async {
        final c = Completer<void>();
        final f = form(signal<M>({'street': ''}),
            (a) => debounce(a['street'], (FieldContext<Object?> x, FormAbortSignal s) => c.future), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        c.complete();
        await c.future;
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize value after most recently returned future completes', () async {
        final first = Completer<void>();
        final second = Completer<void>();
        final results = [first.future, second.future];
        var i = 0;
        final f = form(signal<M>({'street': ''}),
            (a) => debounce(a['street'], (FieldContext<Object?> x, FormAbortSignal s) => results[i++]), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        street.controlValue.set('2000 N Shoreline Blvd');
        expect(street.value(), '');
        first.complete();
        await first.future;
        expect(street.value(), '');
        second.complete();
        await second.future;
        expect(street.value(), '2000 N Shoreline Blvd');
      });

      test('should be ignored if value is directly set before it completes', () async {
        final c = Completer<void>();
        final f = form(signal<M>({'street': ''}),
            (a) => debounce(a['street'], (FieldContext<Object?> x, FormAbortSignal s) => c.future), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        street.value.set('2000 N Shoreline Blvd');
        expect(street.value(), '2000 N Shoreline Blvd');
        expect(street.controlValue(), '2000 N Shoreline Blvd');
        c.complete();
        await c.future;
        expect(street.value(), '2000 N Shoreline Blvd');
      });

      group('abort signal', () {
        test('should be aborted if control value is set again', () async {
          final c = Completer<void>();
          var aborts = 0;
          final f = form(signal<M>({'street': ''}), (a) {
            debounce(a['street'], (FieldContext<Object?> x, FormAbortSignal s) {
              s.addListener(() => aborts++);
              return c.future;
            });
          }, opts());
          final street = f['street']();
          street.controlValue.set('1600 Amphitheatre Pkwy');
          expect(aborts, 0);
          street.controlValue.set('2000 N Shoreline Blvd');
          expect(aborts, 1);
          c.complete();
          await c.future;
          expect(street.value(), '2000 N Shoreline Blvd');
        });

        test('should be aborted on touch', () {
          var aborts = 0;
          final f = form(signal<M>({'street': ''}), (a) {
            debounce(a['street'], (FieldContext<Object?> x, FormAbortSignal s) {
              s.addListener(() => aborts++);
              return forever(x, s);
            });
          }, opts());
          final street = f['street']();
          street.controlValue.set('1600 Amphitheatre Pkwy');
          expect(aborts, 0);
          street.markAsTouched();
          expect(aborts, 1);
          expect(street.value(), '1600 Amphitheatre Pkwy');
        });
      });
    });

    group('until blurred', () {
      test('should synchronize value immediately on touch', () {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 'blur'), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        street.markAsTouched();
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should be ignored if value is directly set before blur', () {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 'blur'), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        street.value.set('2000 N Shoreline Blvd');
        expect(street.controlValue(), '2000 N Shoreline Blvd');
        street.markAsTouched();
        expect(street.value(), '2000 N Shoreline Blvd');
      });

      test('should synchronize descendant values when an ancestor is touched', () {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 'blur'), opts());
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        f().markAsTouched();
        expect(f['street']().value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize the value of a disabled field when it is touched', () {
        final locked = signal(false);
        final f = form(signal<M>({'street': ''}), (a) {
          debounce(a['street'], 'blur');
          disabled(a['street'], when: (_) => locked());
        }, opts());
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        locked.set(true);
        f['street']().markAsTouched();
        expect(f['street']().value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize values below a hidden field when an ancestor is touched', () {
        final showAddress = signal(true);
        final f = form(
            signal<M>({
              'address': <String, Object?>{'street': ''},
            }), (u) {
          debounce(u['address']['street'], 'blur');
          hidden(u['address'], when: (_) => !showAddress());
        }, opts());
        final street = f['address']['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        showAddress.set(false);
        f().markAsTouched();
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('should synchronize descendant values before running the submit action', () async {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a['street'], 'blur'), opts());
        Object? submittedStreet;
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        await submit(f, action((form) => submittedStreet = form['street']().value()));
        expect(submittedStreet, '1600 Amphitheatre Pkwy');
      });

      test('should not create the fields of a hidden subtree when an ancestor is touched', () {
        final f = form(
            signal<M>({
              'address': <String, Object?>{'street': ''},
            }),
            (u) => hidden(u['address'], when: (_) => true),
            opts());
        f().markAsTouched();
        expect((f['address'] as FieldNode).structure.areChildrenMaterialized(), isFalse);
      });

      test('should not run the submit action when a synchronized descendant value is invalid', () async {
        final f = form(signal<M>({'street': '1600 Amphitheatre Pkwy'}), (a) {
          debounce(a['street'], 'blur');
          required(a['street']);
        }, opts());
        var called = false;
        f['street']().controlValue.set('');
        expect(await submit(f, action((form) => called = true)), isFalse);
        expect(called, isFalse);
        expect(f['street']().errors().map((e) => e.kind), ['required']);
      });

      test('should synchronize the values of sibling fields before running the submit action', () async {
        final f = form(signal<M>({'street': '', 'city': ''}), (a) {
          debounce(a['street'], 'blur');
          debounce(a['city'], 'blur');
        }, opts());
        Object? submitted;
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        f['city']().controlValue.set('Mountain View');
        await submit(f, action((form) => submitted = form().value()));
        expect(submitted, {'street': '1600 Amphitheatre Pkwy', 'city': 'Mountain View'});
      });
    });

    group('inheritance', () {
      test('should inherit debounce from parent', () async {
        final f = form(signal<M>({'street': ''}), (a) => debounce(a, 1), opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '');
        await timeout(5);
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });

      test('can override inherited debounce', () {
        final f = form(signal<M>({'street': ''}), (a) {
          debounce(a, 1);
          debounce(a['street'], 0);
        }, opts());
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        expect(f['street']().value(), '1600 Amphitheatre Pkwy');
      });

      test("should not affect parent's debounce", () async {
        final f = form(signal<M>({'street': ''}), (a) {
          debounce(a, 1);
          debounce(a['street'], 0);
        }, opts());
        f().controlValue.set({'street': '1600 Amphitheatre Pkwy'});
        expect(f().controlValue(), {'street': '1600 Amphitheatre Pkwy'});
        expect(f().value(), {'street': ''});
        await timeout(5);
        expect(f().value(), {'street': '1600 Amphitheatre Pkwy'});
      });

      test("should not affect a sibling's debounce", () async {
        final f = form(signal<M>({'street': '', 'city': ''}), (a) => debounce(a['street'], 1), opts());
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        expect(f().value(), {'street': '', 'city': ''});
        f['city']().controlValue.set('Mountain View');
        expect(f().value(), {'street': '', 'city': 'Mountain View'});
        await timeout(5);
        expect(f().value(), {'street': '1600 Amphitheatre Pkwy', 'city': 'Mountain View'});
      });
    });

    group('aggregation', () {
      test('should apply the last debounce rule', () {
        final f = form(signal<M>({'street': '', 'city': ''}), (a) {
          debounce(a['street'], 1);
          debounce(a['street'], 0);
        }, opts());
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        expect(f['street']().value(), '1600 Amphitheatre Pkwy');
      });

      test('should apply the last debounce rule from schemas', () async {
        void schema1(SchemaPath<M> a) => debounce(a['street'], 0);
        void schema2(SchemaPath<M> a) => debounce(a['street'], 1);
        final f = form(signal<M>({'street': '', 'city': ''}), (a) {
          schema1(a);
          schema2(a);
        }, opts());
        f['street']().controlValue.set('1600 Amphitheatre Pkwy');
        expect(f['street']().value(), '');
        await timeout(5);
        expect(f['street']().value(), '1600 Amphitheatre Pkwy');
      });

      test('should apply the last debounce rule from conditional schemas', () {
        final debounced = signal(false);
        final f = form(signal<M>({'street': '', 'city': ''}), (a) {
          applyWhenValue(a, (_) => debounced(), (a) => debounce(a['street'], 0));
          applyWhenValue(a, (_) => debounced(), (a) => debounce(a['street'], 1));
        }, opts());
        final street = f['street']();
        street.controlValue.set('1600 Amphitheatre Pkwy');
        expect(street.value(), '1600 Amphitheatre Pkwy');
        debounced.set(true);
        street.controlValue.set('2000 N Shoreline Blvd');
        expect(street.value(), '1600 Amphitheatre Pkwy');
      });
    });
  });
}
