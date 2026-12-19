// Port of angular/packages/common/src/directives/ng_optimized_image/
// ng_optimized_image.ts.
import 'dart:async';

import '../../../core/application_ref.dart';
import '../../../core/authoring.dart' show booleanAttribute, numberAttribute;
import '../../../core/di/injector.dart';
import '../../../core/image_config.dart';
import '../../../core/metadata.dart';
import '../../../core/render/dom_adapter.dart';
import '../../../core/render/renderer.dart';
import '../../../core/sanitization/bypass.dart' show SafeValue, unwrapSafeValueString;
import '../../../core/view/view.dart' show ChangeDetectorRef, ElementRef, ngDevModeEnabled;
import '../../../core/zone/ng_zone.dart' show NgZone;
import '../../../service_worker/js_json.dart' show jsNumberToString;
import '../../errors.dart';
import '../../util/console.dart';
import 'image_dom.dart' if (dart.library.js_interop) 'image_dom_web.dart' as dom;
import 'image_loader.dart';
import 'image_services.dart';
import 'url.dart';

/// Length of the part of a Base64 image shown in errors.
const int _base64ErrorLength = 50;

/// A `srcset` with width descriptors: `100w, 200w`.
final RegExp _widthSrcset = RegExp(r'^((\s*\d+w\s*(,|$)){1,})$');

/// A `srcset` with density descriptors: `1x, 2x`, `1.5x`.
final RegExp _densitySrcset = RegExp(r'^((\s*\d+(\.\d+)?x\s*(,|$)){1,})$');

/// Higher densities in a `srcset` are errors: the images are too large.
const int absoluteSrcsetDensityCap = 3;

/// The density recommended by the messages.
const int recommendedSrcsetDensityCap = 2;

/// The smallest breakpoint of full-width images.
const int _viewportBreakpointCutoff = 640;

/// Difference of aspect ratios taken as similar.
const double _aspectRatioTolerance = 0.1;

/// Pixels an image may have in excess.
const int _oversizedImageTolerance = 1000;

/// Larger fixed-size images have no automatic `srcset`.
const int _fixedSrcsetWidthLimit = 1920;
const int _fixedSrcsetHeightLimit = 1080;

const int _placeholderDimensionLimit = 1000;

/// Lengths of data URLs of placeholders.
const int dataUrlWarnLimit = 4000;
const int dataUrlErrorLimit = 10000;

/// Images with `priority` above which a warning is shown.
const int _priorityCountThreshold = 10;

int _imagesWithPriority = 0;

/// For tests.
void resetImagePriorityCount() => _imagesWithPriority = 0;

/// Configuration of the placeholder of an image.
class ImagePlaceholderConfig {
  const ImagePlaceholderConfig({this.blur = true});

  /// Whether the placeholder is blurred.
  final bool blur;
}

/// The `ngSrc` of a trusted value is the value.
String unwrapSafeUrl(Object? value) => value is SafeValue ? unwrapSafeValueString(value) : '${value ?? ''}';

/// A URL, or a boolean (or its attribute form).
Object booleanOrUrlAttribute(Object? value) =>
    value is String && value != 'true' && value != 'false' && value != '' ? value : booleanAttribute(value);

/// Loads an image with the best practices of image performance.
///
/// The images that may be the Largest Contentful Paint element, marked with
/// `priority`, are loaded first (`fetchpriority`, preloaded when rendered on
/// the server); the others are loaded lazily. The directive also generates
/// the URLs with the [IMAGE_LOADER], if one is provided, and the `srcset`;
/// it requires `width` and `height` (or `fill`), and warns in dev mode when
/// the image is distorted or too large.
///
/// ```html
/// <img ngSrc="logo.png" width="200" height="100">
/// ```
///
/// Loaders of image services: [provideCloudflareLoader],
/// [provideCloudinaryLoader], [provideImageKitLoader],
/// [provideImgixLoader], [provideNetlifyLoader]. A custom one is a function:
///
/// ```dart
/// ValueProvider(IMAGE_LOADER, (ImageLoaderConfig c) => 'https://example.com/${c.src}?w=${c.width}')
/// ```
@Directive(
  selector: 'img[ngSrc]',
  host: {
    '[style.position]': 'fill ? "absolute" : null',
    '[style.width]': 'fill ? "100%" : null',
    '[style.height]': 'fill ? "100%" : null',
    '[style.inset]': 'fill ? "0" : null',
    '[style.background-size]': 'hasPlaceholder ? "cover" : null',
    '[style.background-position]': 'hasPlaceholder ? "50% 50%" : null',
    '[style.background-repeat]': 'hasPlaceholder ? "no-repeat" : null',
    '[style.background-image]': 'hasPlaceholder ? placeholderImage : null',
    '[style.filter]': 'hasPlaceholder && blursPlaceholder ? "blur(15px)" : null',
  },
)
class NgOptimizedImage implements OnInit, OnChanges {
  NgOptimizedImage() {
    if (ngDevModeEnabled) {
      final observer = _injector.get<LcpImageObserver>(LCP_IMAGE_OBSERVER);
      _destroyRef.onDestroy(() {
        final src = _renderedSrc;
        if (!priority && src != null) observer.unregisterImage(src);
      });
    }
    // Browsers may evaluate the image again while it is removed, with
    // `sizes="auto"` and `loading="lazy"`, and fetch it
    // (https://github.com/angular/angular/issues/67055).
    _destroyRef.onDestroy(() => _renderer.removeAttribute(_img, 'loading'));
  }

  final ImageLoader _loader = inject<ImageLoader>(IMAGE_LOADER);
  final ImageConfig _config = inject<ImageConfig>(IMAGE_CONFIG);
  final Renderer _renderer = inject<Renderer>(Renderer);
  final Object _img = inject<ElementRef<Object>>(ElementRef).nativeElement;
  final Injector _injector = inject<Injector>(Injector);
  final DestroyRef _destroyRef = inject<DestroyRef>(DestroyRef);
  final bool _isServer = isPlatformServer(inject<String>(PLATFORM_ID));

  late final List<int> _breakpoints = [..._config.breakpoints]..sort();

  /// The `src` given by the loader.
  String? _renderedSrc;

  /// The name of the image: the loader makes the `src` of it.
  @Input(null, true, unwrapSafeUrl)
  String ngSrc = '';

  /// Width (`100w, 200w`) or density (`1x, 2x`) descriptors: the `srcset`
  /// has the image of each.
  @Input()
  String? ngSrcset;

  /// The `sizes` of the image, which gives it a responsive `srcset`.
  @Input()
  String? sizes;

  /// The intrinsic width of a responsive image, or the rendered width of a
  /// fixed-size one.
  @Input(null, false, numberAttribute)
  num? width;

  /// See [width].
  @Input(null, false, numberAttribute)
  num? height;

  /// `sync`, `async` or `auto` (the default).
  @Input()
  String? decoding;

  /// `lazy` (the default), `eager` or `auto`. Images that may be the LCP
  /// element should be marked with [priority] instead.
  @Input()
  String? loading;

  /// Whether the image is loaded first.
  @Input(null, false, booleanAttribute)
  bool priority = false;

  /// Parameters for the loader.
  @Input()
  Map<String, Object?>? loaderParams;

  /// Disables the automatic `srcset`.
  @Input(null, false, booleanAttribute)
  bool disableOptimizedSrcset = false;

  /// Makes the image fill its container, without [width] and [height].
  @Input(null, false, booleanAttribute)
  bool fill = false;

  /// The image shown while this one loads: a URL, or true for a small one
  /// given by the loader.
  @Input(null, false, booleanOrUrlAttribute)
  Object? placeholder;

  @Input()
  ImagePlaceholderConfig? placeholderConfig;

  /// The `src` of the element, which cannot be used with [ngSrc].
  @Input()
  String? src;

  /// The `srcset` of the element, which cannot be used with [ngSrcset]. With
  /// [disableOptimizedSrcset] it is set on the element.
  @Input()
  String? srcset;

  bool get hasPlaceholder => placeholder != null && placeholder != false && placeholder != '';
  bool get blursPlaceholder => placeholderConfig?.blur ?? true;

  /// The CSS `background-image` of the placeholder.
  String? get placeholderImage => switch (placeholder) {
        true => 'url("${escapeCssUrl(_load(width: _config.placeholderResolution, isPlaceholder: true))}")',
        final String url => 'url("${escapeCssUrl(url)}")',
        _ => null,
      };

  @override
  void ngOnInit() {
    if (ngDevModeEnabled) _checkInputs();
    if (hasPlaceholder) _removePlaceholderOnLoad();
    _setHostAttributes();
  }

  static bool _isEmpty(String? value) => value == null || value.isEmpty;

  void _setHostAttributes() {
    // The browser only finds the sizes set as attributes.
    if (fill) {
      if (_isEmpty(sizes)) sizes = '100vw';
    } else {
      _setAttribute('width', _number(width!));
      _setAttribute('height', _number(height!));
    }
    final loading = _loadingBehavior;
    _setAttribute('loading', loading);
    _setAttribute('fetchpriority', priority ? 'high' : 'auto');
    // Decoding a priority image at once reduces the content shifts.
    _setAttribute('decoding', priority ? 'sync' : decoding ?? 'auto');
    // Identifies the images of the directive in performance analyses.
    _setAttribute('ng-img', 'true');

    // Last: the other attributes have an effect on the loading.
    final srcset = _updateSrcAndSrcset();

    if (!_isEmpty(sizes)) {
      _setAttribute('sizes', loading == 'lazy' ? 'auto, $sizes' : sizes!);
    } else if (!_isEmpty(ngSrcset) && _widthSrcset.hasMatch(ngSrcset!) && loading == 'lazy') {
      _setAttribute('sizes', 'auto, 100vw');
    }

    if (_isServer && priority) {
      _injector.get<PreloadLinkCreator>(PRELOAD_LINK_CREATOR).createPreloadLinkTag(_renderer, _rewrittenSrc,
          srcset: srcset,
          sizes: sizes,
          crossOrigin: _injector.get<DomAdapter>(DomAdapter).getAttribute(_img, 'crossorigin'));
    }
  }

  @override
  void ngOnChanges(Map<String, SimpleChange> changes) {
    if (ngDevModeEnabled) _checkNoLateChanges(changes);
    final change = changes['ngSrc'];
    if (change != null && !change.firstChange) {
      final oldSrc = _renderedSrc;
      _renderedSrc = null;
      _updateSrcAndSrcset();
      if (ngDevModeEnabled) {
        final newSrc = _renderedSrc;
        if (!_isEmpty(oldSrc) && !_isEmpty(newSrc) && oldSrc != newSrc) {
          _injector
              .get<NgZone>(NgZone)
              .runOutsideAngular(() => _injector.get<LcpImageObserver>(LCP_IMAGE_OBSERVER).updateImage(oldSrc!, newSrc!));
        }
      }
    }
    if (ngDevModeEnabled && changes.containsKey('placeholder') && hasPlaceholder && !_isServer) {
      _checkPlaceholderDimensions();
    }
  }

  String _load({num? width, bool isPlaceholder = false}) {
    final config = ImageLoaderConfig(src: ngSrc, width: width, isPlaceholder: isPlaceholder, loaderParams: loaderParams);
    final (w, h) = (this.width, this.height);
    if (w != null && h != null && w != 0 && h != 0 && !w.isNaN && !h.isNaN && width != null && width != 0) {
      config.height = (width / (w / h)).round();
    }
    return _loader(config);
  }

  String get _loadingBehavior => priority ? 'eager' : loading ?? 'lazy';

  /// The image without a width: the one of the attribute may be the
  /// rendered width, too small for high-density screens.
  String get _rewrittenSrc {
    final src = _renderedSrc;
    return src != null && src.isNotEmpty ? src : _renderedSrc = _load();
  }

  String? _updateSrcAndSrcset() {
    _setAttribute('src', _rewrittenSrc);
    String? srcset;
    if (!_isEmpty(ngSrcset)) {
      final isWidth = _widthSrcset.hasMatch(ngSrcset!);
      srcset = [
        for (final part in ngSrcset!.split(','))
          if (part.isNotEmpty)
            '${_load(width: isWidth ? _parseFloat(part) : _parseFloat(part) * width!)} ${part.trim()}'
      ].join(', ');
    } else if (_generatesSrcset) {
      srcset = _isEmpty(sizes)
          ? [for (final density in const [1, 2]) '${_load(width: width! * density)} ${density}x'].join(', ')
          : [
              for (final b in _breakpoints)
                // A full-width image only needs the widths of viewports.
                if (sizes!.trim() != '100vw' || b >= _viewportBreakpointCutoff) '${_load(width: b)} ${b}w'
            ].join(', ');
    }
    if (!_isEmpty(srcset)) {
      _setAttribute('srcset', srcset!);
    } else if (disableOptimizedSrcset && !_isEmpty(this.srcset)) {
      _setAttribute('srcset', this.srcset!);
    }
    return srcset;
  }

  bool get _generatesSrcset =>
      !disableOptimizedSrcset &&
      _isEmpty(srcset) &&
      _loader != noopImageLoader &&
      !(_isEmpty(sizes) && ((width ?? 0) > _fixedSrcsetWidthLimit || (height ?? 0) > _fixedSrcsetHeightLimit));

  void _removePlaceholderOnLoad() => _onLoad(() {
        placeholder = false;
        _injector.get<ChangeDetectorRef>(ChangeDetectorRef).markForCheck();
      }, orError: true);

  /// Calls [callback] when the image is loaded, or at once if it is.
  void _onLoad(void Function() callback, {bool orError = false}) {
    late final void Function() removeLoad;
    late final void Function() removeError;
    void remove() {
      removeLoad();
      removeError();
    }

    void loaded() {
      remove();
      callback();
    }

    removeLoad = _renderer.listen(_img, 'load', (_) => loaded());
    removeError = _renderer.listen(_img, 'error', (_) => orError ? loaded() : remove());
    _destroyRef.onDestroy(remove);
    if (dom.isImageLoaded(_img)) loaded();
  }

  void _setAttribute(String name, String value) => _renderer.setAttribute(_img, name, value);

  static String _number(num n) => n.isNaN ? 'NaN' : jsNumberToString(n);

  static double _parseFloat(String value) =>
      double.tryParse(RegExp(r'^\d+(\.\d+)?').stringMatch(value.trim()) ?? '') ?? double.nan;

  // ----- dev-mode checks

  String _details([bool includeNgSrc = true]) => imgDirectiveDetails(ngSrc, includeNgSrc);

  Never _fail(int code, String message, {bool includeNgSrc = true}) =>
      throw RuntimeError(code, '${_details(includeNgSrc)} $message');

  void _warn(int code, String message) => consoleWarn(formatRuntimeError(code, '${_details()} $message'));

  void _checkInputs() {
    _checkNotEmpty('ngSrc', ngSrc);
    _checkNgSrcset();
    if (!_isEmpty(src)) {
      _fail(
          RuntimeErrorCode.unexpectedSrcAttr,
          'both `src` and `ngSrc` have been set. '
          'Supplying both of these attributes breaks lazy loading. '
          'The NgOptimizedImage directive sets `src` itself based on the value of `ngSrc`. '
          'To fix this, please remove the `src` attribute.');
    }
    if (!_isEmpty(ngSrcset) && !_isEmpty(srcset)) {
      _fail(
          RuntimeErrorCode.unexpectedSrcsetAttr,
          'both `srcset` and `ngSrcset` have been set. '
          'Supplying both of these attributes breaks lazy loading. '
          'The NgOptimizedImage directive sets `srcset` itself based on the value of '
          '`ngSrcset`. To fix this, please remove the `srcset` attribute.');
    }
    _checkUrlKind();
    final zone = _injector.get<NgZone>(NgZone);
    if (fill) {
      if ((width ?? 0) != 0 || (height ?? 0) != 0) {
        _fail(
            RuntimeErrorCode.invalidInput,
            'the attributes `height` and/or `width` are present '
            'along with the `fill` attribute. Because `fill` mode causes an image to fill its containing '
            'element, the size attributes have no effect and should be removed.');
      }
      // Outside of the zone: no change detection when the image loads.
      zone.runOutsideAngular(() => _onLoad(_checkRenderedHeight));
    } else {
      final missing = [if (width == null) '"width"', if (height == null) '"height"'];
      if (missing.isNotEmpty) {
        _fail(
            RuntimeErrorCode.requiredInputMissing,
            'these required attributes are missing: ${missing.join(', ')}. '
            'Including "width" and "height" attributes will prevent image-related layout shifts. '
            'To fix this, include "width" and "height" attributes on the image tag or turn on '
            '"fill" mode with the `fill` attribute.');
      }
      _checkGreaterThanZero(height!, 'height');
      _checkGreaterThanZero(width!, 'width');
      zone.runOutsideAngular(() => _onLoad(_checkDistortion));
    }
    _checkLoadingAndDecoding();
    if (_isEmpty(ngSrcset) && sizes != null && RegExp(r'((\)|,)\s|^)\d+px').hasMatch(sizes!)) {
      _fail(
          RuntimeErrorCode.invalidInput,
          '`sizes` was set to a string including '
          'pixel values. For automatic `srcset` generation, `sizes` must only include responsive '
          'values, such as `sizes="50vw"` or `sizes="(min-width: 768px) 50vw, 100vw"`. '
          'To fix this, modify the `sizes` attribute, or provide your own `ngSrcset` value directly.',
          includeNgSrc: false);
    }
    _checkPlaceholder();
    if (_loader == noopImageLoader) _checkWithoutLoader();
    zone.runOutsideAngular(
        () => _injector.get<LcpImageObserver>(LCP_IMAGE_OBSERVER).registerImage(_rewrittenSrc, priority));
    if (priority) {
      _injector.get<PreconnectLinkChecker>(PRECONNECT_LINK_CHECKER).assertPreconnect(_rewrittenSrc, ngSrc);
      if (!_isServer) unawaited(_checkPriorityCount(_injector.get<ApplicationRef>(ApplicationRef)));
    }
  }

  void _checkNotEmpty(String name, String value) {
    if (value.trim().isNotEmpty) return;
    _fail(RuntimeErrorCode.invalidInput,
        '`$name` has an invalid value (`$value`). To fix this, change the value to a non-empty string.');
  }

  void _checkNgSrcset() {
    final value = ngSrcset;
    if (value == null) return;
    _checkNotEmpty('ngSrcset', value);
    final isDensity = _densitySrcset.hasMatch(value);
    if (isDensity && value.split(',').any((v) => v.isNotEmpty && _parseFloat(v) > absoluteSrcsetDensityCap)) {
      _fail(
          RuntimeErrorCode.invalidInput,
          'the `ngSrcset` contains an unsupported image density:'
          '`$value`. NgOptimizedImage generally recommends a max image density of '
          '${recommendedSrcsetDensityCap}x but supports image densities up to '
          '${absoluteSrcsetDensityCap}x. The human eye cannot distinguish between image densities '
          'greater than ${recommendedSrcsetDensityCap}x - which makes them unnecessary for '
          'most use cases. Images that will be pinch-zoomed are typically the primary use case for '
          '${absoluteSrcsetDensityCap}x images. Please remove the high density descriptor and try again.');
    }
    if (isDensity || _widthSrcset.hasMatch(value)) return;
    _fail(
        RuntimeErrorCode.invalidInput,
        '`ngSrcset` has an invalid value (`$value`). '
        'To fix this, supply `ngSrcset` using a comma-separated list of one or more width '
        'descriptors (e.g. "100w, 200w") or density descriptors (e.g. "1x, 2x").');
  }

  void _checkUrlKind() {
    var url = ngSrc.trim();
    if (url.startsWith('data:')) {
      if (url.length > _base64ErrorLength) url = '${url.substring(0, _base64ErrorLength)}...';
      _fail(
          RuntimeErrorCode.invalidInput,
          '`ngSrc` is a Base64-encoded string '
          '($url). NgOptimizedImage does not support Base64-encoded strings. '
          'To fix this, disable the NgOptimizedImage directive for this element '
          'by removing `ngSrc` and using a standard `src` attribute instead.',
          includeNgSrc: false);
    }
    if (url.startsWith('blob:')) {
      _fail(
          RuntimeErrorCode.invalidInput,
          '`ngSrc` was set to a blob URL ($url). '
          'Blob URLs are not supported by the NgOptimizedImage directive. '
          'To fix this, disable the NgOptimizedImage directive for this element '
          'by removing `ngSrc` and using a regular `src` attribute instead.');
    }
  }

  void _checkGreaterThanZero(num value, String name) {
    if (value > 0) return;
    _fail(RuntimeErrorCode.invalidInput,
        '`$name` has an invalid value. To fix this, provide `$name` as a number greater than 0.');
  }

  void _checkLoadingAndDecoding() {
    if (!_isEmpty(loading) && priority) {
      _fail(
          RuntimeErrorCode.invalidInput,
          'the `loading` attribute '
          'was used on an image that was marked "priority". '
          'Setting `loading` on priority images is not allowed '
          'because these images will always be eagerly loaded. '
          'To fix this, remove the “loading” attribute from the priority image.');
    }
    if (loading != null && !const {'auto', 'eager', 'lazy'}.contains(loading)) {
      _fail(RuntimeErrorCode.invalidInput,
          'the `loading` attribute has an invalid value (`$loading`). '
          'To fix this, provide a valid value ("lazy", "eager", or "auto").');
    }
    if (decoding != null && !const {'sync', 'async', 'auto'}.contains(decoding)) {
      _fail(RuntimeErrorCode.invalidInput,
          'the `decoding` attribute has an invalid value (`$decoding`). '
          'To fix this, provide a valid value ("sync", "async", or "auto").');
    }
  }

  void _checkPlaceholder() {
    if (placeholderConfig != null && !hasPlaceholder) {
      _fail(
          RuntimeErrorCode.invalidInput,
          '`placeholderConfig` options were provided for an '
          'image that does not use the `placeholder` attribute, and will have no effect.',
          includeNgSrc: false);
    }
    final placeholder = this.placeholder;
    if (placeholder == true && _loader == noopImageLoader) {
      _fail(
          RuntimeErrorCode.missingNecessaryLoader,
          'the `placeholder` attribute is set to true but '
          'no image loader is configured (i.e. the default one is being used), '
          'which would result in the same image being used for the primary image and its placeholder. '
          'To fix this, provide a loader or remove the `placeholder` attribute from the image.');
    }
    if (placeholder is! String || !placeholder.startsWith('data:')) return;
    String message(int limit, String verb, String fix) =>
        'the `placeholder` attribute is set to a data URL which is longer '
        'than $limit characters. This is $verb, as large inline placeholders '
        'directly increase the bundle size of Angular and hurt page load performance. $fix';
    if (placeholder.length > dataUrlErrorLimit) {
      _fail(
          RuntimeErrorCode.oversizedPlaceholder,
          message(dataUrlErrorLimit, 'strongly discouraged',
              'To fix this, generate a smaller data URL placeholder.'));
    }
    if (placeholder.length > dataUrlWarnLimit) {
      _warn(
          RuntimeErrorCode.oversizedPlaceholder,
          message(dataUrlWarnLimit, 'discouraged',
              'For better loading performance, generate a smaller data URL placeholder.'));
    }
  }

  void _checkWithoutLoader() {
    for (final loader in builtInLoaders) {
      if (!loader.testUrl(ngSrc)) continue;
      consoleWarn(formatRuntimeError(
          RuntimeErrorCode.missingBuiltinLoader,
          'NgOptimizedImage: It looks like your images may be hosted on the '
          '${loader.name} CDN, but your app is not using Angular\'s '
          'built-in loader for that CDN. We recommend switching to use '
          'the built-in by calling `provide${loader.name}Loader()` '
          "in your `providers` and passing it your instance's base URL. "
          "If you don't want to use the built-in loader, define a custom "
          'loader function using IMAGE_LOADER to silence this warning.'));
      break;
    }
    if (!_isEmpty(ngSrcset)) {
      _warn(
          RuntimeErrorCode.missingNecessaryLoader,
          'the `ngSrcset` attribute is present but '
          'no image loader is configured (i.e. the default one is being used), '
          'which would result in the same image being used for all configured sizes. '
          'To fix this, provide a loader or remove the `ngSrcset` attribute from the image.');
    }
    if (loaderParams != null) {
      _warn(
          RuntimeErrorCode.missingNecessaryLoader,
          'the `loaderParams` attribute is present but '
          'no image loader is configured (i.e. the default one is being used), '
          'which means that the loaderParams data will not be consumed and will not affect the URL. '
          'To fix this, provide a custom loader or remove the `loaderParams` attribute from the image.');
    }
  }

  static const List<String> _fixedInputs = [
    'ngSrcset',
    'width',
    'height',
    'priority',
    'fill',
    'loading',
    'sizes',
    'loaderParams',
    'disableOptimizedSrcset',
  ];

  void _checkNoLateChanges(Map<String, SimpleChange> changes) {
    for (final name in _fixedInputs) {
      final change = changes[name];
      if (change == null || change.firstChange) continue;
      final reason = name == 'width' || name == 'height'
          ? 'Changing `$name` may result in different attribute value '
              'applied to the underlying image element and cause layout shifts on a page.'
          : 'Changing the `$name` would have no effect on the underlying '
              'image element, because the resource loading has already occurred.';
      _fail(
          RuntimeErrorCode.unexpectedInputChange,
          '`$name` was updated after initialization. '
          'The NgOptimizedImage directive will not react to this input change. $reason '
          'To fix this, either switch `$name` to a static value '
          'or wrap the image element in an @if that is gated on the necessary value.');
    }
  }

  void _checkRenderedHeight() {
    final size = dom.imageSize(_img);
    if (size == null || !fill || size.clientHeight != 0) return;
    _warn(
        RuntimeErrorCode.invalidInput,
        'the height of the fill-mode image is zero. '
        "This is likely because the containing element does not have the CSS 'position' "
        'property set to one of the following: "relative", "fixed", or "absolute". '
        "To fix this problem, make sure the container element has the CSS 'position' "
        'property defined and the height of the element is not zero.');
  }

  static String _round(num n) {
    if (!n.isFinite) return n.isNaN ? 'NaN' : 'Infinity';
    return n == n.roundToDouble() ? jsNumberToString(n) : n.toStringAsFixed(2);
  }

  void _checkDistortion() {
    final size = dom.imageSize(_img);
    if (size == null) return;
    final (:intrinsicWidth, :intrinsicHeight, :renderedWidth, :renderedHeight, clientHeight: _) = size;
    final renderedRatio = renderedWidth / renderedHeight;
    final isRendered = renderedWidth != 0 && renderedHeight != 0;
    final intrinsicRatio = intrinsicWidth / intrinsicHeight;
    final suppliedRatio = width! / height!;
    final intrinsic = 'Intrinsic image size: ${_number(intrinsicWidth)}w x ${_number(intrinsicHeight)}h';
    final rendered = 'Rendered image size: ${_number(renderedWidth)}w x ${_number(renderedHeight)}h';
    // The tolerance accounts for subpixel rendering.
    if ((suppliedRatio - intrinsicRatio).abs() > _aspectRatioTolerance) {
      _warn(
          RuntimeErrorCode.invalidInput,
          'the aspect ratio of the image does not match '
          'the aspect ratio indicated by the width and height attributes. '
          '\n$intrinsic (aspect-ratio: ${_round(intrinsicRatio)}). \nSupplied width and height attributes: '
          '${_number(width!)}w x ${_number(height!)}h (aspect-ratio: ${_round(suppliedRatio)}). '
          '\nTo fix this, update the width and height attributes.');
    } else if (isRendered && (intrinsicRatio - renderedRatio).abs() > _aspectRatioTolerance) {
      _warn(
          RuntimeErrorCode.invalidInput,
          'the aspect ratio of the rendered image '
          "does not match the image's intrinsic aspect ratio. "
          '\n$intrinsic (aspect-ratio: ${_round(intrinsicRatio)}). \n$rendered (aspect-ratio: '
          '${_round(renderedRatio)}). \nThis issue can occur if "width" and "height" '
          'attributes are added to an image without updating the corresponding '
          'image styling. To fix this, adjust image styling. In most cases, '
          'adding "height: auto" or "width: auto" to the image styling will fix '
          'this issue.');
    } else if (_isEmpty(ngSrcset) && isRendered) {
      final recommendedWidth = recommendedSrcsetDensityCap * renderedWidth;
      final recommendedHeight = recommendedSrcsetDensityCap * renderedHeight;
      if (intrinsicWidth - recommendedWidth < _oversizedImageTolerance &&
          intrinsicHeight - recommendedHeight < _oversizedImageTolerance) {
        return;
      }
      _warn(
          RuntimeErrorCode.oversizedImage,
          'the intrinsic image is significantly larger than necessary. '
          '\n$rendered. \n$intrinsic. '
          '\nRecommended intrinsic image size: ${_number(recommendedWidth)}w x ${_number(recommendedHeight)}h. '
          '\nNote: Recommended intrinsic image size is calculated assuming a maximum DPR of '
          '$recommendedSrcsetDensityCap. To improve loading time, resize the image '
          'or consider using the "ngSrcset" and "sizes" attributes.');
    }
  }

  static Future<void> _checkPriorityCount(ApplicationRef app) async {
    if (_imagesWithPriority++ > 0) return;
    await app.whenStable();
    if (_imagesWithPriority <= _priorityCountThreshold) return;
    consoleWarn(formatRuntimeError(
        RuntimeErrorCode.tooManyPriorityAttributes,
        'NgOptimizedImage: The "priority" attribute is set to true more than $_priorityCountThreshold times '
        '($_imagesWithPriority times). '
        'Marking too many images as "high" priority can hurt your application\'s LCP (https://web.dev/lcp). '
        '"Priority" should only be set on the image expected to be the page\'s LCP element.'));
  }

  void _checkPlaceholderDimensions() {
    final size = dom.imageSize(_img);
    if (size == null) return;
    if (!(size.renderedWidth > _placeholderDimensionLimit) && !(size.renderedHeight > _placeholderDimensionLimit)) {
      return;
    }
    _warn(
        RuntimeErrorCode.placeholderDimensionLimitExceeded,
        'it uses a placeholder image, but at least one '
        'of the dimensions attribute (height or width) exceeds the limit of ${_placeholderDimensionLimit}px. '
        'To fix this, use a smaller image as a placeholder.');
  }
}
