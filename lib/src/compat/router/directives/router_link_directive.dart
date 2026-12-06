// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3 `lib/src/directives/router_link_directive.dart`
// (AngularDart router), written with the ngx_next core annotations.
//
// ngx_next: the host element is reached through the platform-neutral
// [Renderer] (browser and server DOM), events are [DomEvent]s.

import '../../../core/di/injector.dart' show OnDestroy;
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart';
import '../../../core/view/view.dart' show ElementRef;
import '../location.dart' show Location;
import '../platform/key_code_stub.dart' if (dart.library.js_interop) '../platform/key_code_web.dart';
import '../router/navigation_params.dart';
import '../router/router.dart';
import '../url.dart';

/// Creates a listener on the target element that routes to a specified link.
///
/// ```html
/// <a routerLink="/heroes">Heroes</a>
/// ```
/// Can also be used with [RouterPath].
/// ```html
/// <a [routerLink]="heroPath.toUrl()">Heroes</a>
/// ```
///
/// The [routerLink] can contain queryParameters or a fragment, ie: /heroes?a=1.
@Directive(
  selector: '[routerLink]',
)
class RouterLink implements OnDestroy {
  final Router _router;
  final Location _location;
  final String? _target;

  /// Removes the `keypress` listener of non-anchor elements.
  void Function()? _keyPressSubscription;
  late String _routerLink;
  String? _cachedVisibleHref;
  Url? _cachedUrl;

  RouterLink(
    this._router,
    this._location,
    @Attribute('target') this._target,
    ElementRef<Object> element,
    Renderer renderer,
  ) {
    // The browser will synthesize a click event for anchor elements when they
    // receive an Enter key press. For other elements, we must manually add a
    // key press listener to ensure the link remains keyboard accessible.
    final nativeElement = element.nativeElement;
    if (renderer.elementHandle(nativeElement).tagName.toLowerCase() != 'a') {
      _keyPressSubscription = renderer.listen(nativeElement, 'keypress', _onKeyPress);
    }
  }

  @Input()
  set routerLink(String routerLink) {
    _routerLink = routerLink;
    _cachedVisibleHref = null;
    _cachedUrl = null;
  }

  Url get url {
    if (_cachedUrl == null) {
      final parsedUrl = Url.parse(_routerLink);
      _cachedUrl = Url(
        _location.normalizePath(parsedUrl.path),
        fragment: parsedUrl.fragment,
        queryParameters: parsedUrl.queryParameters,
      );
    }
    return _cachedUrl!;
  }

  /// Indicates the URL when the hovering on the link.
  @HostBinding('attr.href')
  String get visibleHref {
    // Memoize invoking this external function.
    return _cachedVisibleHref ??= _location.prepareExternalUrl(_routerLink);
  }

  @override
  void ngOnDestroy() {
    _keyPressSubscription?.call();
    _keyPressSubscription = null;
  }

  @HostListener('click', [r'$event'])
  void onClick(DomEvent event) {
    // Control-click (or Command-click) opens link in new tab.
    if (event.ctrlKey || event.metaKey) return;
    _trigger(event);
  }

  void _onKeyPress(DomEvent event) {
    // Control-click (or Command-click) opens link in new tab.
    if (!_isEnter(event) || event.ctrlKey || event.metaKey) {
      return;
    }
    _trigger(event);
  }

  void _trigger(DomEvent event) {
    // The presence of target="_blank" opens link in new tab.
    if (_target == null || _target == '_self') {
      event.preventDefault();
      _router.navigate(
          url.path,
          NavigationParams(
              queryParameters: url.queryParameters, fragment: url.fragment));
    }
  }
}

/// `KeyCode.ENTER` (AngularDart compares the legacy `keyCode`).
const int _enterKeyCode = 13;

/// Whether [event] is an Enter key press: its `key` is `Enter`, or, for
/// synthetic events without a `key`, its legacy `keyCode` is 13.
bool _isEnter(DomEvent event) => event.key == 'Enter' || nativeKeyCode(event.native) == _enterKeyCode;
