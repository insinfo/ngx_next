// Port of angular/packages/forms/signals/test/node/compat/
// signal_form_control.spec.ts.
import 'dart:async';

import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:test/test.dart';

import '../test_util.dart';

late EnvironmentInjector _injector;

SignalFormControl<T> createSignalFormControl<T>(T initialValue, [SchemaFn<T>? schema]) =>
    SignalFormControl<T>(initialValue, schema, FormOptions<T>(injector: _injector));

Matcher throwsUnsupported(String message) =>
    throwsA(isA<SignalFormsError>().having((e) => e.message, 'message', contains(message)));

const _disableEnable = 'Imperatively changing enabled/disabled status in form control is not supported';
const _validators = 'Dynamically adding and removing validators is not supported';

void main() {
  setUp(() {
    _injector = newInjector();
  });

  group('SignalFormControl', () {
    group('value and state access', () {
      test('should have the same value as the signal', () {
        final form = createSignalFormControl(10);
        expect(form.value, 10);
        form.setValue(20);
        expect(form.value, 20);
      });

      test('should expose fieldTree', () {
        final form = createSignalFormControl(10);
        expect(form.fieldTree().value(), 10);
        form.setValue(20);
        expect(form.fieldTree().value(), 20);
      });

      test('should return value for getRawValue', () {
        final form = createSignalFormControl(10);
        expect(form.getRawValue(), 10);
      });
    });

    group('validation', () {
      test('should validate', () {
        final form = createSignalFormControl<String>('', (p) => required(p));
        expect(form.valid, false);
        form.setValue('pirojok');
        expect(form.valid, true);
        form.setValue('');
        expect(form.valid, false);
      });

      test('should expose validation errors through the errors getter', () {
        final form = createSignalFormControl<Object?>('', (p) => required(p));
        final errors = form.errors;
        expect(errors, isNotNull);
        expect(errors!['required'], isA<ValidationError>().having((e) => e.kind, 'kind', 'required'));

        form.setValue(1);
        expect(form.errors, isNull);
      });

      test('should expose pending status for async validators', () async {
        var deferred = Completer<List<ValidationError>>();
        void resolveNext(List<ValidationError> errors) {
          tick();
          deferred.complete(errors);
          deferred = Completer<List<ValidationError>>();
        }

        final form = createSignalFormControl<String>('initial', (p) {
          validateAsync<String, String, List<ValidationError>>(
            p,
            AsyncValidatorOptions<String, String, List<ValidationError>>(
              params: (ctx) => ctx.value(),
              factory: (params) => resource<List<ValidationError>?, String>(
                params: (_) => params(),
                loader: (_) => deferred.future,
              ),
              onSuccess: (errors, ctx) => errors,
              onError: (e, ctx) => null,
            ),
          );
        });

        expect(form.pending, true);
        expect(form.status, FormControlStatus.pending);

        resolveNext([]);
        await whenStable();

        expect(form.pending, false);
        expect(form.status, FormControlStatus.valid);

        form.setValue('invalid');

        expect(form.pending, true);
        expect(form.status, FormControlStatus.pending);

        resolveNext([ValidationError('async-invalid')]);
        await whenStable();

        expect(form.pending, false);
        expect(form.status, FormControlStatus.invalid);
        expect(form.errors?['async-invalid'], isA<ValidationError>().having((e) => e.kind, 'kind', 'async-invalid'));
      });

      test('should support disabled via rules', () {
        final form = createSignalFormControl<int>(10, (p) {
          disabled(p, when: (ctx) => ctx.value() > 15);
        });

        expect(form.disabled, false);
        expect(form.status, FormControlStatus.valid);

        form.setValue(20);

        expect(form.disabled, true);
        expect(form.status, FormControlStatus.disabled);
      });
    });

    group('status management (dirty/touched)', () {
      test('should support markAsTouched', () {
        final form = createSignalFormControl(10);
        expect(form.touched, false);
        form.markAsTouched();
        expect(form.touched, true);
      });

      test('should support markAsDirty', () {
        final form = createSignalFormControl(10);
        expect(form.dirty, false);
        form.markAsDirty();
        expect(form.dirty, true);
      });

      test('should support markAsPristine', () {
        final form = createSignalFormControl(10);
        form.markAsDirty();
        expect(form.dirty, true);
        form.markAsPristine();
        expect(form.dirty, false);
      });

      test('should preserve touched state when markAsPristine is called', () {
        final form = createSignalFormControl(10);
        form.markAsDirty();
        form.markAsTouched();
        expect(form.dirty, true);
        expect(form.touched, true);

        form.markAsPristine();
        expect(form.dirty, false);
        expect(form.touched, true);
      });

      test('should support markAsUntouched', () {
        final form = createSignalFormControl(10);
        form.markAsTouched();
        expect(form.touched, true);
        form.markAsUntouched();
        expect(form.touched, false);
      });

      test('should preserve dirty state when markAsUntouched is called', () {
        final form = createSignalFormControl(10);
        form.markAsDirty();
        form.markAsTouched();
        expect(form.dirty, true);
        expect(form.touched, true);

        form.markAsUntouched();
        expect(form.touched, false);
        expect(form.dirty, true);
      });

      test('should propagate dirty status to parent FormGroup immediately', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        expect(group.dirty, false);
        child.markAsDirty();
        expect(group.dirty, true);
      });

      test('should not propagate dirty status to parent when onlySelf is true', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        child.markAsDirty(onlySelf: true);
        expect(child.dirty, true);
        expect(group.dirty, false);
      });

      test('should propagate touched status to parent FormGroup immediately', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        expect(group.touched, false);
        child.markAsTouched();
        expect(group.touched, true);
      });

      test('should not propagate touched status to parent when onlySelf is true', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        child.markAsTouched(onlySelf: true);
        expect(child.touched, true);
        expect(group.touched, false);
      });

      test('should not propagate pristine status to parent when onlySelf is true', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        group.markAsDirty();
        expect(group.dirty, true);

        child.markAsPristine(onlySelf: true);
        expect(child.pristine, true);
        expect(group.dirty, true);
      });

      test('should not propagate untouched status to parent when onlySelf is true', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        group.markAsTouched();
        expect(group.touched, true);

        child.markAsUntouched(onlySelf: true);
        expect(child.untouched, true);
        expect(group.touched, true);
      });

      test('should propagate dirty status to parent FormGroup from fieldTree update', () {
        final child = createSignalFormControl('meow');
        final group = FormGroup({'child': child});
        expect(group.dirty, false);
        child.fieldTree().markAsDirty();
        tick();
        expect(group.dirty, true);
      });
    });

    group('observables and events', () {
      test('should emit valueChanges when the value updates', () {
        final form = createSignalFormControl(10);
        final emissions = <int>[];
        form.valueChanges.listen(emissions.add);

        form.setValue(20);
        tick();
        expect(emissions, [20]);

        form.setValue(30);
        tick();
        expect(emissions, [20, 30]);
      });

      test('should emit statusChanges when validity toggles', () {
        final form = createSignalFormControl<int?>(null, (p) => required(p));
        final statuses = <FormControlStatus>[];
        form.statusChanges.listen(statuses.add);

        form.setValue(1);
        tick();
        expect(statuses, [FormControlStatus.valid]);

        form.setValue(null);
        tick();
        expect(statuses, [FormControlStatus.valid, FormControlStatus.invalid]);

        form.setValue(10);
        tick();
        expect(statuses, [FormControlStatus.valid, FormControlStatus.invalid, FormControlStatus.valid]);
      });

      test('should NOT track signals read inside statusChanges subscription', () {
        final form = createSignalFormControl<int?>(null, (p) => required(p));
        final otherSignal = signal(0);
        var calls = 0;
        tick(); // Flush effects

        form.statusChanges.listen((_) {
          calls++;
          otherSignal(); // Read another signal
        });

        form.setValue(1);
        tick();
        expect(calls, 1);
        calls = 0;

        // Updating the other signal must not trigger the statusChanges
        // emission (the subscription runs untracked).
        otherSignal.set(1);
        tick();
        expect(calls, 0);
      });

      test('should NOT track signals read inside valueChanges subscription', () {
        final form = createSignalFormControl(10);
        final otherSignal = signal(0);
        final calls = <int>[];
        tick();

        form.valueChanges.listen((v) {
          calls.add(v);
          otherSignal();
        });

        form.setValue(20);
        tick();
        expect(calls, [20]);
        calls.clear();

        otherSignal.set(1);
        tick();
        expect(calls, isEmpty);
      });

      test('should NOT track signals read inside events subscription', () {
        final form = createSignalFormControl(10);
        final otherSignal = signal(0);
        var calls = 0;
        tick();

        form.events.listen((_) {
          calls++;
          otherSignal();
        });

        form.setValue(20);
        tick();
        expect(calls, greaterThan(0));
        calls = 0;

        otherSignal.set(1);
        tick();
        expect(calls, 0);
      });

      test('should emit ValueChangeEvent on events observable', () {
        final form = createSignalFormControl(10);
        final events = <ControlEvent<int>>[];
        form.events.listen(events.add);

        form.setValue(20);
        tick();

        final valueEvents = events.whereType<ValueChangeEvent<int>>().toList();
        expect(valueEvents.length, greaterThan(0));
        expect(valueEvents.last.value, 20);
      });

      test('should emit StatusChangeEvent on events observable when status changes', () {
        final form = createSignalFormControl<int?>(10, (p) => required(p));
        tick();

        final events = <ControlEvent<int?>>[];
        form.events.listen(events.add);

        form.setValue(null);
        tick();

        final statusEvents = events.whereType<StatusChangeEvent>().toList();
        expect(statusEvents.length, greaterThan(0));
        expect(statusEvents.last.status, FormControlStatus.invalid);
      });

      test('should emit TouchedChangeEvent on events observable', () {
        final form = createSignalFormControl(10);
        tick();

        final events = <ControlEvent<int>>[];
        form.events.listen(events.add);

        form.markAsTouched();
        tick();

        expect(events.length, 1);
        expect((events[0] as TouchedChangeEvent).touched, true);
      });

      test('should emit PristineChangeEvent on events observable when dirty changes', () {
        final form = createSignalFormControl(10);
        tick();

        final events = <ControlEvent<int>>[];
        form.events.listen(events.add);
        form.markAsDirty();
        tick();

        expect(events.length, 1);
        expect((events[0] as PristineChangeEvent).pristine, false);
      });
    });

    group('reset', () {
      test('should reset touched and dirty state', () {
        final form = createSignalFormControl(10);
        form.markAsTouched();
        form.markAsDirty();
        expect(form.touched, true);
        expect(form.dirty, true);

        form.reset(value: 10);
        expect(form.touched, false);
        expect(form.dirty, false);
        expect(form.value, 10);
      });

      test('should reset with a new value', () {
        final form = createSignalFormControl('pirojok');
        form.markAsTouched();
        form.markAsDirty();

        form.reset(value: 'buterbrod');
        expect(form.value, 'buterbrod');
        expect(form.sourceValue(), 'buterbrod');
        expect(form.touched, false);
        expect(form.dirty, false);
      });

      test('should throw when boxed value is passed to reset', () {
        final form = createSignalFormControl(10);
        expect(() => form.reset(value: const FormControlState(20, disabled: true)), throwsUnsupported(_disableEnable));
        expect(() => form.reset(value: const FormControlState(20)), throwsUnsupported(_disableEnable));
      });

      // Angular unboxes only `{value, disabled}` objects; in Dart a boxed
      // value is a `FormControlState`, so a map is never unboxed.
      test('should NOT unbox value in reset if it has extra keys', () {
        final form = createSignalFormControl<Object?>(10);
        final complexValue = {'value': 20, 'disabled': true, 'extra': 1};
        form.reset(value: complexValue);
        expect(form.value, complexValue);
      });

      test('should emit FormResetEvent on reset', () {
        final form = createSignalFormControl(10);
        final events = <ControlEvent<int>>[];
        form.events.listen(events.add);

        form.reset(value: 20);
        expect(events.length, 1);
        expect(events[0], isA<FormResetEvent>());
      });

      test('should NOT emit FormResetEvent on reset when emitEvent is false', () {
        final form = createSignalFormControl(10);
        final events = <ControlEvent<int>>[];
        form.events.listen(events.add);

        form.reset(value: 20, emitEvent: false);
        expect(events, isEmpty);
      });

      test('should reset to initial value when no value is provided', () {
        final form = createSignalFormControl('initial');
        form.setValue('changed');
        expect(form.value, 'changed');

        form.reset();
        expect(form.value, 'initial');
      });
    });

    group('unsupported methods', () {
      test('should throw error when calling disable()', () {
        expect(() => createSignalFormControl(10).disable(), throwsUnsupported(_disableEnable));
      });

      test('should throw error when calling enable()', () {
        expect(() => createSignalFormControl(10).enable(), throwsUnsupported(_disableEnable));
      });

      test('should throw error when calling setValidators()', () {
        expect(() => createSignalFormControl(10).setValidators(null), throwsUnsupported(_validators));
      });

      test('should throw error when calling setAsyncValidators()', () {
        expect(() => createSignalFormControl(10).setAsyncValidators(null), throwsUnsupported(_validators));
      });

      test('should throw error when calling addValidators()', () {
        expect(() => createSignalFormControl(10).addValidators(const <Object?>[]), throwsUnsupported(_validators));
      });

      test('should throw error when calling addAsyncValidators()', () {
        expect(
            () => createSignalFormControl(10).addAsyncValidators(const <Object?>[]), throwsUnsupported(_validators));
      });

      test('should throw error when calling removeValidators()', () {
        expect(() => createSignalFormControl(10).removeValidators(const <Object?>[]), throwsUnsupported(_validators));
      });

      test('should throw error when calling removeAsyncValidators()', () {
        expect(() => createSignalFormControl(10).removeAsyncValidators(const <Object?>[]),
            throwsUnsupported(_validators));
      });

      test('should throw error when calling clearValidators()', () {
        expect(() => createSignalFormControl(10).clearValidators(), throwsUnsupported(_validators));
      });

      test('should throw error when calling clearAsyncValidators()', () {
        expect(() => createSignalFormControl(10).clearAsyncValidators(), throwsUnsupported(_validators));
      });

      test('should throw error when calling setErrors()', () {
        expect(() => createSignalFormControl(10).setErrors(null),
            throwsUnsupported('Imperatively setting errors is not supported in signal forms'));
      });

      test('should throw error when calling markAsPending()', () {
        expect(() => createSignalFormControl(10).markAsPending(),
            throwsUnsupported('Imperatively marking as pending is not supported in signal forms'));
      });

      test('should throw error when setting dirty directly', () {
        expect(() => createSignalFormControl(10).dirty = true,
            throwsUnsupported('Setting dirty directly is not supported. Instead use markAsDirty()'));
      });

      test('should throw error when setting pristine directly', () {
        expect(() => createSignalFormControl(10).pristine = true,
            throwsUnsupported('Setting pristine directly is not supported. Instead use reset()'));
      });

      test('should throw error when setting touched directly', () {
        expect(() => createSignalFormControl(10).touched = true,
            throwsUnsupported('Setting touched directly is not supported. Instead use markAsTouched() or reset()'));
      });

      test('should throw error when setting untouched directly', () {
        expect(() => createSignalFormControl(10).untouched = true,
            throwsUnsupported('Setting untouched directly is not supported. Instead use reset()'));
      });

      test('should throw error when updateOn option is passed directly to constructor', () {},
          skip: 'FormOptions has no updateOn in Dart: an updateOn option cannot be passed (Angular checks the '
              'untyped `{updateOn} as any` at runtime). The inherited updateOn is checked: see '
              'signal_form_control_in_form_group_test.dart.');

      test('should return "change" for updateOn', () {
        expect(createSignalFormControl(10).updateOn, FormHooks.change);
      });
    });

    group('callback registration', () {
      test('should call registered onDisabledChange callback when disabled state changes', () {
        final form = createSignalFormControl<int>(10, (p) {
          disabled(p, when: (ctx) => ctx.value() > 15);
        });
        final calls = <bool>[];
        form.registerOnDisabledChange(calls.add);
        tick();
        expect(calls, [false]);
        calls.clear();

        form.setValue(20);
        tick();
        expect(calls, [true]);
      });

      test('should NOT track signals read inside onDisabledChange callback', () {
        final form = createSignalFormControl<int>(10, (p) {
          disabled(p, when: (ctx) => ctx.value() > 15);
        });
        final otherSignal = signal(0);
        final calls = <bool>[];
        form.registerOnDisabledChange((isDisabled) {
          calls.add(isDisabled);
          otherSignal(); // Read another signal
        });
        tick();
        expect(calls.length, 1);
        calls.clear();

        // Updating the other signal must not trigger the callback.
        otherSignal.set(1);
        tick();
        expect(calls, isEmpty);

        // Sanity check: update the form value to trigger disabled change.
        form.setValue(20);
        tick();
        expect(calls, [true]);
      });
    });

    group('effects and loops', () {
      test('should NOT cause an infinite loop when an effect reads dirty and calls markAsUntouched', () {
        final form = createSignalFormControl(10);
        form.markAsDirty();
        tick();

        final ref = effect((_) {
          if (form.dirty) form.markAsUntouched();
        }, manualCleanup: true);
        addTearDown(ref.destroy);
        tick();
      });

      test('should NOT cause an infinite loop when an effect reads touched and calls markAsPristine', () {
        final form = createSignalFormControl(10);
        form.markAsTouched();
        tick();

        final ref = effect((_) {
          if (form.touched) form.markAsPristine();
        }, manualCleanup: true);
        addTearDown(ref.destroy);
        tick();
      });
    });

    group('dependency injection', () {
      test('should be created without an explicit injector in an injection context', () {
        final form = runInInjectionContext(_injector, () => SignalFormControl(10));
        expect(form.value, 10);
      });
    });

    group('options handling', () {
      test('should accept options as the second argument', () {
        final control = SignalFormControl.withOptions(10, FormOptions<int>(name: 'customControl', injector: _injector));
        expect(control.value, 10);
        expect(control.fieldTree().name(), 'customControl');
      });

      test('should accept options as the second argument outside injection context', () {
        final control = SignalFormControl.withOptions(10, FormOptions<int>(injector: _injector));
        expect(control.value, 10);
      });

      test('should accept options as the third argument with schema function', () {
        final control = SignalFormControl<String>(
          '',
          (p) => required(p),
          FormOptions<String>(name: 'requiredControl', injector: _injector),
        );
        expect(control.fieldTree().name(), 'requiredControl');
        expect(control.valid, false);
        control.setValue('hello');
        expect(control.valid, true);
      });

      test('should accept options as the third argument with undefined schema', () {
        final control = SignalFormControl(10, null, FormOptions<int>(name: 'customControl', injector: _injector));
        expect(control.value, 10);
        expect(control.fieldTree().name(), 'customControl');
      });

      test('should accept Schema instance created with schema()', () {
        final customSchema = schema<String>((p) => required(p));
        final control =
            SignalFormControl<String>('', customSchema, FormOptions<String>(name: 'schemaControl', injector: _injector));
        expect(control.fieldTree().name(), 'schemaControl');
        expect(control.valid, false);
        control.setValue('hello');
        expect(control.valid, true);
      });

      test('should throw when unsupported updateOn option is passed as second argument', () {},
          skip: 'FormOptions has no updateOn in Dart (see "updateOn option is passed directly to constructor").');

      test('should throw when unsupported updateOn option is passed as third argument', () {},
          skip: 'FormOptions has no updateOn in Dart (see "updateOn option is passed directly to constructor").');
    });
  });
}
