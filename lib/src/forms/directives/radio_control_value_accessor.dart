// Port of angular/packages/forms/src/directives/radio_control_value_accessor.ts.
import '../../common/util/js.dart' show jsStrictEquals;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ngDevModeEnabled;
import '../errors.dart';
import 'control_value_accessor.dart';
import 'ng_control.dart';
import 'shared.dart';

const Provider radioValueAccessor = ExistingProvider(NG_VALUE_ACCESSOR, RadioControlValueAccessor, multi: true);

Never _throwNameError() {
  throw RuntimeError(FormsErrorCode.nameAndFormControlNameMustMatch, '''

      If you define both a name and a formControlName attribute on your radio button, their values
      must match. Ex: <input type="radio" formControlName="food" name="food">
    ''');
}

/// Class used by Angular to track radio buttons. For internal use only.
@Injectable()
class RadioControlRegistry {
  RadioControlRegistry();

  final List<(NgControl, RadioControlValueAccessor)> _accessors = <(NgControl, RadioControlValueAccessor)>[];

  /// Adds a control to the internal registry. For internal use only.
  void add(NgControl control, RadioControlValueAccessor accessor) {
    _accessors.add((control, accessor));
  }

  /// Removes a control from the internal registry. For internal use only.
  void remove(RadioControlValueAccessor accessor) {
    for (var i = _accessors.length - 1; i >= 0; --i) {
      if (identical(_accessors[i].$2, accessor)) {
        _accessors.removeAt(i);
        return;
      }
    }
  }

  /// Selects a radio button. For internal use only.
  void select(RadioControlValueAccessor accessor) {
    // Snapshot: unchecking a radio may run user code that changes the
    // registry (Angular iterates with `forEach` over a live array).
    for (final c in List<(NgControl, RadioControlValueAccessor)>.of(_accessors)) {
      if (_isSameGroup(c, accessor) && !identical(c.$2, accessor)) {
        c.$2.fireUncheck(accessor.value);
      }
    }
  }

  bool _isSameGroup((NgControl, RadioControlValueAccessor) controlPair, RadioControlValueAccessor accessor) {
    if (controlPair.$1.control == null) return false;
    return identical(controlPair.$1.parent, accessor.ngControl.parent) && controlPair.$2.name == accessor.name;
  }
}

/// `providedIn: 'root'` definition of [RadioControlRegistry].
final InjectableDef<RadioControlRegistry> radioControlRegistryInjectable =
    InjectableDef<RadioControlRegistry>(token: RadioControlRegistry, factory: RadioControlRegistry.new);

/// The [ControlValueAccessor] for writing radio control values and
/// listening to radio control changes. The value accessor is used by the
/// `FormControlDirective`, `FormControlName`, and `NgModel` directives.
///
/// ```html
/// <form [formGroup]="form">
///   <input type="radio" formControlName="food" value="beef" > Beef
///   <input type="radio" formControlName="food" value="lamb"> Lamb
///   <input type="radio" formControlName="food" value="fish"> Fish
/// </form>
/// ```
@Directive(
  selector:
      'input[type=radio]:not([ngNoCva])[formControlName],input[type=radio]:not([ngNoCva])[formControl],input[type=radio]:not([ngNoCva])[ngModel]',
  host: {'(change)': 'handleChange()', '(blur)': 'onTouched()'},
  providers: [radioValueAccessor],
)
class RadioControlValueAccessor extends BuiltInControlValueAccessor implements OnChanges, OnInit, OnDestroy {
  /// Must be created in the injection context of the host element.
  RadioControlValueAccessor()
      : _registry = _injectRegistry(),
        _injector = inject<Injector>(Injector),
        _callSetDisabledState =
            inject<SetDisabledStateOption?>(CALL_SET_DISABLED_STATE, optional: true) ?? setDisabledStateDefault,
        super();

  static RadioControlRegistry _injectRegistry() {
    injectableRegistry.putIfAbsent(RadioControlRegistry, () => radioControlRegistryInjectable);
    return inject<RadioControlRegistry>(RadioControlRegistry);
  }

  final RadioControlRegistry _registry;
  final Injector _injector;
  final SetDisabledStateOption _callSetDisabledState;

  /// Framework-internal: whether the radio is checked (Angular's `_state`).
  bool state = false;

  /// Framework-internal: the control directive of the radio (Angular's
  /// `_control`), available from `ngOnInit`.
  NgControl get ngControl => _ngControl!;
  NgControl? _ngControl;

  /// Framework-internal: the registered change function (Angular's `_fn`).
  void Function(Object? value)? fn;

  bool _setDisabledStateFired = false;

  /// The registered callback function called when a change event occurs on
  /// the input element (Angular overrides `onChange` with a zero-argument
  /// function; the host `change` listener calls [handleChange]).
  void Function() _radioOnChange = _noop;

  static void _noop() {}

  /// Handles the `change` event of the radio.
  void handleChange() => _radioOnChange();

  /// Tracks the name of the radio input element.
  @Input()
  String? name;

  /// Tracks the name of the `FormControl` bound to the directive. The name
  /// corresponds to a key in the parent `FormGroup` or `FormArray`.
  @Input()
  String? formControlName;

  /// Tracks the value of the radio input element.
  @Input()
  Object? value;

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    final control = _ngControl?.control;

    if (changes.containsKey('value') && control != null) {
      writeValue(control.value);
    }
  }

  @override
  void ngOnInit() {
    _ngControl = _injector.get<NgControl>(NgControl);
    _checkName();
    _registry.add(ngControl, this);
  }

  @override
  void ngOnDestroy() {
    _registry.remove(this);
  }

  /// Sets the "checked" property value on the radio input element.
  @override
  void writeValue(Object? value) {
    state = jsStrictEquals(value, this.value);
    setProperty('checked', state);
  }

  /// Registers a function called when the control value changes.
  @override
  void registerOnChange(void Function(Object? value) fn) {
    this.fn = fn;
    _radioOnChange = () {
      fn(value);
      _registry.select(this);
    };
  }

  @override
  void setDisabledState(bool isDisabled) {
    // `setDisabledState` is supposed to be called whenever the disabled
    // state of a control changes, including upon control creation. However,
    // a longstanding bug caused the method to not fire when an *enabled*
    // control was attached. This bug was fixed in v15 in #47576.
    //
    // This had a side effect: previously, it was possible to instantiate a
    // reactive form control with `[attr.disabled]=true`, even though the
    // corresponding control was enabled in the model. This resulted in a
    // mismatch between the model and the DOM. Now, because
    // `setDisabledState` is always called, the value in the DOM will be
    // immediately overwritten with the "correct" enabled value.
    //
    // However, the fix also created an exceptional case: radio buttons.
    // Because Reactive Forms models the entire group of radio buttons as a
    // single `FormControl`, there is no way to control the disabled state
    // for individual radios, so they can no longer be configured as
    // disabled. Thus, we keep the old behavior for radio buttons, so that
    // `[attr.disabled]` continues to work. Specifically, we drop the first
    // call to `setDisabledState` if `disabled` is `false`, and we are not in
    // legacy mode.
    if (_setDisabledStateFired ||
        isDisabled ||
        _callSetDisabledState == SetDisabledStateOption.whenDisabledForLegacyCode) {
      setProperty('disabled', isDisabled);
    }
    _setDisabledStateFired = true;
  }

  /// Sets the "value" on the radio input element and unchecks it.
  void fireUncheck(Object? value) {
    writeValue(value);
  }

  void _checkName() {
    final name = this.name;
    final formControlName = this.formControlName;
    if (name != null &&
        name.isNotEmpty &&
        formControlName != null &&
        formControlName.isNotEmpty &&
        name != formControlName &&
        ngDevModeEnabled) {
      _throwNameError();
    }
    if ((name == null || name.isEmpty) && formControlName != null && formControlName.isNotEmpty) {
      this.name = formControlName;
    }
  }
}
