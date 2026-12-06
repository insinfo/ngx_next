@TestOn('vm')
library;

import 'package:ngx_next/src/animations/browser/render/animation_driver.dart';
import 'package:ngx_next/src/animations/browser/render/web_animations/create_driver.dart';
import 'package:test/test.dart';

void main() {
  test('createWebAnimationsDriver() is a NoopAnimationDriver off the browser', () {
    expect(createWebAnimationsDriver(), isA<NoopAnimationDriver>());
    expect(webAnimationsSupported, isFalse);
  });
}
