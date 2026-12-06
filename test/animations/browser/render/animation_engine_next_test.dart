// ngx tests for render/animation_engine_next.ts (Angular covers the engine
// through the animation integration specs of @angular/core, which need the
// animation renderer): the engine API as the renderer drives it, over the
// server DOM with the MockAnimationDriver.
import 'dart:async';

import 'package:ngx_next/src/animations/animation_event.dart';
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/animation_style_normalizer.dart';
import 'package:ngx_next/src/animations/browser/render/animation_dom.dart';
import 'package:ngx_next/src/animations/browser/render/animation_engine_next.dart';
import 'package:ngx_next/src/animations/browser/render/transition_animation_engine.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart';

import '../shared.dart';

const String NS = 'ns1';

void main() {
  final dom = AnimationDom.platform;
  late SDocument document;
  late SElement host;
  late AnimationEngine engine;
  late List<(Object, Object?)> removed;

  setUp(() {
    MockAnimationDriver.log = [];
    document = SDocument();
    host = SElement('div');
    document.body.appendChild(host);
    engine = AnimationEngine(document, MockAnimationDriver(), const NoopAnimationStyleNormalizer());
    removed = [];
    engine.onRemovalComplete = (element, context) {
      removed.add((element, context));
      // The renderer removes the node from its parent here.
      (element as SNode).remove();
    };
    engine.register(NS, host);
  });

  List<MockAnimationPlayer> log() => MockAnimationDriver.log.cast<MockAnimationPlayer>();

  test('registers triggers, processes trigger values and flushes the transitions', () {
    engine.registerTrigger('c1', NS, host, 'fade', const trigger('fade', [
      transition('* => on', [style({'opacity': 0}), animate(500, style({'opacity': 1}))]),
    ]));
    engine.process(NS, host, 'fade', 'on');
    expect(engine.players, isEmpty);
    engine.flush();
    expect(engine.players.length, 1);
    expect(log().single.element, same(host));
    expect(log().single.duration, 500);
    expect(dom.hasClass(host, 'ng-tns-$NS'), isTrue);
    expect(dom.hasClass(host, 'ng-trigger'), isTrue);
    expect(dom.hasClass(host, 'ng-trigger-fade'), isTrue);
    expect(dom.hasClass(host, 'ng-animating'), isTrue);
    engine.players.single.finish();
    expect(dom.hasClass(host, 'ng-animating'), isFalse);
    expect(engine.players, isEmpty);
  });

  test('throws when a trigger fails to build', () {
    expect(
      () => engine.registerTrigger('c1', NS, host, 'bad', const trigger('bad', [
        transition('a => b', animate('nope')),
      ])),
      throwsErrorMatching(RegExp('The animation trigger "bad" has failed to build due to the following errors')),
    );
  });

  test('matches boolean and numeric state values like JavaScript', () {
    engine.registerTrigger('c1', NS, host, 'open', const trigger('open', [
      state('true', style({'height': '100px'})),
      state('false', style({'height': '0px'})),
      transition('false => true', animate(100)),
      transition('1 => 2', animate(200)),
    ]));
    engine.process(NS, host, 'open', false);
    engine.flush();
    engine.process(NS, host, 'open', true);
    engine.flush();
    final player = log().last;
    expect(player.duration, 100);
    engine.players.last.finish();
    expect(dom.getStyle(host, 'height'), '100px');

    engine.process(NS, host, 'open', 1);
    engine.flush();
    engine.process(NS, host, 'open', 2);
    engine.flush();
    expect(log().last.duration, 200);
  });

  test('accepts the {value, params} map form and interpolates its params', () {
    engine.registerTrigger('c1', NS, host, 'size', const trigger('size', [
      transition('* => big', [style({'width': '0px'}), animate('{{time}}', style({'width': '{{w}}'}))],
          AnimationOptions(params: {'time': 10, 'w': '1px'})),
    ]));
    engine.process(NS, host, 'size', {
      'value': 'big',
      'params': {'time': '300ms', 'w': '50px'},
    });
    engine.flush();
    final player = log().single;
    expect(player.duration, 300);
    expect(player.keyframes.last['width'], '50px');
  });

  test('re-applies the state styles when only the params change', () {
    engine.registerTrigger('c1', NS, host, 'size', const trigger('size', [
      state('fixed', style({'width': '{{w}}'}), AnimationOptions(params: {'w': '1px'})),
    ]));
    engine.process(NS, host, 'size', {
      'value': 'fixed',
      'params': {'w': '10px'},
    });
    engine.flush();
    engine.players.forEach((p) => p.finish());
    expect(dom.getStyle(host, 'width'), '10px');

    engine.process(NS, host, 'size', {
      'value': 'fixed',
      'params': {'w': '20px'},
    });
    engine.flush();
    expect(dom.getStyle(host, 'width'), '20px');
  });

  test('delivers start/done events with the flush id to listeners', () {
    engine.registerTrigger('c1', NS, host, 'fade', const trigger('fade', [
      transition('* => *', [animate(100, style({'opacity': 1}))]),
    ]));
    final events = <AnimationEvent>[];
    engine.listen(NS, host, 'fade', 'start', (e) => events.add(e!));
    engine.listen(NS, host, 'fade', 'done', (e) => events.add(e!));
    engine.process(NS, host, 'fade', 'a');
    engine.flush(7);
    expect(events.map((e) => e.phaseName), ['start']);
    engine.players.single.finish();
    expect(events.map((e) => e.phaseName), ['start', 'done']);
    expect(events.map((e) => e.internalData), [7, 7]);
    expect(events.last.toState, 'a');
    expect(events.last.fromState, 'void');
  });

  test('completes a removal without a leave animation immediately', () {
    final child = SElement('span');
    host.appendChild(child);
    engine.onInsert(NS, child, host, true);
    engine.flush();

    engine.onRemove(NS, child, 'delegate');
    expect(removed, [(child, 'delegate')]);
    expect(child.parent, isNull);
  });

  test('removes non-element nodes immediately', () {
    final text = SText('x');
    host.appendChild(text);
    engine.onRemove(NS, text, 'delegate');
    expect(removed, [(text, 'delegate')]);
  });

  test('delays a removal until its :leave animation is done', () async {
    final child = SElement('div');
    host.appendChild(child);
    engine.registerTrigger('c1', NS, host, 'item', const trigger('item', [
      transition(':leave', [animate(1000, style({'opacity': 0}))]),
    ]));
    engine.onInsert(NS, child, host, true);
    engine.process(NS, child, 'item', 'shown');
    engine.flush();
    engine.players.forEach((p) => p.finish());

    engine.onRemove(NS, child, 'delegate');
    expect(removed, isEmpty);
    engine.flush();
    expect(removed, isEmpty);
    expect(engine.players.length, 1);
    final leavePlayer = log().last;
    expect(leavePlayer.element, same(child));
    expect(leavePlayer.keyframes.last['opacity'], 0);

    var renderingDone = false;
    unawaited(engine.whenRenderingDone().then((_) => renderingDone = true));
    await Future<void>.delayed(Duration.zero);
    expect(renderingDone, isFalse);

    engine.players.single.finish();
    expect(removed, [(child, 'delegate')]);
    expect(child.parent, isNull);
    await Future<void>.delayed(Duration.zero);
    expect(renderingDone, isTrue);
  });

  test('keeps a removed element that is re-inserted before the flush (move)', () {
    final child = SElement('div');
    host.appendChild(child);
    engine.registerTrigger('c1', NS, host, 'item', const trigger('item', [
      transition(':leave', [animate(1000, style({'opacity': 0}))]),
    ]));
    engine.onInsert(NS, child, host, true);
    engine.process(NS, child, 'item', 'shown');
    engine.flush();
    engine.players.forEach((p) => p.finish());

    engine.onRemove(NS, child, 'delegate');
    engine.onInsert(NS, child, host, true);
    engine.flush();
    expect(removed, isEmpty);
    expect(child.parent, same(host));
  });

  test('animates the :enter children queried by a parent trigger', () {
    engine.registerTrigger('c1', NS, host, 'list', const trigger('list', [
      transition('* => *', [
        query(':enter', [style({'opacity': 0}), animate(300, style({'opacity': 1}))],
            AnimationQueryOptions(optional: true)),
      ]),
    ]));
    final list = SElement('ul');
    host.appendChild(list);
    engine.process(NS, list, 'list', 0);
    engine.flush();

    final item = SElement('li');
    list.appendChild(item);
    engine.onInsert(NS, item, list, true);
    engine.process(NS, list, 'list', 1);
    engine.flush();

    final itemPlayers = log().where((p) => identical(p.element, item)).toList();
    expect(itemPlayers.length, 1);
    expect(itemPlayers.single.duration, 300);
    expect(dom.hasClass(item, 'ng-star-inserted'), isTrue);
    // The temporary enter class is removed after the flush.
    expect(dom.hasClass(item, 'ng-enter0'), isFalse);
    expect(dom.hasClass(item, 'ng-animating'), isTrue);
  });

  test('skips the animations of disabled elements but still fires their callbacks', () {
    engine.registerTrigger('c1', NS, host, 'fade', const trigger('fade', [
      state('on', style({'opacity': 1})),
      transition('* => on', [animate(800)]),
    ]));
    engine.disableAnimations(host, true);
    expect(dom.hasClass(host, 'ng-animate-disabled'), isTrue);

    final events = <AnimationEvent>[];
    engine.listen(NS, host, 'fade', 'done', (e) => events.add(e!));
    engine.process(NS, host, 'fade', 'on');
    engine.flush();
    expect(engine.players, isEmpty);
    expect(events.single.disabled, isTrue);
    expect(events.single.totalTime, 800);
    expect(dom.getStyle(host, 'opacity'), '1');

    engine.disableAnimations(host, false);
    expect(dom.hasClass(host, 'ng-animate-disabled'), isFalse);
  });

  // The animation renderer strips the first `@` of `@@id:command`.
  test('runs timeline commands and their listeners', () {
    const steps = [style({'width': '0px'}), animate(400, style({'width': '10px'}))];
    engine.process('', null, '@t1:register', [steps]);
    engine.process('', host, '@t1:create', [const AnimationOptions()]);
    expect(engine.players.length, 1);

    final events = <AnimationEvent>[];
    engine.listen('', host, '@t1:start', '', (e) => events.add(e!));
    engine.listen('', host, '@t1:done', '', (e) => events.add(e!));
    engine.process('', host, '@t1:play', const <Object?>[]);
    expect(events.map((e) => e.phaseName), ['start']);
    engine.process('', host, '@t1:setPosition', ['0.5']);
    engine.process('', host, '@t1:finish', const <Object?>[]);
    expect(events.map((e) => e.phaseName), ['start', 'done']);

    engine.process('', host, '@t1:destroy', const <Object?>[]);
    expect(engine.players, isEmpty);
    expect(
      () => engine.process('', host, '@t1:play', const <Object?>[]),
      throwsErrorMatching(RegExp('Unable to find the timeline player referenced by t1')),
    );
  });

  test('destroys a namespace after the flush, once the flushed animations are done', () {
    engine.registerTrigger('c1', NS, host, 'fade', const trigger('fade', [
      transition('* => *', [animate(100, style({'opacity': 1}))]),
    ]));
    engine.process(NS, host, 'fade', 'a');
    engine.flush();
    final player = engine.players.single as TransitionAnimationPlayer;

    var quiet = false;
    engine.afterFlushAnimationsDone(() => quiet = true);
    engine.process(NS, host, 'fade', 'b');
    engine.destroy(NS, 'delegate');
    engine.flush();
    expect(player.destroyed, isTrue);
    expect(quiet, isFalse);
    final player2 = engine.players.single as TransitionAnimationPlayer;
    expect(player2.destroyed, isFalse);

    player2.finish();
    expect(quiet, isTrue);
    // ns.destroy() destroyed the players of the namespace.
    expect(player2.destroyed, isTrue);
    // The namespace is gone: its triggers are no longer processed.
    engine.process(NS, host, 'fade', 'c');
    engine.flush();
    expect(engine.players, isEmpty);
  });

  test('exposes the removal state of removed elements', () {
    final child = SElement('div');
    host.appendChild(child);
    engine.registerTrigger('c1', NS, host, 'item', const trigger('item', [
      transition(':leave', [animate(1000, style({'opacity': 0}))]),
    ]));
    engine.process(NS, child, 'item', 'x');
    engine.flush();
    engine.onRemove(NS, child, 'delegate');
    final state = dom.getData(child, REMOVAL_FLAG) as ElementAnimationState;
    expect(state.setForRemoval, 'delegate');
    expect(state.hasAnimation, isTrue);
    expect(state.namespaceId, NS);
    expect(state.previousTriggersValues, {'item': 'x'});
  });
}
