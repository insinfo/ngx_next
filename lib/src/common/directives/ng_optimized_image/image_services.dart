// Port of angular/packages/common/src/directives/ng_optimized_image/
// {lcp_image_observer,preconnect_link_checker,preload-link-creator,tokens,
// error_helper}.ts.
import '../../../core/application_ref.dart' show PLATFORM_ID, isPlatformServer;
import '../../../core/di/injector.dart';
import '../../../core/render/dom_adapter.dart';
import '../../../core/render/renderer.dart';
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../errors.dart';
import '../../util/console.dart';
import 'image_dom.dart' if (dart.library.js_interop) 'image_dom_web.dart' as dom;
import 'url.dart';

/// The start of the messages about an image.
String imgDirectiveDetails(String? ngSrc, [bool includeNgSrc = true]) {
  final info = includeNgSrc ? '(activated on an <img> element with the `ngSrc="$ngSrc"`) ' : '';
  return 'The NgOptimizedImage directive ${info}has detected that';
}

// ----- Largest Contentful Paint

class _ObservedImage {
  _ObservedImage(this.priority);
  bool priority;
  bool modified = false;
  bool warnedPriority = false;
  bool warnedModified = false;
  int count = 1;
}

/// Detects the images treated as the Largest Contentful Paint element
/// without having the `priority` attribute. Only used in dev mode.
class LcpImageObserver {
  LcpImageObserver() {
    if (isPlatformServer(inject<String>(PLATFORM_ID))) return;
    _disconnect = dom.observeLcpImages(_check);
    inject<DestroyRef>(DestroyRef).onDestroy(() {
      _disconnect?.call();
      _images.clear();
    });
  }

  void Function()? _disconnect;

  /// URL → image.
  final Map<String, _ObservedImage> _images = {};

  void _check(String src) {
    // Not supported by the directive.
    if (src.startsWith('data:') || src.startsWith('blob:')) return;
    final img = _images[src];
    if (img == null) return;
    if (!img.priority && !img.warnedPriority) {
      img.warnedPriority = true;
      consoleError(formatRuntimeError(
          RuntimeErrorCode.lcpImgMissingPriority,
          '${imgDirectiveDetails(src)} this image is the Largest Contentful Paint (LCP) '
          'element but was not marked "priority". This image should be marked '
          '"priority" in order to prioritize its loading. '
          'To fix this, add the "priority" attribute.'));
    }
    if (img.modified && !img.warnedModified) {
      img.warnedModified = true;
      consoleWarn(formatRuntimeError(
          RuntimeErrorCode.lcpImgNgsrcModified,
          '${imgDirectiveDetails(src)} this image is the Largest Contentful Paint (LCP) '
          'element and has had its "ngSrc" attribute modified. This can cause '
          'slower loading performance. It is recommended not to modify the "ngSrc" '
          'property on any image which could be the LCP element.'));
    }
  }

  String _url(String src) => getUrl(src, dom.pageUrl).toString();

  void registerImage(String rewrittenSrc, bool isPriority) {
    if (_disconnect == null) return;
    final url = _url(rewrittenSrc);
    final existing = _images[url];
    if (existing == null) {
      _images[url] = _ObservedImage(isPriority);
    } else {
      existing.priority |= isPriority;
      existing.count++;
    }
  }

  void unregisterImage(String rewrittenSrc) {
    if (_disconnect != null) _release(_url(rewrittenSrc));
  }

  _ObservedImage? _release(String url) {
    final image = _images[url];
    if (image != null && --image.count <= 0) _images.remove(url);
    return image;
  }

  void updateImage(String originalSrc, String newSrc) {
    if (_disconnect == null) return;
    final originalUrl = _url(originalSrc);
    final newUrl = _url(newSrc);
    if (originalUrl == newUrl) return;
    final original = _release(originalUrl);
    if (original == null) return;
    final existing = _images[newUrl];
    if (existing != null) existing.count++;
    final image = existing ?? (_images[newUrl] = _ObservedImage(original.priority));
    image
      ..priority |= original.priority
      ..modified = true
      ..warnedPriority |= original.warnedPriority
      ..warnedModified |= original.warnedModified;
  }
}

// ignore: constant_identifier_names
const InjectionToken<LcpImageObserver> LCP_IMAGE_OBSERVER =
    InjectionToken<LcpImageObserver>('LCPImageObserver', factory: LcpImageObserver.new);

// ----- preconnect

/// The origins excluded from the checks of `<link rel="preconnect">`: a
/// string, or a (nested) list of strings.
// ignore: constant_identifier_names
const InjectionToken<Object?> PRECONNECT_CHECK_BLOCKLIST = InjectionToken<Object?>('PRECONNECT_CHECK_BLOCKLIST');

/// Checks that the origins of the images with `priority` have a
/// `<link rel="preconnect">`. Only used in dev mode.
class PreconnectLinkChecker {
  PreconnectLinkChecker() {
    _exclude(inject<Object?>(PRECONNECT_CHECK_BLOCKLIST, optional: true));
  }

  final DomAdapter _dom = inject<DomAdapter>(DomAdapter);
  final bool _isServer = isPlatformServer(inject<String>(PLATFORM_ID));
  final Set<String> _blocklist = {'localhost', '127.0.0.1', '0.0.0.0', '[::1]', '::1'};
  final Set<String> _seen = {};

  /// Queried once for the application: the links rarely change.
  Set<String>? _preconnectOrigins;

  void _exclude(Object? origins) {
    if (origins is Iterable<Object?>) {
      origins.forEach(_exclude);
    } else if (origins != null) {
      _blocklist.add(extractHostname('$origins'));
    }
  }

  void assertPreconnect(String rewrittenSrc, String originalNgSrc) {
    if (_isServer) return;
    final url = getUrl(rewrittenSrc, dom.pageUrl);
    if (_blocklist.contains(url.host) || !_seen.add(url.origin)) return;
    final origins = _preconnectOrigins ??= {
      for (final link in _dom.querySelectorAll(_dom.document, 'link[rel=preconnect]'))
        if (_dom.getAttribute(link, 'href') case final href?) getUrl(href, dom.pageUrl).origin,
    };
    if (origins.contains(url.origin)) return;
    consoleWarn(formatRuntimeError(
        RuntimeErrorCode.priorityImgMissingPreconnectTag,
        '${imgDirectiveDetails(originalNgSrc)} there is no preconnect tag present for this '
        'image. Preconnecting to the origin(s) that serve priority images ensures that these '
        'images are delivered as soon as possible. To fix this, please add the following '
        'element into the <head> of the document:\n'
        '  <link rel="preconnect" href="${url.origin}">'));
  }
}

// ignore: constant_identifier_names
const InjectionToken<PreconnectLinkChecker> PRECONNECT_LINK_CHECKER =
    InjectionToken<PreconnectLinkChecker>('PreconnectLinkChecker', factory: PreconnectLinkChecker.new);

// ----- preload

const int defaultPreloadedImagesLimit = 5;

Set<String> _noImages() => {};

/// The images preloaded by the document rendered on the server.
// ignore: constant_identifier_names
const InjectionToken<Set<String>> PRELOADED_IMAGES =
    InjectionToken<Set<String>>('NG_OPTIMIZED_PRELOADED_IMAGES', factory: _noImages);

/// Adds `<link rel="preload">` for the images with `priority` to the
/// document rendered on the server.
class PreloadLinkCreator {
  final Set<String> _preloadedImages = inject<Set<String>>(PRELOADED_IMAGES);
  final DomAdapter _dom = inject<DomAdapter>(DomAdapter);
  bool _warned = false;

  void createPreloadLinkTag(Renderer renderer, String src, {String? srcset, String? sizes, String? crossOrigin}) {
    if (ngDevModeEnabled && !_warned && _preloadedImages.length >= defaultPreloadedImagesLimit) {
      _warned = true;
      consoleWarn(formatRuntimeError(
          RuntimeErrorCode.tooManyPreloadedImages,
          'The `NgOptimizedImage` directive has detected that more than '
          '$defaultPreloadedImagesLimit images were marked as priority. '
          'This might negatively affect an overall performance of the page. '
          'To fix this, remove the "priority" attribute from images with less priority.'));
    }
    final mode = crossOrigin == null
        ? null
        : (crossOrigin.toLowerCase() == 'use-credentials' ? 'use-credentials' : 'anonymous');
    if (!_preloadedImages.add('$src:$mode')) return;
    final link = renderer.createElement('link');
    renderer
      ..setAttribute(link, 'as', 'image')
      ..setAttribute(link, 'href', src)
      ..setAttribute(link, 'rel', 'preload')
      ..setAttribute(link, 'fetchpriority', 'high');
    if (crossOrigin != null) renderer.setAttribute(link, 'crossorigin', crossOrigin);
    if (sizes != null && sizes.isNotEmpty) renderer.setAttribute(link, 'imagesizes', sizes);
    if (srcset != null && srcset.isNotEmpty) renderer.setAttribute(link, 'imagesrcset', srcset);
    renderer.appendChild(_dom.head, link);
  }
}

// ignore: constant_identifier_names
const InjectionToken<PreloadLinkCreator> PRELOAD_LINK_CREATOR =
    InjectionToken<PreloadLinkCreator>('PreloadLinkCreator', factory: PreloadLinkCreator.new);
