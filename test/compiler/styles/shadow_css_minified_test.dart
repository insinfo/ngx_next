// ShadowCss handles the CSS the esbuild port produces (minified, and the
// development output) exactly like Angular's: the fixture holds the port's
// output for the minifier's edge cases and Angular-specific selectors, and
// what `encapsulateStyle` of @angular/compiler 22.3.2 makes of it (see
// benchmark/README.md, "Stylesheet minification", for how it is generated).
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:ngx_next/src/compiler/shadow_css.dart';
import 'package:test/test.dart';

void main() {
  final cases = (jsonDecode(File('test/compiler/styles/fixtures/shadow_css_minified.json').readAsStringSync())
          as List<Object?>)
      .cast<Map<String, Object?>>();
  for (final c in cases) {
    test(c['name'], () {
      expect(encapsulateStyle(c['input']! as String), c['expected']);
    });
  }
}
