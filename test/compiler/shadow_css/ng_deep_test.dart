// Ported from angular/packages/compiler/test/shadow_css/ng_deep_spec.ts

import 'package:test/test.dart';

import 'utils.dart';

void main() {
  group('ShadowCss, ng-deep', () {
    test('should handle /deep/', () {
      final css = shim('x /deep/ y {}', 'contenta');
      expect(css, equalsCss('x[contenta] y {}'));
    });

    test('should handle >>>', () {
      final css = shim('x >>> y {}', 'contenta');
      expect(css, equalsCss('x[contenta] y {}'));
    });

    test('should handle ::ng-deep', () {
      var css = '::ng-deep y {}';
      expect(shim(css, 'contenta'), equalsCss('y {}'));
      css = 'x ::ng-deep y {}';
      expect(shim(css, 'contenta'), equalsCss('x[contenta] y {}'));
      css = ':host > ::ng-deep .x {}';
      expect(shim(css, 'contenta', 'h'), equalsCss('[h] > .x {}'));
      css = ':host ::ng-deep > .x {}';
      expect(shim(css, 'contenta', 'h'), equalsCss('[h] > .x {}'));
      css = ':host > ::ng-deep > .x {}';
      expect(shim(css, 'contenta', 'h'), equalsCss('[h] > > .x {}'));
    });
  });
}
