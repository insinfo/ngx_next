// Port of angular/packages/common/test/image_loaders/image_loader_spec.ts.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/directives/ng_optimized_image/url.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:test/test.dart';

ImageLoader _loaderOf(List<Object> providers) => Injector.create(providers: providers).get<ImageLoader>(IMAGE_LOADER);

Matcher _error(String message) => throwsA(isA<RuntimeError>().having((e) => '$e', 'message', message));

Matcher _absoluteUrl(String src, String path) =>
    _error('NG02959: Image loader has detected a `<img>` tag with an invalid `ngSrc` attribute: $src. '
        'This image loader expects `ngSrc` to be a relative URL - however the provided value is an absolute URL. '
        'To fix this, provide `ngSrc` as a path relative to the base URL configured for this loader (`$path`).');

Matcher _invalidPath(String path, String formats) =>
    _error('NG02959: Image loader has detected an invalid path (`$path`). '
        'To fix this, supply a path using one of the following formats: $formats');

typedef _Case = ({num? width, bool placeholder, Map<String, Object?>? params, String url});

_Case _c(String url, {num? width, bool placeholder = false, Map<String, Object?>? params}) =>
    (width: width, placeholder: placeholder, params: params, url: url);

void main() {
  void loader(String name, String path, List<Object> Function(String path) provide, String formats, List<_Case> cases) {
    group('$name loader', () {
      test('builds URLs', () {
        // With and without the slashes between the path and the image.
        for (final (p, src) in [(path, 'img.png'), ('$path/', 'img.png'), (path, '/img.png')]) {
          final load = _loaderOf(provide(p));
          for (final c in cases) {
            expect(
                load(ImageLoaderConfig(
                    src: src, width: c.width, isPlaceholder: c.placeholder, loaderParams: c.params)),
                c.url);
          }
        }
      });

      test('reports absolute image URLs and invalid paths', () {
        const src = 'https://angular.dev/img.png';
        expect(() => _loaderOf(provide(path))(ImageLoaderConfig(src: src)), _absoluteUrl(src, path));
        expect(() => provide('my-account'), _invalidPath('my-account', formats));
      });
    });
  }

  const imgix = 'https://somesite.imgix.net';
  loader('Imgix', imgix, provideImgixLoader, 'https://somepath.imgix.net/', [
    _c('$imgix/img.png?auto=format'),
    _c('$imgix/img.png?auto=format&w=100', width: 100),
    _c('$imgix/img.png?auto=format&q=20', placeholder: true),
    _c('$imgix/img.png?auto=format&bri=50&con=20', params: {'transform': 'bri=50,con=20'}),
    _c('$imgix/img.png?auto=format&w=500&q=20&bri=10&flip=hv',
        width: 500, placeholder: true, params: {'transform': {'bri': '10', 'flip': 'hv'}}),
  ]);

  const cloudinary = 'https://res.cloudinary.com/mysite';
  loader('Cloudinary', cloudinary, provideCloudinaryLoader,
      'https://res.cloudinary.com/mysite or https://mysite.cloudinary.com or https://subdomain.mysite.com', [
    _c('$cloudinary/image/upload/f_auto,q_auto/img.png'),
    _c('$cloudinary/image/upload/f_auto,q_auto:low/img.png', placeholder: true),
    _c('$cloudinary/image/upload/f_auto,q_auto,r_max/img.png', params: {'rounded': true}),
    _c('$cloudinary/image/upload/f_auto,q_auto,e_grayscale,r_10,f_webp/img.png',
        params: {'transform': {'e': 'grayscale', 'r': 10, 'f': 'webp'}}),
    _c('$cloudinary/image/upload/f_auto,q_auto,r_max,e_blur:300/img.png',
        params: {'rounded': true, 'transform': 'e_blur:300'}),
    _c('$cloudinary/image/upload/f_auto,q_auto,w_500,q_80,e_sharpen/img.png',
        width: 500, params: {'transform': {'q': 80, 'e': 'sharpen'}}),
  ]);

  const imageKit = 'https://ik.imageengine.io/imagetest';
  loader('ImageKit', imageKit, provideImageKitLoader, 'https://ik.imagekit.io/mysite or https://subdomain.mysite.com', [
    _c('$imageKit/img.png'),
    _c('$imageKit/tr:w-100/img.png', width: 100),
    _c('$imageKit/tr:w-30,q-20/img.png', width: 30, placeholder: true),
    _c('$imageKit/tr:r-max,fo-auto/img.png', params: {'transform': 'r-max,fo-auto'}),
    _c('$imageKit/tr:w-500,q-20,e-grayscale/img.png',
        width: 500, placeholder: true, params: {'transform': {'e': 'grayscale'}}),
  ]);

  const cloudflare = 'https://mysite.com';
  loader('Cloudflare', cloudflare, provideCloudflareLoader, 'https://<ZONE>/cdn-cgi/image/<OPTIONS>/<SOURCE-IMAGE>', [
    _c('$cloudflare/cdn-cgi/image/format=auto/img.png'),
    _c('$cloudflare/cdn-cgi/image/format=auto,width=100/img.png', width: 100),
    _c('$cloudflare/cdn-cgi/image/format=auto,quality=20/img.png', placeholder: true),
    _c('$cloudflare/cdn-cgi/image/format=auto,fit=cover,gravity=auto,height=300/img.png',
        params: {'transform': {'fit': 'cover', 'gravity': 'auto', 'height': 300}}),
  ]);

  group('Netlify loader', () {
    String load(String? path, ImageLoaderConfig config) => _loaderOf(provideNetlifyLoader(path))(config);

    test('builds URLs', () {
      expect(load('https://mysite.com', ImageLoaderConfig(src: 'img.png')),
          'https://mysite.com/.netlify/images?url=%2Fimg.png');
      expect(load('https://mysite.com/', ImageLoaderConfig(src: '/img.png', width: 100)),
          'https://mysite.com/.netlify/images?url=%2Fimg.png&w=100');
      expect(load(null, ImageLoaderConfig(src: 'img.png')), '/.netlify/images?url=%2Fimg.png');
      expect(load('https://mysite.com', ImageLoaderConfig(src: 'https://angular.dev/a b.png')),
          'https://mysite.com/.netlify/images?url=https%3A%2F%2Fangular.dev%2Fa+b.png');
    });

    test('has a low quality for placeholders without another one', () {
      expect(load('https://mysite.com', ImageLoaderConfig(src: 'img.png', isPlaceholder: true)),
          'https://mysite.com/.netlify/images?url=%2Fimg.png&q=20');
      expect(
          load('https://mysite.com', ImageLoaderConfig(src: 'img.png', isPlaceholder: true, loaderParams: {'quality': 50})),
          'https://mysite.com/.netlify/images?url=%2Fimg.png&q=50');
    });

    test('warns about unknown parameters', () {
      final messages = <String>[];
      final sink = consoleSink;
      consoleSink = (_, message) => messages.add(message);
      addTearDown(() => consoleSink = sink);
      expect(
          load('https://mysite.com',
              ImageLoaderConfig(src: 'img.png', loaderParams: {'height': 10, 'fit': 'cover', 'unknown': 1})),
          'https://mysite.com/.netlify/images?url=%2Fimg.png&h=10&fit=cover');
      expect(messages, [
        'NG02959: The Netlify image loader has detected an `<img>` tag with the unsupported attribute "`unknown`".'
      ]);
    });

    test('reports invalid paths', () => expect(() => provideNetlifyLoader('mysite'), throwsA(isA<RuntimeError>())));
  });

  test('isValidPath', () {
    expect(isValidPath('https://cdn.imageprovider.com/image-test'), isTrue);
    expect(isValidPath('https://imageprovider.com'), isTrue);
    for (final path in ['', 'myaccount', 'myaccount.imageprovider.com', 'somepa\th.imageprovider.com? few']) {
      expect(isValidPath(path), isFalse, reason: path);
    }
  });

  test('escapeCssUrl', () {
    expect(escapeCssUrl('http://x.com/i\nm\rg\f.j\x00pg'), 'http://x.com/img.jpg');
    expect(escapeCssUrl('http://x.com/img".jpg'), r'http://x.com/img\".jpg');
    expect(escapeCssUrl(r'a\b'), r'a\\b');
  });
}
