// Port of `ImageConfig` (angular/packages/core/src/application/
// application_tokens.ts).
import 'di/injector.dart';

/// Configuration of `NgOptimizedImage` and of the warnings about images.
class ImageConfig {
  const ImageConfig({
    this.breakpoints = defaultBreakpoints,
    this.placeholderResolution = 30,
    this.disableImageSizeWarning = false,
    this.disableImageLazyLoadWarning = false,
  });

  static const List<int> defaultBreakpoints = [
    16, 32, 48, 64, 96, 128, 256, 384, 640, 750, 828, 1080, 1200, 1920, 2048, 3840, //
  ];

  /// The widths of the generated responsive `srcset`s.
  final List<int> breakpoints;

  /// The width of automatic placeholders.
  final int placeholderResolution;

  // TODO(core): the image performance warnings of Angular
  // (image_performance_warning.ts), which read these two.
  final bool disableImageSizeWarning;
  final bool disableImageLazyLoadWarning;
}

ImageConfig _defaultConfig() => const ImageConfig();

/// Configures `NgOptimizedImage`.
// ignore: constant_identifier_names
const InjectionToken<ImageConfig> IMAGE_CONFIG = InjectionToken<ImageConfig>('ImageConfig', factory: _defaultConfig);
