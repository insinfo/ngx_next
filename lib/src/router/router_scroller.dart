// Port of angular/packages/router/src/router_scroller.ts.
part of 'router_library.dart';

/// Provides the [RouterScroller] when in-memory scrolling is enabled
/// (Angular's `ROUTER_SCROLLER`).
const InjectionToken<RouterScroller> ROUTER_SCROLLER = InjectionToken<RouterScroller>('Router Scroller');

/// Restores scroll positions and scrolls to anchors after navigations
/// (Angular's `RouterScroller`).
class RouterScroller implements OnDestroy {
  /// Creates the scroller in an injection context.
  RouterScroller([InMemoryScrollingOptions options = const InMemoryScrollingOptions()])
      : _scrollPositionRestoration = options.scrollPositionRestoration ?? ScrollPositionRestoration.disabled,
        _anchorScrolling = options.anchorScrolling ?? AnchorScrolling.disabled {
    if (_isHydrating) {
      inject<ApplicationRef>(ApplicationRef).whenStable().then((_) => _isHydrating = false);
    }
  }

  final ScrollPositionRestoration _scrollPositionRestoration;
  final AnchorScrolling _anchorScrolling;

  StreamSubscription<Object>? _routerEventsSubscription;
  StreamSubscription<Object>? _scrollEventsSubscription;

  int _lastId = 0;
  NavigationTrigger? _lastSource = NavigationTrigger.imperative;
  int _restoredId = 0;
  final Map<int, List<num>> _store = <int, List<num>>{};

  /// No scroll event is emitted until the hydrated application is stable:
  /// the user may have scrolled the server-rendered page already.
  bool _isHydrating = inject<bool?>(IS_HYDRATION_DOM_REUSE_ENABLED, optional: true) ?? false;

  final UrlSerializer _urlSerializer = inject<UrlSerializer>(UrlSerializer);

  /// The viewport scroller used to scroll.
  final ViewportScroller viewportScroller = inject<ViewportScroller>(ViewportScroller);
  final NavigationTransitions _transitions = inject<NavigationTransitions>(NavigationTransitions);

  /// Starts listening to navigations (called by the bootstrap listener of
  /// `provideRouter`).
  void init() {
    // We want to disable the automatic scrolling because having two places
    // responsible for scrolling results race conditions, especially given
    // that browser don't implement this behavior consistently.
    if (_scrollPositionRestoration != ScrollPositionRestoration.disabled) {
      viewportScroller.setHistoryScrollRestoration(HistoryScrollRestoration.manual);
    }
    _routerEventsSubscription = _createScrollEvents();
    _scrollEventsSubscription = _consumeScrollEvents();
  }

  StreamSubscription<Object> _createScrollEvents() {
    return _transitions.events.listen((e) {
      if (e is NavigationStart) {
        // Store the scroll position of the current stable navigations.
        _store[_lastId] = viewportScroller.getScrollPosition();
        _lastSource = e.navigationTrigger;
        final restoredId = e.restoredState?['navigationId'];
        _restoredId = restoredId is num ? restoredId.toInt() : 0;
      } else if (e is NavigationEnd) {
        _lastId = e.id;
        _scheduleScrollEvent(e, _urlSerializer.parse(e.urlAfterRedirects).fragment);
      } else if (e is NavigationSkipped && e.code == NavigationSkippedCode.IgnoredSameUrlNavigation) {
        _lastSource = null;
        _restoredId = 0;
        _scheduleScrollEvent(e, _urlSerializer.parse(e.url).fragment);
      }
    });
  }

  StreamSubscription<Object> _consumeScrollEvents() {
    return _transitions.events.listen((e) {
      if (e is! Scroll || e.scrollBehavior == NavigationResetBehavior.manual) return;
      const instantScroll = ScrollOptions(behavior: ScrollBehavior.instant);
      // A popstate navigation.
      final position = e.position;
      if (position != null) {
        if (_scrollPositionRestoration == ScrollPositionRestoration.top) {
          viewportScroller.scrollToPosition(const <num>[0, 0], instantScroll);
        } else if (_scrollPositionRestoration == ScrollPositionRestoration.enabled) {
          viewportScroller.scrollToPosition(position, instantScroll);
        }
        // An imperative navigation.
      } else {
        final anchor = e.anchor;
        if (anchor != null && anchor.isNotEmpty && _anchorScrolling == AnchorScrolling.enabled) {
          viewportScroller.scrollToAnchor(anchor);
        } else if (_scrollPositionRestoration != ScrollPositionRestoration.disabled) {
          viewportScroller.scrollToPosition(const <num>[0, 0]);
        }
      }
    });
  }

  void _scheduleScrollEvent(RouterEvent routerEvent, String? anchor) {
    if (_isHydrating) return;
    final scroll = untracked(_transitions.currentNavigation.call)?.extras.scroll;
    // The scroll event needs to be delayed until after change detection.
    // Otherwise, we may attempt to restore the scroll position before the
    // router outlet has fully rendered the component by executing its
    // update block of the template function.
    nextTaskOrAnimationFrame().then((_) {
      _transitions.events
          .add(Scroll(routerEvent, _lastSource == NavigationTrigger.popstate ? _store[_restoredId] : null, anchor, scroll));
    });
  }

  @override
  void ngOnDestroy() {
    _routerEventsSubscription?.cancel();
    _scrollEventsSubscription?.cancel();
  }
}
