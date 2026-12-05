// VM implementation of `select_options.dart` (server DOM).
import '../../core/render/renderer.dart';
import '../../platform/server/dom.dart';

/// The `value`s of the selected options of the `<select>` [target], or null
/// when the target is not a select element of the server DOM.
List<String>? selectedOptionValues(DomEventTarget target) {
  final select = target.native;
  if (select is! SElement) return null;
  final values = <String>[];
  _collect(select, values);
  return values;
}

void _collect(SParentNode parent, List<String> values) {
  for (final child in parent.children) {
    if (child is! SElement) continue;
    if (child.tagName.toLowerCase() == 'option') {
      if (child.properties['selected'] == true || child.hasAttribute('selected')) {
        values.add(_optionValue(child));
      }
    } else {
      _collect(child, values);
    }
  }
}

/// `HTMLOptionElement.value`: the `value` property or attribute, else the
/// text with whitespace stripped and collapsed.
String _optionValue(SElement option) {
  final property = option.properties['value'];
  if (property != null) return property.toString();
  final attribute = option.getAttribute('value');
  if (attribute != null) return attribute;
  return option.textContent.trim().split(RegExp(r'[ \t\n\f\r]+')).join(' ');
}
