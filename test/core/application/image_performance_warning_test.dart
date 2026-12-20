// Tests of the image performance warnings (Angular tests them end to end, in
// integration/image-directive).
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/image_performance_warning.dart';
import 'package:test/test.dart';

PageImage image(String src, {bool lazy = false, bool usesDirective = false, (num, num)? rendered, num intrinsic = 2000}) =>
    (
      src: src,
      lazy: lazy,
      usesDirective: usesDirective,
      size: rendered == null
          ? null
          : (width: rendered.$1, height: rendered.$2, intrinsicWidth: intrinsic, intrinsicHeight: intrinsic),
    );

void main() {
  const config = ImageConfig();

  test('warns about images much larger than rendered', () {
    final images = [
      image('a.png', rendered: (800, 1500)),
      image('b.png', rendered: (801, 801)),
      image('c.SVG', rendered: (10, 10)),
      image('directive.png', rendered: (10, 10), usesDirective: true),
      image('cover.png'),
    ];
    expect(imagePerformanceWarnings(images, config), [
      allOf(startsWith('NG0913: An image with src a.png has intrinsic file dimensions much larger than its rendered size.'),
          endsWith('https://angular.dev/errors/NG0913')),
    ]);
    expect(imagePerformanceWarnings(images, config, devicePixelRatio: 2), isEmpty);
    expect(imagePerformanceWarnings(images, const ImageConfig(disableImageSizeWarning: true)), isEmpty);
  });

  test('warns about a lazy-loaded Largest Contentful Paint image', () {
    List<String> check(List<PageImage> images, [ImageConfig options = config]) =>
        imagePerformanceWarnings(images, options, lcpImageUrl: 'lcp.png');
    final lazy = image('lcp.png', lazy: true);
    expect(check([lazy]), [contains('An image with src lcp.png is the Largest Contentful Paint (LCP) element')]);
    expect(check([image('lcp.png')]), isEmpty);
    expect(check([image('other.png', lazy: true)]), isEmpty);
    // One of the images with the URL is not lazy, or it has its own warning.
    expect(check([lazy, image('lcp.png')]), isEmpty);
    expect(check([image('lcp.png', lazy: true, usesDirective: true)]), isEmpty);
    expect(check([lazy], const ImageConfig(disableImageLazyLoadWarning: true)), isEmpty);
    expect(imagePerformanceWarnings([lazy], config), isEmpty);
  });
}
