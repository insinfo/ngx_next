// Port of angular/packages/router/src/directives/router_link.ts.
part of '../router_library.dart';

/// Reactive view of the current URL used by [RouterLink] to recompute its
/// `href` (Angular's `ReactiveRouterState`, provided in root).
class ReactiveRouterState implements OnDestroy {
  ReactiveRouterState() {
    _updateState();
    _subscription = _router.events.listen((e) {
      if (e is NavigationEnd) _updateState();
    });
  }

  final Router _router = inject<Router>(Router);
  final StateManager _stateManager = inject<StateManager>(StateManager);
  final UrlSerializer _serializer = inject<UrlSerializer>(UrlSerializer);
  late final StreamSubscription<Event> _subscription;

  final WritableSignal<String?> fragment = signal<String?>('');
  final WritableSignal<Params> queryParams = signal<Params>(<String, Object?>{});
  final WritableSignal<String> path = signal<String>('');

  void _updateState() {
    final tree = _stateManager.getCurrentUrlTree();
    fragment.set(tree.fragment);
    queryParams.set(tree.queryParams);
    path.set(_serializer.serialize(UrlTree(tree.root)));
  }

  @override
  void ngOnDestroy() {
    _subscription.cancel();
  }
}

const Object _unsetRelativeTo = Object();

/// When applied to an element in a template, makes that element a link that
/// initiates navigation to a route (Angular's `RouterLink`).
///
/// ```html
/// <a routerLink="/user/bob">link to user component</a>
/// <a [routerLink]="['/user', user.id, {details: true}]"
///    [queryParams]="{debug: true}" fragment="education">...</a>
/// ```
///
/// On `<a>` and `<area>` elements (and custom elements observing `href`) the
/// `href` attribute is kept in sync with the target URL and modified clicks
/// (ctrl/meta/shift/alt, middle button, `target` other than `_self`) are
/// left to the browser.
@Directive(
  selector: '[routerLink]',
  host: {
    '[attr.href]': 'reactiveHref()',
    '[attr.target]': 'reactiveTarget()',
  },
)
class RouterLink implements OnChanges, OnDestroy {
  RouterLink()
      : _router = inject<Router>(Router),
        _route = inject<ActivatedRoute>(ActivatedRoute),
        _tabIndexAttribute = injectAttribute('tabindex'),
        _hrefAttributeValue = injectAttribute('href'),
        _renderer = inject<Renderer>(Renderer),
        _el = inject<ElementRef<Object>>(ElementRef),
        _locationStrategy = inject<LocationStrategy?>(LocationStrategy, optional: true),
        _errorHandler = inject<ErrorHandler?>(ErrorHandler, optional: true),
        _options = inject<RouterConfigOptions?>(ROUTER_CONFIGURATION, optional: true),
        _reactiveRouterState = inject<ReactiveRouterState>(ReactiveRouterState) {
    final dom = inject<DomAdapter?>(DomAdapter, optional: true);
    final tagName = dom?.nodeName(_el.nativeElement).toLowerCase();
    _isAnchorElement =
        tagName == 'a' || tagName == 'area' || (tagName != null && customElementObservesHref(tagName));

    if (ngDevModeEnabled) {
      effect((_) {
        final relativeTo = _relativeTo();
        if (isUrlTree(_routerLinkInput()) &&
            (_fragment() != null ||
                _queryParams() != null ||
                _queryParamsHandling() != null ||
                _preserveFragment() ||
                (relativeTo != null && !identical(relativeTo, _unsetRelativeTo)))) {
          throw RuntimeError(RouterErrorCode.invalidRouterLinkInputs,
              'Cannot configure queryParams or fragment when using a UrlTree as the routerLink input value.');
        }
      });
    }
  }

  final Router _router;
  final ActivatedRoute _route;
  final String? _tabIndexAttribute;
  final String? _hrefAttributeValue;
  final Renderer _renderer;
  final ElementRef<Object> _el;
  final LocationStrategy? _locationStrategy;
  final ErrorHandler? _errorHandler;
  final RouterConfigOptions? _options;
  final ReactiveRouterState _reactiveRouterState;

  /// Whether this link is on an element with an `href` (`<a>`, `<area>`,
  /// custom elements observing `href`).
  late final bool _isAnchorElement;

  /// The `href` of the link, recomputed when the inputs or the router
  /// state they depend on change (host binding of `attr.href`).
  late final WritableSignal<String?> reactiveHref = linkedSignal<String?>(() {
    if (!_isAnchorElement) return _hrefAttributeValue;
    _reactiveRouterState.path();
    if (_preserveFragment()) _reactiveRouterState.fragment();
    bool shouldTrackParams(QueryParamsHandling? handling) =>
        handling == QueryParamsHandling.preserve || handling == QueryParamsHandling.merge;
    if (shouldTrackParams(_queryParamsHandling()) || shouldTrackParams(_options?.defaultQueryParamsHandling)) {
      _reactiveRouterState.queryParams();
    }
    return _computeHref(_createUrlTree());
  });

  /// Represents an `href` attribute value applied to a host element, when
  /// the host element is an `<a>`/`<area>` tag (or a compatible custom
  /// element). For other tags, the value is null.
  String? get href => untracked(reactiveHref.call);

  set href(String? value) => reactiveHref.set(value);

  /// The `target` attribute of the anchor (host binding of `attr.target`).
  final WritableSignal<String?> reactiveTarget = signal<String?>(null);

  @Input()
  set target(String? value) => reactiveTarget.set(value);
  String? get target => untracked(reactiveTarget.call);

  final WritableSignal<Params?> _queryParams = signal<Params?>(null, equal: _neverEqual);

  /// Passed to [Router.createUrlTree] as part of the [UrlCreationOptions].
  @Input()
  set queryParams(Params? value) => _queryParams.set(value);
  Params? get queryParams => untracked(_queryParams.call);

  final WritableSignal<String?> _fragment = signal<String?>(null);

  @Input()
  set fragment(String? value) => _fragment.set(value);
  String? get fragment => untracked(_fragment.call);

  final WritableSignal<QueryParamsHandling?> _queryParamsHandling = signal<QueryParamsHandling?>(null);

  @Input()
  set queryParamsHandling(QueryParamsHandling? value) => _queryParamsHandling.set(value);
  QueryParamsHandling? get queryParamsHandling => untracked(_queryParamsHandling.call);

  final WritableSignal<Map<String, Object?>?> _state = signal<Map<String, Object?>?>(null, equal: _neverEqual);

  /// Passed to [Router.navigateByUrl] as part of the
  /// [NavigationBehaviorOptions].
  @Input()
  set state(Map<String, Object?>? value) => _state.set(value);
  Map<String, Object?>? get state => untracked(_state.call);

  final WritableSignal<Object?> _info = signal<Object?>(null, equal: _neverEqual);

  @Input()
  set info(Object? value) => _info.set(value);
  Object? get info => untracked(_info.call);

  final WritableSignal<Object?> _relativeTo = signal<Object?>(_unsetRelativeTo);

  /// The route relative to which the link is resolved. Defaults to the
  /// route of the component declaring the link; set to null to resolve
  /// from the root.
  @Input()
  set relativeTo(ActivatedRoute? value) => _relativeTo.set(value);
  ActivatedRoute? get relativeTo {
    final v = untracked(_relativeTo.call);
    return identical(v, _unsetRelativeTo) ? null : v as ActivatedRoute?;
  }

  final WritableSignal<bool> _preserveFragment = signal<bool>(false);

  @Input(null, false, booleanAttribute)
  set preserveFragment(bool value) => _preserveFragment.set(value);
  bool get preserveFragment => untracked(_preserveFragment.call);

  final WritableSignal<bool> _skipLocationChange = signal<bool>(false);

  @Input(null, false, booleanAttribute)
  set skipLocationChange(bool value) => _skipLocationChange.set(value);
  bool get skipLocationChange => untracked(_skipLocationChange.call);

  final WritableSignal<bool> _replaceUrl = signal<bool>(false);

  @Input(null, false, booleanAttribute)
  set replaceUrl(bool value) => _replaceUrl.set(value);
  bool get replaceUrl => untracked(_replaceUrl.call);

  /// The URL displayed in the browser (a `String` or [UrlTree]) when
  /// different from the routed URL.
  final InputSignal<Object?> browserUrl = input<Object?>(null);

  /// Scroll handling of the navigation (experimental platform navigation).
  final InputSignal<NavigationResetBehavior?> scroll = input<NavigationResetBehavior?>(null);

  /// Emits this link whenever its inputs change (used by
  /// [RouterLinkActive]).
  final Subject<RouterLink> onChanges = Subject<RouterLink>();

  void _setTabIndexIfNotOnNativeEl(String? newTabIndex) {
    if (_tabIndexAttribute != null || _isAnchorElement) return;
    _applyAttributeValue('tabindex', newTabIndex);
  }

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    // Emitted on any input change so RouterLinkActive can re-check
    // whether this link is active.
    onChanges.add(this);
  }

  final WritableSignal<Object?> _routerLinkInput = signal<Object?>(null);

  /// Commands to pass to [Router.createUrlTree]: a `List` of commands, a
  /// `String` (a single command) or a [UrlTree]. null disables the link.
  @Input()
  set routerLink(Object? commandsOrUrlTree) {
    if (commandsOrUrlTree == null) {
      _routerLinkInput.set(null);
      _setTabIndexIfNotOnNativeEl(null);
    } else {
      if (isUrlTree(commandsOrUrlTree)) {
        _routerLinkInput.set(commandsOrUrlTree);
      } else {
        _routerLinkInput.set(commandsOrUrlTree is List ? List<Object?>.of(commandsOrUrlTree) : <Object?>[commandsOrUrlTree]);
      }
      _setTabIndexIfNotOnNativeEl('0');
    }
  }

  /// Host listener of `click`: returns false (preventing the default action)
  /// when the router handled the click.
  @HostListener('click', [r'$event'])
  bool handleClick(DomEvent event) =>
      onClick(mouseButtonOf(event), event.ctrlKey, event.shiftKey, event.altKey, event.metaKey);

  /// Navigates to the link target unless the click is a modified click on an
  /// anchor. Returns whether the browser should perform the default action.
  bool onClick(int button, bool ctrlKey, bool shiftKey, bool altKey, bool metaKey) {
    final urlTree = this.urlTree;
    if (urlTree == null) return true;

    // If this is an anchor element, the user could be opening the link in a
    // new tab or window. Let the browser handle the event.
    if (_isAnchorElement) {
      if (button != 0 || ctrlKey || shiftKey || altKey || metaKey) return true;
      final target = this.target;
      if (target != null && target != '_self') return true;
    }

    final extras = NavigationBehaviorOptions(
      skipLocationChange: skipLocationChange,
      replaceUrl: replaceUrl,
      state: state,
      info: info,
      browserUrl: browserUrl(),
      scroll: scroll(),
    );
    // Errors of the navigation are reported to the application error
    // handler (Angular's INTERNAL_APPLICATION_ERROR_HANDLER).
    _router.navigateByUrl(urlTree, extras).catchError((Object e, StackTrace st) {
      final handler = _errorHandler;
      if (handler != null) {
        handler.handleError(e, st);
      } else {
        Zone.current.handleUncaughtError(e, st);
      }
      return false;
    });

    // Return `false` for `<a>` elements to prevent default action and
    // cancel the native behavior, since the navigation is handled by the
    // router.
    return !_isAnchorElement;
  }

  @override
  void ngOnDestroy() {}

  void _applyAttributeValue(String attrName, String? attrValue) {
    final nativeElement = _el.nativeElement;
    if (attrValue != null) {
      _renderer.setAttribute(nativeElement, attrName, attrValue);
    } else {
      _renderer.removeAttribute(nativeElement, attrName);
    }
  }

  UrlTree? _createUrlTree() {
    final routerLinkInput = _routerLinkInput();
    if (routerLinkInput == null) return null;
    if (routerLinkInput is UrlTree) return routerLinkInput;
    final relativeTo = _relativeTo();
    return _router.createUrlTree(
      routerLinkInput as List<Object?>,
      UrlCreationOptions(
        // `relativeTo` signals to the router where the link should be
        // resolved from; null (set explicitly) means the root.
        relativeTo: identical(relativeTo, _unsetRelativeTo) ? _route : relativeTo as ActivatedRoute?,
        queryParams: _queryParams(),
        fragment: _fragment(),
        queryParamsHandling: _queryParamsHandling(),
        preserveFragment: _preserveFragment(),
      ),
    );
  }

  /// The [UrlTree] the link navigates to, or null when disabled.
  UrlTree? get urlTree => untracked(_createUrlTree);

  String? _computeHref(UrlTree? urlTree) {
    final strategy = _locationStrategy;
    return urlTree != null && strategy != null ? strategy.prepareExternalUrl(_router.serializeUrl(urlTree)) : null;
  }
}

bool _neverEqual(Object? a, Object? b) => false;
