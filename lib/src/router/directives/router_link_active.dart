// Port of angular/packages/router/src/directives/router_link_active.ts.
part of '../router_library.dart';

/// Tracks whether the linked route of an element is currently active, and
/// allows you to specify one or more CSS classes to add to the element when
/// the linked route is active (Angular's `RouterLinkActive`).
///
/// ```html
/// <a routerLink="/user/bob" routerLinkActive="active-link"
///    [routerLinkActiveOptions]="{'exact': true}">Bob</a>
/// <div routerLinkActive="active-link" #rla="routerLinkActive">...</div>
/// ```
///
/// `routerLinkActiveOptions` is a `Map` with an `exact` key (`{'exact':
/// true}`), an [IsActiveMatchOptions], or null (never active).
@Directive(selector: '[routerLinkActive]', exportAs: 'routerLinkActive')
class RouterLinkActive implements OnChanges, OnDestroy, AfterContentInit {
  RouterLinkActive()
      : _router = inject<Router>(Router),
        _element = inject<ElementRef<Object>>(ElementRef),
        _renderer = inject<Renderer>(Renderer),
        _cdr = inject<ChangeDetectorRef>(ChangeDetectorRef),
        _link = inject<RouterLink?>(RouterLink, optional: true) {
    _routerEventsSubscription = _router.events.listen((s) {
      if (s is NavigationEnd) _update();
    });
  }

  final Router _router;
  final ElementRef<Object> _element;
  final Renderer _renderer;
  final ChangeDetectorRef _cdr;
  final RouterLink? _link;

  late final StreamSubscription<Event> _routerEventsSubscription;
  /// Subscriptions to the `onChanges` of the tracked links (Angular merges
  /// them with `from(...).pipe(mergeAll())`).
  List<StreamSubscription<RouterLink>> _linkInputChangesSubscriptions = const [];

  List<String> _classes = const <String>[];
  bool _isActive = false;

  // TODO(core): Angular collects the descendant links with
  // `@ContentChildren(RouterLink, {descendants: true})`; ngx_next has no
  // content queries at runtime yet, so they are set through [links] (the
  // RouterLink on the same element is always tracked).
  List<RouterLink> _links = const <RouterLink>[];
  bool _contentInitialized = false;

  /// The [RouterLink]s inside this element (Angular's content query).
  List<RouterLink> get links => _links;

  set links(List<RouterLink> value) {
    _links = List<RouterLink>.of(value);
    // `QueryList.changes` emission.
    if (_contentInitialized) _onLinksChanged();
  }

  /// Whether the link(s) of this element are active.
  bool get isActive => _isActive;

  /// Options to configure how to determine if the router link is active.
  ///
  /// These options are passed to the [isActive] function.
  @Input()
  Object? routerLinkActiveOptions = const <String, Object?>{'exact': false};

  /// Aria-current attribute to apply when the router link is active (`'page'`,
  /// `'step'`, `'location'`, `'date'`, `'time'`, `true` or `false`).
  @Input()
  Object? ariaCurrentWhenActive;

  /// Emits when the active state of the link(s) changes.
  final OutputEmitterRef<bool> isActiveChange = output<bool>();

  @override
  void ngAfterContentInit() {
    _contentInitialized = true;
    // `of(this.links.changes, of(null)).pipe(mergeAll())`: the initial
    // `null` triggers the first update.
    _onLinksChanged();
  }

  void _onLinksChanged() {
    _update();
    _subscribeToEachLinkOnChanges();
  }

  void _subscribeToEachLinkOnChanges() {
    _cancelLinkInputChanges();
    final link = _link;
    final allLinks = <RouterLink>[..._links, if (link != null) link];
    void onLinkChanged(RouterLink link) {
      if (_isActive != _isLinkActive(_router)(link)) _update();
    }

    _linkInputChangesSubscriptions = [for (final l in allLinks) l.onChanges.listen(onLinkChanged)];
  }

  void _cancelLinkInputChanges() {
    for (final s in _linkInputChangesSubscriptions) {
      s.cancel();
    }
    _linkInputChangesSubscriptions = const [];
  }

  /// The CSS classes to add when the link is active (a space-separated
  /// `String` or a `List<String>`).
  @Input()
  set routerLinkActive(Object? data) {
    final List<String> classes;
    if (data == null) {
      classes = const <String>[];
    } else if (data is List) {
      classes = [for (final c in data) if (c is String && c.isNotEmpty) c];
    } else {
      classes = (data as String).split(' ').where((c) => c.isNotEmpty).toList();
    }
    for (final c in _classes) {
      if (!classes.contains(c)) _renderer.removeClass(_element.nativeElement, c);
    }
    _classes = classes;
  }

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    _update();
  }

  @override
  void ngOnDestroy() {
    _routerEventsSubscription.cancel();
    _cancelLinkInputChanges();
  }

  void _update() {
    if (!_contentInitialized || !_router.navigated) return;
    if (routerLinkActiveOptions == null && !_isActive) return;

    scheduleMicrotask(() {
      final hasActiveLinks = _hasActiveLinks();
      for (final c in _classes) {
        if (hasActiveLinks) {
          _renderer.addClass(_element.nativeElement, c);
        } else {
          _renderer.removeClass(_element.nativeElement, c);
        }
      }
      final ariaCurrent = ariaCurrentWhenActive;
      if (hasActiveLinks && ariaCurrent != null) {
        _renderer.setAttribute(_element.nativeElement, 'aria-current', ariaCurrent.toString());
      } else {
        _renderer.removeAttribute(_element.nativeElement, 'aria-current');
      }

      // Only emit change if the active state changed.
      if (_isActive != hasActiveLinks) {
        _isActive = hasActiveLinks;
        _cdr.markForCheck();
        // Emit on isActiveChange after classes are updated.
        isActiveChange.emit(hasActiveLinks);
      }
    });
  }

  bool Function(RouterLink link) _isLinkActive(Router router) {
    final opts = routerLinkActiveOptions;
    if (opts == null) return (_) => false;
    final IsActiveMatchOptions options;
    if (opts is IsActiveMatchOptions) {
      options = opts;
    } else if (opts is Map && opts['exact'] == true) {
      options = exactMatchOptions;
    } else {
      options = subsetMatchOptions;
    }
    return (RouterLink link) {
      final urlTree = link.urlTree;
      return urlTree != null && untracked(_isActiveSignal(urlTree, router, options).call);
    };
  }

  bool _hasActiveLinks() {
    final isActiveCheckFn = _isLinkActive(_router);
    final link = _link;
    return (link != null && isActiveCheckFn(link)) || _links.any(isActiveCheckFn);
  }
}

// The top-level `isActive` is shadowed by [RouterLinkActive.isActive].
Signal<bool> _isActiveSignal(UrlTree url, Router router, IsActiveMatchOptions options) =>
    isActive(url, router, options);
