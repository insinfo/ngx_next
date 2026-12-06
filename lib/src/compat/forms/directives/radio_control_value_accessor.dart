// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/radio_control_value_accessor.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart' show Renderer;
import '../../../core/view/view.dart' show ElementRef;
import 'control_value_accessor.dart' show ChangeHandler, ControlValueAccessor, ngValueAccessor, TouchHandler;
import 'ng_control.dart' show NgControl;
import 'shared.dart' show setElementDisabled;

const Provider radioValueAccessor = ExistingProvider(ngValueAccessor, RadioControlValueAccessor, multi: true);

/// Internal class used by Angular to uncheck radio buttons with the matching
/// name.
///
/// ngforms requires it in the application providers (`formProviders`); here
/// it is also `providedIn: 'root'` (the ngx_next default of `@Injectable`),
/// so `formProviders` is optional. Providing it in a component still gives
/// that subtree its own registry.
@Injectable()
class RadioControlRegistry {
  final List<List<Object>> _accessors = [];
  void add(NgControl control, RadioControlValueAccessor accessor) {
    _accessors.add([control, accessor]);
  }

  void remove(RadioControlValueAccessor accessor) {
    var indexToRemove = -1;
    for (var i = 0; i < _accessors.length; ++i) {
      if (identical(_accessors[i][1], accessor)) {
        indexToRemove = i;
      }
    }
    _accessors.removeAt(indexToRemove);
  }

  void select(RadioControlValueAccessor accessor) {
    for (var c in _accessors) {
      if (identical((c[0] as NgControl).control?.root, accessor._control.control?.root) &&
          !identical(c[1], accessor)) {
        (c[1] as RadioControlValueAccessor).fireUncheck();
      }
    }
  }
}

/// The value provided by the forms API for radio buttons.
class RadioButtonState {
  final bool checked;
  final String value;

  RadioButtonState(this.checked, this.value);
}

/// The accessor for writing a radio control value and listening to changes that
/// is used by the `NgModel`, `NgFormControl`, and `NgControlName` directives.
///
/// ### Example
///
/// ```dart
/// @Component(
///   template: '''
///     <input type="radio" name="food" [(ngModel)]="foodChicken">
///     <input type="radio" name="food" [(ngModel)]="foodFish">
///   '''
/// )
/// class FoodCmp {
///   RadioButtonState foodChicken = new RadioButtonState(true, "chicken");
///   RadioButtonState foodFish = new RadioButtonState(false, "fish");
/// }
/// ```
@Directive(
  selector: 'input[type=radio][ngControl],'
      'input[type=radio][ngFormControl],'
      'input[type=radio][ngModel]',
  providers: [radioValueAccessor],
  host: {
    '(change)': 'changeHandler()',
    // TODO(compat): inherited from TouchHandler in ngforms; drop once the ngx
    // compiler merges the member metadata of mixins.
    '(blur)': 'touchHandler()',
  },
)
class RadioControlValueAccessor extends Object
    with TouchHandler, ChangeHandler<RadioButtonState>
    implements ControlValueAccessor<RadioButtonState>, OnDestroy, OnInit {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;
  final RadioControlRegistry _registry;
  final Injector _injector;
  RadioButtonState? _state;
  late NgControl _control;

  @Input()
  String? name;

  RadioControlValueAccessor(this._elementRef, this._renderer, this._registry, this._injector);

  void changeHandler() {
    onChange(RadioButtonState(true, _state!.value), rawValue: _state!.value);
    _registry.select(this);
  }

  @override
  void ngOnInit() {
    _control = _injector.get<NgControl>(NgControl);
    _registry.add(_control, this);
  }

  @override
  void ngOnDestroy() {
    _registry.remove(this);
  }

  @override
  void writeValue(RadioButtonState? value) {
    _state = value;
    if (value?.checked ?? false) {
      _renderer.setProperty(_elementRef.nativeElement, 'checked', true);
    }
  }

  void fireUncheck() {
    onChange(RadioButtonState(false, _state!.value), rawValue: _state!.value);
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    setElementDisabled(_renderer, _elementRef.nativeElement, isDisabled);
  }
}
