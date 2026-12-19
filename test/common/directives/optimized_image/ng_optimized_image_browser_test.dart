// The specs of ng_optimized_image_spec.ts about loaded images and the page
// (see ng_optimized_image_test.dart for the others).
@TestOn('browser')
library;

import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/directives/ng_optimized_image/image_services.dart';
import 'package:ngx_next/src/common/directives/ng_optimized_image/ng_optimized_image.ngx.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

/// An SVG image of [width] x [height], served from a blob: data URLs are not
/// supported by the directive, but the loader can give one.
String _svg(int width, int height) => 'data:image/svg+xml,${Uri.encodeComponent('<svg xmlns="http://www.w3.org/2000/svg" '
    'width="$width" height="$height"><rect width="100%" height="100%"/></svg>')}';

void main() {
  registerTestBedHooks(setUp, tearDown);

  final warnings = <String>[];
  setUp(() {
    warnings.clear();
    resetImagePriorityCount();
    final sink = consoleSink;
    consoleSink = (_, message) => warnings.add(message);
    addTearDown(() => consoleSink = sink);
  });

  void configure(String Function(ImageLoaderConfig config) loader, [List<Object> providers = const []]) =>
      TestBed.configureTestingModule(
          providers: [ValueProvider(IMAGE_LOADER, loader), ...providers]);

  DirectiveFixture<NgOptimizedImage> create(Map<String, Object?> inputs) =>
      TestBed.createDirective(NgOptimizedImageNgDef, bindings: [
        for (final MapEntry(:key, :value) in {'ngSrc': 'img.png', ...inputs}.entries) inputBinding(key, () => value),
      ])
        ..detectChanges();

  /// Waits for the image to load (or fail), then for its listeners.
  Future<web.HTMLImageElement> loaded(DirectiveFixture<NgOptimizedImage> fixture) async {
    final img = fixture.nativeElement as web.HTMLImageElement;
    for (var i = 0; i < 200 && !img.complete; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return img;
  }

  const eager = {'loading': 'eager', 'disableOptimizedSrcset': true};

  test('warns when the size is not the one of the image', () async {
    configure((_) => _svg(200, 100));
    await loaded(create({...eager, 'width': 100, 'height': 100}));
    expect(warnings.single, startsWith('NG02952:'));
    expect(warnings.single, contains('does not match the aspect ratio indicated by the width and height attributes'));
    expect(warnings.single, contains('Intrinsic image size: 200w x 100h (aspect-ratio: 2).'));
  });

  test('warns when the image is distorted', () async {
    configure((_) => _svg(200, 100));
    final fixture = create({...eager, 'width': 200, 'height': 100});
    (fixture.nativeElement as web.HTMLImageElement).style.width = '50px';
    await loaded(fixture);
    expect(warnings.single, contains("the rendered image does not match the image's intrinsic aspect ratio"));
    expect(warnings.single, contains('Rendered image size: 50w x 100h (aspect-ratio: 0.50).'));
  });

  test('warns when the image is too large', () async {
    configure((_) => _svg(3000, 3000));
    await loaded(create({...eager, 'width': 10, 'height': 10}));
    expect(warnings.single, startsWith('NG02960:'));
    expect(warnings.single, contains('Recommended intrinsic image size: 20w x 20h.'));
  });

  test('does not warn about a correct image', () async {
    configure((_) => _svg(200, 100));
    await loaded(create({...eager, 'width': 200, 'height': 100}));
    expect(warnings, isEmpty);
  });

  test('warns when an image filling its container has no height', () async {
    configure((_) => _svg(200, 100));
    final fixture = create({...eager, 'fill': true});
    (fixture.nativeElement as web.HTMLImageElement).style.display = 'none';
    await loaded(fixture);
    expect(warnings.single, contains('the height of the fill-mode image is zero'));
  });

  test('removes the placeholder once loaded, or when it fails', () async {
    for (final src in [_svg(200, 100), 'data:image/png,invalid']) {
      configure((_) => src);
      final fixture = create({...eager, 'width': 200, 'height': 100, 'placeholder': 'data:,'});
      final img = fixture.nativeElement as web.HTMLImageElement;
      expect(img.style.backgroundImage, isNotEmpty);
      await loaded(fixture);
      fixture.detectChanges();
      expect(img.style.backgroundImage, isEmpty);
      TestBed.resetTestingModule();
    }
  });

  group('preconnect links', () {
    String loader(ImageLoaderConfig config) => 'https://angular.dev/${config.src}';
    const priority = {'width': 10, 'height': 10, 'priority': true};

    void addLink(String href) {
      final link = web.document.createElement('link') as web.HTMLLinkElement
        ..rel = 'preconnect'
        ..href = href;
      web.document.head!.appendChild(link);
      addTearDown(() => link.remove());
    }

    test('are missing', () {
      configure(loader);
      create(priority);
      create({...priority, 'ngSrc': 'b.png'});
      // Once for an origin.
      expect(warnings.single, startsWith('NG02956:'));
      expect(warnings.single, contains('<link rel="preconnect" href="https://angular.dev">'));
    });

    test('are found', () {
      addLink('https://angular.dev');
      configure(loader);
      create(priority);
      expect(warnings, isEmpty);
    });

    test('are not needed without priority', () {
      configure(loader);
      create({'width': 10, 'height': 10});
      expect(warnings, isEmpty);
    });

    test('are not checked for the excluded origins', () {
      for (final Object value in [
        'https://angular.dev',
        'angular.dev',
        [
          ['https://a.com', 'https://angular.dev']
        ],
      ]) {
        configure(loader, [ValueProvider(PRECONNECT_CHECK_BLOCKLIST, value)]);
        create(priority);
        expect(warnings, isEmpty);
        TestBed.resetTestingModule();
      }
    });

    test('warn about the number of images with priority', () async {
      configure((config) => 'http://localhost/${config.src}');
      for (var i = 0; i < 11; i++) {
        create({...priority, 'ngSrc': '$i.png'});
      }
      await TestBed.inject<ApplicationRef>(ApplicationRef).whenStable();
      await Future<void>.delayed(Duration.zero);
      expect(warnings.single, startsWith('NG02966:'));
      expect(warnings.single, contains('(11 times)'));
    });
  });

  test('is not preloaded in the browser', () {
    configure((config) => 'http://localhost/${config.src}');
    create({'width': 10, 'height': 10, 'priority': true});
    expect(TestBed.inject<Set<String>>(PRELOADED_IMAGES), isEmpty);
  });
}
