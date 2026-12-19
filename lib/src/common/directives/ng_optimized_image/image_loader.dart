// Port of angular/packages/common/src/directives/ng_optimized_image/
// image_loaders/.
import '../../../core/di/injector.dart';
import '../../../core/view/view.dart' show ngDevModeEnabled;
import '../../../service_worker/js_json.dart' show jsNumberToString;
import '../../errors.dart';
import '../../util/console.dart';
import 'url.dart';

/// What an [ImageLoader] makes the URL of an image of.
class ImageLoaderConfig {
  ImageLoaderConfig({required this.src, this.width, this.height, this.isPlaceholder = false, this.loaderParams});

  /// The file name of the image.
  String src;

  /// The width of the requested image (in a `srcset`).
  num? width;

  /// The height of the requested image (in a `srcset`).
  num? height;

  /// Whether the image is a small placeholder.
  bool isPlaceholder;

  /// Parameters given by the user.
  Map<String, Object?>? loaderParams;
}

/// Gives the URL of an image.
typedef ImageLoader = String Function(ImageLoaderConfig config);

/// The default loader: the `src` as it is.
String noopImageLoader(ImageLoaderConfig config) => config.src;

ImageLoader _noop() => noopImageLoader;

/// The loader of `NgOptimizedImage`.
// ignore: constant_identifier_names
const InjectionToken<ImageLoader> IMAGE_LOADER = InjectionToken<ImageLoader>('ImageLoader', factory: _noop);

/// A built-in loader whose CDN can be recognized in URLs.
class ImageLoaderInfo {
  const ImageLoaderInfo(this.name, this.pattern);
  final String name;
  final String pattern;
  bool testUrl(String url) => RegExp(pattern).hasMatch(url);
}

const List<ImageLoaderInfo> builtInLoaders = [
  ImageLoaderInfo('Imgix', r'https?://[^/]+\.imgix\.net/.+'),
  ImageLoaderInfo('ImageKit', r'https?://[^/]+\.imagekit\.io/.+'),
  ImageLoaderInfo('Cloudinary', r'https?://[^/]+\.cloudinary\.com/.+'),
  ImageLoaderInfo('Netlify', r'https?://[^/]+\.netlify\.app/.+'),
];

/// The quality of placeholders.
const String _placeholderQuality = '20';

String _number(num n) => jsNumberToString(n);

bool _isSet(num? n) => n != null && n != 0 && !n.isNaN;

List<Object> _loaderProviders(
    String path, List<String> exampleUrls, String Function(String path, ImageLoaderConfig config) buildUrl) {
  if (!isValidPath(path)) {
    throw RuntimeError(
        RuntimeErrorCode.invalidLoaderArguments,
        ngDevModeEnabled
            ? 'Image loader has detected an invalid path (`$path`). '
                'To fix this, supply a path using one of the following formats: ${exampleUrls.join(' or ')}'
            : null);
  }
  final base = normalizePath(path);
  String loader(ImageLoaderConfig config) {
    if (isAbsoluteUrl(config.src)) {
      throw RuntimeError(
          RuntimeErrorCode.invalidLoaderArguments,
          ngDevModeEnabled
              ? 'Image loader has detected a `<img>` tag with an invalid `ngSrc` attribute: ${config.src}. '
                  'This image loader expects `ngSrc` to be a relative URL - '
                  'however the provided value is an absolute URL. '
                  'To fix this, provide `ngSrc` as a path relative to the base URL '
                  'configured for this loader (`$base`).'
              : null);
    }
    return buildUrl(
        base,
        ImageLoaderConfig(
          src: normalizeSrc(config.src),
          width: config.width,
          height: config.height,
          isPlaceholder: config.isPlaceholder,
          loaderParams: config.loaderParams,
        ));
  }

  return [ValueProvider(IMAGE_LOADER, loader)];
}

/// The `transform` parameter of [config]: a string, or a map whose entries
/// are joined with [separator].
String? _transform(ImageLoaderConfig config, String separator) => switch (config.loaderParams?['transform']) {
      null || '' => null,
      final Map<Object?, Object?> m => m.entries.map((e) => '${e.key}$separator${e.value}').join(','),
      final other => '$other',
    };

/// Cloudflare Images: `https://<ZONE>/cdn-cgi/image/<OPTIONS>/<SOURCE-IMAGE>`.
List<Object> provideCloudflareLoader(String path) =>
    _loaderProviders(path, const ['https://<ZONE>/cdn-cgi/image/<OPTIONS>/<SOURCE-IMAGE>'], _cloudflareUrl);

String _cloudflareUrl(String path, ImageLoaderConfig config) {
  final transform = _transform(config, '=');
  final params = [
    'format=auto',
    if (_isSet(config.width)) 'width=${_number(config.width!)}',
    if (_isSet(config.height)) 'height=${_number(config.height!)}',
    if (config.isPlaceholder) 'quality=$_placeholderQuality',
    if (transform != null) transform,
  ];
  return '$path/cdn-cgi/image/${params.join(',')}/${config.src}';
}

/// Cloudinary: `https://res.cloudinary.com/mysite`.
List<Object> provideCloudinaryLoader(String path) => _loaderProviders(
    path,
    const ['https://res.cloudinary.com/mysite', 'https://mysite.cloudinary.com', 'https://subdomain.mysite.com'],
    _cloudinaryUrl);

String _cloudinaryUrl(String path, ImageLoaderConfig config) {
  final rounded = config.loaderParams?['rounded'];
  final transform = _transform(config, '_');
  final params = [
    'f_auto',
    config.isPlaceholder ? 'q_auto:low' : 'q_auto',
    if (_isSet(config.width)) 'w_${_number(config.width!)}',
    if (_isSet(config.height)) 'h_${_number(config.height!)}',
    if (rounded != null && rounded != false) 'r_max',
    if (transform != null) transform,
  ];
  return '$path/image/upload/${params.join(',')}/${config.src}';
}

/// ImageKit: `https://ik.imagekit.io/mysite`.
List<Object> provideImageKitLoader(String path) => _loaderProviders(
    path, const ['https://ik.imagekit.io/mysite', 'https://subdomain.mysite.com'], _imageKitUrl);

String _imageKitUrl(String path, ImageLoaderConfig config) {
  final transform = _transform(config, '-');
  final params = [
    if (_isSet(config.width)) 'w-${_number(config.width!)}',
    if (_isSet(config.height)) 'h-${_number(config.height!)}',
    if (config.isPlaceholder) 'q-$_placeholderQuality',
    if (transform != null) transform,
  ];
  return Uri.parse([path, if (params.isNotEmpty) 'tr:${params.join(',')}', config.src].join('/')).toString();
}

/// Imgix: `https://somepath.imgix.net/`.
List<Object> provideImgixLoader(String path) =>
    _loaderProviders(path, const ['https://somepath.imgix.net/'], _imgixUrl);

String _imgixUrl(String path, ImageLoaderConfig config) {
  final transform = _transform(config, '=');
  final params = [
    'auto=format',
    if (_isSet(config.width)) 'w=${_number(config.width!)}',
    if (_isSet(config.height)) 'h=${_number(config.height!)}',
    if (config.isPlaceholder) 'q=$_placeholderQuality',
    if (transform != null) ...transform.split(','),
  ];
  return Uri.parse('$path/${config.src}').replace(query: params.join('&')).toString();
}

/// Netlify Image CDN. [path] is the URL of the site, by default the current
/// one.
List<Object> provideNetlifyLoader([String? path]) {
  if (path != null && path.isNotEmpty && !isValidPath(path)) {
    throw RuntimeError(
        RuntimeErrorCode.invalidLoaderArguments,
        ngDevModeEnabled
            ? 'Image loader has detected an invalid path (`$path`). '
                'To fix this, supply either the full URL to the Netlify site, or leave it empty to use the current site.'
            : null);
  }
  final origin = path == null || path.isEmpty ? '' : Uri.parse(path).origin;
  String loader(ImageLoaderConfig config) => _netlifyUrl(config, origin);
  return [ValueProvider(IMAGE_LOADER, loader)];
}

const Map<String, String> _netlifyParams = {
  'height': 'h',
  'fit': 'fit',
  'quality': 'q',
  'q': 'q',
  'position': 'position',
};

String _netlifyUrl(ImageLoaderConfig config, String origin) {
  if (!isAbsoluteUrl(config.src) && !config.src.startsWith('/')) config.src = '/${config.src}';
  final loaderParams = config.loaderParams ?? const {};
  final quality = loaderParams['quality'] ?? loaderParams['q'];
  final params = {
    'url': config.src,
    if (_isSet(config.width)) 'w': _number(config.width!),
    if (_isSet(config.height)) 'h': _number(config.height!),
    // A quality given by the user is always used.
    if (config.isPlaceholder && (quality == null || quality == '' || quality == 0)) 'q': _placeholderQuality,
  };
  loaderParams.forEach((name, value) {
    final param = _netlifyParams[name];
    if (param != null) {
      params[param] = value is num ? _number(value) : '$value';
    } else if (ngDevModeEnabled) {
      consoleWarn(formatRuntimeError(RuntimeErrorCode.invalidLoaderArguments,
          'The Netlify image loader has detected an `<img>` tag with the unsupported attribute "`$name`".'));
    }
  });
  return '$origin/.netlify/images?'
      '${params.entries.map((e) => '${_formEncode(e.key)}=${_formEncode(e.value)}').join('&')}';
}

/// The encoding of `URLSearchParams`.
String _formEncode(String value) => Uri.encodeQueryComponent(value)
    .replaceAllMapped(RegExp("[!~'()]"), (m) => '%${m[0]!.codeUnitAt(0).toRadixString(16).toUpperCase()}');
