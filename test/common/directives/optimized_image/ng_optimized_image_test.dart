// Port of angular/packages/common/test/directives/
// ng_optimized_image_spec.ts, on the server renderer. The specs of loaded
// images are in ng_optimized_image_browser_test.dart.
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/common/directives/ng_optimized_image/image_services.dart';
import 'package:ngx_next/src/common/directives/ng_optimized_image/ng_optimized_image.ngx.dart';
import 'package:ngx_next/src/common/util/console.dart';
import 'package:ngx_next/src/platform/server/dom.dart' show SDocument, SElement;
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'components.ngx.dart';

const _base = 'https://angular.dev';

String _loader(ImageLoaderConfig c) => c.src.startsWith('http') ? c.src : '$_base/${c.src}';

/// Shows what the loader is asked for.
String _paramsLoader(ImageLoaderConfig c) {
  final params = [
    if (c.width != null) 'w=${c.width}',
    if (c.height != null) 'h=${c.height}',
    if (c.isPlaceholder) 'ph=true',
    if (c.loaderParams != null) 'p=${c.loaderParams}',
  ];
  return '$_base/${c.src}${params.isEmpty ? '' : '?${params.join('&')}'}';
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  final warnings = <String>[];
  setUp(() {
    warnings.clear();
    final sink = consoleSink;
    consoleSink = (_, message) => warnings.add(message);
    addTearDown(() => consoleSink = sink);
  });

  void configure({ImageLoader? loader = _loader, ImageConfig? config, List<Object> providers = const []}) =>
      TestBed.configureTestingModule(providers: [
        if (loader != null) ValueProvider(IMAGE_LOADER, loader),
        if (config != null) ValueProvider(IMAGE_CONFIG, config),
        ...providers,
      ]);

  DirectiveFixture<NgOptimizedImage> create(Map<String, Object? Function()> inputs) =>
      TestBed.createDirective(NgOptimizedImageNgDef,
          bindings: [for (final MapEntry(:key, :value) in inputs.entries) inputBinding(key, value)]);

  /// The image with [inputs], with a size unless it has one of those.
  SElement image(Map<String, Object?> inputs) {
    final sized = inputs.containsKey('fill') || inputs.containsKey('width') || inputs.containsKey('height');
    final fixture = create({
      for (final MapEntry(:key, :value) in {
        'ngSrc': 'path/img.png',
        if (!sized) ...{'width': '150', 'height': '50'},
        ...inputs,
      }.entries)
        key: () => value,
    })
      ..detectChanges();
    return fixture.nativeElement as SElement;
  }

  Matcher throwsCode(int code, [String text = '']) =>
      throwsA(isA<RuntimeError>().having((e) => e.code, 'code', code).having((e) => '$e', 'message', contains(text)));

  group('attributes', () {
    test('of an image', () {
      configure();
      final img = image({});
      expect({
        for (final a in ['width', 'height', 'loading', 'fetchpriority', 'decoding', 'ng-img', 'src', 'srcset', 'sizes'])
          a: img.getAttribute(a),
      }, {
        'width': '150',
        'height': '50',
        'loading': 'lazy',
        'fetchpriority': 'auto',
        'decoding': 'auto',
        'ng-img': 'true',
        'src': '$_base/path/img.png',
        'srcset': '$_base/path/img.png 1x, $_base/path/img.png 2x',
        'sizes': null,
      });
    });

    test('of an image with priority', () {
      configure();
      final img = image({'priority': ''});
      expect([for (final a in ['loading', 'fetchpriority', 'decoding']) img.getAttribute(a)], ['eager', 'high', 'sync']);
    });

    test('can be given', () {
      configure();
      final img = image({'loading': 'eager', 'decoding': 'async'});
      expect([for (final a in ['loading', 'fetchpriority', 'decoding']) img.getAttribute(a)], ['eager', 'auto', 'async']);
    });

    test('which start the loading are set last', () {
      configure();
      final names = image({'priority': true}).attributes.keys.toList();
      expect(names.indexOf('src'), greaterThan(names.indexOf('loading')));
      expect(names.indexOf('src'), greaterThan(names.indexOf('fetchpriority')));
    });
  });

  group('errors', () {
    setUp(configure);

    final cases = <String, (Map<String, Object?>, int, String)>{
      'src and ngSrc': ({'src': 'a.png'}, 2950, 'both `src` and `ngSrc` have been set'),
      'srcset and ngSrcset': ({'ngSrcset': '1x', 'srcset': 'a 1x'}, 2951, 'both `srcset` and `ngSrcset` have been set'),
      'base64': (
        {'ngSrc': 'data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDovL3d3dy53My5vcmcvMjAw'},
        2952,
        'The NgOptimizedImage directive has detected that `ngSrc` is a Base64-encoded string '
            '(data:image/svg+xml;base64,PHN2ZyB4bWxucz0iaHR0cDov...)'
      ),
      'blob': ({'ngSrc': 'blob:a'}, 2952, 'was set to a blob URL (blob:a)'),
      'empty ngSrc': ({'ngSrc': ' '}, 2952, '`ngSrc` has an invalid value (` `)'),
      'no width': ({'height': 1}, 2954, 'attributes are missing: "width".'),
      'no height': ({'width': 1}, 2954, 'attributes are missing: "height".'),
      'zero width': ({'width': '0', 'height': 1}, 2952, '`width` has an invalid value'),
      'invalid width': ({'width': '10px', 'height': 1}, 2952, '`width` has an invalid value'),
      'invalid height': ({'width': 1, 'height': 'a'}, 2952, '`height` has an invalid value'),
      'fill with a size': ({'fill': true, 'width': 1}, 2952, 'present along with the `fill` attribute'),
      'loading with priority': ({'loading': 'lazy', 'priority': true}, 2952, 'marked "priority"'),
      'invalid loading': ({'loading': 'fast'}, 2952, 'the `loading` attribute has an invalid value (`fast`)'),
      'invalid decoding': ({'decoding': 'fast'}, 2952, 'the `decoding` attribute has an invalid value (`fast`)'),
      'sizes in pixels': ({'sizes': '(min-width: 1px) 100px'}, 2952, '`sizes` was set to a string including pixel'),
      'placeholderConfig': (
        {'placeholderConfig': const ImagePlaceholderConfig()},
        2952,
        '`placeholderConfig` options were provided'
      ),
      'data URL too long': ({'placeholder': 'data:${'a' * 10000}'}, 2965, 'longer than 10000 characters'),
      'high density': ({'ngSrcset': '1x, 4x'}, 2952, 'contains an unsupported image density:`1x, 4x`'),
      for (final srcset in [
        '', '100w 200w', '1x 2x', '1.2.3x', 'img.png 100w', 'img.png 1x', 'a100w', '-1x', 'junk, 1x', '1x, junk', //
        '100w, 1x', '1x, 100w'
      ])
        'ngSrcset "$srcset"': ({'ngSrcset': srcset}, 2952, '`ngSrcset` has an invalid value (`$srcset`)'),
    };
    cases.forEach((name, c) {
      test(name, () => expect(() => image(c.$1), throwsCode(c.$2, c.$3)));
    });

    test('changed inputs', () {
      for (final (name, value, changed) in [
        ('width', 10, 11),
        ('loading', 'lazy', 'eager'),
        ('priority', false, true),
        ('sizes', '10vw', '20vw'),
      ]) {
        Object? current = value;
        final fixture = create({
          'ngSrc': () => 'img.png',
          'width': () => 1,
          'height': () => 1,
          name: () => current,
        })
          ..detectChanges();
        current = changed;
        expect(fixture.detectChanges, throwsCode(2953, '`$name` was updated after initialization'));
      }
    });
  });

  test('the image can change', () {
    configure(loader: _paramsLoader);
    var src = 'a.png';
    final fixture = create({'ngSrc': () => src, 'width': () => 10, 'height': () => 10})..detectChanges();
    src = 'b.png';
    fixture.detectChanges();
    final img = fixture.nativeElement as SElement;
    expect(img.getAttribute('src'), '$_base/b.png');
    expect(img.getAttribute('srcset'), '$_base/b.png?w=10&h=10 1x, $_base/b.png?w=20&h=20 2x');
  });

  test('accepts a trusted URL', () {
    configure();
    final url = TestBed.inject<DomSanitizer>(DomSanitizer).bypassSecurityTrustUrl('$_base/safe.png');
    expect(image({'ngSrc': url}).getAttribute('src'), '$_base/safe.png');
  });

  group('fill mode', () {
    setUp(configure);

    test('has styles and sizes', () {
      final img = image({'fill': ''});
      expect(img.getAttribute('style')!.replaceAll(' ', ''),
          allOf(contains('position:absolute'), contains('width:100%'), contains('height:100%'), contains('inset:0')));
      expect(img.getAttribute('sizes'), 'auto, 100vw');
      expect(img.getAttribute('width'), isNull);
      expect(image({'fill': true, 'priority': true}).getAttribute('sizes'), '100vw');
      expect(image({'fill': true, 'sizes': '50vw', 'loading': 'eager'}).getAttribute('sizes'), '50vw');
      expect(image({'fill': true, 'sizes': '50vw'}).getAttribute('sizes'), 'auto, 50vw');
    });

    test('has no styles otherwise', () => expect(image({}).getAttribute('style') ?? '', ''));

    test('keeps the styles of the element', () {
      final fixture = TestBed.createComponent(StaticImagesNgDef)..detectChanges();
      final img = (fixture.nativeElement as SElement).querySelector('img')!;
      expect(img.getAttribute('style')!.replaceAll(' ', ''), startsWith('border-radius:5px;position:absolute'));
    });
  });

  group('placeholder', () {
    setUp(() => configure(loader: _paramsLoader, config: const ImageConfig(placeholderResolution: 40)));
    String style(Map<String, Object?> inputs) => image(inputs).getAttribute('style') ?? '';

    test('has styles', () {
      for (final value in [true, '', 'true']) {
        expect(
            style({'placeholder': value}),
            allOf(
              contains('background-size: cover'),
              contains('background-position: 50% 50%'),
              contains('background-repeat: no-repeat'),
              contains('$_base/path/img.png?w=40&h=13&ph=true'),
              contains('blur(15px)'),
            ));
      }
      expect(style({'placeholder': 'assets/ph.png'}), contains('assets/ph.png'));
      expect(style({'placeholder': 'false'}), '');
      expect(style({'placeholder': true, 'placeholderConfig': const ImagePlaceholderConfig(blur: false)}),
          isNot(contains('blur')));
    });

    test('is escaped', () {
      final fixture = create({
        'ngSrc': () => 'img.png',
        'width': () => 1,
        'height': () => 1,
        'placeholder': () => 'https://mysite.com/img.png"); color: red;/*',
      });
      fixture.detectChanges();
      expect(fixture.directiveInstance.placeholderImage, r'url("https://mysite.com/img.png\"); color: red;/*")');
    });

    test('warns about long data URLs', () {
      image({'placeholder': 'data:${'a' * 5000}'});
      expect(warnings.single, startsWith('NG02965:'));
      expect(warnings.single, contains('longer than 4000 characters. This is discouraged'));
    });
  });

  group('loaders', () {
    test('are not required', () {
      configure(loader: null);
      final img = image({'sizes': '100vw'});
      expect(img.getAttribute('src'), 'path/img.png');
      expect(img.getAttribute('srcset'), isNull);
      expect(warnings, isEmpty);
    });

    test('warn when they are missing', () {
      configure(loader: null);
      for (final (url, name) in [
        ('https://some.imgix.net/img.png', 'Imgix'),
        ('https://some.imagekit.io/img.png', 'ImageKit'),
        ('https://some.cloudinary.com/img.png', 'Cloudinary'),
        ('https://some.netlify.app/img.png', 'Netlify'),
      ]) {
        warnings.clear();
        image({'ngSrc': url});
        expect(warnings.single, startsWith('NG02962:'));
        expect(warnings.single, contains('hosted on the $name CDN'));
      }
      warnings.clear();
      image({'ngSrcset': '1x', 'loaderParams': {'a': 1}});
      expect(warnings, [contains('the `ngSrcset` attribute'), contains('the `loaderParams` attribute')]);
      expect(() => image({'placeholder': true}), throwsCode(2963, '`placeholder` attribute is set to true'));
    });

    test('get the parameters, and the height of widths', () {
      configure(loader: _paramsLoader);
      final img = image({'loaderParams': {'a': 1}});
      expect(img.getAttribute('src'), '$_base/path/img.png?p={a: 1}');
      expect(img.getAttribute('srcset'),
          '$_base/path/img.png?w=150&h=50&p={a: 1} 1x, $_base/path/img.png?w=300&h=100&p={a: 1} 2x');
    });
  });

  group('srcset', () {
    final fullWidths = [640, 750, 828, 1080, 1200, 1920, 2048, 3840];
    String widths(List<int> widths, {bool height = false}) =>
        widths.map((w) => '$_base/path/img.png?w=$w${height ? '&h=${(w / 3).round()}' : ''} ${w}w').join(', ');

    test('of descriptors', () {
      final requested = <num>[];
      configure(loader: (c) {
        if (c.width case final w?) requested.add(w);
        return c.src;
      });
      for (final (ngSrcset, srcset, w) in [
        ('100w, 200w', 'path/img.png 100w, path/img.png 200w', [100, 200]),
        ('1x, 2x', 'path/img.png 1x, path/img.png 2x', [150, 300]),
        ('100w', 'path/img.png 100w', [100]),
        ('  100w,   200w ', 'path/img.png 100w, path/img.png 200w', [100, 200]),
        ('1x, 2x,', 'path/img.png 1x, path/img.png 2x', [150, 300]),
        ('1x, 2x, 3x', 'path/img.png 1x, path/img.png 2x, path/img.png 3x', [150, 300, 450]),
        ('1.75x, 2.5x', 'path/img.png 1.75x, path/img.png 2.5x', [262.5, 375]),
      ]) {
        requested.clear();
        expect(image({'ngSrcset': ngSrcset}).getAttribute('srcset'), srcset);
        expect(requested, w);
      }
    });

    test('gives sizes to lazy images', () {
      configure();
      expect(image({'ngSrcset': '100w, 200w'}).getAttribute('sizes'), 'auto, 100vw');
      expect(image({'ngSrcset': '100w, 200w', 'priority': true}).getAttribute('sizes'), isNull);
      expect(image({'ngSrcset': '1x', 'sizes': '(min-width: 1px) 100px'}).getAttribute('sizes'),
          'auto, (min-width: 1px) 100px');
    });

    test('is generated', () {
      configure(loader: _paramsLoader);
      String? srcset(Map<String, Object?> inputs) => image(inputs).getAttribute('srcset');
      expect(srcset({'sizes': '100vw'}), widths(fullWidths, height: true));
      expect(srcset({'sizes': '2vw'}), widths([16, 32, 48, 64, 96, 128, 256, 384, ...fullWidths], height: true));
      expect(srcset({'fill': true}), widths(fullWidths));
      expect(srcset({'width': 1100, 'height': 2400}), isNull);
      expect(srcset({'width': 3000, 'height': 400}), isNull);
      expect(srcset({'width': 3000, 'height': 1000, 'sizes': '100vw'}), widths(fullWidths, height: true));
      expect(srcset({'disableOptimizedSrcset': '', 'sizes': '50vw'}), isNull);
      expect(srcset({'disableOptimizedSrcset': '', 'srcset': 'a 1x'}), 'a 1x');
    });

    test('has the sorted breakpoints of the configuration', () {
      configure(loader: _paramsLoader, config: const ImageConfig(breakpoints: [48, 16, 3840, 640, 1280]));
      expect(image({'sizes': '2vw'}).getAttribute('srcset'), widths([16, 48, 640, 1280, 3840], height: true));
    });
  });

  group('preload links', () {
    List<SElement> links() {
      final document = TestBed.inject<DomAdapter>(DomAdapter).document as SDocument;
      return document.head.querySelectorAll('link[rel=preload]').toList();
    }

    test('of the images with priority', () {
      configure(loader: _paramsLoader);
      image({'priority': true, 'sizes': '10vw', 'ngSrcset': '100w'});
      final link = links().single;
      expect({for (final a in ['as', 'href', 'fetchpriority', 'imagesizes', 'crossorigin']) a: link.getAttribute(a)}, {
        'as': 'image',
        'href': '$_base/path/img.png',
        'fetchpriority': 'high',
        'imagesizes': '10vw',
        'crossorigin': null,
      });
      expect(link.getAttribute('imagesrcset'), endsWith(' 100w'));
    });

    test('are separate for each CORS mode, without duplicates', () {
      configure();
      TestBed.createComponent(StaticImagesNgDef).detectChanges();
      expect([for (final l in links()) l.getAttribute('crossorigin')], ['anonymous', null]);
      expect(TestBed.inject<Set<String>>(PRELOADED_IMAGES),
          {'$_base/path/img.png:anonymous', '$_base/path/img.png:null'});
    });

    test('warn when there are many', () {
      configure();
      for (var i = 0; i < 9; i++) {
        image({'priority': true, 'ngSrc': 'img$i.png'});
      }
      expect(warnings.single, startsWith('NG02961: The `NgOptimizedImage` directive has detected that more than 5 images'));
    });
  });
}
