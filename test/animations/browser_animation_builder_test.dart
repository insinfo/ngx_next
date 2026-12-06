// Port of angular/packages/animations/test/browser_animation_builder_spec.ts
// on the server DOM with the mock animation driver.
import 'package:ngx_next/animations.dart' hide group;
import 'package:ngx_next/animations_browser.dart';
import 'package:ngx_next/animations_testing.dart';
import 'package:ngx_next/core.dart';
import 'package:ngx_next/src/core/application_ref.dart' show createApplicationRef;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:ngx_next/src/platform/server/server_renderer.dart';
import 'package:test/test.dart';

Future<ApplicationRef> _app(SDocument doc, List<Object> providers) => createApplicationRef(
    renderer: ServerRenderer(doc), platformId: 'browser', document: doc, providers: providers);

void main() {
  setUp(() => MockAnimationDriver.log.clear());

  test('builds animations that are played through the animation engine', () async {
    final doc = SDocument();
    final app = await _app(doc, [...provideNoopAnimations(), ValueProvider(AnimationDriver, MockAnimationDriver())]);
    final builder = app.injector.get<AnimationBuilder>(AnimationBuilder);
    expect(builder, isA<BrowserAnimationBuilder>());
    final el = SElement('div');
    doc.body.appendChild(el);
    final factory = builder.build([
      style({'opacity': 0}),
      animate(1000, style({'opacity': 1})),
    ]);
    final player = factory.create(el);
    final log = <String>[];
    player
      ..onStart(() => log.add('start'))
      ..onDone(() => log.add('done'));
    player.play();
    expect(player.hasStarted(), isTrue);
    final mock = MockAnimationDriver.log.single as MockAnimationPlayer;
    expect(mock.duration, 1000);
    expect(mock.keyframes.first['opacity'], '0');
    mock.finish();
    await Future<void>.delayed(Duration.zero);
    expect(log, ['start', 'done']);
    player.destroy();
    app.destroy();
  });

  test('throws NG03600 when injected without animation providers', () async {
    final app = await _app(SDocument(), const []);
    expect(() => app.injector.get<AnimationBuilder>(AnimationBuilder),
        throwsA(isA<Error>().having((e) => e.toString(), 'message', contains('NG03600'))));
    app.destroy();
  });
}
