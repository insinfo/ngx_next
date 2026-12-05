// Browser implementation of `select_options.dart`.
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../../core/render/renderer.dart';

/// The `value`s of the selected options of the `<select>` [target], or null
/// when the target is not a select element.
List<String>? selectedOptionValues(DomEventTarget target) {
  final node = target.native as JSObject;
  if (!node.isA<web.HTMLSelectElement>()) return null;
  final select = node as web.HTMLSelectElement;
  final values = <String>[];
  final selectedOptions = select.selectedOptions;
  for (var i = 0; i < selectedOptions.length; i++) {
    final opt = selectedOptions.item(i)! as web.HTMLOptionElement;
    values.add(opt.value);
  }
  return values;
}
