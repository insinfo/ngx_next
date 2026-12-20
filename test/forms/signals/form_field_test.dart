// Tests of the `[formField]` and `[formRoot]` directives for native hosts,
// driven through a recording Renderer (the directive only touches the DOM
// through Renderer/ElementHandle/DomEvent). Port of the native-control parts
// of angular/packages/forms/signals/test/web/form_field_directive.spec.ts
// that do not need a compiled template.
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/render/renderer.dart';
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/view.dart' show ElementRef;
import 'package:ngx_next/src/forms/signals/directive/control_dom_vm.dart' show createInputValidityMonitor;
import 'package:ngx_next/src/forms/signals/directive/input_validity_monitor.dart';
import 'package:ngx_next/src/forms/signals/signals.dart';
import 'package:test/test.dart';

import 'test_util.dart';

typedef M = Map<String, Object?>;

class FakeElement implements ElementHandle {
  FakeElement(this.tagName, [Map<String, String>? attrs]) : attributes = {...?attrs};
  @override
  final String tagName;
  final Map<String, String> attributes;
  final Set<String> classes = {};
  final Map<String, List<void Function(DomEvent)>> listeners = {};
  @override
  String value = '';
  @override
  bool checked = false;
  @override
  bool disabled = false;
  @override
  String textContent = '';
  int focusCount = 0;

  void dispatch(String type) {
    for (final l in [...?listeners[type]]) {
      l(FakeEvent(type, this));
    }
  }

  /// Simulates typing: sets the value and fires `input`.
  void type(String v) {
    value = v;
    dispatch('input');
  }

  @override
  String get id => attributes['id'] ?? '';
  @override
  String? getAttribute(String name) => attributes[name];
  @override
  void setAttribute(String name, String value) => attributes[name] = value;
  @override
  void removeAttribute(String name) => attributes.remove(name);
  @override
  bool hasAttribute(String name) => attributes.containsKey(name);
  @override
  void focus({bool preventScroll = false, bool? focusVisible}) => focusCount++;
  @override
  void blur() => dispatch('blur');
  @override
  void click() {}
  @override
  void select() {}
  @override
  void scrollIntoView() {}
  @override
  List<String>? get selectedOptionValues => null;
  @override
  Object get native => this;
}

class FakeEvent implements DomEvent {
  FakeEvent(this.type, this.target);
  @override
  final String type;
  @override
  final DomEventTarget? target;
  bool prevented = false;
  @override
  DomEventTarget? get currentTarget => target;
  @override
  String? get key => null;
  @override
  String? get code => null;
  @override
  bool get altKey => false;
  @override
  bool get ctrlKey => false;
  @override
  bool get metaKey => false;
  @override
  bool get shiftKey => false;
  @override
  num? get clientX => null;
  @override
  num? get clientY => null;
  @override
  int? get button => null;
  @override
  void preventDefault() => prevented = true;
  @override
  void stopPropagation() {}
  @override
  bool get defaultPrevented => prevented;
  @override
  Object get native => this;
}

class FakeRenderer extends Renderer {
  @override
  Object get document => throw UnimplementedError();
  @override
  ElementHandle elementHandle(Object element) => element as FakeElement;
  @override
  void setProperty(Object el, String name, Object? value) {
    final e = el as FakeElement;
    switch (name) {
      case 'value':
        e.value = value as String;
      case 'checked':
        e.checked = value as bool;
      default:
        throw UnsupportedError(name);
    }
  }

  @override
  void setAttribute(Object el, String name, String value, [String? namespace]) =>
      (el as FakeElement).attributes[name] = value;
  @override
  void removeAttribute(Object el, String name, [String? namespace]) => (el as FakeElement).attributes.remove(name);
  @override
  void addClass(Object el, String name) => (el as FakeElement).classes.add(name);
  @override
  void removeClass(Object el, String name) => (el as FakeElement).classes.remove(name);
  @override
  void Function() listen(Object target, String eventName, void Function(DomEvent event) callback, [ListenerOptions? options]) {
    final list = (target as FakeElement).listeners.putIfAbsent(eventName, () => []);
    list.add(callback);
    return () => list.remove(callback);
  }

  @override
  Object createElement(String name, [String? namespace]) => throw UnimplementedError();
  @override
  Object createComment(String value) => throw UnimplementedError();
  @override
  Object createText(String value) => throw UnimplementedError();
  @override
  void appendChild(Object parent, Object newChild) => throw UnimplementedError();
  @override
  void insertBefore(Object parent, Object newChild, Object? refChild, [bool isMove = false]) => throw UnimplementedError();
  @override
  void removeChild(Object? parent, Object oldChild, [bool requireSynchronousElementRemoval = false]) => throw UnimplementedError();
  @override
  Object selectRootElement(Object selectorOrNode, {bool preserveContent = false}) => throw UnimplementedError();
  @override
  Object? parentNode(Object node) => null;
  @override
  Object? nextSibling(Object node) => null;
  @override
  void setStyle(Object el, String style, String value, [int flags = 0]) {}
  @override
  void removeStyle(Object el, String style, [int flags = 0]) {}
  @override
  void setValue(Object node, String value) {}
  @override
  void clearChildren(Object el) {}
}

/// Creates a `[formField]` directive on [el] bound to [field].
(FormField, EnvironmentInjector) bind(FakeElement el, FieldTree<Object?> field, {List<Object> providers = const []}) {
  final injector = Injector.create(providers: [
    ValueProvider(Renderer, FakeRenderer()),
    ValueProvider(ElementRef, ElementRef<Object>(el)),
    const FactoryProvider(INPUT_VALIDITY_MONITOR, createInputValidityMonitor),
    ...providers,
  ]);
  final dir = runInInjectionContext(injector, FormField.new);
  dir.field.applyValue(field);
  runControlHooks(dir, el, el.tagName);
  tick();
  return (dir, injector);
}

void main() {
  group('[formField] on native controls', () {
    test('syncs a text input both ways', () {
      final f = form(signal<M>({'name': 'Alex'}), null, opts());
      final el = FakeElement('input');
      final (dir, _) = bind(el, f['name']);
      expect(el.value, 'Alex');
      el.type('Miles');
      expect(f['name']().value(), 'Miles');
      expect(f['name']().dirty(), isTrue);
      f['name']().value.set('Kirill');
      tick();
      expect(el.value, 'Kirill');
      expect(f['name']().formFieldBindings(), [dir]);
    });

    test('marks the field touched on blur', () {
      final f = form(signal<M>({'name': ''}), null, opts());
      final el = FakeElement('input');
      bind(el, f['name']);
      expect(f['name']().touched(), isFalse);
      el.blur();
      expect(f['name']().touched(), isTrue);
    });

    test('binds checkbox and radio inputs', () {
      final f = form(signal<M>({'agree': false, 'color': 'red'}), null, opts());
      final box = FakeElement('input', {'type': 'checkbox'});
      bind(box, f['agree']);
      expect(box.checked, isFalse);
      box
        ..checked = true
        ..dispatch('input');
      expect(f['agree']().value(), isTrue);

      final red = FakeElement('input', {'type': 'radio'})..value = 'red';
      final blue = FakeElement('input', {'type': 'radio'})..value = 'blue';
      bind(red, f['color']);
      bind(blue, f['color']);
      expect(red.checked, isTrue);
      expect(blue.checked, isFalse);
      f['color']().value.set('blue');
      tick();
      expect(red.checked, isFalse);
      expect(blue.checked, isTrue);
    });

    test('parses number inputs and reports parse errors for text inputs bound to numbers', () {
      final f = form(signal<M>({'age': 3, 'count': 1}), null, opts());
      final age = FakeElement('input', {'type': 'number'});
      bind(age, f['age']);
      expect(age.value, '3');
      age.type('42');
      expect(f['age']().value(), 42);
      age.type('');
      expect(f['age']().value(), isNull);

      final count = FakeElement('input');
      bind(count, f['count']);
      count.type('abc');
      expect(f['count']().errors().map((e) => e.kind), ['parse']);
      expect(f['count']().value(), 1);
      count.type('7');
      expect(f['count']().errors(), isEmpty);
      expect(f['count']().value(), 7);
    });

    test('binds date inputs to DateTime values', () {
      final f = form(signal<M>({'day': DateTime.utc(2026, 4, 1)}),
          (p) => minDate(p.child<DateTime?>('day'), DateTime.utc(2026)), opts());
      final el = FakeElement('input', {'type': 'date'});
      bind(el, f['day']);
      expect(el.value, '2026-04-01');
      expect(el.attributes['min'], '2026-01-01');
      el.type('2026-12-25');
      expect(f['day']().value(), DateTime.utc(2026, 12, 25));
    });

    test('writes native attributes from the field state', () {
      final isDisabled = signal(false);
      final f = form(signal<M>({'name': ''}), (p) {
        required(p['name']);
        maxLength(p['name'], 10);
        disabled(p['name'], when: (_) => isDisabled());
      }, opts(name: 'f'));
      final el = FakeElement('input');
      bind(el, f['name']);
      expect(el.attributes, {'name': 'f.name', 'required': '', 'maxLength': '10'});
      isDisabled.set(true);
      tick();
      expect(el.attributes['disabled'], '');
    });

    test('applies configured classes', () {
      final f = form(signal<M>({'name': ''}), (p) => required(p['name']), opts());
      final el = FakeElement('input');
      bind(el, f['name'], providers: [
        provideSignalFormsConfig(SignalFormsConfig(classes: {
          'ng-invalid': (b) => b.state().invalid(),
          'ng-touched': (b) => b.state().touched(),
        })),
      ]);
      expect(el.classes, {'ng-invalid'});
      el.type('x');
      el.blur();
      tick();
      expect(el.classes, {'ng-touched'});
    });

    test('focusBoundControl focuses the bound element', () {
      final f = form(signal<M>({'name': ''}), null, opts());
      final el = FakeElement('input');
      bind(el, f['name']);
      f['name']().focusBoundControl();
      expect(el.focusCount, 1);
    });

    test('reset re-writes the control and clears parse errors', () {
      final f = form(signal<M>({'count': 1}), null, opts());
      final el = FakeElement('input');
      bind(el, f['count']);
      el.type('abc');
      expect(f['count']().errors().map((e) => e.kind), ['parse']);
      f().reset();
      tick();
      expect(f['count']().errors(), isEmpty);
      expect(el.value, '1');
    });

    test('unregisters the binding and flushes blur debounces on destroy', () {
      final f = form(signal<M>({'name': ''}), (p) => debounce(p['name'], 'blur'), opts());
      final el = FakeElement('input');
      final (_, injector) = bind(el, f['name']);
      el.type('typed');
      expect(f['name']().value(), '');
      injector.destroy();
      expect(f['name']().formFieldBindings(), isEmpty);
      expect(f['name']().value(), 'typed');
    });
  });

  group('[formRoot]', () {
    test('submits through the form submission options', () async {
      var submitted = 0;
      final f = form(
          signal<M>({'name': 'x'}),
          null,
          FormOptions<M>(
              injector: newInjector(),
              submission: FormSubmitOptions<M>(action: (f, d) async {
                submitted++;
                return null;
              })));
      final dir = FormRoot();
      dir.fieldTree.applyValue(f);
      final event = FakeEvent('submit', null);
      dir.onSubmit(event);
      await whenStable();
      expect(event.defaultPrevented, isTrue);
      expect(submitted, 1);
    });

    test('does not submit without submission options', () {
      final f = form(signal<M>({'name': 'x'}), null, opts());
      final dir = FormRoot();
      dir.fieldTree.applyValue(f);
      final event = FakeEvent('submit', null);
      dir.onSubmit(event);
      expect(event.defaultPrevented, isTrue);
      expect(f().touched(), isFalse);
    });
  });
}
