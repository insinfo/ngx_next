// Directive wiring tests: directives are instantiated through node
// injectors on server-DOM elements, as compiled views create them, and DOM
// events are simulated by calling the host listeners.
//
// Directive providers declared with `ExistingProvider` (`NG_VALUE_ACCESSOR`,
// `NgControl`, `ControlContainer`) are registered here as
// `FactoryProvider`s resolving the directive from its node injector: the
// core NodeInjector resolves `useExisting` providers of directives inside
// an isolated environment injector, which cannot see the element's
// directives yet (see the forms report, "core changes").
import 'package:ngx_next/forms.dart';
import 'package:ngx_next/src/common/util/console.dart' show consoleSink;
import 'package:ngx_next/src/core/di/injector.dart';
import 'package:ngx_next/src/core/metadata.dart' show SimpleChange;
import 'package:ngx_next/src/core/signals/signals.dart';
import 'package:ngx_next/src/core/view/view.dart' show ChangeDetectorRef, NodeInjector;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

import '../model/util.dart' show timeout;
import 'util.dart';

/// An element with its node injector.
class Node {
  Node(this.element, this.injector);
  final SElement element;
  final NodeInjector injector;

  T get<T>(Type type) => injector.directive<T>(type);
}

/// Creates a node injector for [element] with the given directive types.
/// [accessor] is registered as `NG_VALUE_ACCESSOR`, [control] as
/// `NgControl` and [container] as `ControlContainer`.
Node node(
  FormsTestBed tb,
  SElement element, {
  Node? parent,
  Map<Type, Object? Function()> directives = const {},
  Type? accessor,
  Type? control,
  Type? container,
  List<Object> providers = const [],
}) {
  late NodeInjector inj;
  inj = NodeInjector(
    parent?.injector ?? tb.app.injector,
    element,
    renderer: tb.renderer,
    providers: [
      ValueProvider(ChangeDetectorRef, tb.cdr),
      if (accessor != null) FactoryProvider(NG_VALUE_ACCESSOR, () => inj.directive<Object?>(accessor), multi: true),
      if (control != null) FactoryProvider(NgControl, () => inj.directive<Object?>(control)),
      if (control != null) NG_CONTROL_INTEGRATION_PROVIDER,
      if (container != null) FactoryProvider(ControlContainer, () => inj.directive<Object?>(container)),
      ...providers,
    ],
  );
  directives.forEach(inj.registerDirectiveFactory);
  return Node(element, inj);
}

/// A [ControlDirectiveHost] for a custom control (`FormUiControl`).
class FakeHost implements ControlDirectiveHost {
  FakeHost(this.nativeElement, {this.inputs = const {'value', 'touched', 'dirty', 'valid', 'invalid', 'errors'}});

  @override
  final Object nativeElement;

  final Set<String> inputs;
  final Map<String, Object?> written = {};
  final List<Object?> modelWrites = [];
  void Function(Object? value)? modelListener;
  final Map<String, void Function()> outputListeners = {};

  @override
  String get descriptor => 'FakeHost';

  @override
  bool get hasPassThrough => false;

  @override
  Object? get customControl => this;

  @override
  void listenToCustomControlModel(void Function(Object? value) listener) => modelListener = listener;

  @override
  void listenToCustomControlOutput(String outputName, void Function() listener) =>
      outputListeners[outputName] = listener;

  @override
  void setCustomControlModelInput(Object? value) => modelWrites.add(value);

  @override
  bool customControlHasInput(String inputName) => inputs.contains(inputName);

  @override
  bool setInputOnDirectives(String inputName, Object? value,
      [bool Function(Object? currentValue, Object directive)? writePredicate]) {
    if (!inputs.contains(inputName)) return false;
    if (writePredicate != null && !writePredicate(written[inputName], this)) return true;
    written[inputName] = value;
    return true;
  }
}

class _ParseError implements FormParseError {
  _ParseError(this.kind);
  @override
  final String kind;
}

void main() {
  late FormsTestBed tb;
  late List<String> warnings;
  late void Function(String, String) previousSink;

  setUp(() async {
    tb = await FormsTestBed.start();
    warnings = [];
    previousSink = consoleSink;
    consoleSink = (level, message) => warnings.add(message);
  });

  tearDown(() {
    consoleSink = previousSink;
    tb.destroy();
  });

  Node ngModelInput({Node? parent, Map<String, String> attrs = const {}}) => node(
        tb,
        tb.element('input', attrs: attrs, parent: parent?.element),
        parent: parent,
        directives: {DefaultValueAccessor: DefaultValueAccessor.new, NgModel: NgModel.new},
        accessor: DefaultValueAccessor,
        control: NgModel,
      );

  group('NgModel (standalone)', () {
    test('writes the model to the view and emits ngModelChange on input', () async {
      final n = ngModelInput();
      final ngModel = n.get<NgModel>(NgModel);
      final changes = <Object?>[];
      ngModel.update.listen(changes.add);

      ngModel.model = 'hello';
      ngModel.ngOnChanges({'model': SimpleChange(null, 'hello', true)});
      await timeout();
      expect(n.element.getAttribute('value'), 'hello');
      expect(ngModel.value, 'hello');

      n.get<DefaultValueAccessor>(DefaultValueAccessor).handleInput('world');
      expect(changes, ['world']);
      expect(ngModel.value, 'world');
      expect(ngModel.dirty, isTrue);
      expect(ngModel.viewModel, 'world');

      n.get<DefaultValueAccessor>(DefaultValueAccessor).onTouched();
      expect(ngModel.touched, isTrue);
    });

    test('does not write back a model equal to the view model', () async {
      final n = ngModelInput();
      final ngModel = n.get<NgModel>(NgModel);
      ngModel.ngOnChanges({'model': SimpleChange(null, null, true)});
      await timeout();
      n.get<DefaultValueAccessor>(DefaultValueAccessor).handleInput('typed');
      ngModel.model = 'typed';
      ngModel.ngOnChanges({'model': SimpleChange(null, 'typed', false)});
      expect(ngModel.viewModel, 'typed');
    });

    test('supports updateOn: blur', () async {
      final n = ngModelInput();
      final ngModel = n.get<NgModel>(NgModel);
      final changes = <Object?>[];
      ngModel.update.listen(changes.add);
      ngModel.options = {'updateOn': 'blur'};
      ngModel.ngOnChanges({'options': SimpleChange(null, ngModel.options, true)});

      final accessor = n.get<DefaultValueAccessor>(DefaultValueAccessor);
      accessor.handleInput('a');
      expect(ngModel.value, isNull);
      expect(changes, isEmpty);
      accessor.onTouched();
      expect(ngModel.value, 'a');
      expect(changes, ['a']);
    });

    test('ngModel inside a form without name throws NG01352', () {
      final form = node(tb, tb.element('form'), directives: {NgForm: NgForm.new}, container: NgForm);
      form.get<NgForm>(NgForm);
      final n = ngModelInput(parent: form);
      final ngModel = n.get<NgModel>(NgModel);
      expect(() => ngModel.ngOnChanges({}), throwsA(predicate((e) => '$e'.startsWith('NG01352'))));
    });
  });

  group('NgForm', () {
    late Node form;
    late NgForm ngForm;

    setUp(() {
      form = node(tb, tb.element('form'), directives: {NgForm: NgForm.new}, container: NgForm);
      ngForm = form.get<NgForm>(NgForm);
    });

    NgModel named(String name, {Object? model}) {
      final n = ngModelInput(parent: form);
      final ngModel = n.get<NgModel>(NgModel);
      ngModel.name = name;
      ngModel.model = model;
      ngModel.ngOnChanges({
        'name': SimpleChange(null, name, true),
        'model': SimpleChange(null, model, true),
      });
      return ngModel;
    }

    test('registers named controls asynchronously', () async {
      named('first', model: 'Nancy');
      named('last', model: 'Drew');
      expect(ngForm.value, <String, Object?>{});
      await timeout();
      expect(ngForm.value, {'first': 'Nancy', 'last': 'Drew'});
      expect(ngForm.controls.keys, ['first', 'last']);
    });

    test('re-registers a control whose name changes', () async {
      final ngModel = named('first', model: 'x');
      await timeout();
      ngModel.name = 'renamed';
      ngModel.ngOnChanges({'name': SimpleChange('first', 'renamed', false)});
      await timeout();
      expect(ngForm.value, {'renamed': 'x'});
    });

    test('removes controls of destroyed directives', () async {
      final ngModel = named('first', model: 'x');
      await timeout();
      ngModel.ngOnDestroy();
      await timeout();
      expect(ngForm.value, <String, Object?>{});
    });

    test('submits, emits ngSubmit and keeps the default action of dialog forms', () async {
      final submits = <Object?>[];
      ngForm.ngSubmit.listen(submits.add);
      final event = FakeEvent('submit', tb.renderer.elementHandle(form.element));
      expect(ngForm.onSubmit(event), isFalse);
      expect(ngForm.submitted, isTrue);
      expect(submits, [same(event)]);

      tb.renderer.setAttribute(form.element, 'method', 'dialog');
      expect(ngForm.onSubmit(event), isTrue);
    });

    test('commits updateOn: submit values on submit', () async {
      ngForm.options = {'updateOn': 'submit'};
      ngForm.ngAfterViewInit();
      final ngModel = named('first', model: 'a');
      final changes = <Object?>[];
      ngModel.update.listen(changes.add);
      await timeout();

      final input = ngModel;
      // The accessor of the NgModel.
      (input.valueAccessor! as DefaultValueAccessor).handleInput('b');
      expect(ngForm.value, {'first': 'a'});
      ngForm.onSubmit(null);
      expect(ngForm.value, {'first': 'b'});
      expect(changes, ['b']);
    });

    test('resets the form and its submitted state', () async {
      named('first', model: 'a');
      await timeout();
      ngForm.onSubmit(null);
      ngForm.onReset();
      expect(ngForm.submitted, isFalse);
      expect(ngForm.value, {'first': null});
      ngForm.resetForm(value: {'first': 'z'});
      expect(ngForm.value, {'first': 'z'});
    });

    test('groups controls with ngModelGroup', () async {
      final groupNode = node(tb, tb.element('div', parent: form.element),
          parent: form, directives: {NgModelGroup: NgModelGroup.new}, container: NgModelGroup);
      final group = groupNode.get<NgModelGroup>(NgModelGroup);
      group.name = 'person';
      group.ngOnInit();
      final n = ngModelInput(parent: groupNode);
      final ngModel = n.get<NgModel>(NgModel);
      ngModel.name = 'login';
      ngModel.model = 'nancy';
      ngModel.ngOnChanges({'name': SimpleChange(null, 'login', true), 'model': SimpleChange(null, 'nancy', true)});
      await timeout();
      expect(ngForm.value, {
        'person': {'login': 'nancy'},
      });
      expect(ngModel.path, ['person', 'login']);
      expect(group.control, same(ngForm.form.get('person')));
    });
  });

  group('Reactive directives', () {
    late Node formNode;
    late FormGroupDirective formDir;
    late FormGroup model;

    setUp(() {
      model = FormGroup({
        'name': FormControl<String?>('Nancy'),
        'tags': FormArray<AbstractControl<Object?>>([FormControl<Object?>('a')]),
      });
      formNode = node(tb, tb.element('form'),
          directives: {FormGroupDirective: FormGroupDirective.new}, container: FormGroupDirective);
      formDir = formNode.get<FormGroupDirective>(FormGroupDirective);
      formDir.form = model;
      formDir.ngOnChanges({'form': SimpleChange(null, model, true)});
    });

    Node controlName(Object name, {Node? parent}) {
      final n = node(tb, tb.element('input', parent: (parent ?? formNode).element),
          parent: parent ?? formNode,
          directives: {DefaultValueAccessor: DefaultValueAccessor.new, FormControlName: FormControlName.new},
          accessor: DefaultValueAccessor,
          control: FormControlName);
      final dir = n.get<FormControlName>(FormControlName);
      dir.name = name;
      dir.ngOnChanges({'name': SimpleChange(null, name, true)});
      return n;
    }

    test('binds formControlName in both directions', () {
      final n = controlName('name');
      expect(n.element.getAttribute('value'), 'Nancy');
      n.get<DefaultValueAccessor>(DefaultValueAccessor).handleInput('Drew');
      expect(model.value['name'], 'Drew');
      model.get('name')!.setValue('Bess');
      expect(n.element.getAttribute('value'), 'Bess');
    });

    test('re-binds directives when a control is replaced', () {
      final n = controlName('name');
      model.setControl('name', FormControl<String?>('Replaced'));
      expect(n.element.getAttribute('value'), 'Replaced');
      expect(n.get<FormControlName>(FormControlName).control, same(model.get('name')));
    });

    test('binds controls of a formArrayName by index', () {
      final arrayNode = node(tb, tb.element('div', parent: formNode.element),
          parent: formNode, directives: {FormArrayName: FormArrayName.new}, container: FormArrayName);
      final arrayDir = arrayNode.get<FormArrayName>(FormArrayName);
      arrayDir.name = 'tags';
      arrayDir.ngOnInit();
      final n = controlName(0, parent: arrayNode);
      expect(n.element.getAttribute('value'), 'a');
      n.get<DefaultValueAccessor>(DefaultValueAccessor).handleInput('b');
      expect(model.value['tags'], ['b']);
      expect(n.get<FormControlName>(FormControlName).path, ['tags', '0']);
    });

    test('throws NG01050 for formControlName without a parent form', () {
      final n = node(tb, tb.element('input'),
          directives: {DefaultValueAccessor: DefaultValueAccessor.new, FormControlName: FormControlName.new},
          accessor: DefaultValueAccessor,
          control: FormControlName);
      final dir = n.get<FormControlName>(FormControlName);
      dir.name = 'x';
      expect(() => dir.ngOnChanges({}), throwsA(predicate((e) => '$e'.startsWith('NG01050'))));
    });

    test('warns once about ngModel with formControlName', () {
      final n = controlName('name');
      final dir = n.get<FormControlName>(FormControlName);
      FormControlName.ngModelWarningSentOnce.sent = false;
      dir.model = 'x';
      dir.ngOnChanges({'model': SimpleChange(null, 'x', true)});
      dir.model = 'y';
      dir.ngOnChanges({'model': SimpleChange('x', 'y', false)});
      expect(warnings.where((w) => w.contains('ngModel on the same form field as formControlName')).length, 1);
      expect(model.value['name'], 'y');
    });

    test('warns about the disabled attribute', () {
      final n = controlName('name');
      n.get<FormControlName>(FormControlName).isDisabled = true;
      expect(warnings.single, contains('disabled attribute with a reactive form directive'));
    });

    test('formControl binds a standalone control', () {
      final control = FormControl<String?>('init', Validators.required);
      final n = node(tb, tb.element('input'),
          directives: {DefaultValueAccessor: DefaultValueAccessor.new, FormControlDirective: FormControlDirective.new},
          accessor: DefaultValueAccessor,
          control: FormControlDirective);
      final dir = n.get<FormControlDirective>(FormControlDirective);
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      expect(n.element.getAttribute('value'), 'init');
      n.get<DefaultValueAccessor>(DefaultValueAccessor).handleInput('');
      expect(control.value, '');
      expect(control.hasError('required'), isTrue);

      // Disabling the control disables the element.
      control.disable();
      expect(n.element.hasAttribute('disabled'), isTrue);
      control.enable();
      expect(n.element.hasAttribute('disabled'), isFalse);

      // Destroying the directive detaches the accessor.
      dir.ngOnDestroy();
      control.setValue('after');
      expect(n.element.getAttribute('value'), isNot('after'));
    });

    test('submit and reset', () {
      final submits = <Object?>[];
      formDir.ngSubmit.listen(submits.add);
      controlName('name');
      model.get('name')!.setValue('x');
      expect(formDir.onSubmit(null), isFalse);
      expect(formDir.submitted, isTrue);
      expect(submits, [null]);
      formDir.onReset();
      expect(formDir.submitted, isFalse);
      expect(model.value['name'], isNull);
    });
  });

  group('NgControlStatus', () {
    test('reflects the control state', () {
      final control = FormControl<String?>(null, Validators.required);
      final dir = FormControlDirective.withDependencies(valueAccessors: [DummyControlValueAccessor()]);
      final status = NgControlStatus.withControl(dir);
      expect(status.isValid, isFalse, reason: 'no control bound yet');
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      expect(status.isInvalid, isTrue);
      expect(status.isPristine, isTrue);
      expect(status.isUntouched, isTrue);
      control.setValue('x');
      control.markAsDirty();
      control.markAsTouched();
      expect(status.isValid, isTrue);
      expect(status.isDirty, isTrue);
      expect(status.isTouched, isTrue);
      expect(status.isPending, isFalse);
    });

    test('tracks the control signals', () {
      final control = FormControl<String?>(null, Validators.required);
      final dir = FormControlDirective.withDependencies(valueAccessors: [DummyControlValueAccessor()]);
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      final status = NgControlStatus.withControl(dir);
      final valid = computed(() => status.isValid);
      final touched = computed(() => status.isTouched);
      expect(valid(), isFalse);
      expect(touched(), isFalse);
      control.setValue('x');
      control.markAsTouched();
      expect(valid(), isTrue);
      expect(touched(), isTrue);
    });

    test('group status reports submission', () {
      final form = NgForm.withValidators([], []);
      final status = NgControlStatusGroup.withContainer(form);
      final submitted = computed(() => status.isSubmitted);
      expect(submitted(), isFalse);
      form.onSubmit(null);
      expect(submitted(), isTrue);

      final reactive = FormGroupDirective.withValidators([], []);
      final reactiveStatus = NgControlStatusGroup.withContainer(reactive);
      expect(reactiveStatus.isValid, isFalse, reason: 'no form bound yet');
      reactive.form = FormGroup({});
      reactive.onSubmit(null);
      expect(reactiveStatus.isSubmitted, isTrue);
      expect(NgControlStatusGroup.withContainer(null).isSubmitted, isFalse);
    });
  });

  group('custom controls (ngControlCreate / ngControlUpdate)', () {
    late Node n;
    late FormControlDirective dir;
    late FakeHost host;

    setUp(() {
      n = node(tb, tb.element('custom-input'),
          directives: {FormControlDirective: FormControlDirective.new}, control: FormControlDirective);
      dir = n.get<FormControlDirective>(FormControlDirective);
      host = FakeHost(n.element);
      dir.ngControlCreate(host);
    });

    test('binds the value and the status to the custom control', () {
      final control = FormControl<String?>('v', Validators.required);
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      expect(dir.isCustomControlBased, isTrue);
      expect(dir.valueAccessor, isNull);
      dir.ngControlUpdate(host);
      expect(host.modelWrites, ['v']);
      expect(host.written['valid'], isTrue);
      expect(host.written['touched'], isFalse);
      expect(host.written['errors'], isEmpty);

      control.setValue(null);
      dir.ngControlUpdate(host);
      expect(host.modelWrites, ['v', null]);
      final errors = host.written['errors']! as List<Object?>;
      expect(errors.single, isA<ReactiveValidationError<Object?>>());
      expect((errors.single! as ReactiveValidationError<Object?>).kind, 'required');
      expect(host.written['invalid'], isTrue);
    });

    test('commits values and touches from the custom control', () {
      final control = FormControl<String?>('v');
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      dir.ngControlUpdate(host);
      final changes = <Object?>[];
      dir.update.listen(changes.add);

      host.modelListener!('typed');
      expect(control.value, 'typed');
      expect(control.dirty, isTrue);
      expect(changes, ['typed']);
      dir.ngControlUpdate(host);
      expect(host.modelWrites, ['v'], reason: 'the custom control already holds the value');

      host.outputListeners['touch']!();
      expect(control.touched, isTrue);
    });

    test('defers commits with updateOn: blur', () {
      final control = FormControl<String?>('v', const FormControlOptions(updateOn: FormHooks.blur));
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      dir.ngControlUpdate(host);
      host.modelListener!('typed');
      expect(control.value, 'v');
      host.outputListeners['touch']!();
      expect(control.value, 'typed');
      expect(control.touched, isTrue);
    });

    test('falls back to the native disabled attribute', () {
      final input = tb.element('input');
      final inputNode = node(tb, input,
          directives: {FormControlDirective: FormControlDirective.new}, control: FormControlDirective);
      final inputDir = inputNode.get<FormControlDirective>(FormControlDirective);
      final inputHost = FakeHost(input, inputs: const {'value'});
      inputDir.ngControlCreate(inputHost);
      final control = FormControl<String?>.state(const FormControlState('v', disabled: true));
      inputDir.form = control;
      inputDir.ngOnChanges({'form': SimpleChange(null, control, true)});
      inputDir.ngControlUpdate(inputHost);
      expect(input.hasAttribute('disabled'), isTrue);
      control.enable();
      inputDir.ngControlUpdate(inputHost);
      expect(input.hasAttribute('disabled'), isFalse);
    });

    test('notifies the custom control of resets through FORM_CONTROL_INTEGRATION', () {
      final control = FormControl<String?>('v');
      final resets = <Object?>[];
      final integration = n.injector.get<FormControlIntegration>(FORM_CONTROL_INTEGRATION);
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      integration.onReset = resets.add;
      control.reset(value: 'r');
      expect(resets, ['r']);
      expect(host.modelWrites.last, 'r');
    });

    test('adds parse errors of the custom control as validation errors', () async {
      final control = FormControl<String?>('v');
      final parseErrors = signal<List<FormParseError>>([_ParseError('parse')]);
      final integration = n.injector.get<FormControlIntegration>(FORM_CONTROL_INTEGRATION);
      integration.setParseErrors(parseErrors);
      dir.form = control;
      dir.ngOnChanges({'form': SimpleChange(null, control, true)});
      expect(control.errors!.keys, ['parse']);

      parseErrors.set(const []);
      tb.tick();
      await timeout();
      tb.tick();
      expect(control.errors, isNull);
    });
  });
}
