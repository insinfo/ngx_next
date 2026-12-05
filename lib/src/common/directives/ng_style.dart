// Port of angular/packages/common/src/directives/ng_style.ts.
import '../../core/di/injector.dart';
import '../../core/metadata.dart';
import '../../core/render/renderer.dart';
import '../../core/view/view.dart' show ElementRef;
import '../differs/keyvalue_differs.dart';
import '../util/js.dart';

/// An attribute directive that updates styles for the containing HTML
/// element.
///
/// Sets one or more style properties, specified as colon-separated
/// key-value pairs. The key is a style name, with an optional `.<unit>`
/// suffix (such as 'top.px', 'font-style.em'). The value is an expression
/// to be evaluated. The resulting non-null value, expressed in the given
/// unit, is assigned to the given style property. If the result of
/// evaluation is null, the corresponding style is removed.
@Directive(selector: '[ngStyle]')
class NgStyle implements DoCheck {
  NgStyle()
      : _ngEl = inject<ElementRef<Object>>(ElementRef),
        _differs = injectKeyValueDiffers(),
        _renderer = inject<Renderer>(Renderer);

  final ElementRef<Object> _ngEl;
  final KeyValueDiffers _differs;
  final Renderer _renderer;

  Map<String, Object?>? _ngStyle;
  KeyValueDiffer<String, Object?>? _differ;

  @Input('ngStyle')
  set ngStyle(Map<String, Object?>? values) {
    _ngStyle = values;
    if (_differ == null && values != null) {
      _differ = _differs.find(values).create<String, Object?>();
    }
  }

  @override
  void ngDoCheck() {
    final differ = _differ;
    if (differ != null) {
      final changes = differ.diff(_ngStyle);
      if (changes != null) _applyChanges(changes);
    }
  }

  void _setStyle(String nameAndUnit, Object? value) {
    // `const [name, unit] = nameAndUnit.split('.')`
    final dot = nameAndUnit.indexOf('.');
    final String name;
    String? unit;
    if (dot < 0) {
      name = nameAndUnit;
    } else {
      name = nameAndUnit.substring(0, dot);
      final next = nameAndUnit.indexOf('.', dot + 1);
      unit = nameAndUnit.substring(dot + 1, next < 0 ? nameAndUnit.length : next);
    }
    final flags = !name.contains('-') ? 0 : RendererStyleFlags.dashCase;

    if (value != null) {
      // The DOM converts the value with `String(value)`.
      _renderer.setStyle(
        _ngEl.nativeElement,
        name,
        unit != null && unit.isNotEmpty ? '${jsToString(value)}$unit' : jsToString(value),
        flags,
      );
    } else {
      _renderer.removeStyle(_ngEl.nativeElement, name, flags);
    }
  }

  void _applyChanges(KeyValueChanges<String, Object?> changes) {
    changes.forEachRemovedItem((record) => _setStyle(record.key, null));
    changes.forEachAddedItem((record) => _setStyle(record.key, record.currentValue));
    changes.forEachChangedItem((record) => _setStyle(record.key, record.currentValue));
  }
}
