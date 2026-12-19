// Port of angular/packages/forms/src/directives/select_control_value_accessor.ts.
import '../../common/util/js.dart' show jsObjectIs, jsToString, jsTypeOf;
import '../../core/render/after_render.dart' show AfterRenderPhase, afterNextRender;
import '../../core/application_ref.dart';
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/view/view.dart' show ChangeDetectorRef, ElementRef, ngDevModeEnabled;
import '../../core/render/renderer.dart';
import '../errors.dart';
import 'control_value_accessor.dart';

const Provider selectValueAccessor = ExistingProvider(NG_VALUE_ACCESSOR, SelectControlValueAccessor, multi: true);

/// Truthy non-primitive (`value && typeof value === 'object'`).
bool _isTruthyObject(Object? value) => value != null && jsTypeOf(value) == 'object';

/// `str.slice(0, 50)`.
String _slice50(String s) => s.length > 50 ? s.substring(0, 50) : s;

String _buildValueString(String? id, Object? value) {
  if (id == null) return jsToString(value);
  if (_isTruthyObject(value)) value = 'Object';
  return _slice50('$id: ${jsToString(value)}');
}

String _extractId(String valueString) => valueString.split(':')[0];

/// A `compareWith` function (Angular's `(o1: any, o2: any) => boolean`).
typedef CompareWithFn = bool Function(Object? o1, Object? o2);

/// Throws NG01201 when a `compareWith` input is not a function.
CompareWithFn checkCompareWith(Object? fn) {
  if (fn is CompareWithFn) return fn;
  if (ngDevModeEnabled) {
    throw RuntimeError(FormsErrorCode.compareWithNotAFn, 'compareWith must be a function, but received ${_jsonStringify(fn)}');
  }
  return fn as CompareWithFn;
}

String _jsonStringify(Object? value) {
  if (value == null) return 'null';
  if (value is String) return '"$value"';
  if (value is num || value is bool) return jsToString(value);
  if (value is List) return '[${value.map(_jsonStringify).join(',')}]';
  if (value is Map) {
    return '{${value.entries.map((e) => '"${e.key}":${_jsonStringify(e.value)}').join(',')}}';
  }
  return '{}';
}

/// The [ControlValueAccessor] for writing select control values and
/// listening to select control changes. The value accessor is used by the
/// `FormControlDirective`, `FormControlName`, and `NgModel` directives.
///
/// If your option values are simple strings, you can bind to the normal
/// `value` property on the option. If your option values happen to be
/// objects (and you'd like to save the selection in your form as an object),
/// use `ngValue` instead:
///
/// ```html
/// <select [formControl]="countryControl">
///   @for (country of countries; track country) {
///     <option [ngValue]="country">{{country.name}}</option>
///   }
/// </select>
/// ```
///
/// Angular uses object identity to select options by default. To customize
/// the default option comparison algorithm, `<select>` supports a
/// `compareWith` input. `compareWith` takes a **function** which has two
/// arguments: `option1` and `option2`. If `compareWith` is given, Angular
/// selects option by the return value of the function.
@Directive(
  selector:
      'select:not([multiple]):not([ngNoCva])[formControlName],select:not([multiple]):not([ngNoCva])[formControl],select:not([multiple]):not([ngNoCva])[ngModel]',
  host: {'(change)': 'onChange(\$event.target?.value)', '(blur)': 'onTouched()'},
  providers: [selectValueAccessor],
)
class SelectControlValueAccessor extends BuiltInControlValueAccessor {
  /// Must be created in the injection context of the host element.
  SelectControlValueAccessor()
      : _appRefInjector = inject<ApplicationRef>(ApplicationRef).injector,
        _destroyRef = inject<DestroyRef>(DestroyRef),
        _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef),
        super();

  /// The current value.
  Object? value;

  /// Framework-internal: the values of the `<option>`s, by id (Angular's
  /// `_optionMap`).
  final Map<String, Object?> optionMap = <String, Object?>{};

  int _idCounter = 0;

  /// Tracks the option comparison algorithm for tracking identities when
  /// checking for changes.
  @Input()
  set compareWith(Object? fn) {
    _compareWith = checkCompareWith(fn);
  }

  CompareWithFn _compareWith = jsObjectIs;

  // We need this because we might be in the process of destroying the root
  // injector, which is marked as destroyed before running destroy hooks.
  // Attempting to use afterNextRender with the node injector would
  // eventually run into that already destroyed injector.
  final EnvironmentInjector _appRefInjector;
  final DestroyRef _destroyRef;
  final ChangeDetectorRef _cdr;
  bool _queuedWrite = false;

  /// Framework-internal: re-writes the current value after the next render
  /// (once the options are up to date), Angular's `_writeValueAfterRender`.
  void writeValueAfterRender() {
    if (_queuedWrite || _appRefInjector.destroyed) {
      return;
    }

    _queuedWrite = true;

    afterNextRender(() {
      if (_destroyRef.destroyed) {
        return;
      }
      _queuedWrite = false;
      writeValue(value);
    }, phase: AfterRenderPhase.write, injector: _appRefInjector);
  }

  /// Sets the "value" property on the select element.
  @override
  void writeValue(Object? value) {
    // TODO(atscott): This could likely be optimized more by only marking for
    // check if the value is changed note that this needs to include both the
    // internal value and the value in the DOM.
    _cdr.markForCheck();
    this.value = value;
    final id = getOptionId(value);
    final valueString = _buildValueString(id, value);
    setProperty('value', valueString);
  }

  /// Registers a function called when the control value changes.
  @override
  void registerOnChange(void Function(Object? value) fn) {
    onChange = (valueString) {
      value = getOptionValue(valueString as String);
      fn(value);
    };
  }

  /// Framework-internal: allocates the id of a new option (Angular's
  /// `_registerOption`).
  String registerOption() => (_idCounter++).toString();

  /// Framework-internal: the id of the option holding [value] (Angular's
  /// `_getOptionId`).
  String? getOptionId(Object? value) {
    for (final id in optionMap.keys) {
      if (_compareWith(optionMap[id], value)) return id;
    }
    return null;
  }

  /// Framework-internal: the value of the option with [valueString]
  /// (Angular's `_getOptionValue`).
  Object? getOptionValue(String valueString) {
    final id = _extractId(valueString);
    return optionMap.containsKey(id) ? optionMap[id] : valueString;
  }
}

/// Marks `<option>` as dynamic, so Angular can be notified when options
/// change.
@Directive(selector: 'option')
class NgSelectOption implements OnDestroy {
  /// Must be created in the injection context of the `<option>` element.
  NgSelectOption()
      : _element = inject<ElementRef<Object>>(ElementRef),
        _renderer = inject<Renderer>(Renderer),
        _select = inject<SelectControlValueAccessor?>(SelectControlValueAccessor, optional: true, host: true) {
    final select = _select;
    if (select != null) id = select.registerOption();
  }

  final ElementRef<Object> _element;
  final Renderer _renderer;
  final SelectControlValueAccessor? _select;

  /// ID of the option element.
  String? id;

  /// Tracks the value bound to the option element. Unlike the value
  /// binding, ngValue supports binding to objects.
  @Input('ngValue')
  set ngValue(Object? value) {
    final select = _select;
    if (select == null) return;
    select.optionMap[id!] = value;
    _setElementValue(_buildValueString(id, value));
    select.writeValueAfterRender();
  }

  /// Tracks simple string values bound to the option element. For objects,
  /// use the `ngValue` input binding.
  @Input('value')
  set value(Object? value) {
    _setElementValue(value);
    _select?.writeValueAfterRender();
  }

  void _setElementValue(Object? value) {
    _renderer.setProperty(_element.nativeElement, 'value', value);
  }

  @override
  void ngOnDestroy() {
    final select = _select;
    if (select != null) {
      select.optionMap.remove(id);
      select.writeValueAfterRender();
    }
  }
}
