// Copyright (c) 2014-2020 Dart Project Authors. MIT license, see the LICENSE
// file in this directory.
//
// Port of ngrouter 4.0.0-dev.3
// `lib/src/directives/router_link_active_directive.dart` (AngularDart router),
// written with the ngx_next core annotations.
//
// ngx_next: classes are toggled through the platform-neutral [Renderer]. The
// content query of ngx_next (as Angular's) does not match the directives of
// the host element itself, which AngularDart's did: the [RouterLink] of the
// host (`<a routerLink="..." routerLinkActive="...">`) is injected instead.

import 'dart:async';

import '../../../core/di/injector.dart' show OnDestroy;
import '../../../core/metadata.dart';
import '../../../core/render/renderer.dart' show Renderer;
import '../../../core/view/query.dart' show ContentChildren, QueryList;
import '../../../core/view/view.dart';
import '../../../third_party/collection/collection.dart' show MapEquality;
import '../router/router.dart';
import '../router/router_state.dart';
import 'router_link_directive.dart';

/// Adds a CSS class to the bound element when the link's route becomes active.
///
/// ```html
/// <a routerLink="/user/bob" routerLinkActive="active-link">Bob</a>
/// ```
///
/// May also be used on an element containing a [RouterLink].
/// ```html
/// <div routerLinkActive="active-link">
///   <a routerLink="/user/bob">Bob</a>
/// </div>
/// ```
@Directive(
  selector: '[routerLinkActive]',
)
class RouterLinkActive implements AfterViewInit, OnDestroy {
  final Object _element;
  final Router _router;
  final Renderer _renderer;

  /// The [RouterLink] of the host element, if any.
  final RouterLink? _hostLink;

  late StreamSubscription<RouterState> _routeChanged;
  late List<String> _classes;

  @ContentChildren(RouterLink)
  QueryList<RouterLink>? links;

  RouterLinkActive(
    ElementRef<Object> element,
    this._router,
    this._renderer,
    @Optional() @Self() this._hostLink,
  ) : _element = element.nativeElement;

  @override
  void ngOnDestroy() => _routeChanged.cancel();

  @override
  void ngAfterViewInit() {
    // ignore: deprecated_member_use_from_same_package
    _routeChanged = _router.stream.listen(_update);
    _update(_router.current);
  }

  @Input()
  set routerLinkActive(Object classes) {
    if (classes is String) {
      _classes = [classes];
    } else if (classes is List<String>) {
      _classes = classes;
    } else if (ngDevModeEnabled) {
      throw ArgumentError(
        'Expected a string or list of strings. Got $classes.',
      );
    }
  }

  void _update(RouterState? routerState) {
    var isActive = false;
    final links = this.links;
    final hostLink = _hostLink;
    if (routerState != null && (links != null || hostLink != null)) {
      for (var link in [if (hostLink != null) hostLink, ...?links]) {
        final url = link.url;
        if (url.path != routerState.path) continue;
        // Only compare query parameters if specified in the [routerLink].
        if (url.queryParameters.isNotEmpty &&
            !const MapEquality<String, String>()
                .equals(url.queryParameters, routerState.queryParameters)) {
          continue;
        }
        // Only compare fragment identifier if specified in the [routerLink].
        if (url.fragment.isNotEmpty && url.fragment != routerState.fragment) {
          continue;
        }
        // The link matches the current router state and should be activated.
        isActive = true;
        break;
      }
    }
    for (final className in _classes) {
      if (isActive) {
        _renderer.addClass(_element, className);
      } else {
        _renderer.removeClass(_element, className);
      }
    }
  }
}
