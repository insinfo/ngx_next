// Port of angular/packages/animations/browser/test/render/transition_animation_engine_spec.ts.
//
// Angular runs these specs in the browser only; here they run in the VM
// over the server DOM (`AnimationDom.platform`) with the MockAnimationDriver.
import 'package:ngx_next/src/animations/animation_event.dart';
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast_builder.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_trigger.dart';
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/animation_style_normalizer.dart';
import 'package:ngx_next/src/animations/browser/render/animation_dom.dart';
import 'package:ngx_next/src/animations/browser/render/shared.dart';
import 'package:ngx_next/src/animations/browser/render/transition_animation_engine.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:ngx_next/src/common/util/js.dart' show jsParseFloat;
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

import '../shared.dart';

void describe(String name, void Function() body) => t.group(name, body);

const String DEFAULT_NAMESPACE_ID = 'id';

final AnimationDom dom = AnimationDom.platform;

void main() {
  final driver = MockAnimationDriver();
  late SDocument document;
  late SElement element;

  describe('TransitionAnimationEngine', () {
    setUp(() {
      MockAnimationDriver.log = [];
      document = SDocument();
      element = SElement('div');
      document.body.appendChild(element);
    });

    tearDown(() {
      element.remove();
    });

    TransitionAnimationEngine makeEngine([AnimationStyleNormalizer? normalizer]) {
      final engine = TransitionAnimationEngine(
        getBodyNode(dom, document),
        driver,
        normalizer ?? const NoopAnimationStyleNormalizer(),
      );
      engine.createNamespace(DEFAULT_NAMESPACE_ID, element);
      return engine;
    }

    String styleOf(SElement e, String prop) => dom.getStyle(e, prop);

    describe('trigger registration', () {
      test('should ignore and not throw an error if the same trigger is registered twice', () {
        // TODO (matsko): ask why this is avoided
        final engine = makeEngine();
        registerTrigger(element, engine, trigger('trig', []));
        expect(() {
          registerTrigger(element, engine, trigger('trig', []));
        }, returnsNormally);
      });
    });

    describe('property setting', () {
      test('should invoke a transition based on a property change', () {
        final engine = makeEngine();
        const trig = trigger('myTrigger', [
          transition('* => *', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, 'myTrigger', 'value');
        engine.flush();
        expect(engine.players.length, 1);

        final player = MockAnimationDriver.log.removeLast() as MockAnimationPlayer;
        expect(player.keyframes, [
          {'height': '0px', 'offset': 0},
          {'height': '100px', 'offset': 1},
        ]);
      });

      test('should not queue an animation if the property value has not changed at all', () {
        final engine = makeEngine();

        const trig = trigger('myTrigger', [
          transition('* => *', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        registerTrigger(element, engine, trig);
        engine.flush();
        expect(engine.players.length, 0);

        setProperty(element, engine, 'myTrigger', 'abc');
        engine.flush();
        expect(engine.players.length, 1);

        setProperty(element, engine, 'myTrigger', 'abc');
        engine.flush();
        expect(engine.players.length, 1);
      });

      test('should read the value from a trigger object whose own key shadows hasOwnProperty', () {
        final engine = makeEngine();

        const trig = trigger('myTrigger', [
          transition('* => *', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        registerTrigger(element, engine, trig);

        // A bound trigger value in the `{value, params}` object form can come from
        // untrusted data (e.g. a parsed JSON payload) and carry an own `hasOwnProperty`
        // key that shadows the method. Detecting the object form must not depend on it.
        final value = <String, dynamic>{'value': 'matched', 'hasOwnProperty': 'x'};
        expect(() => setProperty(element, engine, 'myTrigger', value), returnsNormally);

        engine.flush();
        expect(engine.players.length, 1);
      });

      test('should throw an error if an animation property without a matching trigger is changed', () {
        final engine = makeEngine();
        expect(() {
          setProperty(element, engine, 'myTrigger', 'no');
        }, throwsErrorMatching(RegExp('The provided animation trigger "myTrigger" has not been registered!')));
      });
    });

    describe('removal operations', () {
      test("should cleanup all inner state that's tied to an element once removed", () {
        final engine = makeEngine();

        const trig = trigger('myTrigger', [
          transition(':leave', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, 'myTrigger', 'value');
        engine.flush();
        expect(engine.statesByElement.containsKey(element), isTrue, reason: 'Expected element data to be defined.');
        expect(engine.playersByElement.containsKey(element), isTrue, reason: 'Expected element data to be defined.');

        engine.destroy(DEFAULT_NAMESPACE_ID, null);
        engine.removeNode(DEFAULT_NAMESPACE_ID, element, true);
        engine.flush();
        engine.players[0].finish();

        expect(engine.statesByElement.containsKey(element), isFalse,
            reason: 'Expected element data to be undefined.');
        expect(engine.playersByElement.containsKey(element), isFalse,
            reason: 'Expected element data to be undefined.');
      });

      test('should create and recreate a namespace for a host element with the same component source', () {
        final engine = makeEngine();

        const trig = trigger('myTrigger', [
          transition('* => *', animate(1234, style({'color': 'red'}))),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, 'myTrigger', 'value');
        engine.flush();
        expect(((engine.players[0]).getRealPlayer() as MockAnimationPlayer).duration, 1234);

        engine.destroy(DEFAULT_NAMESPACE_ID, null);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, 'myTrigger', 'value2');
        engine.flush();
        expect(((engine.players[0]).getRealPlayer() as MockAnimationPlayer).duration, 1234);
      });

      test('should clear child node data when a parent node with leave transition is removed', () {
        final engine = makeEngine();
        final child = SElement('div');
        const parentTrigger = trigger('parent', [
          transition(':leave', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);
        const childTrigger = trigger('child', [
          transition(':enter', [style({'opacity': '0'}), animate(1000, style({'opacity': '1'}))]),
        ]);

        registerTrigger(element, engine, parentTrigger);
        registerTrigger(child, engine, childTrigger);

        element.appendChild(child);
        engine.insertNode(DEFAULT_NAMESPACE_ID, child, element, true);

        setProperty(element, engine, 'parent', 'value');
        setProperty(child, engine, 'child', 'visible');
        engine.flush();

        expect(engine.statesByElement.containsKey(element), isTrue, reason: 'Expected parent data to be defined.');
        expect(engine.statesByElement.containsKey(child), isTrue, reason: 'Expected child data to be defined.');

        engine.removeNode(DEFAULT_NAMESPACE_ID, element, true);
        engine.flush();
        engine.players[0].finish();

        expect(engine.statesByElement.containsKey(element), isFalse, reason: 'Expected parent data to be cleared.');
        expect(engine.statesByElement.containsKey(child), isFalse, reason: 'Expected child data to be cleared.');
      });
    });

    describe('event listeners', () {
      test('should listen to the onStart operation for the animation', () {
        final engine = makeEngine();

        const trig = trigger('myTrigger', [
          transition('* => *', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        var count = 0;
        registerTrigger(element, engine, trig);
        listen(element, engine, 'myTrigger', 'start', (_) => count++);
        setProperty(element, engine, 'myTrigger', 'value');
        expect(count, 0);

        engine.flush();
        expect(count, 1);
      });

      test('should listen to the onDone operation for the animation', () {
        final engine = makeEngine();

        const trig = trigger('myTrigger', [
          transition('* => *', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        var count = 0;
        registerTrigger(element, engine, trig);
        listen(element, engine, 'myTrigger', 'done', (_) => count++);
        setProperty(element, engine, 'myTrigger', 'value');
        expect(count, 0);

        engine.flush();
        expect(count, 0);

        engine.players[0].finish();
        expect(count, 1);
      });

      test("should throw an error when an event is listened to that isn't supported", () {
        final engine = makeEngine();
        const trig = trigger('myTrigger', []);
        registerTrigger(element, engine, trig);

        expect(() {
          listen(element, engine, 'myTrigger', 'explode', (_) {});
        },
            throwsErrorMatching(RegExp(
                'The provided animation trigger event "explode" for the animation trigger "myTrigger" is not supported!')));
      });

      test("should throw an error when an event is listened for a trigger that doesn't exist", () {
        final engine = makeEngine();
        expect(() {
          listen(element, engine, 'myTrigger', 'explode', (_) {});
        },
            throwsErrorMatching(RegExp('Unable to listen on the animation trigger event "explode" because the '
                'animation trigger "myTrigger" doesn\'t exist!')));
      });

      test('should throw an error when an undefined event is listened for', () {
        final engine = makeEngine();
        const trig = trigger('myTrigger', []);
        registerTrigger(element, engine, trig);
        expect(() {
          listen(element, engine, 'myTrigger', '', (_) {});
        },
            throwsErrorMatching(RegExp(
                'Unable to listen on the animation trigger "myTrigger" because the provided event is undefined!')));
      });

      test('should retain event listeners and call them for successive animation state changes', () {
        final engine = makeEngine();
        const trig = trigger('myTrigger', [
          transition('* => *', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);

        registerTrigger(element, engine, trig);

        var count = 0;
        listen(element, engine, 'myTrigger', 'start', (_) => count++);

        setProperty(element, engine, 'myTrigger', '123');
        engine.flush();
        expect(count, 1);

        setProperty(element, engine, 'myTrigger', '456');
        engine.flush();
        expect(count, 2);
      });

      test('should only fire event listener changes for when the corresponding trigger changes state', () {
        final engine = makeEngine();
        const trig1 = trigger('myTrigger1', [
          transition('* => 123', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);
        registerTrigger(element, engine, trig1);

        const trig2 = trigger('myTrigger2', [
          transition('* => 123', [style({'width': '0px'}), animate(1000, style({'width': '100px'}))]),
        ]);
        registerTrigger(element, engine, trig2);

        var count = 0;
        listen(element, engine, 'myTrigger1', 'start', (_) => count++);

        setProperty(element, engine, 'myTrigger1', '123');
        engine.flush();
        expect(count, 1);

        setProperty(element, engine, 'myTrigger2', '123');
        engine.flush();
        expect(count, 1);
      });

      test('should allow a listener to be deregistered, but only after a flush occurs', () {
        final engine = makeEngine();
        const trig = trigger('myTrigger', [
          transition('* => 123', [style({'height': '0px'}), animate(1000, style({'height': '100px'}))]),
        ]);
        registerTrigger(element, engine, trig);

        var count = 0;
        final deregisterFn = listen(element, engine, 'myTrigger', 'start', (_) => count++);
        setProperty(element, engine, 'myTrigger', '123');
        engine.flush();
        expect(count, 1);

        deregisterFn();
        engine.flush();

        setProperty(element, engine, 'myTrigger', '456');
        engine.flush();
        expect(count, 1);
      });

      test('should trigger a listener callback with an AnimationEvent argument', () {
        final engine = makeEngine();
        registerTrigger(
          element,
          engine,
          const trigger('myTrigger', [
            transition('* => *', [style({'height': '0px'}), animate(1234, style({'height': '100px'}))]),
          ]),
        );

        // we do this so that the next transition has a starting value that isn't null
        setProperty(element, engine, 'myTrigger', '123');
        engine.flush();

        AnimationEvent? capture;
        listen(element, engine, 'myTrigger', 'start', (e) => capture = e);
        listen(element, engine, 'myTrigger', 'done', (e) => capture = e);
        setProperty(element, engine, 'myTrigger', '456');
        engine.flush();

        expect(eventToMap(capture!), {
          'element': element,
          'triggerName': 'myTrigger',
          'phaseName': 'start',
          'fromState': '123',
          'toState': '456',
          'totalTime': 1234,
          'disabled': false,
        });

        capture = null;
        final player = engine.players.removeLast();
        player.finish();

        expect(eventToMap(capture!), {
          'element': element,
          'triggerName': 'myTrigger',
          'phaseName': 'done',
          'fromState': '123',
          'toState': '456',
          'totalTime': 1234,
          'disabled': false,
        });
      });
    });

    describe('transition operations', () {
      test('should persist the styles on the element as actual styles once the animation is complete', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('on', style({'height': '100px'})),
          state('off', style({'height': '0px'})),
          transition('on => off', animate(9876)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'on');
        setProperty(element, engine, trig.name, 'off');
        engine.flush();

        expect(styleOf(element, 'height'), isNot('0px'));
        engine.players[0].finish();
        expect(styleOf(element, 'height'), '0px');
      });

      test(
          'should remove all existing state styling from an element when a follow-up transition occurs on the same '
          'trigger', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('a', style({'height': '100px'})),
          state('b', style({'height': '500px'})),
          state('c', style({'width': '200px'})),
          transition('* => *', animate(9876)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'a');
        setProperty(element, engine, trig.name, 'b');
        engine.flush();

        final player1 = engine.players[0];
        player1.finish();
        expect(styleOf(element, 'height'), '500px');

        setProperty(element, engine, trig.name, 'c');
        engine.flush();

        final player2 = engine.players[0];
        expect(styleOf(element, 'height'), isNot('500px'));
        player2.finish();
        expect(styleOf(element, 'width'), '200px');
        expect(styleOf(element, 'height'), isNot('500px'));
      });

      test('should allow two animation transitions with different triggers to animate in parallel', () {
        final engine = makeEngine();
        const trig1 = trigger('something1', [
          state('a', style({'width': '100px'})),
          state('b', style({'width': '200px'})),
          transition('* => *', animate(1000)),
        ]);

        const trig2 = trigger('something2', [
          state('x', style({'height': '500px'})),
          state('y', style({'height': '1000px'})),
          transition('* => *', animate(2000)),
        ]);

        registerTrigger(element, engine, trig1);
        registerTrigger(element, engine, trig2);

        var doneCount = 0;
        void doneCallback() {
          doneCount++;
        }

        setProperty(element, engine, trig1.name, 'a');
        setProperty(element, engine, trig1.name, 'b');
        setProperty(element, engine, trig2.name, 'x');
        setProperty(element, engine, trig2.name, 'y');
        engine.flush();

        final player1 = engine.players[0];
        player1.onDone(doneCallback);
        expect(doneCount, 0);

        final player2 = engine.players[1];
        player2.onDone(doneCallback);
        expect(doneCount, 0);

        player1.finish();
        expect(doneCount, 1);

        player2.finish();
        expect(doneCount, 2);

        expect(styleOf(element, 'width'), '200px');
        expect(styleOf(element, 'height'), '1000px');
      });

      test('should cancel a previously running animation when a follow-up transition kicks off on the same trigger',
          () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('x', style({'opacity': 0})),
          state('y', style({'opacity': 0.5})),
          state('z', style({'opacity': 1})),
          transition('* => *', animate(1000)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'x');
        setProperty(element, engine, trig.name, 'y');
        engine.flush();

        expect(jsParseFloat(styleOf(element, 'opacity')), isNot(0.5));

        final player1 = engine.players[0];
        setProperty(element, engine, trig.name, 'z');
        engine.flush();

        final player2 = engine.players[0];

        expect(jsParseFloat(styleOf(element, 'opacity')), isNot(0.5));

        player2.finish();
        expect(jsParseFloat(styleOf(element, 'opacity')), 1);

        player1.finish();
        expect(jsParseFloat(styleOf(element, 'opacity')), 1);
      });

      test('should pass in the previously running players into the follow-up transition player when cancelled', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('x', style({'opacity': 0})),
          state('y', style({'opacity': 0.5})),
          state('z', style({'opacity': 1})),
          transition('* => *', animate(1000)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'x');
        setProperty(element, engine, trig.name, 'y');
        engine.flush();

        final player1 = MockAnimationDriver.log.removeLast() as MockAnimationPlayer;
        player1.setPosition(0.5);

        setProperty(element, engine, trig.name, 'z');
        engine.flush();

        final player2 = MockAnimationDriver.log.removeLast() as MockAnimationPlayer;
        expect(player2.previousPlayers, [player1]);
        player2.finish();

        setProperty(element, engine, trig.name, 'x');
        engine.flush();

        final player3 = MockAnimationDriver.log.removeLast() as MockAnimationPlayer;
        expect(player3.previousPlayers, isEmpty);
      });

      test('should cancel all existing players if a removal animation is set to occur', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('m', style({'opacity': 0})),
          state('n', style({'opacity': 1})),
          transition('* => *', animate(1000)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'm');
        setProperty(element, engine, trig.name, 'n');
        engine.flush();

        var doneCount = 0;
        void doneCallback() {
          doneCount++;
        }

        final player1 = engine.players[0];
        player1.onDone(doneCallback);

        expect(doneCount, 0);

        setProperty(element, engine, trig.name, 'void');
        engine.flush();

        expect(doneCount, 1);
      });

      test('should only persist styles that exist in the final state styles and not the last keyframe', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('0', style({'width': '0px'})),
          state('1', style({'width': '100px'})),
          transition('* => *', [animate(1000, style({'height': '200px'}))]),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, '0');
        setProperty(element, engine, trig.name, '1');
        engine.flush();

        final player = engine.players[0];
        expect(styleOf(element, 'width'), isNot('100px'));

        player.finish();
        expect(styleOf(element, 'height'), isNot('200px'));
        expect(styleOf(element, 'width'), '100px');
      });

      test('should default to using styling from the `*` state if a matching state is not found', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('a', style({'opacity': 0})),
          state('*', style({'opacity': 0.5})),
          transition('* => *', animate(1000)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'a');
        setProperty(element, engine, trig.name, 'z');
        engine.flush();

        engine.players[0].finish();
        expect(jsParseFloat(styleOf(element, 'opacity')), 0.5);
      });

      test('should treat `void` as `void`', () {
        final engine = makeEngine();
        const trig = trigger('something', [
          state('a', style({'opacity': 0})),
          state('void', style({'opacity': 0.8})),
          transition('* => *', animate(1000)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'a');
        setProperty(element, engine, trig.name, 'void');
        engine.flush();

        engine.players[0].finish();
        expect(jsParseFloat(styleOf(element, 'opacity')), 0.8);
      });
    });

    describe('style normalizer', () {
      test('should normalize the style values that are animateTransitioned within an a transition animation', () {
        final engine = makeEngine(SuffixNormalizer('-normalized'));

        const trig = trigger('something', [
          state('on', style({'height': 100})),
          state('off', style({'height': 0})),
          transition('on => off', animate(9876)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'on');
        setProperty(element, engine, trig.name, 'off');
        engine.flush();

        final player = MockAnimationDriver.log.removeLast() as MockAnimationPlayer;
        expect(player.keyframes, [
          {'height-normalized': '100-normalized', 'offset': 0},
          {'height-normalized': '0-normalized', 'offset': 1},
        ]);
      });

      test('should throw an error when normalization fails within a transition animation', () {
        final engine = makeEngine(ExactCssValueNormalizer({'left': '100px'}));

        const trig = trigger('something', [
          state('a', style({'left': '0px', 'width': '200px'})),
          state('b', style({'left': '100px', 'width': '100px'})),
          transition('a => b', animate(9876)),
        ]);

        registerTrigger(element, engine, trig);
        setProperty(element, engine, trig.name, 'a');
        setProperty(element, engine, trig.name, 'b');

        var errorMessage = '';
        try {
          engine.flush();
        } catch (e) {
          errorMessage = e.toString();
        }

        expect(errorMessage, matches(RegExp('Unable to animate due to the following errors:')));
        expect(errorMessage, matches(RegExp('- The CSS property `left` is not allowed to be `0px`')));
        expect(errorMessage, matches(RegExp('- The CSS property `width` is not allowed')));
      });
    });

    describe('view operations', () {
      test('should perform insert operations immediately ', () {
        final engine = makeEngine();

        final child1 = SElement('div');
        final child2 = SElement('div');
        element.appendChild(child1);
        element.appendChild(child2);

        element.appendChild(child1);
        engine.insertNode(DEFAULT_NAMESPACE_ID, child1, element, true);
        element.appendChild(child2);
        engine.insertNode(DEFAULT_NAMESPACE_ID, child2, element, true);

        expect(containsElement(dom, element, child1), isTrue);
        expect(containsElement(dom, element, child2), isTrue);
      });

      test('should not throw an error if a missing namespace is used', () {
        final engine = makeEngine();
        const ID = 'foo';
        const TRIGGER = 'fooTrigger';
        expect(() {
          engine.trigger(ID, element, TRIGGER, 'something');
        }, returnsNormally);
      });

      test('should still apply state-styling to an element even if it is not yet inserted into the DOM', () {
        final engine = makeEngine();
        final orphanElement = SElement('div');
        orphanElement.addClass('orphan');

        registerTrigger(
          orphanElement,
          engine,
          const trigger('trig', [
            state('go', style({'opacity': 0.5})),
            transition('* => go', animate(1000)),
          ]),
        );

        setProperty(orphanElement, engine, 'trig', 'go');
        engine.flush();
        expect(engine.players.length, 0);
        expect(styleOf(orphanElement, 'opacity'), '0.5');
      });
    });
  });
}

Map<String, Object?> eventToMap(AnimationEvent e) => {
      'element': e.element,
      'triggerName': e.triggerName,
      'phaseName': e.phaseName,
      'fromState': e.fromState,
      'toState': e.toState,
      'totalTime': e.totalTime,
      'disabled': e.disabled,
    };

class SuffixNormalizer extends AnimationStyleNormalizer {
  SuffixNormalizer(this._suffix);

  final String _suffix;

  @override
  String normalizePropertyName(String propertyName, List<RuntimeError> errors) => propertyName + _suffix;

  @override
  String normalizeStyleValue(
          String userProvidedProperty, String normalizedProperty, Object value, List<RuntimeError> errors) =>
      '$value$_suffix';
}

class ExactCssValueNormalizer extends AnimationStyleNormalizer {
  ExactCssValueNormalizer(this._allowedValues);

  final Map<String, Object> _allowedValues;

  @override
  String normalizePropertyName(String propertyName, List<RuntimeError> errors) {
    if (_allowedValues[propertyName] == null) {
      errors.add(_error('The CSS property `$propertyName` is not allowed'));
    }
    return propertyName;
  }

  @override
  Object normalizeStyleValue(
      String userProvidedProperty, String normalizedProperty, Object value, List<RuntimeError> errors) {
    final expectedValue = _allowedValues[userProvidedProperty];
    if (expectedValue != value) {
      errors.add(_error('The CSS property `$userProvidedProperty` is not allowed to be `$value`'));
    }
    // Angular returns `undefined` for a property that is not allowed.
    return expectedValue ?? '';
  }
}

/// Angular's `new Error(message)` (its `message` is the plain text).
RuntimeError _error(String message) => _PlainError(message);

class _PlainError extends RuntimeError {
  _PlainError(String message) : super(0, message);

  @override
  String toString() => message!;
}

void registerTrigger(Object element, TransitionAnimationEngine engine, AnimationTriggerMetadata metadata,
    [String id = DEFAULT_NAMESPACE_ID]) {
  final errors = <RuntimeError>[];
  final warnings = <String>[];
  final driver = MockAnimationDriver();
  final name = metadata.name;
  final ast = buildAnimationAst(driver, metadata, errors, warnings) as TriggerAst;
  if (errors.isNotEmpty) {}
  final trigger = buildTrigger(name, ast, const NoopAnimationStyleNormalizer());
  engine.register(id, element);
  engine.registerTrigger(id, name, trigger);
}

void setProperty(Object element, TransitionAnimationEngine engine, String property, Object? value,
    [String id = DEFAULT_NAMESPACE_ID]) {
  engine.trigger(id, element, property, value);
}

void Function() listen(Object element, TransitionAnimationEngine engine, String eventName, String phaseName,
    void Function(AnimationEvent? event) callback,
    [String id = DEFAULT_NAMESPACE_ID]) {
  return engine.listen(id, element, eventName, phaseName, callback);
}
