// Tests of the built-in value accessors (Angular covers them in
// value_accessor_integration_spec.ts through compiled templates; here the
// accessors run against the server DOM, with DOM events simulated by
// calling the host listeners) and a port of
// select_multiple_control_value_accessor_spec.ts.
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart' show SimpleChange;
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

import 'util.dart';

/// The `DomEventTarget` of a server-DOM element.
DomEventTarget targetOf(FormsTestBed tb, SElement el) => tb.renderer.elementHandle(el);

void main() {
  late FormsTestBed tb;

  setUp(() async {
    tb = await FormsTestBed.start();
  });

  tearDown(() => tb.destroy());

  group('DefaultValueAccessor', () {
    test('writes the value property (null as empty string)', () {
      final input = tb.element('input');
      final accessor = tb.defaultAccessor(input);
      accessor.writeValue('abc');
      expect(input.getAttribute('value'), 'abc');
      accessor.writeValue(null);
      expect(input.getAttribute('value'), '');
    });

    test('reports input values and touches', () {
      final accessor = tb.defaultAccessor();
      final values = <Object?>[];
      var touched = 0;
      accessor.registerOnChange(values.add);
      accessor.registerOnTouched(() => touched++);
      accessor.handleInput('a');
      accessor.onTouched();
      expect(values, ['a']);
      expect(touched, 1);
    });

    test('buffers IME composition by default', () {
      final accessor = tb.defaultAccessor();
      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.compositionStart();
      accessor.handleInput('ni');
      expect(values, isEmpty);
      accessor.compositionEnd('你');
      expect(values, ['你']);
      accessor.handleInput('你好');
      expect(values, ['你', '你好']);
    });

    test('does not buffer when COMPOSITION_BUFFER_MODE is false', () {
      final accessor = tb.create(tb.element('input'), DefaultValueAccessor.new,
          providers: [const ValueProvider(COMPOSITION_BUFFER_MODE, false)]);
      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.compositionStart();
      accessor.handleInput('ni');
      accessor.compositionEnd('你');
      expect(values, ['ni']);
    });

    test('sets the disabled property', () {
      final input = tb.element('input');
      final accessor = tb.defaultAccessor(input);
      accessor.setDisabledState(true);
      expect(input.hasAttribute('disabled'), isTrue);
      accessor.setDisabledState(false);
      expect(input.hasAttribute('disabled'), isFalse);
    });
  });

  group('CheckboxControlValueAccessor', () {
    test('writes and reads the checked state', () {
      final input = tb.element('input', attrs: {'type': 'checkbox'});
      final accessor = tb.create(input, CheckboxControlValueAccessor.new);
      accessor.writeValue(true);
      expect(input.hasAttribute('checked'), isTrue);
      accessor.writeValue(false);
      expect(input.hasAttribute('checked'), isFalse);

      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.onChange(true);
      expect(values, [true]);
    });
  });

  group('NumberValueAccessor', () {
    test('parses numeric input', () {
      final input = tb.element('input', attrs: {'type': 'number'});
      final accessor = tb.create(input, NumberValueAccessor.new);
      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.onChange('');
      accessor.onChange('1.5');
      accessor.onChange('12abc');
      expect(values, [null, 1.5, 12]);

      accessor.writeValue(null);
      expect(input.getAttribute('value'), '');
      accessor.writeValue(3);
      expect(input.getAttribute('value'), '3');
    });
  });

  group('RangeValueAccessor', () {
    test('parses range input', () {
      final input = tb.element('input', attrs: {'type': 'range'});
      final accessor = tb.create(input, RangeValueAccessor.new);
      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.onChange('42');
      accessor.onChange('');
      expect(values, [42, null]);
    });
  });

  group('RadioControlValueAccessor', () {
    late FormGroupDirective form;
    late FormGroup model;

    RadioControlValueAccessor radio(String value, {String? name, String formControlName = 'food'}) {
      final input = tb.element('input', attrs: {'type': 'radio'});
      late RadioControlValueAccessor accessor;
      final dir = FormControlName.withDependencies(parent: form, valueAccessors: [
        // Resolved lazily below: the accessor needs the NgControl.
      ]);
      dir.name = formControlName;
      accessor = tb.create(input, RadioControlValueAccessor.new, providers: [ValueProvider(NgControl, dir)]);
      accessor
        ..value = value
        ..name = name
        ..formControlName = formControlName;
      dir.valueAccessor = accessor;
      accessor.ngOnInit();
      dir.ngOnChanges({});
      return accessor;
    }

    setUp(() {
      model = FormGroup({'food': FormControl<Object?>('fish')});
      form = FormGroupDirective.withValidators([], []);
      form.form = model;
      form.ngOnChanges({'form': SimpleChange(null, model, true)});
    });

    test('checks the radio matching the model and updates the model on change', () {
      final beef = radio('beef');
      final fish = radio('fish');
      expect(beef.state, isFalse);
      expect(fish.state, isTrue);

      beef.handleChange();
      expect(model.value, {'food': 'beef'});
      expect(beef.state, isFalse, reason: 'the DOM already checked it; only siblings are unchecked');
      expect(fish.state, isFalse);

      model.get('food')!.setValue('fish');
      expect(fish.state, isTrue);
      expect(beef.state, isFalse);
    });

    test('takes its name from formControlName', () {
      final r = radio('beef');
      expect(r.name, 'food');
    });

    test('throws when name and formControlName differ', () {
      expect(
          () => radio('beef', name: 'drink'),
          throwsA(predicate((e) =>
              '$e'.contains('NG01202') && '$e'.contains('If you define both a name and a formControlName attribute'))));
    });

    test('keeps [attr.disabled] on creation of an enabled control', () {
      final input = tb.element('input', attrs: {'type': 'radio'});
      final dir = FormControlDirective.withDependencies();
      final accessor = tb.create(input, RadioControlValueAccessor.new, providers: [ValueProvider(NgControl, dir)]);
      tb.renderer.setAttribute(input, 'disabled', '');
      accessor.setDisabledState(false);
      expect(input.hasAttribute('disabled'), isTrue);
      accessor.setDisabledState(false);
      expect(input.hasAttribute('disabled'), isFalse);
    });

    test('writes the first setDisabledState in legacy mode', () {
      final input = tb.element('input', attrs: {'type': 'radio'});
      final dir = FormControlDirective.withDependencies();
      final accessor = tb.create(input, RadioControlValueAccessor.new, providers: [
        ValueProvider(NgControl, dir),
        const ValueProvider(CALL_SET_DISABLED_STATE, SetDisabledStateOption.whenDisabledForLegacyCode),
      ]);
      tb.renderer.setAttribute(input, 'disabled', '');
      accessor.setDisabledState(false);
      expect(input.hasAttribute('disabled'), isFalse);
    });
  });

  group('SelectControlValueAccessor', () {
    late SElement select;
    late SelectControlValueAccessor accessor;

    NgSelectOption option({Object? ngValue, Object? value, bool useNgValue = true}) {
      final el = tb.element('option', parent: select);
      final opt = tb.create(el, NgSelectOption.new, providers: [ValueProvider(SelectControlValueAccessor, accessor)]);
      if (useNgValue) {
        opt.ngValue = ngValue;
      } else {
        opt.value = value;
      }
      return opt;
    }

    setUp(() {
      select = tb.element('select');
      accessor = tb.create(select, SelectControlValueAccessor.new);
    });

    test('maps ngValue objects to option value strings', () {
      final a = {'name': 'a'};
      final b = {'name': 'b'};
      final optA = option(ngValue: a);
      option(ngValue: b);
      expect(optA.id, '0');
      expect((select.children[0] as SElement).getAttribute('value'), '0: Object');
      expect((select.children[1] as SElement).getAttribute('value'), '1: Object');

      accessor.writeValue(b);
      expect(select.getAttribute('value'), '1: Object');
      expect(tb.cdr.markForCheckCount, greaterThan(0));

      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.onChange('0: Object');
      expect(values.single, same(a));
      expect(accessor.value, same(a));
    });

    test('uses primitive values in the value string', () {
      option(ngValue: 'SF');
      option(ngValue: 42);
      expect((select.children[0] as SElement).getAttribute('value'), '0: SF');
      expect((select.children[1] as SElement).getAttribute('value'), '1: 42');
      accessor.writeValue(42);
      expect(select.getAttribute('value'), '1: 42');
      accessor.writeValue('missing');
      expect(select.getAttribute('value'), 'missing');
    });

    test('returns the raw string for unknown option ids', () {
      final values = <Object?>[];
      accessor.registerOnChange(values.add);
      accessor.onChange('plain');
      expect(values, ['plain']);
    });

    test('supports compareWith', () {
      option(ngValue: {'id': 1});
      option(ngValue: {'id': 2});
      accessor.compareWith = (Object? a, Object? b) => a is Map && b is Map && a['id'] == b['id'];
      accessor.writeValue({'id': 2});
      expect(select.getAttribute('value'), '1: Object');
    });

    test('throws when compareWith is not a function', () {
      expect(() => accessor.compareWith = 'nope',
          throwsA(predicate((e) => '$e'.startsWith('NG01201: compareWith must be a function, but received "nope"'))));
    });

    test('re-writes the value after render when options change', () async {
      // After-render hooks do not run on the server.
      tb.destroy();
      tb = await FormsTestBed.start(platformId: 'browser');
      select = tb.element('select');
      accessor = tb.create(select, SelectControlValueAccessor.new);
      accessor.writeValue('B');
      expect(select.getAttribute('value'), 'B');
      option(useNgValue: false, value: 'A');
      option(ngValue: 'B');
      // The option ids are known once the options are rendered.
      tb.tick();
      expect(select.getAttribute('value'), '1: B');
    });

    test('removes destroyed options', () {
      final opt = option(ngValue: 'A');
      expect(accessor.optionMap, {'0': 'A'});
      opt.ngOnDestroy();
      expect(accessor.optionMap, isEmpty);
    });
  });

  group('SelectMultipleControlValueAccessor', () {
    late SElement select;
    late SelectMultipleControlValueAccessor accessor;

    setUp(() {
      select = tb.element('select', attrs: {'multiple': ''});
      accessor = tb.create(select, SelectMultipleControlValueAccessor.new);
    });

    NgSelectMultipleOption addOption(Object? value) {
      final element = tb.element('option', parent: select);
      final option = tb.create(element, NgSelectMultipleOption.new,
          providers: [ValueProvider(SelectMultipleControlValueAccessor, accessor)]);
      option.ngValue = value;
      return option;
    }

    List<bool> states() => selectedStates(select);

    test('should select only the first registered option for duplicate identities', () {
      final value = <String, Object?>{};
      addOption(value);
      addOption(value);
      addOption(<String, Object?>{});
      addOption('other');

      accessor.writeValue([value, 'other']);
      expect(states(), [true, false, false, true]);

      accessor.writeValue([value, value]);
      expect(states(), [true, false, false, false]);
      // Angular then moves the first <option> to the end of the <select>
      // and checks that registration order (not DOM order) decides; the
      // server DOM has no `options` reordering helper, the registration
      // order case is covered above.
    });

    test('should distinguish signed zero and select only the first NaN option', () {
      for (final value in <Object?>[0.0, -0.0, double.nan, double.nan, 'other']) {
        addOption(value);
      }

      accessor.writeValue([-0.0, double.nan]);
      expect(states(), [false, true, true, false, false]);

      accessor.writeValue([0.0, 'other']);
      expect(states(), [true, false, false, false, true]);
    });

    test('should preserve custom comparison order and first matches', () {
      final values = [
        {'id': 1},
        {'id': 1},
        {'id': 2},
      ];
      for (final value in values) {
        addOption(value);
      }
      final calls = <List<Object?>>[];
      accessor.compareWith = (Object? a, Object? b) {
        calls.add([a, b]);
        return (a! as Map)['id'] == (b! as Map)['id'];
      };
      final selected = [
        {'id': 2},
        {'id': 1},
      ];

      accessor.writeValue(selected);
      expect(states(), [true, false, true]);
      expect(calls.length, 4);
      expect(calls[0][0], same(values[0]));
      expect(calls[0][1], same(selected[0]));
      expect(calls[1][0], same(values[1]));
      expect(calls[2][0], same(values[2]));
      expect(calls[3][0], same(values[0]));
      expect(calls[3][1], same(selected[1]));
    });

    test('should ignore values without registered options', () {
      addOption('A');
      addOption('B');

      accessor.writeValue(['missing']);
      expect(states(), [false, false]);

      accessor.compareWith = (Object? a, Object? b) => a == b;
      accessor.writeValue(['missing', 'B']);
      expect(states(), [false, true]);
    });

    for (final binding in ['value', 'ngValue']) {
      test('should synchronously transfer the first match after a [$binding] update', () {
        final first = addOption('A');
        addOption('A');
        addOption('B');
        accessor.writeValue(['A', 'B']);

        void set(Object? v) => binding == 'value' ? first.value = v : first.ngValue = v;

        set('C');
        expect(states(), [false, true, true]);

        set('A');
        expect(states(), [true, false, true]);
      });
    }

    test('should synchronously select the next duplicate when the first match is removed', () {
      final first = addOption('A');
      addOption('A');
      addOption('B');
      accessor.writeValue(['A', 'B']);

      first.ngOnDestroy();
      expect(states().sublist(1), [true, true]);
    });

    test('should synchronously clear native selection for an empty or null model', () {
      addOption('A');
      addOption('B');

      accessor.writeValue(['A', 'B']);
      accessor.writeValue([]);
      expect(states(), [false, false]);

      tb.renderer.setProperty(select.children[0], 'selected', true);
      accessor.writeValue(null);
      expect(states(), [false, false]);
    });

    test('should synchronously clear other options when an option changes with an empty model', () {
      addOption('A');
      final changed = addOption('B');
      accessor.writeValue([]);
      tb.renderer.setProperty(select.children[0], 'selected', true);

      changed.ngValue = 'C';
      expect(states(), [false, false]);
    });

    test('reads the selected options on change', () {
      final a = {'id': 'a'};
      addOption(a);
      addOption('B');
      addOption('C');
      final values = <Object?>[];
      accessor.registerOnChange(values.add);

      tb.renderer.setProperty(select.children[0], 'selected', true);
      tb.renderer.setProperty(select.children[2], 'selected', true);
      accessor.onChange(targetOf(tb, select));
      expect(values.single, [same(a), 'C']);
      expect(accessor.value, [same(a), 'C']);
    });
  });
}
