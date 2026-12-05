// Port of angular/packages/forms/src/directives/select_multiple_control_value_accessor.ts.
import 'dart:collection';

import '../../common/util/js.dart' show jsIdentityHash, jsObjectIs, jsToString, jsTypeOf;
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ElementRef;
import 'control_value_accessor.dart';
import 'select_control_value_accessor.dart' show CompareWithFn, checkCompareWith;
import 'select_options.dart';

const Provider selectMultipleValueAccessor =
    ExistingProvider(NG_VALUE_ACCESSOR, SelectMultipleControlValueAccessor, multi: true);

String _buildValueString(String? id, Object? value) {
  if (id == null) return jsToString(value);
  if (value is String) value = "'$value'";
  if (value != null && jsTypeOf(value) == 'object') value = 'Object';
  final s = '$id: ${jsToString(value)}';
  return s.length > 50 ? s.substring(0, 50) : s;
}

String _extractId(String valueString) => valueString.split(':')[0];

/// The [ControlValueAccessor] for writing multi-select control values and
/// listening to multi-select control changes. The value accessor is used by
/// the `FormControlDirective`, `FormControlName`, and `NgModel` directives.
///
/// ```html
/// <select multiple [formControl]="countryControl">
///   @for (country of countries; track country) {
///     <option [ngValue]="country">{{country.name}}</option>
///   }
/// </select>
/// ```
///
/// To customize the default option comparison algorithm, `<select>`
/// supports a `compareWith` input (see [SelectControlValueAccessor]).
@Directive(
  selector:
      'select[multiple]:not([ngNoCva])[formControlName],select[multiple]:not([ngNoCva])[formControl],select[multiple]:not([ngNoCva])[ngModel]',
  host: {'(change)': 'onChange(\$event.target)', '(blur)': 'onTouched()'},
  providers: [selectMultipleValueAccessor],
)
class SelectMultipleControlValueAccessor extends BuiltInControlValueAccessor {
  /// Must be created in the injection context of the host element.
  SelectMultipleControlValueAccessor() : super();

  /// The current value.
  Object? value;

  /// Framework-internal: the options, by id (Angular's `_optionMap`).
  final Map<String, NgSelectMultipleOption> optionMap = <String, NgSelectMultipleOption>{};

  int _idCounter = 0;

  /// Tracks the option comparison algorithm for tracking identities when
  /// checking for changes.
  @Input()
  set compareWith(Object? fn) {
    _compareWith = checkCompareWith(fn);
  }

  CompareWithFn _compareWith = jsObjectIs;

  /// Sets the "value" property on one or of more of the select's options.
  @override
  void writeValue(Object? value) {
    this.value = value;
    void Function(NgSelectMultipleOption opt, String id) optionSelectedStateSetter;
    if (value is List) {
      // convert values to ids
      final ids = _getOptionIds(value);
      optionSelectedStateSetter = (opt, id) {
        opt.setSelected(ids.contains(id));
      };
    } else {
      optionSelectedStateSetter = (opt, id) {
        opt.setSelected(false);
      };
    }
    // Snapshot: like `Map.prototype.forEach`, tolerate options removed
    // while iterating.
    for (final entry in optionMap.entries.toList()) {
      optionSelectedStateSetter(entry.value, entry.key);
    }
  }

  /// Registers a function called when the control value changes and writes
  /// an array of the selected options.
  @override
  void registerOnChange(void Function(Object? value) fn) {
    onChange = (element) {
      final selected = <Object?>[];
      final values = element is DomEventTarget ? selectedOptionValues(element) : null;
      if (values != null) {
        for (final optionValue in values) {
          selected.add(getOptionValue(optionValue));
        }
      }
      value = selected;
      fn(selected);
    };
  }

  /// Framework-internal: registers an option and returns its id (Angular's
  /// `_registerOption`).
  String registerOption(NgSelectMultipleOption value) {
    final id = (_idCounter++).toString();
    optionMap[id] = value;
    return id;
  }

  Set<String> _getOptionIds(List<Object?> values) {
    if (!identical(_compareWith, jsObjectIs) || values.length < 2) {
      return <String>{
        for (final value in values)
          if (getOptionId(value) case final String id) id,
      };
    }

    // An `Object.is` set (Angular keeps -0 apart from 0 in its
    // SameValueZero `Set` with a sentinel).
    final remainingValues = LinkedHashSet<Object?>(equals: jsObjectIs, hashCode: jsIdentityHash)..addAll(values);

    final ids = <String>{};
    for (final MapEntry(key: id, value: option) in optionMap.entries) {
      if (remainingValues.isEmpty) break;
      // Removing the value preserves the first registered match for
      // duplicate options.
      if (remainingValues.remove(option.optionValue)) ids.add(id);
    }
    return ids;
  }

  /// Framework-internal: the id of the option holding [value] (Angular's
  /// `_getOptionId`).
  String? getOptionId(Object? value) {
    for (final id in optionMap.keys) {
      if (_compareWith(optionMap[id]!.optionValue, value)) return id;
    }
    return null;
  }

  /// Framework-internal: the value of the option with [valueString]
  /// (Angular's `_getOptionValue`).
  Object? getOptionValue(String valueString) {
    final id = _extractId(valueString);
    return optionMap.containsKey(id) ? optionMap[id]!.optionValue : valueString;
  }
}

/// Marks `<option>` as dynamic, so Angular can be notified when options
/// change (Angular's `ɵNgSelectMultipleOption`).
@Directive(selector: 'option')
class NgSelectMultipleOption implements OnDestroy {
  /// Must be created in the injection context of the `<option>` element.
  NgSelectMultipleOption()
      : _element = inject<ElementRef<Object>>(ElementRef),
        _renderer = inject<Renderer>(Renderer),
        _select = inject<SelectMultipleControlValueAccessor?>(SelectMultipleControlValueAccessor,
            optional: true, host: true) {
    final select = _select;
    if (select != null) {
      id = select.registerOption(this);
    }
  }

  final ElementRef<Object> _element;
  final Renderer _renderer;
  final SelectMultipleControlValueAccessor? _select;

  /// ID of the option element.
  String? id;

  /// Framework-internal: the value of the option (Angular's `_value`).
  Object? optionValue;

  /// Tracks the value bound to the option element. Unlike the value
  /// binding, ngValue supports binding to objects.
  @Input('ngValue')
  set ngValue(Object? value) {
    final select = _select;
    if (select == null) return;
    optionValue = value;
    _setElementValue(_buildValueString(id, value));
    select.writeValue(select.value);
  }

  /// Tracks simple string values bound to the option element. For objects,
  /// use the `ngValue` input binding.
  @Input('value')
  set value(Object? value) {
    final select = _select;
    if (select != null) {
      optionValue = value;
      _setElementValue(_buildValueString(id, value));
      select.writeValue(select.value);
    } else {
      _setElementValue(value);
    }
  }

  void _setElementValue(Object? value) {
    _renderer.setProperty(_element.nativeElement, 'value', value);
  }

  /// Framework-internal: sets the `selected` property (Angular's
  /// `_setSelected`).
  void setSelected(bool selected) {
    _renderer.setProperty(_element.nativeElement, 'selected', selected);
  }

  @override
  void ngOnDestroy() {
    final select = _select;
    if (select != null) {
      select.optionMap.remove(id);
      select.writeValue(select.value);
    }
  }
}
