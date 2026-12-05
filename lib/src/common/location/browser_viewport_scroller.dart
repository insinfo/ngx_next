// Port of BrowserViewportScroller (angular/packages/common/src/
// viewport_scroller.ts). Browser-only library.
import 'package:web/web.dart' as web;

import '../errors.dart';
import 'viewport_scroller.dart';

/// Manages the scroll position for a browser window (Angular's
/// `BrowserViewportScroller`).
class BrowserViewportScroller extends ViewportScroller {
  BrowserViewportScroller([web.Document? document, web.Window? window])
      : _document = document ?? web.document,
        _window = window ?? web.window;

  final web.Document _document;
  final web.Window _window;
  List<num> Function() _offset = () => const <num>[0, 0];

  @override
  void setOffset(Object offset) {
    _offset = viewportOffsetGetter(offset);
  }

  @override
  List<num> getScrollPosition() => <num>[_window.scrollX, _window.scrollY];

  @override
  void scrollToPosition(List<num> position, [ScrollOptions? options]) {
    _window.scrollTo(_scrollToOptions(options, position[0], position[1]));
  }

  @override
  void scrollToAnchor(String target, [ScrollOptions? options]) {
    final elSelected = _findAnchorFromDocument(_document, target);
    if (elSelected != null) {
      _scrollToElement(elSelected, options);
      // After scrolling to the element, the spec dictates that we follow
      // the focus steps for the target. Rather than following the robust
      // steps, simply attempt focus.
      elSelected.focus(web.FocusOptions(preventScroll: true));
    }
  }

  @override
  void setHistoryScrollRestoration(HistoryScrollRestoration scrollRestoration) {
    try {
      _window.history.scrollRestoration = scrollRestoration.name;
    } catch (_) {
      // ignore: avoid_print
      print(formatRuntimeError(
          2400,
          'Failed to set `window.history.scrollRestoration`. '
          'Scroll position may not be preserved across navigation.'));
    }
  }

  void _scrollToElement(web.HTMLElement el, ScrollOptions? options) {
    final rect = el.getBoundingClientRect();
    final left = rect.left + _window.scrollX;
    final top = rect.top + _window.scrollY;
    final offset = _offset();
    _window.scrollTo(_scrollToOptions(options, left - offset[0], top - offset[1]));
  }

  static web.ScrollToOptions _scrollToOptions(ScrollOptions? options, num left, num top) {
    final behavior = options?.behavior;
    return behavior == null
        ? web.ScrollToOptions(left: left.toDouble(), top: top.toDouble())
        : web.ScrollToOptions(left: left.toDouble(), top: top.toDouble(), behavior: behavior.name);
  }
}

web.HTMLElement? _findAnchorFromDocument(web.Document document, String target) {
  final byId = document.getElementById(target);
  if (byId != null) return byId as web.HTMLElement;
  final byName = document.getElementsByName(target);
  if (byName.length > 0) return byName.item(0) as web.HTMLElement?;
  // `getElementById` and `getElementsByName` won't pierce through the
  // shadow DOM so we need to look inside the shadow roots.
  final body = document.body;
  if (body != null) {
    final treeWalker = document.createTreeWalker(body, _showElement);
    web.Node? currentNode = treeWalker.currentNode;
    while (currentNode != null) {
      final shadowRoot = (currentNode as web.Element).shadowRoot;
      if (shadowRoot != null) {
        final result = shadowRoot.getElementById(target) ??
            shadowRoot.querySelector('[name="${web.CSS.escape(target)}"]');
        if (result != null) return result as web.HTMLElement;
      }
      currentNode = treeWalker.nextNode();
    }
  }
  return null;
}

/// `NodeFilter.SHOW_ELEMENT`.
const int _showElement = 0x1;
