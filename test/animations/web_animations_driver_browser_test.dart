@TestOn('browser')
library;

import 'dart:async';

import 'package:ngx_next/src/animations/browser/render/web_animations/create_driver.dart';
import 'package:ngx_next/src/animations/browser/render/web_animations/web_animations_driver.dart';
import 'package:ngx_next/src/animations/browser/render/web_animations/web_animations_player.dart';
import 'package:test/test.dart';
import 'package:web/web.dart' as web;

void main() {
  late web.HTMLElement el;
  setUp(() {
    el = web.document.createElement('div') as web.HTMLElement;
    web.document.body!.append(el);
  });
  tearDown(() => el.remove());

  test('createWebAnimationsDriver() is a WebAnimationsDriver in the browser', () {
    expect(createWebAnimationsDriver(), isA<WebAnimationsDriver>());
    expect(webAnimationsSupported, isTrue);
  });

  test('animate() plays keyframes with Element.animate and calls onDone', () async {
    final driver = WebAnimationsDriver();
    final player = driver.animate(el, [
      {'opacity': '0', 'offset': 0},
      {'opacity': '1', 'offset': 1},
    ], 20, 0, 'ease-in') as WebAnimationsPlayer;
    expect(player.element, same(el));
    expect(player.options, {'duration': 20, 'delay': 0, 'fill': 'both', 'easing': 'ease-in'});
    final done = Completer<void>();
    var started = false;
    player
      ..onStart(() => started = true)
      ..onDone(done.complete)
      ..play();
    expect(started, isTrue);
    expect(player.domPlayer, isNotNull);
    await done.future.timeout(const Duration(seconds: 5));
    expect(player.getPosition(), closeTo(1, 0.01));
  });

  test('a delayed animation fills forwards and omits an empty easing', () {
    final player = WebAnimationsDriver().animate(el, [
      {'opacity': '0'},
      {'opacity': '1'},
    ], 100, 50, '') as WebAnimationsPlayer;
    expect(player.options, {'duration': 100, 'delay': 50, 'fill': 'forwards'});
    expect(player.totalTime, 150);
    player.destroy();
  });

  test('setPosition() scrubs the animation', () {
    final player = WebAnimationsDriver().animate(el, [
      {'width': '0px'},
      {'width': '100px'},
    ], 1000, 0);
    player
      ..init()
      ..setPosition(0.5);
    expect(player.getPosition(), closeTo(0.5, 0.01));
    expect(web.window.getComputedStyle(el).width, '50px');
    player.destroy();
  });

  test('beforeDestroy() snapshots the computed styles merged into the next player', () {
    final driver = WebAnimationsDriver();
    final first = driver.animate(el, [
      {'width': '0px'},
      {'width': '100px'},
    ], 1000, 0) as WebAnimationsPlayer;
    first
      ..play()
      ..setPosition(0.25);
    first.beforeDestroy!();
    expect(first.currentSnapshot, {'width': '25px'});
    first.destroy();
    final second = driver.animate(el, [
      {'height': '0px'},
      {'height': '10px'},
    ], 1000, 0, null, [first]) as WebAnimationsPlayer;
    expect(second.keyframes.first['width'], '25px');
    second.destroy();
  });

  test('validateAnimatableStyleProperty() checks camelCase properties', () {
    final driver = WebAnimationsDriver();
    expect(driver.validateAnimatableStyleProperty('backgroundColor'), isTrue);
    expect(driver.validateAnimatableStyleProperty('display'), isFalse);
  });
}
