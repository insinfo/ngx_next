// Port of ngx_forms 9.0.0-dev.2 (ngforms 5.0.0-dev.3)
// `test/directives_test.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see
// lib/src/compat/forms/LICENSE.
//
// The accessors take the element value as the `$event.target.value` of their
// host listener (ngforms 5 `handleChange(String value)`); the fork's variant
// reads it back from the element, which these tests also cover through the
// server renderer. mockito's `MockControlValueAccessor` is a hand-written
// fake.
import 'package:ngx_next/compat/ngx_forms/ngx_forms.dart';
import 'package:ngx_next/src/compat/forms/directives/shared.dart';
import 'package:ngx_next/src/core/render/renderer.dart' show Renderer;
import 'package:ngx_next/src/core/view/view.dart' show ElementRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

import 'util.dart' show throwsWith;

class DummyControlValueAccessor implements ControlValueAccessor<dynamic> {
  dynamic writtenValue;

  @override
  void writeValue(dynamic obj) {
    writtenValue = obj;
  }

  @override
  void registerOnChange(ChangeFunction<dynamic> fn) {}
  @override
  void registerOnTouched(TouchFunction fn) {}
  @override
  void onDisabledChanged(bool isDisabled) {}
}

/// Stands for mockito's `MockControlValueAccessor` (a custom accessor).
class MockControlValueAccessor extends DummyControlValueAccessor {}

class CustomValidatorDirective implements Validator {
  @override
  Map<String, dynamic> validate(AbstractControl c) {
    return {'custom': true};
  }
}

void main() {
  late SDocument document;
  late Renderer renderer;

  setUp(() {
    document = SDocument();
    renderer = ServerRenderer(document);
  });

  ElementRef<Object> element(String tag) {
    final e = renderer.createElement(tag) as SElement;
    renderer.appendChild(document.body, e);
    return ElementRef<Object>(e);
  }

  group('Native value accessors', () {
    test('default accessor reads input, textarea, and custom element values', () {
      for (final (tag, expected) in [
        ('input', 'input value'),
        ('textarea', 'textarea value'),
        ('div', 'custom element value'),
      ]) {
        final ref = element(tag);
        renderer.setProperty(ref.nativeElement, 'value', expected);
        final accessor = DefaultValueAccessor(ref, renderer);
        String? changedValue;
        String? changedRawValue;
        accessor.onChange = (String value, {String? rawValue}) {
          changedValue = value;
          changedRawValue = rawValue;
        };

        accessor.handleChange(renderer.elementHandle(ref.nativeElement).value);

        expect(changedValue, expected);
        expect(changedRawValue, expected);
      }
    });

    test('default accessor writes the value and the disabled state', () {
      final ref = element('input');
      final accessor = DefaultValueAccessor(ref, renderer);
      final handle = renderer.elementHandle(ref.nativeElement);
      accessor.writeValue('abc');
      expect(handle.value, 'abc');
      accessor.writeValue(null);
      expect(handle.value, '');
      accessor.onDisabledChanged(true);
      expect(handle.disabled, isTrue);
      accessor.onDisabledChanged(false);
      expect(handle.disabled, isFalse);
    });

    test('number accessor reads the injected input value', () {
      final ref = element('input');
      final accessor = NumberValueAccessor(ref, renderer);
      double? changedValue;
      String? changedRawValue;
      accessor.onChange = (double? value, {String? rawValue}) {
        changedValue = value;
        changedRawValue = rawValue;
      };

      accessor.handleChange('12.5');

      expect(changedValue, 12.5);
      expect(changedRawValue, '12.5');

      accessor.handleChange('');
      expect(changedValue, isNull);
      expect(changedRawValue, '');
    });

    test('checkbox accessor reads the injected input checked state', () {
      final ref = element('input');
      final accessor = CheckboxControlValueAccessor(ref, renderer);
      bool? changedValue;
      String? changedRawValue;
      accessor.onChange = (bool value, {String? rawValue}) {
        changedValue = value;
        changedRawValue = rawValue;
      };

      accessor.handleChange(true);

      expect(changedValue, isTrue);
      expect(changedRawValue, 'true');
    });

    test('checkbox accessor writes a null value as unchecked', () {
      final ref = element('input');
      final accessor = CheckboxControlValueAccessor(ref, renderer);
      final handle = renderer.elementHandle(ref.nativeElement);
      accessor.writeValue(true);
      expect(handle.checked, isTrue);
      accessor.writeValue(null);
      expect(handle.checked, isFalse);
    });

    test('select accessor reads the injected select value', () {
      final accessor = SelectControlValueAccessor(element('select'), renderer);
      Object? changedValue;
      String? changedRawValue;
      accessor.onChange = (value, {String? rawValue}) {
        changedValue = value;
        changedRawValue = rawValue;
      };

      accessor.handleChange('selected');

      expect(changedValue, 'selected');
      expect(changedRawValue, 'selected');
    });
  });

  group('Shared selectValueAccessor', () {
    late DefaultValueAccessor defaultAccessor;

    setUp(() {
      defaultAccessor = DefaultValueAccessor(element('input'), renderer);
    });
    test('should throw when given an empty array', () {
      expect(() => selectValueAccessor([]), throwsWith('No valid value accessor for'));
    });
    test('should return the default value accessor when no other provided', () {
      expect(selectValueAccessor([defaultAccessor]), defaultAccessor);
    });
    test('should return checkbox accessor when provided', () {
      var checkboxAccessor = CheckboxControlValueAccessor(element('input'), renderer);
      expect(selectValueAccessor([defaultAccessor, checkboxAccessor]), checkboxAccessor);
    });
    test('should return select accessor when provided', () {
      var selectAccessor = SelectControlValueAccessor(element('select'), renderer);
      expect(selectValueAccessor([defaultAccessor, selectAccessor]), selectAccessor);
    });
    test('should throw when more than one build-in accessor is provided', () {
      var checkboxAccessor = CheckboxControlValueAccessor(element('input'), renderer);
      var selectAccessor = SelectControlValueAccessor(element('select'), renderer);
      expect(() => selectValueAccessor([checkboxAccessor, selectAccessor]),
          throwsWith('More than one built-in value accessor matches'));
    });
    test('should return custom accessor when provided', () {
      var customAccessor = MockControlValueAccessor();
      var checkboxAccessor = CheckboxControlValueAccessor(element('input'), renderer);
      expect(selectValueAccessor([defaultAccessor, customAccessor, checkboxAccessor]), customAccessor);
    });
    test('should throw when more than one custom accessor is provided', () {
      var customAccessor = MockControlValueAccessor();
      expect(() => selectValueAccessor([customAccessor, customAccessor]),
          throwsWith('More than one custom value accessor matches'));
    });
  });
  group('Shared composeValidators', () {
    test('should compose functions', () {
      Map<String, dynamic> dummy1(_) => {'dummy1': true};
      Map<String, dynamic> dummy2(_) => {'dummy2': true};
      var v = composeValidators([dummy1, dummy2])!;
      expect(v(Control('')), {'dummy1': true, 'dummy2': true});
    });

    test('should compose validator directives', () {
      Map<String, dynamic> dummy1(_) => {'dummy1': true};
      var v = composeValidators([dummy1, CustomValidatorDirective()])!;
      expect(v(Control('')), {'dummy1': true, 'custom': true});
    });
  });

  group('Shared setUpControl', () {
    test('wires view -> model, model -> view, disabled and touched', () {
      final accessor = _RecordingAccessor();
      final dir = NgModel(null, [accessor]);
      final control = Control<dynamic>('init');
      final updates = <dynamic>[];
      dir.update.listen(updates.add);
      setUpControl(control, dir);
      expect(accessor.written, ['init']);

      accessor.onChange!('typed', rawValue: 'raw');
      expect(control.value, 'typed');
      expect(control.rawValue, 'raw');
      expect(control.dirty, isTrue);
      expect(updates, ['typed']);
      expect(accessor.written, ['init'], reason: 'view changes are not written back');

      control.updateValue('model');
      expect(accessor.written, ['init', 'model']);

      expect(control.touched, isFalse);
      accessor.onTouched!();
      expect(control.touched, isTrue);
    });

    test('forwards the disabled state', () async {
      final accessor = _RecordingAccessor();
      final control = Control<dynamic>('x')..markAsDisabled();
      setUpControl(control, NgModel(null, [accessor]));
      expect(accessor.disabled, [true]);
      control.markAsEnabled();
      await Future<void>.delayed(Duration.zero);
      expect(accessor.disabled, [true, false]);
    });
  });
}

class _RecordingAccessor implements ControlValueAccessor<dynamic> {
  final written = <dynamic>[];
  final disabled = <bool>[];
  ChangeFunction<dynamic>? onChange;
  TouchFunction? onTouched;

  @override
  void writeValue(dynamic obj) => written.add(obj);

  @override
  void registerOnChange(ChangeFunction<dynamic> f) => onChange = f;

  @override
  void registerOnTouched(TouchFunction f) => onTouched = f;

  @override
  void onDisabledChanged(bool isDisabled) => disabled.add(isDisabled);
}
