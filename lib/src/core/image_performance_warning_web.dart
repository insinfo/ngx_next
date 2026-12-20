// The images of the page.
import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../common/directives/ng_optimized_image/image_dom_web.dart' show imageSize, observeLcpImages;
import 'image_performance_warning.dart';

/// Waits for the observer to report the image that triggers the load event.
const Duration _scanDelay = Duration(milliseconds: 200);

/// Calls [onLcpImage] with the URL of the Largest Contentful Paint image each
/// time it changes, and [onLoaded] once the page is loaded. Returns a
/// function that stops it.
void Function()? watchImages(void Function(String src) onLcpImage,
    void Function(Iterable<PageImage> images, num devicePixelRatio) onLoaded) {
  final stopObserver = observeLcpImages((src) {
    // Their content is already in the page.
    if (!src.startsWith('data:') && !src.startsWith('blob:')) onLcpImage(src);
  });
  if (stopObserver == null) return null;
  // Not in the application's zone: there is nothing to render.
  return Zone.root.run(() {
    Timer? timer;
    void scan() => timer = Timer(_scanDelay, () => onLoaded(_pageImages(), web.window.devicePixelRatio));
    final onLoad = ((web.Event _) => scan()).toJS;
    // An application created later never sees the load event.
    if (web.document.readyState == 'complete') {
      scan();
    } else {
      web.window.addEventListener('load', onLoad, web.AddEventListenerOptions(once: true));
    }
    return () {
      stopObserver();
      timer?.cancel();
      web.window.removeEventListener('load', onLoad);
    };
  });
}

Iterable<PageImage> _pageImages() sync* {
  final images = web.document.images;
  for (var i = 0; i < images.length; i++) {
    final image = images.item(i)! as web.HTMLImageElement;
    final size = imageSize(image);
    // With `object-fit: cover` the image may be a sprite sheet.
    final cover = web.window.getComputedStyle(image).getPropertyValue('object-fit') == 'cover';
    yield (
      src: image.src,
      lazy: image.loading == 'lazy',
      usesDirective: image.hasAttribute('ng-img'),
      size: cover || size == null
          ? null
          : (
              width: size.renderedWidth,
              height: size.renderedHeight,
              intrinsicWidth: size.intrinsicWidth,
              intrinsicHeight: size.intrinsicHeight,
            ),
    );
  }
}
