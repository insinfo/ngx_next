// Port of less.js `lib/less/tree/selector.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../js.dart';
import '../visitors/visitor.dart';
import 'combinator.dart';
import 'element.dart';
import 'extend.dart';
import 'node.dart';

class Selector extends Node {
  /// Without [elements], it is `&`. They are [Element]s, or the selectors of a
  /// list in parentheses with the commas between them.
  Selector(List<Node>? elements, {this.extendList, this.condition, int? index, FileInfo? fileInfo})
      : elements = elements ?? [Element(Combinator(''), '&', index: index, fileInfo: fileInfo)] {
    evaldCondition = condition == null;
    ownIndex = index;
    ownFileInfo = fileInfo;
    setParents(this.elements, this);
  }

  static List<Selector> createEmptySelectors(int? index, FileInfo? fileInfo) =>
      [Selector(null, index: index, fileInfo: fileInfo)..mediaEmpty = true];

  @override
  NodeType get type => NodeType.selector;

  List<Node> elements;
  List<Extend>? extendList;
  Node? condition;

  /// Whether the guard passed.
  late bool evaldCondition;
  bool mediaEmpty = false;
  List<String>? _mixinElements;

  Combinator combinatorAt(int i) {
    final element = elements[i];
    return element is Element ? element.combinator : jsUndefined('value');
  }

  @override
  void accept(TreeVisitor visitor) {
    elements = visitor.visitArray(elements);
    final extendList = this.extendList;
    if (extendList != null) this.extendList = visitor.visitArray(extendList);
    if (condition != null) condition = visitor.visit(condition);
  }

  Selector createDerived(List<Node> elements, {List<Extend>? extendList, bool? evaldCondition}) =>
      Selector(elements, extendList: extendList ?? this.extendList, index: index, fileInfo: fileInfo)
        ..copyVisibility(this)
        ..evaldCondition = evaldCondition ?? this.evaldCondition
        ..mediaEmpty = mediaEmpty;

  /// The number of elements of [other] this selector starts with, when it
  /// starts with all of them.
  int match(Selector other) {
    final elements = this.elements;
    final mixinElements = other.mixinElements;
    final count = mixinElements.length;
    if (count == 0 || elements.length < count) return 0;
    for (var i = 0; i < count; i++) {
      if (elements[i].value != mixinElements[i]) return 0;
    }
    return count; // return number of matched elements
  }

  /// The simple selectors, as those of the calls of mixins.
  List<String> get mixinElements => _mixinElements ??= _findMixinElements();

  List<String> _findMixinElements() {
    final String text;
    final first = elements.isEmpty ? null : elements[0];
    if (elements.length == 1 && first is Element && first.value is String) {
      text = first.combinator.text + (first.value as String);
    } else {
      final out = StringBuffer();
      for (final element in elements) {
        out.write(element is Element ? element.combinator.text : jsUndefined('value'));
        var value = element.value;
        if (value is Node) {
          final inner = value.value;
          if (inner != null && inner != '' && inner != 0.0) value = inner;
        }
        out.write(jsString(value));
      }
      text = out.toString();
    }
    final result = _split(text);
    if (result.isNotEmpty && result[0] == '&') result.removeAt(0);
    return result;
  }

  /// The matches of `[,&#*.\w-]([\w-]|(\\.))*`.
  static List<String> _split(String text) {
    final result = <String>[];
    final length = text.length;
    var i = 0;
    while (i < length) {
      final c = text.codeUnitAt(i);
      // , & # * .
      if (!isNameChar(c) && c != 0x2C && c != 0x26 && c != 0x23 && c != 0x2A && c != 0x2E) {
        i++;
        continue;
      }
      final start = i++;
      while (i < length) {
        final c = text.codeUnitAt(i);
        if (isNameChar(c)) {
          i++;
        } else if (c == 0x5C && i + 1 < length && !_isLineTerminator(text.codeUnitAt(i + 1))) {
          i += 2;
        } else {
          break;
        }
      }
      result.add(text.substring(start, i));
    }
    return result;
  }

  static bool _isLineTerminator(int c) => c == 0x0A || c == 0x0D || c == 0x2028 || c == 0x2029;

  bool get isJustParentSelector {
    if (mediaEmpty || elements.length != 1) return false;
    final element = elements[0];
    return element is Element && element.value == '&' && element.combinator.emptyOrWhitespace;
  }

  @override
  Selector eval(Context context) {
    final condition = this.condition;
    final evaldCondition = condition == null ? null : BoolNode.truthy(condition.eval(context));
    final extendList = this.extendList;
    return createDerived([for (final element in elements) element.eval(context)],
        extendList: extendList == null ? null : [for (final extend in extendList) extend.eval(context)],
        evaldCondition: evaldCondition);
  }

  @override
  void genCSS(Context context, CssOutput output) {
    if (!context.firstSelector) {
      final first = elements[0];
      if (first is! Element) jsUndefined('value');
      if (first.combinator.value == '') output.add(' ', fileInfo, index);
    }
    for (final element in elements) {
      element.genCSS(context, output);
    }
  }

  bool get isOutput => evaldCondition;
}
