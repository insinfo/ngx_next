// Tests for `encapsulateStyle` / `compileStyles` (ported from
// angular/packages/compiler/src/render3/view/compiler.ts, which has no
// dedicated upstream spec) and for JS-parity edge cases of the port.

import 'package:ngx_next/src/compiler/shadow_css.dart';
import 'package:test/test.dart';

void main() {
  group('encapsulateStyle', () {
    test('should keep the %COMP% placeholder without an identifier', () {
      expect(encapsulateStyle('div {}'), 'div[_ngcontent-%COMP%] {}');
      expect(encapsulateStyle(':host {}'), '[_nghost-%COMP%] {}');
      expect(encapsulateStyle('div {}', ''), 'div[_ngcontent-%COMP%] {}');
    });

    test('should use the component identifier', () {
      expect(encapsulateStyle('div {}', 'abc'), 'div[_ngcontent-abc] {}');
      expect(encapsulateStyle(':host {}', 'abc'), '[_nghost-abc] {}');
      expect(
        // (three spaces: `${part} ${separator} ` around a space combinator)
        encapsulateStyle(':host .a {}', 'abc'),
        '[_nghost-abc]   .a[_ngcontent-abc] {}',
      );
    });

    test('should honour JS replacement patterns in the identifier', () {
      // `'_nghost-%COMP%'.replace('%COMP%', '$&x')` === '_nghost-%COMP%x'
      expect(encapsulateStyle(':host {}', r'$&x'), '[_nghost-%COMP%x] {}');
      // `$$` is an escaped `$`.
      expect(encapsulateStyle('div {}', r'a$$b'), r'div[_ngcontent-a$b] {}');
    });
  });

  group('compileStyles', () {
    test('should shim every style with the same selectors', () {
      expect(
        compileStyles(['div {}', ':host {}', ''], CONTENT_ATTR, HOST_ATTR),
        ['div[_ngcontent-%COMP%] {}', '[_nghost-%COMP%] {}', ''],
      );
    });
  });

  group('JS parity edge cases', () {
    test('a literal %COMMENT% without comments stringifies `undefined`', () {
      expect(ShadowCss().shimCssText('%COMMENT% a {}', 'contenta'),
          'undefined a[contenta] {}');
    });

    test('malformed input does not throw', () {
      const inputs = [
        ':where(',
        ':where( {}',
        ':is(.a {}',
        ':host-context(',
        ':host-context( {}',
        ':host-context(.a {}',
        ':host( {}',
        '\\{%BLOCK%} a {}',
        '__ph-99__ {}',
        'a { b',
        '"unterminated { a {}',
        '}}} a {}',
        '@keyframes {}',
        'a { animation: ; }',
        '\u0085a\u0085 {}',
      ];
      for (final input in inputs) {
        expect(() => ShadowCss().shimCssText(input, 'contenta', 'hosta'),
            returnsNormally,
            reason: input);
      }
    });
  });
}
