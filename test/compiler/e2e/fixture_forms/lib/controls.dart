// Custom form controls and helper directives of the forms fixture.
import 'package:ngx_next/core.dart';
import 'package:ngx_next/forms.dart';

/// A ControlValueAccessor component (Angular's value_accessor_integration
/// `CounterInput`-like custom accessor).
@Component(
  selector: 'counter-input',
  template: '<button class="inc" (click)="increment()">{{ value }}</button>',
  changeDetection: ChangeDetectionStrategy.eager,
  providers: [ExistingProvider(NG_VALUE_ACCESSOR, CounterInput, multi: true)],
)
class CounterInput with ControlValueAccessor {
  int value = 0;
  bool isDisabled = false;
  void Function(Object? value) _onChange = _noopChange;
  void Function() _onTouched = _noop;

  /// The `name` input (set by `[formField]` when it is unset).
  @Input()
  String? name;

  static void _noopChange(Object? _) {}
  static void _noop() {}

  void increment() {
    value++;
    _onChange(value);
    _onTouched();
  }

  @override
  void writeValue(Object? obj) => value = obj is int ? obj : 0;

  @override
  void registerOnChange(void Function(Object? value) fn) => _onChange = fn;

  @override
  void registerOnTouched(void Function() fn) => _onTouched = fn;

  @override
  void setDisabledState(bool isDisabled) => this.isDisabled = isDisabled;
}

/// A ControlValueAccessor component with a required signal `name` input
/// (signal forms interop: `[formField]` must not override a bound name).
@Component(
  selector: 'named-cva',
  template: '{{ value }}',
  changeDetection: ChangeDetectionStrategy.eager,
  providers: [ExistingProvider(NG_VALUE_ACCESSOR, NamedCva, multi: true)],
)
class NamedCva with ControlValueAccessor {
  final name = input.required<String>();
  Object? value;

  @override
  void writeValue(Object? obj) => value = obj;

  @override
  void registerOnChange(void Function(Object? value) fn) {}

  @override
  void registerOnTouched(void Function() fn) {}
}

/// A signal forms custom control (`FormValueControl`): a `value` model and
/// some of the optional `FormUiControl` inputs.
@Component(
  selector: 'rating-control',
  changeDetection: ChangeDetectionStrategy.eager,
  template: '<span class="stars">{{ value() }}</span>',
)
class RatingControl with FormUiControl<int> implements FormValueControl<int> {
  @override
  final value = model<int>(0);

  @override
  final InputSignalWithTransform<bool, Object?> disabled = input<bool>(false);

  @override
  final InputSignalWithTransform<bool, Object?> touched = input<bool>(false);

  @override
  final InputSignalWithTransform<List<ValidationError>, Object?> errors =
      input<List<ValidationError>>(const <ValidationError>[]);

  @override
  final OutputEmitterRef<void> touch = output<void>();

  void rate(int stars) => value.set(stars);
  void blur() => touch.emit(null);
}

/// A directive with inputs named after field state properties: `[formField]`
/// forwards the state to them (signal forms interop "properties").
@Directive(selector: '[stateProbe]')
class StateProbe {
  final disabled = input<bool>(false);
  final touched = input<bool>(false);
}

/// A plain directive with a `formField` input: `[formField]` on its host is
/// a pass-through (the control directive does not bind the host).
@Directive(selector: '[passThrough]')
class PassThrough {
  final formField = input<Object?>(null);
}

/// Two validator directives on the same element: their multi providers are
/// merged into one `NG_VALIDATORS` list (Angular's element injector).
@Directive(
  selector: '[noFoo]',
  providers: [ExistingProvider(NG_VALIDATORS, NoFoo, multi: true)],
)
class NoFoo with Validator {
  @override
  ValidationErrors? validate(AbstractControl<Object?> control) => control.value == 'foo' ? {'noFoo': true} : null;
}

@Directive(
  selector: '[noBar]',
  providers: [ExistingProvider(NG_VALIDATORS, NoBar, multi: true)],
)
class NoBar with Validator {
  @override
  ValidationErrors? validate(AbstractControl<Object?> control) =>
      '${control.value}'.contains('bar') ? {'noBar': true} : null;
}

/// A component whose template uses `ngModel` inside the form of its parent
/// (Angular's "ngModel in a nested component with viewProviders").
@Component(
  selector: 'nested-input',
  imports: [FormsModule],
  template: '<input id="nested" name="nested" [(ngModel)]="nested">',
  changeDetection: ChangeDetectionStrategy.eager,
  viewProviders: [ExistingProvider(ControlContainer, NgForm)],
)
class NestedInput {
  String nested = 'inner';
}
