// Port of angular/packages/common/src/viewport_scroller.ts (platform-neutral
// part; the browser implementation is in browser_viewport_scroller.dart).

/// Scroll behavior of [ScrollOptions] (DOM `ScrollBehavior`).
enum ScrollBehavior { auto, instant, smooth }

/// Options of scrolling methods (DOM `ScrollOptions`).
class ScrollOptions {
  const ScrollOptions({this.behavior});

  final ScrollBehavior? behavior;
}

/// History scroll restoration mode (`history.scrollRestoration`).
enum HistoryScrollRestoration { auto, manual }

/// Defines a scroll position manager. Implemented by
/// `BrowserViewportScroller` in the browser and [NullViewportScroller]
/// elsewhere (Angular's `ViewportScroller`).
abstract class ViewportScroller {
  const ViewportScroller();

  /// Configures the top offset used when scrolling to an anchor: an `[x,
  /// y]` list or a function returning one.
  void setOffset(Object offset);

  /// Retrieves the current scroll position as `[x, y]`.
  List<num> getScrollPosition();

  /// Scrolls to a specified position (`[x, y]`).
  void scrollToPosition(List<num> position, [ScrollOptions? options]);

  /// Scrolls to an anchor element (an element with the given `id` or
  /// `name`).
  void scrollToAnchor(String anchor, [ScrollOptions? options]);

  /// Disables automatic scroll restoration provided by the browser.
  void setHistoryScrollRestoration(HistoryScrollRestoration scrollRestoration);
}

/// Provides an empty implementation of the viewport scroller (Angular's
/// `NullViewportScroller`), used on the server.
class NullViewportScroller extends ViewportScroller {
  const NullViewportScroller();

  @override
  void setOffset(Object offset) {}

  @override
  List<num> getScrollPosition() => const <num>[0, 0];

  @override
  void scrollToPosition(List<num> position, [ScrollOptions? options]) {}

  @override
  void scrollToAnchor(String anchor, [ScrollOptions? options]) {}

  @override
  void setHistoryScrollRestoration(HistoryScrollRestoration scrollRestoration) {}
}

/// Normalizes the argument of [ViewportScroller.setOffset].
List<num> Function() viewportOffsetGetter(Object offset) {
  if (offset is List<num>) return () => offset;
  if (offset is List<num> Function()) return offset;
  throw ArgumentError.value(offset, 'offset', 'expected [x, y] or a function returning [x, y]');
}
