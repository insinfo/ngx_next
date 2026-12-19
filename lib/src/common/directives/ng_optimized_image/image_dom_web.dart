// The browser APIs `NgOptimizedImage` reads.
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'image_dom.dart' show ImageSize;

void Function()? observeLcpImages(void Function(String src) callback) {
  if (!globalContext.has('PerformanceObserver')) return null;
  final observer = web.PerformanceObserver(((web.PerformanceObserverEntryList list, web.PerformanceObserver _) {
    final entries = list.getEntries().toDart;
    if (entries.isEmpty) return;
    // The latest entry is the best signal of which element is the LCP one:
    // the first image of a page is often a candidate without being it.
    final element = (entries.last as JSObject)['element'];
    if (element == null) return;
    final src = (element as JSObject)['src'];
    if (src != null && src.isA<JSString>()) callback((src as JSString).toDart);
  }).toJS);
  observer.observe(web.PerformanceObserverInit(type: 'largest-contentful-paint', buffered: true));
  return () => observer.disconnect();
}

String get pageUrl => web.window.location.href;

bool isImageLoaded(Object image) {
  // Safari may report `complete` before the image is loaded.
  final img = image as web.HTMLImageElement;
  return img.complete && img.naturalWidth != 0;
}

double _parseFloat(String value) => double.tryParse(RegExp(r'^-?[\d.]+').stringMatch(value.trim()) ?? '') ?? double.nan;

ImageSize? imageSize(Object image) {
  final img = image as web.HTMLImageElement;
  final style = web.window.getComputedStyle(img);
  double px(String property) => _parseFloat(style.getPropertyValue(property));
  var width = px('width');
  var height = px('height');
  if (style.getPropertyValue('box-sizing') == 'border-box') {
    width -= px('padding-right') + px('padding-left');
    height -= px('padding-top') + px('padding-bottom');
  }
  return (
    intrinsicWidth: img.naturalWidth,
    intrinsicHeight: img.naturalHeight,
    renderedWidth: width,
    renderedHeight: height,
    clientHeight: img.clientHeight,
  );
}
