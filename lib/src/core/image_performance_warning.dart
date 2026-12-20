// Port of angular/packages/core/src/image_performance_warning.ts.
import '../common/errors.dart' show errorDetailsPageBaseUrl, formatRuntimeError;
import '../common/util/console.dart' show consoleWarn;
import 'di/injector.dart';
import 'image_config.dart';
import 'image_performance_warning_vm.dart'
    if (dart.library.js_interop) 'image_performance_warning_web.dart' as platform;

const int _imagePerformanceWarning = 913;

/// How many pixels an image may be larger than needed.
const num _oversizedImageTolerance = 1200;

/// An image of the page, as its warnings need it. The sizes are those the
/// image is rendered with and has in its file, or null when they are not
/// comparable.
typedef PageImage = ({
  String src,
  bool lazy,
  bool usesDirective,
  ({num width, num height, num intrinsicWidth, num intrinsicHeight})? size,
});

/// Warns in development mode about images of the page that are much larger
/// than rendered, and about a lazy-loaded Largest Contentful Paint image.
/// [IMAGE_CONFIG] disables the warnings. Started by the bootstrap, in the
/// browser.
class ImagePerformanceWarning implements OnDestroy {
  final ImageConfig _options = inject<ImageConfig>(IMAGE_CONFIG);
  void Function()? _stop;
  String? _lcpImageUrl;

  void start() {
    if (_options.disableImageSizeWarning && _options.disableImageLazyLoadWarning) return;
    _stop = platform.watchImages((src) => _lcpImageUrl = src, _scanImages);
  }

  @override
  void ngOnDestroy() => _stop?.call();

  void _scanImages(Iterable<PageImage> images, num devicePixelRatio) {
    for (final warning in imagePerformanceWarnings(images, _options,
        lcpImageUrl: _lcpImageUrl, devicePixelRatio: devicePixelRatio)) {
      consoleWarn(warning);
    }
  }
}

/// The warnings about [images]. The images of `NgOptimizedImage` have their
/// own ones.
List<String> imagePerformanceWarnings(Iterable<PageImage> images, ImageConfig options,
    {String? lcpImageUrl, num devicePixelRatio = 1}) {
  final warnings = <String>[];
  var lcpElementFound = false;
  // Once true, stays so: several images may have the same URL, and only some
  // be lazy.
  var lcpElementLoadedCorrectly = false;
  for (final image in images) {
    if (!options.disableImageSizeWarning && !image.usesDirective && _isOversized(image, devicePixelRatio)) {
      warnings.add(formatRuntimeError(
          _imagePerformanceWarning,
          'An image with src ${image.src} has intrinsic file dimensions much larger than its '
          'rendered size. This can negatively impact application loading performance. '
          'For more information about addressing or disabling this warning, see '
          '$errorDetailsPageBaseUrl/NG0913'));
    }
    if (!options.disableImageLazyLoadWarning && lcpImageUrl != null && image.src == lcpImageUrl) {
      lcpElementFound = true;
      if (!image.lazy || image.usesDirective) lcpElementLoadedCorrectly = true;
    }
  }
  if (lcpElementFound && !lcpElementLoadedCorrectly) {
    warnings.add(formatRuntimeError(
        _imagePerformanceWarning,
        'An image with src $lcpImageUrl is the Largest Contentful Paint (LCP) element '
        'but was given a "loading" value of "lazy", which can negatively impact '
        'application loading performance. This warning can be addressed by '
        'changing the loading value of the LCP image to "eager", or by using the '
        "NgOptimizedImage directive's prioritization utilities. For more "
        'information about addressing or disabling this warning, see '
        '$errorDetailsPageBaseUrl/NG0913'));
  }
  return warnings;
}

bool _isOversized(PageImage image, num devicePixelRatio) {
  final size = image.size;
  // SVG images scale to any size without losing quality.
  if (size == null || image.src.toLowerCase().endsWith('.svg')) return false;
  return size.intrinsicWidth - devicePixelRatio * size.width >= _oversizedImageTolerance ||
      size.intrinsicHeight - devicePixelRatio * size.height >= _oversizedImageTolerance;
}
