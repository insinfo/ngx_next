// Port of less.js `lib/less/tree/extend.js`. Apache License 2.0, see LICENSE.

import '../contexts.dart';
import '../visitors/visitor.dart';
import 'node.dart';
import 'ruleset.dart';
import 'selector.dart';

class Extend extends Node {
  Extend(this.selector, this.option, {int? index, FileInfo? fileInfo})
      : objectId = _nextId++,
        allowBefore = option == 'all' || option == '!all' {
    parentIds = [objectId];
    ownIndex = index;
    ownFileInfo = fileInfo;
    selector.parent = this;
  }

  static int _nextId = 0;

  @override
  NodeType get type => NodeType.extend;

  Selector selector;

  /// `all`, `!all` or null.
  final String? option;
  final int objectId;
  late List<int> parentIds;

  /// Whether there may be other elements around the match.
  final bool allowBefore;
  bool get allowAfter => allowBefore;

  // Set by the visitors.

  List<Selector> selfSelectors = const [];
  late Ruleset ruleset;
  bool firstExtendOnThisSelectorPath = false;
  bool hasFoundMatches = false;

  @override
  bool get allowRoot => true;

  @override
  void accept(TreeVisitor visitor) => selector = visitor.visit(selector) as Selector;

  @override
  Extend eval(Context context) =>
      Extend(selector.eval(context), option, index: index, fileInfo: fileInfo)..copyVisibility(this);

  Extend clone() => Extend(selector, option, index: index, fileInfo: fileInfo)..copyVisibility(this);

  /// it concatenates (joins) all selectors in selector array
  void findSelfSelectors(List<Selector> selectors) {
    final selfElements = <Node>[];
    for (var i = 0; i < selectors.length; i++) {
      final elements = selectors[i].elements;
      // duplicate the logic in genCSS function inside the selector node.
      // future TODO - move both logics into the selector joiner visitor
      if (i > 0 && elements.isNotEmpty) {
        final combinator = selectors[i].combinatorAt(0);
        if (combinator.value == '') combinator.value = ' ';
      }
      selfElements.addAll(elements);
    }
    selfSelectors = [Selector(selfElements)..copyVisibility(this)];
  }
}
