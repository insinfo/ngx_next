// Port of angular/packages/elements/src/{utils,extract-projectable-nodes}.ts.
import 'package:web/web.dart' as web;

/// `someInput` → `some-input`.
String camelToDashCase(String input) =>
    input.replaceAllMapped(RegExp('[A-Z]'), (m) => '-${m[0]!.toLowerCase()}');

/// The child nodes of [host] to project in each `<ng-content>` of
/// [selectors].
List<List<Object>> extractProjectableNodes(web.HTMLElement host, List<String> selectors) {
  final projectable = [for (final _ in selectors) <Object>[]];
  final wildcard = selectors.indexOf('*');
  for (web.Node? node = host.firstChild; node != null; node = node.nextSibling) {
    var index = wildcard;
    if (node.nodeType == web.Node.ELEMENT_NODE) {
      final element = node as web.Element;
      final matching = selectors.indexWhere((s) => s != '*' && element.matches(s));
      if (matching != -1) index = matching;
    }
    if (index != -1) projectable[index].add(node);
  }
  return projectable;
}
