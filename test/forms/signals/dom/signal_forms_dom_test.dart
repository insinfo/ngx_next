// Port of the cases of angular/packages/forms/signals/test/web/
// {form_field,focus,input_validity_monitor}.spec.ts that need a real DOM.
@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/forms/signals/directive/control_dom_web.dart';
import 'package:ngx_next/src/forms/signals/directive/input_validity_monitor.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

import 'components.ngx.dart';

class _TestInputValidityMonitor implements InputValidityMonitor {
  bool badInput = false;
  void Function()? callback;

  @override
  void watchValidity(DestroyRef destroyRef, Object element, void Function() callback) => this.callback = callback;

  @override
  bool isBadInput(Object element) => badInput;

  void setInputState(web.HTMLInputElement element, String value, bool badInput) {
    final valueChanged = element.value != value;
    final badInputChanged = this.badInput != badInput;
    this.badInput = badInput;
    element.value = value;
    if (valueChanged) element.dispatchEvent(web.Event('input'));
    if (badInputChanged) callback?.call();
  }
}

web.HTMLInputElement _input() => web.document.createElement('input') as web.HTMLInputElement;

int _styles(JSObject root) => root
    .callMethod<JSObject>('querySelectorAll'.toJS, 'style'.toJS)
    .getProperty<JSNumber>('length'.toJS)
    .toDartInt;

void main() {
  registerTestBedHooks(setUp, tearDown);

  web.Element root(ComponentFixture<Object> fixture) => fixture.nativeElement as web.Element;
  web.HTMLSelectElement select(ComponentFixture<Object> fixture) =>
      root(fixture).querySelector('select') as web.HTMLSelectElement;

  Future<void> settle(ComponentFixture<Object> fixture) async {
    fixture.detectChanges();
    await fixture.whenStable();
    // Mutation observers are called in a microtask of the browser.
    await Future<void>.delayed(Duration.zero);
  }

  group('select', () {
    test('gets its value when it is unhidden', () async {
      final fixture = TestBed.createComponent(HiddenSelectNgDef);
      await settle(fixture);
      expect(root(fixture).querySelector('select'), isNull);

      fixture.componentInstance.f().value.set('two');
      await settle(fixture);
      final selects = root(fixture).querySelectorAll('select');
      expect([for (var i = 0; i < selects.length; i++) (selects.item(i) as web.HTMLSelectElement).value], ['two', 'two']);
    });

    test('resyncs its value when an option is added', () async {
      final fixture = TestBed.createComponent(OptionsSelectNgDef);
      await settle(fixture);
      expect(select(fixture).value, '');

      fixture.componentInstance.options.update((o) => [...o, 'four']);
      await settle(fixture);
      expect(select(fixture).value, 'four');
    });

    test('resyncs its value when the text nested in an option changes', () async {
      final fixture = TestBed.createComponent(LabelSelectNgDef);
      await settle(fixture);
      expect(select(fixture).value, '');

      fixture.componentInstance.label.set('two');
      await settle(fixture);
      expect(select(fixture).value, 'two');

      // No option matches the field value anymore: nothing is selected.
      fixture.componentInstance.label.set('three');
      await settle(fixture);
      expect(select(fixture).value, '');
    });

    test('does not resync when the text of an option with an explicit value changes', () async {
      final fixture = TestBed.createComponent(ValueSelectNgDef);
      await settle(fixture);
      expect(select(fixture).value, 'two');

      // Moves the selection, to see whether the value is written again.
      select(fixture).selectedIndex = -1;
      fixture.componentInstance.label.set('Second');
      await settle(fixture);
      expect(select(fixture).selectedIndex, -1);

      fixture.componentInstance.value.set('three');
      await settle(fixture);
      fixture.componentInstance.value.set('two');
      await settle(fixture);
      expect(select(fixture).value, 'two');
    });
  });

  group('input validity', () {
    test('the value is read again when the native UI clears a date without an input event', () {
      final monitor = _TestInputValidityMonitor();
      TestBed.configureTestingModule(providers: [ValueProvider(INPUT_VALIDITY_MONITOR, monitor)]);
      final fixture = TestBed.createComponent(DateInputNgDef)..detectChanges();
      final f = fixture.componentInstance.f;
      final input = root(fixture).querySelector('input') as web.HTMLInputElement;
      expect(input.value, '2024-01-01');
      expect(f().errors(), isEmpty);

      monitor.setInputState(input, '', true);
      expect([for (final e in f().errors()) e.kind], ['parse']);

      monitor.setInputState(input, '', false);
      expect(f().errors(), isEmpty);
      expect(f().value(), '');
    });

    test('works in a shadow root', () {
      final fixture = TestBed.createComponent(ShadowInputNgDef)..detectChanges();
      final shadowRoot = root(fixture).shadowRoot!;
      final input = shadowRoot.querySelector('input') as web.HTMLInputElement;
      input.value = '';
      input.dispatchEvent(
          web.AnimationEvent('animationstart', web.AnimationEventInit(animationName: 'ng-invalid', bubbles: true)));
      expect(fixture.componentInstance.f().value(), '');
    });

    test('one style is added to each document or shadow root', () {
      final monitor = TestBed.inject(INPUT_VALIDITY_MONITOR) as AnimationInputValidityMonitor;
      final destroyRef = TestBed.inject<DestroyRef>(DestroyRef);
      final (a, b) = (_input(), _input());
      web.document.body!
        ..appendChild(a)
        ..appendChild(b);
      final count = _styles(web.document.head!);
      monitor.watchValidity(destroyRef, a, () {});
      monitor.watchValidity(destroyRef, b, () {});
      expect(_styles(web.document.head!), count + 1);

      final shadows = [
        for (var i = 0; i < 2; i++)
          web.document.createElement('div').attachShadow(web.ShadowRootInit(mode: 'open'))
            ..appendChild(_input())
            ..appendChild(_input())
      ];
      for (final shadow in shadows) {
        final inputs = shadow.querySelectorAll('input');
        for (var i = 0; i < inputs.length; i++) {
          monitor.watchValidity(destroyRef, inputs.item(i)!, () {});
        }
      }
      expect([for (final shadow in shadows) _styles(shadow)], [1, 1]);

      monitor.ngOnDestroy();
      expect(_styles(web.document.head!), count);
      a.remove();
      b.remove();
    });

    test('isBadInput reads validity.badInput', () {
      final monitor = TestBed.inject(INPUT_VALIDITY_MONITOR);
      expect(monitor.isBadInput(_input()), isFalse);
      final validity = JSObject()..setProperty('badInput'.toJS, true.toJS);
      expect(monitor.isBadInput(JSObject()..setProperty('validity'.toJS, validity)), isTrue);
    });
  });

  group('document order', () {
    test('focuses the first control in the DOM, with the focus options', () {
      final fixture = TestBed.createComponent(FocusOrderNgDef)..detectChanges();
      web.document.body!.appendChild(root(fixture));
      final f = fixture.componentInstance.f;
      f().focusBoundControl();
      expect(web.document.activeElement?.id, 'input2');

      // Bound after input2, but before it in the document.
      fixture.componentInstance.showFirst.set(true);
      fixture.detectChanges();
      f().focusBoundControl();
      expect(web.document.activeElement?.id, 'input1');

      final calls = <bool>[];
      final input = root(fixture).querySelector('#input1')! as JSObject;
      input.setProperty('focus'.toJS, ((web.FocusOptions options) => calls.add(options.preventScroll)).toJS);
      f().focusBoundControl(const FieldFocusOptions(preventScroll: true));
      expect(calls, [true]);
    });

    test('errorSummary is sorted by the position of the controls', () {
      final fixture = TestBed.createComponent(ErrorOrderNgDef)..detectChanges();
      List<String?> summary() => [for (final e in fixture.componentInstance.f().errorSummary()) e.message];
      // `c` has no control: it is the last one.
      expect(summary(), ['a', 'b', 'c']);

      fixture.componentInstance.showFirst.set(true);
      fixture.detectChanges();
      // Sorted when the errors change, as in Angular: the bindings are read
      // untracked.
      fixture.componentInstance.f().value.set({'a': null, 'b': null, 'c': null});
      expect(summary(), ['b', 'a', 'c']);
    });
  });

  group('warnings', () {
    final warnings = <String>[];
    final previous = consoleSink;
    setUp(() {
      warnings.clear();
      consoleSink = (level, message) => warnings.add(message);
    });
    tearDown(() => consoleSink = previous);

    test('a hidden field is rendered', () {
      TestBed.createComponent(RenderedHiddenNgDef).detectChanges();
      expect(warnings, [contains("NG01916: Field '<root>' is hidden but is being rendered")]);
    });

    test('a text input receives null', () {
      final fixture = TestBed.createComponent(NullTextNgDef)..detectChanges();
      // The directive sets the name of the control to the name of the field.
      final name = fixture.componentInstance.f().name();
      expect(warnings, [contains('NG01921: The text input $name received a null value')]);
    });
  });

  test('the configured classes are applied after rendering', () {
    TestBed.configureTestingModule(providers: [
      provideSignalFormsConfig(SignalFormsConfig(classes: {'touched': (field) => field.state().touched()})),
    ]);
    final fixture = TestBed.createComponent(DateInputNgDef)..detectChanges();
    final input = root(fixture).querySelector('input')!;
    expect(input.classList.contains('touched'), isFalse);
    input.dispatchEvent(web.Event('blur'));
    fixture.detectChanges();
    expect(input.classList.contains('touched'), isTrue);
  });
}
