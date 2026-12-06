// Port of angular/packages/animations/browser/test/dsl/animation_trigger_spec.ts.
//
// Mapping notes:
// * Angular only runs this spec in a browser (`isNode` guard); here the
//   element is a server DOM node (`SElement`).
// * `state(1 as any as string, ...)` → `state('1', ...)` (state names are
//   strings in Dart).
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_transition_instruction.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_trigger.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/browser/util.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

import '../shared.dart';

void describe(String name, void Function() body) => t.group(name, body);

void main() {
  describe('AnimationTrigger', () {
    late SDocument document;
    late SElement element;
    setUp(() {
      document = SDocument();
      element = SElement('div');
      document.body.appendChild(element);
    });

    tearDown(() {
      element.remove();
    });

    describe('trigger validation', () {
      test('should group errors together for an animation trigger', () {
        expect(() {
          makeTrigger('myTrigger', const [transition('12345', animate(3333))]);
        }, throwsErrorMatching(RegExp('NG03403: Animation parsing for the myTrigger trigger have failed')));
      });

      test('should throw an error when a transition within a trigger contains an invalid expression', () {
        expect(() {
          makeTrigger('name', const [transition('somethingThatIsWrong', animate(3333))]);
        },
            throwsErrorMatching(
                RegExp('- NG03015: The provided transition expression "somethingThatIsWrong" is not supported')));
      });

      test('should throw an error if an animation alias is used that is not yet supported', () {
        expect(() {
          makeTrigger('name', const [transition(':angular', animate(3333))]);
        }, throwsErrorMatching(RegExp('- NG03016: The transition alias value ":angular" is not supported')));
      });
    });

    describe('trigger usage', () {
      test('should construct a trigger based on the states and transition data', () {
        final result = makeTrigger('name', const [
          state('on', style({'width': 0})),
          state('off', style({'width': 100})),
          transition('on => off', animate(1000)),
          transition('off => on', animate(1000)),
        ]);

        expect(result.states['on']!.buildStyles({}, []), {'width': 0});
        expect(result.states['off']!.buildStyles({}, []), {'width': 100});
        expect(result.transitionFactories.length, 2);
      });

      test('should allow multiple state values to use the same styles', () {
        final result = makeTrigger('name', const [
          state('on, off', style({'width': 50})),
          transition('on => off', animate(1000)),
          transition('off => on', animate(1000)),
        ]);

        expect(result.states['on']!.buildStyles({}, []), {'width': 50});
        expect(result.states['off']!.buildStyles({}, []), {'width': 50});
      });

      test('should find the first transition that matches', () {
        final result = makeTrigger('name', const [
          transition('a => b', animate(1234)),
          transition('b => c', animate(5678)),
        ]);

        final trans = buildTransition(result, element, 'b', 'c')!;
        expect(trans.timelines.length, 1);
        final timeline = trans.timelines[0];
        expect(timeline.duration, 5678);
      });

      test('should find a transition with a `*` value', () {
        final result = makeTrigger('name', const [
          transition('* => b', animate(1234)),
          transition('b => *', animate(5678)),
          transition('* => *', animate(9999)),
        ]);

        var trans = buildTransition(result, element, 'b', 'c')!;
        expect(trans.timelines[0].duration, 5678);

        trans = buildTransition(result, element, 'a', 'b')!;
        expect(trans.timelines[0].duration, 1234);

        trans = buildTransition(result, element, 'c', 'c')!;
        expect(trans.timelines[0].duration, 9999);
      });

      test('should null when no results are found', () {
        final result = makeTrigger('name', const [transition('a => b', animate(1111))]);

        final trigger = result.matchTransition('b', 'a', <String, Object?>{}, {});
        expect(trigger, isNull);
      });

      test('should support bi-directional transition expressions', () {
        final result = makeTrigger('name', const [transition('a <=> b', animate(2222))]);

        final t1 = buildTransition(result, element, 'a', 'b')!;
        expect(t1.timelines[0].duration, 2222);

        final t2 = buildTransition(result, element, 'b', 'a')!;
        expect(t2.timelines[0].duration, 2222);
      });

      test('should support multiple transition statements in one string', () {
        final result = makeTrigger('name', const [transition('a => b, b => a, c => *', animate(1234))]);

        final t1 = buildTransition(result, element, 'a', 'b')!;
        expect(t1.timelines[0].duration, 1234);

        final t2 = buildTransition(result, element, 'b', 'a')!;
        expect(t2.timelines[0].duration, 1234);

        final t3 = buildTransition(result, element, 'c', 'a')!;
        expect(t3.timelines[0].duration, 1234);
      });

      describe('params', () {
        test('should support transition-level animation variable params', () {
          final result = makeTrigger('name', [
            transition(
              'a => b',
              const [
                style({'height': '{{ a }}'}),
                animate(1000, style({'height': '{{ b }}'})),
              ],
              buildParams({'a': '100px', 'b': '200px'}),
            ),
          ]);

          final trans = buildTransition(result, element, 'a', 'b')!;
          final keyframes = trans.timelines[0].keyframes;
          expect(keyframes, [
            {'height': '100px', 'offset': 0},
            {'height': '200px', 'offset': 1},
          ]);
        });

        test('should substitute variable params provided directly within the transition match', () {
          final result = makeTrigger('name', [
            transition(
              'a => b',
              const [
                style({'height': '{{ a }}'}),
                animate(1000, style({'height': '{{ b }}'})),
              ],
              buildParams({'a': '100px', 'b': '200px'}),
            ),
          ]);

          final trans =
              buildTransition(result, element, 'a', 'b', const AnimationOptions(), buildParams({'a': '300px'}))!;

          final keyframes = trans.timelines[0].keyframes;
          expect(keyframes, [
            {'height': '300px', 'offset': 0},
            {'height': '200px', 'offset': 1},
          ]);
        });
      });

      test('should match `true` and `false` given boolean values', () {
        final result = makeTrigger('name', const [
          state('false', style({'color': 'red'})),
          state('true', style({'color': 'green'})),
          transition('true <=> false', animate(1234)),
        ]);

        final trans = buildTransition(result, element, false, true)!;
        expect(trans.timelines[0].duration, 1234);
      });

      test('should match `1` and `0` given boolean values', () {
        final result = makeTrigger('name', const [
          state('0', style({'color': 'red'})),
          state('1', style({'color': 'green'})),
          transition('1 <=> 0', animate(4567)),
        ]);

        final trans = buildTransition(result, element, false, true)!;
        expect(trans.timelines[0].duration, 4567);
      });

      test(
          'should match `true` and `false` state styles on a `1 <=> 0` boolean transition given boolean '
          'values', () {
        final result = makeTrigger('name', const [
          state('false', style({'color': 'red'})),
          state('true', style({'color': 'green'})),
          transition('1 <=> 0', animate(4567)),
        ]);

        final trans = buildTransition(result, element, false, true)!;
        expect(trans.timelines[0].keyframes, [
          {'offset': 0, 'color': 'red'},
          {'offset': 1, 'color': 'green'},
        ]);
      });

      test(
          'should match `1` and `0` state styles on a `true <=> false` boolean transition given boolean '
          'values', () {
        final result = makeTrigger('name', const [
          state('0', style({'color': 'orange'})),
          state('1', style({'color': 'blue'})),
          transition('true <=> false', animate(4567)),
        ]);

        final trans = buildTransition(result, element, false, true)!;
        expect(trans.timelines[0].keyframes, [
          {'offset': 0, 'color': 'orange'},
          {'offset': 1, 'color': 'blue'},
        ]);
      });

      test('should treat numeric values (disguised as strings) as proper state values', () {
        final result = makeTrigger('name', const [
          state('1', style({'opacity': 0})),
          state('0', style({'opacity': 0})),
          transition('* => *', animate(1000)),
        ]);

        expect(() {
          buildTransition(result, element, false, true)!;
        }, returnsNormally);
      });

      describe('aliases', () {
        test('should alias the :enter transition as void => *', () {
          final result = makeTrigger('name', const [transition(':enter', animate(3333))]);

          final trans = buildTransition(result, element, 'void', 'something')!;
          expect(trans.timelines[0].duration, 3333);
        });

        test('should alias the :leave transition as * => void', () {
          final result = makeTrigger('name', const [transition(':leave', animate(3333))]);

          final trans = buildTransition(result, element, 'something', 'void')!;
          expect(trans.timelines[0].duration, 3333);
        });
      });
    });
  });
}

AnimationTransitionInstruction? buildTransition(
  AnimationTrigger trigger,
  Object element,
  Object? fromState,
  Object? toState, [
  AnimationOptions? fromOptions,
  AnimationOptions? toOptions,
]) {
  final params = toOptions?.params ?? <String, Object?>{};
  final trans = trigger.matchTransition(fromState, toState, element, params);
  if (trans != null) {
    final driver = MockAnimationDriver();
    return trans.build(
      driver,
      element,
      fromState,
      toState,
      ENTER_CLASSNAME,
      LEAVE_CLASSNAME,
      fromOptions,
      toOptions,
    );
  }
  return null;
}

AnimationOptions buildParams(Map<String, Object?> params) => AnimationOptions(params: params);
