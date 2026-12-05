// Port of angular/packages/forms/src/form_builder.ts.
import '../core/di/injector.dart';
import '../core/metadata.dart';
import 'model/model.dart';

/// Whether [options] is an [AbstractControlOptions] (or a map carrying its
/// keys), as opposed to the deprecated `{validator, asyncValidator}` map.
bool _isAbstractControlOptions(Object? options) {
  if (options is AbstractControlOptions) return true;
  return options is Map &&
      (options.containsKey('asyncValidators') ||
          options.containsKey('validators') ||
          options.containsKey('updateOn'));
}

AbstractControlOptions _toAbstractControlOptions(Object options) {
  if (options is AbstractControlOptions) return options;
  final map = options as Map<Object?, Object?>;
  return FormControlOptions(
    validators: map['validators'],
    asyncValidators: map['asyncValidators'],
    updateOn: FormHooks.parse(map['updateOn']),
    nonNullable: map['nonNullable'] == true,
    initialValueIsDefault: map['initialValueIsDefault'] == true,
  );
}

/// Angular passes any plain object given as `validatorOrOpts` to the control
/// constructors, which treat it as an options object. Dart maps written in
/// that style (`{'updateOn': 'blur'}`) are converted to
/// [FormControlOptions]; functions, lists and option objects pass through.
Object? _normalizeValidatorOrOpts(Object? validatorOrOpts) =>
    validatorOrOpts is Map ? _toAbstractControlOptions(validatorOrOpts) : validatorOrOpts;

/// Creates an [AbstractControl] from a user-specified configuration.
///
/// The `FormBuilder` provides syntactic sugar that shortens creating
/// instances of a [FormControl], [FormGroup], or [FormArray]. It reduces the
/// amount of boilerplate needed to build complex forms.
///
/// A control configuration is one of:
/// * an existing [AbstractControl] (used as is);
/// * a `List` `[formState, validatorOrValidators?, asyncValidatorOrValidators?]`;
/// * a [FormControlState] or any other value (the initial value).
///
/// ```dart
/// final fb = inject<FormBuilder>(FormBuilder);
/// final form = fb.group({
///   'name': ['', Validators.required],
///   'address': fb.group({'street': '', 'city': ''}),
///   'aliases': fb.array(['']),
/// });
/// ```
@Injectable()
class FormBuilder {
  FormBuilder();

  bool _useNonNullable = false;

  /// Returns a FormBuilder in which automatically constructed [FormControl]
  /// elements have `{nonNullable: true}` and are non-nullable.
  ///
  /// **Constructing non-nullable controls**
  ///
  /// When constructing a control, it will be non-nullable, and will reset to
  /// its initial value.
  NonNullableFormBuilder get nonNullable => _NonNullableFormBuilder();

  /// Constructs a new [FormGroup] instance.
  ///
  /// [controls] is a collection of child controls. The key for each child is
  /// the name under which it is registered.
  ///
  /// [options] is an [AbstractControlOptions] (or a map with its keys:
  /// `validators`, `asyncValidators`, `updateOn`). The deprecated map form
  /// `{'validator': fn, 'asyncValidator': fn}` is also accepted.
  FormGroup group(Map<String, Object?> controls, [Object? options]) {
    final reducedControls = reduceControls<AbstractControl<Object?>>(controls);
    AbstractControlOptions newOptions = const FormControlOptions();
    if (_isAbstractControlOptions(options)) {
      newOptions = _toAbstractControlOptions(options!);
    } else if (options != null) {
      final legacy = options as Map<Object?, Object?>;
      newOptions = FormControlOptions(validators: legacy['validator'], asyncValidators: legacy['asyncValidator']);
    }
    return FormGroup(reducedControls, newOptions);
  }

  /// Constructs a new [FormRecord] instance. Accepts a single generic
  /// argument, which is the type of each control inside the record.
  FormRecord<C> record<C extends AbstractControl<Object?>>(Map<String, Object?> controls,
      [AbstractControlOptions? options]) {
    final reducedControls = reduceControls<C>(controls);
    return FormRecord<C>(reducedControls, options);
  }

  /// Constructs a new [FormControl] with the given state, validators and
  /// options. Sets `{nonNullable: true}` in the options to get a
  /// non-nullable control. Otherwise, the control will be nullable. Accepts a
  /// single generic argument, which is the type of the control's value.
  ///
  /// [formState] initializes the control with an initial state value, or
  /// with a [FormControlState] that contains both a value and a disabled
  /// status. [validatorOrOpts] is a synchronous validator function, a `List`
  /// of such functions, or a [FormControlOptions] object. [asyncValidator]
  /// is a single async validator or a `List` of them.
  FormControl<T> control<T>(Object? formState, [Object? validatorOrOpts, Object? asyncValidator]) {
    validatorOrOpts = _normalizeValidatorOrOpts(validatorOrOpts);
    if (!_useNonNullable) {
      return FormControl<T>.fromFormState(formState, validatorOrOpts, asyncValidator);
    }
    final AbstractControlOptions options;
    if (_isAbstractControlOptions(validatorOrOpts)) {
      options = _toAbstractControlOptions(validatorOrOpts!);
    } else {
      options = AbstractControlOptions(validators: validatorOrOpts, asyncValidators: asyncValidator);
    }
    return FormControl<T>.fromFormState(
      formState,
      FormControlOptions(
        validators: options.validators,
        asyncValidators: options.asyncValidators,
        updateOn: options.updateOn,
        nonNullable: true,
      ),
    );
  }

  /// Constructs a new [FormArray] from the given array of configurations,
  /// validators and options. Accepts a single generic argument, which is the
  /// type of each control inside the array.
  FormArray<C> array<C extends AbstractControl<Object?>>(List<Object?> controls,
      [Object? validatorOrOpts, Object? asyncValidator]) {
    final createdControls = <C>[for (final c in controls) createControl(c) as C];
    return FormArray<C>(createdControls, _normalizeValidatorOrOpts(validatorOrOpts), asyncValidator);
  }

  /// Framework-internal (Angular's `_reduceControls`).
  Map<String, C> reduceControls<C extends AbstractControl<Object?>>(Map<String, Object?> controls) {
    final createdControls = <String, C>{};
    controls.forEach((controlName, config) {
      createdControls[controlName] = createControl(config) as C;
    });
    return createdControls;
  }

  /// Framework-internal (Angular's `_createControl`).
  AbstractControl<Object?> createControl(Object? controls) {
    if (controls is FormControl) {
      return controls;
    } else if (controls is AbstractControl) {
      return controls;
    } else if (controls is List) {
      final value = controls.isNotEmpty ? controls[0] : null;
      final validator = controls.length > 1 ? controls[1] : null;
      final asyncValidator = controls.length > 2 ? controls[2] : null;
      return control<Object?>(value, validator, asyncValidator);
    } else {
      return control<Object?>(controls);
    }
  }
}

final class _NonNullableFormBuilder extends FormBuilder implements NonNullableFormBuilder {
  _NonNullableFormBuilder() {
    _useNonNullable = true;
  }
}

/// [FormBuilder] which automatically constructs [FormControl] elements
/// with `{nonNullable: true}` and are non-nullable.
///
/// Injecting it returns `inject(FormBuilder).nonNullable`.
abstract class NonNullableFormBuilder {
  /// Similar to [FormBuilder.group], except any implicitly constructed
  /// [FormControl] will be non-nullable (i.e. it will have `nonNullable` set
  /// to true). Note that already-constructed controls will not be altered.
  FormGroup group(Map<String, Object?> controls, [Object? options]);

  /// Similar to [FormBuilder.record], except any implicitly constructed
  /// [FormControl] will be non-nullable.
  FormRecord<C> record<C extends AbstractControl<Object?>>(Map<String, Object?> controls,
      [AbstractControlOptions? options]);

  /// Similar to [FormBuilder.array], except any implicitly constructed
  /// [FormControl] will be non-nullable.
  FormArray<C> array<C extends AbstractControl<Object?>>(List<Object?> controls,
      [Object? validatorOrOpts, Object? asyncValidator]);

  /// Similar to [FormBuilder.control], except this overridden version of
  /// `control` forces `nonNullable` to be `true`, resulting in the control
  /// always being non-nullable.
  FormControl<T> control<T>(Object? formState, [Object? validatorOrOpts, Object? asyncValidator]);
}

/// UntypedFormBuilder is the same as [FormBuilder], but it provides untyped
/// controls.
///
/// In Dart a builder call without a type context already produces
/// `AbstractControl<Object?>` children (Angular's untyped `any` forms), so
/// this class only exists for API parity.
@Injectable()
class UntypedFormBuilder extends FormBuilder {
  UntypedFormBuilder();
}

/// `providedIn: 'root'` definitions of the form builders.
final InjectableDef<FormBuilder> formBuilderInjectable =
    InjectableDef<FormBuilder>(token: FormBuilder, factory: FormBuilder.new);

/// `NonNullableFormBuilder` resolves to `inject(FormBuilder).nonNullable`.
final InjectableDef<NonNullableFormBuilder> nonNullableFormBuilderInjectable = InjectableDef<NonNullableFormBuilder>(
    token: NonNullableFormBuilder, factory: () => inject<FormBuilder>(FormBuilder).nonNullable);

final InjectableDef<UntypedFormBuilder> untypedFormBuilderInjectable =
    InjectableDef<UntypedFormBuilder>(token: UntypedFormBuilder, factory: UntypedFormBuilder.new);
