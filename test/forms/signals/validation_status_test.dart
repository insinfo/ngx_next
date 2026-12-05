// Port of angular/packages/forms/signals/test/node/validation_status.spec.ts.
import 'dart:async';

import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

List<ValidationError> validateValue(String value) => value == 'INVALID' ? [ValidationError('custom')] : [];

List<ValidationError> validateValueForChild(String value, FieldTree<Object?>? fieldTree) =>
    value == 'INVALID' ? [ValidationError('custom', fieldTree: fieldTree)] : [];

/// Async validator whose loader resolves on the next event-loop turn
/// (Angular's `setTimeout` loader).
AsyncValidatorOptions<T, String, List<ValidationError>> asyncOpts<T>(
  String? Function(FieldContext<T> ctx) params, {
  MapToErrorsFn<T, List<ValidationError>>? onSuccess,
  Object? debounce,
  Future<List<ValidationError>> Function(String params)? load,
}) =>
    AsyncValidatorOptions<T, String, List<ValidationError>>(
      params: params,
      debounce: debounce,
      factory: (p) => resource<List<ValidationError>?, String>(
        params: (_) => p(),
        loader: (lp) => load != null
            ? load(lp.params)
            : Future<List<ValidationError>>.delayed(Duration.zero, () => validateValueForChild(lp.params, null)),
      ),
      onSuccess: onSuccess ?? (results, ctx) => results,
      onError: (e, ctx) => null,
    );

void main() {
  group('validation status', () {
    group('single-field validator', () {
      test('should affect field validity', () {
        final f = form(signal('VALID'), (p) => validate<String>(p, (ctx) => validateValue(ctx.value())), opts());
        expect(f().valid(), true);
        expect(f().invalid(), false);
        f().value.set('INVALID');
        expect(f().valid(), false);
        expect(f().invalid(), true);
      });

      test('validity should flow from child to parent', () {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID'}),
            (p) => validate(p.child<String>('child'), (ctx) => validateValue(ctx.value())), opts());
        expect(f().valid(), true);
        f['child']().value.set('INVALID');
        expect(f().valid(), false);
        expect(f().invalid(), true);
      });

      test('validity should not flow from parent to child', () {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID'}),
            (p) => validate(p, (ctx) => validateValue(ctx.value()['child'] as String)), opts());
        expect(f['child']().valid(), true);
        f['child']().value.set('INVALID');
        expect(f['child']().valid(), true);
        expect(f['child']().invalid(), false);
      });

      test('should not notify dependents if errors are shallowly equal', () {
        var computeCount = 0;
        final val = signal('VALID');
        final f = form(val,
            (p) => validate<String>(p, (ctx) => ctx.value() == 'INVALID' ? [ValidationError('custom')] : []), opts());
        final errorWatcher = computed(() {
          computeCount++;
          return f().errors();
        });
        errorWatcher();
        expect(computeCount, 1);
        val.set('STILL_VALID');
        errorWatcher();
        expect(computeCount, 1);
      });
    });

    group('tree validator', () {
      test('should affect validity of host field if no target specified', () {
        final f = form(
            signal('VALID'), (p) => validateTree<String>(p, (ctx) => validateValueForChild(ctx.value(), null)), opts());
        expect(f().valid(), true);
        f().value.set('INVALID');
        expect(f().valid(), false);
        expect(f().invalid(), true);
      });

      test('should affect validity of targeted field', () {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID'}), (p) {
          validateTree<Map<String, Object?>>(
              p, (ctx) => validateValueForChild(ctx.value()['child'] as String, ctx.fieldTreeOf(p['child'])));
        }, opts());
        expect(f['child']().valid(), true);
        f['child']().value.set('INVALID');
        expect(f['child']().valid(), false);
        expect(f['child']().invalid(), true);
        expect(f().valid(), false);
      });

      test('should not affect sibling validity', () {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID', 'sibling': ''}), (p) {
          validateTree<Map<String, Object?>>(
              p, (ctx) => validateValueForChild(ctx.value()['child'] as String, ctx.fieldTreeOf(p['child'])));
        }, opts());
        f['child']().value.set('INVALID');
        expect(f['sibling']().valid(), true);
        expect(f['sibling']().invalid(), false);
      });
    });

    group('async validator', () {
      test('should affect validity of host field if no target specified', () async {
        final f = form(signal('VALID'), (p) => validateAsync(p, asyncOpts<String>((ctx) => ctx.value())), opts());
        expect(f().pending(), true);
        expect(f().valid(), false);
        expect(f().invalid(), false);
        await whenStable();
        expect(f().pending(), false);
        expect(f().valid(), true);
        expect(f().invalid(), false);
        f().value.set('INVALID');
        expect(f().pending(), true);
        expect(f().valid(), false);
        expect(f().invalid(), false);
        await whenStable();
        expect(f().pending(), false);
        expect(f().valid(), false);
        expect(f().invalid(), true);
      });

      test('should affect validity of targeted field', () async {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID'}), (p) {
          validateAsync(
              p,
              asyncOpts<Map<String, Object?>>((ctx) => ctx.value()['child'] as String,
                  onSuccess: (results, ctx) => [
                        for (final e in results) ValidationError(e.kind, fieldTree: ctx.fieldTreeOf(p['child'])),
                      ]));
        }, opts());
        expect(f['child']().pending(), true);
        expect(f['child']().valid(), false);
        await whenStable();
        expect(f['child']().pending(), false);
        expect(f['child']().valid(), true);
        f['child']().value.set('INVALID');
        expect(f['child']().pending(), true);
        expect(f['child']().invalid(), false);
        await whenStable();
        expect(f['child']().pending(), false);
        expect(f['child']().valid(), false);
        expect(f['child']().invalid(), true);
      });

      test('pending should flow from parent to child', () async {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID', 'sibling': ''}), (p) {
          validateAsync(p, asyncOpts<Map<String, Object?>>((ctx) => ctx.value()['child'] as String));
        }, opts());
        expect(f['sibling']().pending(), true);
        expect(f['sibling']().valid(), false);
        await whenStable();
        expect(f['sibling']().pending(), false);
        expect(f['sibling']().valid(), true);
        f['child']().value.set('INVALID');
        expect(f['sibling']().pending(), true);
        await whenStable();
        expect(f['sibling']().pending(), false);
        expect(f['sibling']().valid(), true);
      });

      test('parent should be pending/invalid while child is pending/invalid', () async {
        final f = form(signal<Map<String, Object?>>({'child': 'VALID'}), (p) {
          validateAsync(p.child<String>('child'), asyncOpts<String>((ctx) => ctx.value()));
        }, opts());
        expect(f().pending(), true);
        expect(f().valid(), false);
        await whenStable();
        expect(f().pending(), false);
        expect(f().valid(), true);
        f['child']().value.set('INVALID');
        expect(f().pending(), true);
        await whenStable();
        expect(f().pending(), false);
        expect(f().valid(), false);
      });

      test('pending should flow from child to grandparent', () async {
        final f = form(
            signal<Map<String, Object?>>({
              'grandparent': <String, Object?>{
                'parent': <String, Object?>{'child': 'VALID'},
              },
            }), (p) {
          validateAsync(p['grandparent']['parent'].child<String>('child'), asyncOpts<String>((ctx) => ctx.value()));
        }, opts());
        final gp = f['grandparent'];
        expect(gp['parent']['child']().pending(), true);
        expect(gp['parent']().pending(), true);
        expect(gp().pending(), true);
        expect(f().pending(), true);
        await whenStable();
        expect(gp['parent']['child']().pending(), false);
        expect(gp['parent']().pending(), false);
        expect(gp().pending(), false);
        expect(f().pending(), false);
      });

      test('should produce pending status during debounce period', () async {
        final f = form(
            signal('VALID'), (p) => validateAsync(p, asyncOpts<String>((ctx) => ctx.value(), debounce: 100)), opts());
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await whenStable();
        expect(f().pending(), false);
        f().value.set('INVALID');
        await whenStable();
        expect(f().pending(), true, reason: 'pending during debounce');
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await whenStable();
        expect(f().pending(), false);
        expect(f().invalid(), true);
      });
    });

    group('multiple validators', () {
      test('should be invalid status when validators are mix of valid and invalid', () {
        final f = form(signal('MIXED'), (p) {
          validate(p, (_) => <ValidationError>[]);
          validate(p, (_) => [ValidationError('custom')]);
        }, opts());
        expect(f().pending(), false);
        expect(f().valid(), false);
      });

      test('should be pending status when validators are mix of valid and pending', () {
        final f = form(signal('MIXED'), (p) {
          validate(p, (_) => <ValidationError>[]);
          validateAsync(p, asyncOpts<String>((_) => '', load: (_) => Completer<List<ValidationError>>().future));
        }, opts());
        expect(f().pending(), true);
        expect(f().valid(), false);
      });

      test('should be invalid status when validators are mix of invalid and pending', () async {
        final f = form(signal('MIXED'), (p) {
          validateAsync(p, asyncOpts<String>((_) => '', load: (_) async => [ValidationError('custom')]));
          validateAsync(p, asyncOpts<String>((_) => '', load: (_) => Completer<List<ValidationError>>().future));
        }, opts());
        await whenStable();
        expect(f().pending(), true, reason: 'pending');
        expect(f().valid(), false, reason: 'valid');
        expect(f().invalid(), true, reason: 'invalid');
      });

      test('should be invalid status when validators are mix of valid, invalid, and pending', () async {
        final f = form(signal('MIXED'), (p) {
          validate(p, (_) => <ValidationError>[]);
          validateAsync(p, asyncOpts<String>((_) => '', load: (_) async => [ValidationError('custom')]));
          validateAsync(p, asyncOpts<String>((_) => '', load: (_) async => <ValidationError>[]));
          validateAsync(p, asyncOpts<String>((_) => '', load: (_) => Completer<List<ValidationError>>().future));
        }, opts());
        await whenStable();
        expect(f().pending(), true, reason: 'pending');
        expect(f().valid(), false, reason: 'valid');
      });
    });

    group('NgValidationError', () {
      test('is checks the standard error types', () {
        expect(requiredError(), isA<NgValidationError>());
        expect(ValidationError('min'), isNot(isA<NgValidationError>()));
        expect(patternError(RegExp(r'.*@.*\.com')), isA<NgValidationError>());
      });
    });
  });
}
