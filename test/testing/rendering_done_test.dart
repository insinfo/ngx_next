import 'package:ngx_next/animations.dart';
import 'package:ngx_next/animations_browser.dart';
import 'package:ngx_next/animations_testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/testing.dart';
import 'package:test/test.dart';

import 'rendering_done_test.ngx.dart';

@Component(template: '<p [@fade]="state()"></p>', animations: [
  trigger('fade', [
    transition('a => b', [
      style({'opacity': 0}),
      animate(100, style({'opacity': 1})),
    ]),
  ]),
])
class Fading {
  final state = signal('a');
}

void main() {
  registerTestBedHooks(setUp, tearDown);

  test('whenRenderingDone waits for the animations', () async {
    TestBed.configureTestingModule(
        providers: [...provideAnimations(), ValueProvider(AnimationDriver, MockAnimationDriver())]);
    final fixture = TestBed.createComponent(FadingNgDef);
    await fixture.whenRenderingDone();
    fixture.componentInstance.state.set('b');
    fixture.detectChanges();
    final player = MockAnimationDriver.log.last as MockAnimationPlayer;
    var done = false;
    final rendering = fixture.whenRenderingDone().then((_) => done = true);
    await pumpEventQueue();
    expect(done, isFalse);
    player.finish();
    await rendering;
  });
}
