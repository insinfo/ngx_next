// Ported from ngforms 5.0.0-dev.3
// `lib/src/directives/select_control_value_accessor.dart`.
// Copyright (c) 2014-2020 Dart Project Authors. MIT license: see the
// LICENSE file in the parent directory.
import '../../../core/di/injector.dart';
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart' show Renderer;
import '../../../core/view/view.dart' show ElementRef;
import 'control_value_accessor.dart' show ChangeHandler, ControlValueAccessor, ngValueAccessor, TouchHandler;

const Provider selectValueAccessor = ExistingProvider(ngValueAccessor, SelectControlValueAccessor, multi: true);

/// Whether [value] is considered a "primitive" (in JavaScript): a [num],
/// [bool], [String] or null (ngdart's `IsPrimitive` extension of
/// `src/utilities.dart`).
bool _isPrimitive(Object? value) => value is num || value is bool || value == null || value is String;

String _buildValueString(String? id, Object? value) {
  if (id == null) return '$value';
  if (!_isPrimitive(value)) value = 'Object';
  var s = '$id: $value';
  // TODO: Fix this magic maximum 50 characters (from TS-transpile).
  if (s.length > 50) {
    s = s.substring(0, 50);
  }
  return s;
}

String _extractId(String valueString) => valueString.split(':')[0];

/// The accessor for writing a value and listening to changes on a select
/// element.
///
/// Note: We have to listen to the 'change' event because 'input' events aren't
/// fired for selects in Firefox and IE:
/// https://bugzilla.mozilla.org/show_bug.cgi?id=1024350
/// https://developer.microsoft.com/en-us/microsoft-edge/platform/issues/4660045
@Directive(
  selector: 'select[ngControl],select[ngFormControl],select[ngModel]',
  providers: [selectValueAccessor],
  host: {
    '(change)': r'handleChange($event.target!.value)',
    // TODO(compat): inherited from TouchHandler in ngforms; drop once the ngx
    // compiler merges the member metadata of mixins.
    '(blur)': 'touchHandler()',
  },
)
class SelectControlValueAccessor extends Object
    with TouchHandler, ChangeHandler<dynamic>
    implements ControlValueAccessor<Object?> {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;
  Object? value;
  final Map<String, Object?> _optionMap = <String, Object?>{};
  num _idCounter = 0;

  SelectControlValueAccessor(this._elementRef, this._renderer);

  void handleChange(String value) {
    onChange(_getOptionValue(value), rawValue: value);
  }

  @override
  void writeValue(Object? value) {
    this.value = value;
    var valueString = _buildValueString(_getOptionId(value), value);
    _renderer.setProperty(_elementRef.nativeElement, 'value', valueString);
  }

  @override
  void onDisabledChanged(bool isDisabled) {
    _renderer.setProperty(_elementRef.nativeElement, 'disabled', isDisabled);
  }

  String _registerOption() => (_idCounter++).toString();

  String? _getOptionId(Object? value) {
    for (var id in _optionMap.keys) {
      if (identical(_optionMap[id], value)) return id;
    }
    return null;
  }

  dynamic _getOptionValue(String valueString) {
    var value = _optionMap[_extractId(valueString)];
    return value ?? valueString;
  }
}

/// Marks `<option>` as dynamic, so Angular can be notified when options change.
///
/// ### Example
///
///     <select ngControl="city">
///       <option *ngFor="let c of cities" [value]="c"></option>
///     </select>
@Directive(
  selector: 'option',
)
class NgSelectOption implements OnDestroy {
  final ElementRef<Object> _elementRef;
  final Renderer _renderer;
  final SelectControlValueAccessor? _select;
  late final String id;
  NgSelectOption(this._elementRef, this._renderer, @Optional() @Host() this._select) {
    if (_select != null) id = _select._registerOption();
  }

  @Input('ngValue')
  set ngValue(Object? value) {
    var select = _select;
    if (select == null) return;
    select._optionMap[id] = value;
    _setElementValue(_buildValueString(id, value));
    select.writeValue(select.value);
  }

  @Input('value')
  set value(Object? value) {
    var select = _select;
    _setElementValue(value as String);
    if (select != null) select.writeValue(select.value);
  }

  void _setElementValue(String value) {
    _renderer.setProperty(_elementRef.nativeElement, 'value', value);
  }

  @override
  void ngOnDestroy() {
    var select = _select;
    if (select != null) {
      select._optionMap.remove(id);
      select.writeValue(select.value);
    }
  }
}
