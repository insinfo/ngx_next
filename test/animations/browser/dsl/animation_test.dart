// Port of angular/packages/animations/browser/test/dsl/animation_spec.ts.
//
// Mapping notes:
// * Angular only runs this spec in a browser (`isNode` guard); here the
//   elements are server DOM nodes (`SElement`), which is what
//   `AnimationDom.platform` (and so `MockAnimationDriver`) operates on in the
//   VM.
// * Style object literals are Dart maps (`style({'width': 0})`); metadata
//   literals (`{type: AnimationMetadataType.Style, offset: 0, ...}`) are the
//   metadata classes (`AnimationStyleMetadata({...}, 0)`).
// * Jasmine's `describe` is [describe] (package:test's `group` clashes with
//   the `group()` DSL builder).
// * `toThrowError(/re/)` matches the error's string form (Angular's
//   `err.message`, `NG0xxxx: ...`).
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast_builder.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_timeline_instruction.dart';
import 'package:ngx_next/src/animations/browser/dsl/element_instruction_map.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

import '../shared.dart';

SElement createDiv() => SElement('div');

void describe(String name, void Function() body) => t.group(name, body);

void main() {
  describe('Animation', () {
    late SDocument document;
    late SElement rootElement;
    late SElement subElement1;
    late SElement subElement2;

    setUp(() {
      document = SDocument();
      rootElement = createDiv();
      subElement1 = createDiv();
      subElement2 = createDiv();
      document.body.appendChild(rootElement);
      rootElement.appendChild(subElement1);
      rootElement.appendChild(subElement2);
    });

    tearDown(() {
      rootElement.remove();
    });

    describe('validation', () {
      test('should throw an error if one or more but not all keyframes() styles contain offsets', () {
        const steps = animate(
            1000,
            keyframes([
              style({'opacity': 0}),
              style({'opacity': 1, 'offset': 1}),
            ]));

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp(r'Not all style\(\) steps within the declared keyframes\(\) contain offsets')));
      });

      test('should throw an error if not all offsets are between 0 and 1', () {
        var steps = const animate(
            1000,
            keyframes([
              style({'opacity': 0, 'offset': -1}),
              style({'opacity': 1, 'offset': 1}),
            ]));

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp('Please ensure that all keyframe offsets are between 0 and 1')));

        steps = const animate(
            1000,
            keyframes([
              style({'opacity': 0, 'offset': 0}),
              style({'opacity': 1, 'offset': 1.1}),
            ]));

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp('Please ensure that all keyframe offsets are between 0 and 1')));
      });

      test('should throw an error if a smaller offset shows up after a bigger one', () {
        const steps = animate(
            1000,
            keyframes([
              style({'opacity': 0, 'offset': 1}),
              style({'opacity': 1, 'offset': 0}),
            ]));

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp('Please ensure that all keyframe offsets are in order')));
      });

      test('should throw an error if any styles overlap during parallel animations', () {
        const steps = group([
          sequence([
            // 0 -> 2000ms
            style({'opacity': 0}),
            animate('500ms', style({'opacity': 0.25})),
            animate('500ms', style({'opacity': 0.5})),
            animate('500ms', style({'opacity': 0.75})),
            animate('500ms', style({'opacity': 1})),
          ]),
          animate(
              '1s 500ms',
              keyframes([
                // 0 -> 1500ms
                style({'width': 0}),
                style({'opacity': 1, 'width': 1000}),
              ])),
        ]);

        expect(() {
          validateAndThrowAnimationSequence(steps);
        },
            throwsErrorMatching(
                RegExp('The CSS property "opacity" that exists between the times of "0ms" and "2000ms" is also being '
                    'animated in a parallel animation between the times of "0ms" and "1500ms"')));
      });

      test(
          'should not throw an error if animations overlap in different query levels within different '
          'transitions', () {
        const steps = trigger('myAnimation', [
          transition(
              'a => b',
              group([
                query('h1', animate('1s', style({'opacity': 0}))),
                query('h2', animate('1s', style({'opacity': 1}))),
              ])),
          transition(
              'b => a',
              group([
                query('h1', animate('1s', style({'opacity': 0}))),
                query('h2', animate('1s', style({'opacity': 1}))),
              ])),
        ]);

        expect(() => validateAndThrowAnimationSequence(steps), returnsNormally);
      });

      test('should not allow triggers to be defined with a prefixed `@` symbol', () {
        const steps = trigger('@foo', []);

        expect(
            () => validateAndThrowAnimationSequence(steps),
            throwsErrorMatching(RegExp(
                r"animation triggers cannot be prefixed with an `@` sign \(e\.g\. trigger\('@foo', \[...\]\)\)")));
      });

      test('should throw an error if an animation time is invalid', () {
        const steps = [
          animate('500xs', style({'opacity': 1}))
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp('The provided timing value "500xs" is invalid')));

        const steps2 = [
          animate('500ms 500ms 500ms ease-out', style({'opacity': 1}))
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps2);
        }, throwsErrorMatching(RegExp('The provided timing value "500ms 500ms 500ms ease-out" is invalid')));
      });

      test('should throw if negative durations are used', () {
        const steps = [
          animate(-1000, style({'opacity': 1}))
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp('Duration values below 0 are not allowed for this animation step')));

        const steps2 = [
          animate('-1s', style({'opacity': 1}))
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps2);
        }, throwsErrorMatching(RegExp('Duration values below 0 are not allowed for this animation step')));
      });

      test('should throw if negative delays are used', () {
        const steps = [
          animate('1s -500ms', style({'opacity': 1}))
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp('Delay values below 0 are not allowed for this animation step')));

        const steps2 = [
          animate('1s -0.5s', style({'opacity': 1}))
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps2);
        }, throwsErrorMatching(RegExp('Delay values below 0 are not allowed for this animation step')));
      });

      test('should throw if keyframes() is not used inside of animate()', () {
        const steps = [keyframes([])];

        expect(() {
          validateAndThrowAnimationSequence(steps);
        }, throwsErrorMatching(RegExp(r'keyframes\(\) must be placed inside of a call to animate\(\)')));

        const steps2 = [
          group([keyframes([])])
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps2);
        }, throwsErrorMatching(RegExp(r'keyframes\(\) must be placed inside of a call to animate\(\)')));
      });

      test('should throw if dynamic style substitutions are used without defaults within state() definitions', () {
        const steps = [
          state(
              'final',
              style({
                'width': '{{ one }}px',
                'borderRadius': '{{ two }}px {{ three }}px',
              })),
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps);
        },
            throwsErrorMatching(
                RegExp(r'state\("final", ...\) must define default values for all the following style substitutions: '
                    'one, two, three')));

        const steps2 = [
          state(
              'panfinal',
              style({
                'color': '{{ greyColor }}',
                'borderColor': '1px solid {{ greyColor }}',
                'backgroundColor': '{{ redColor }}',
              }),
              AnimationOptions(params: {'redColor': 'maroon'})),
        ];

        expect(() {
          validateAndThrowAnimationSequence(steps2);
        },
            throwsErrorMatching(RegExp(
                r'state\("panfinal", ...\) must define default values for all the following style substitutions: '
                'greyColor')));
      });

      test('should provide a warning if an invalid CSS property is used in the animation', () {
        const steps = [
          animate(1000, style({'abc': '500px'}))
        ];

        expect(getValidationWarningsForAnimationSequence(steps), [
          'The following provided properties are not recognized: abc',
        ]);
      });

      test('should provide a warning if multiple invalid CSS properties are used in the animation', () {
        const steps = [
          state(
              'state',
              style({
                '123': '100px',
              })),
          style({'abc': '200px'}),
          animate(1000, style({'xyz': '300px'})),
        ];

        expect(getValidationWarningsForAnimationSequence(steps), [
          'The following provided properties are not recognized: 123, abc, xyz',
        ]);
      });

      test('should allow a vendor-prefixed property to be used in an animation sequence without throwing an error', () {
        const steps = [
          style({'webkitTransform': 'translateX(0px)'}),
          animate(1000, style({'webkitTransform': 'translateX(100px)'})),
        ];

        expect(() => validateAndThrowAnimationSequence(steps), returnsNormally);
      });

      test('should allow for old CSS properties (like transform) to be auto-prefixed by webkit', () {
        const steps = [
          style({'transform': 'translateX(-100px)'}),
          animate(1000, style({'transform': 'translateX(500px)'})),
        ];

        expect(() => validateAndThrowAnimationSequence(steps), returnsNormally);
      });
    });

    describe('keyframe building', () {
      describe('style() / animate()', () {
        test('should produce a balanced series of keyframes given a sequence of animate steps', () {
          const steps = [
            style({'width': 0}),
            animate(1000, style({'height': 50})),
            animate(1000, style({'width': 100})),
            animate(1000, style({'height': 150})),
            animate(1000, style({'width': 200})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players[0].keyframes, [
            {'height': AUTO_STYLE, 'width': 0, 'offset': 0},
            {'height': 50, 'width': 0, 'offset': 0.25},
            {'height': 50, 'width': 100, 'offset': 0.5},
            {'height': 150, 'width': 100, 'offset': 0.75},
            {'height': 150, 'width': 200, 'offset': 1},
          ]);
        });

        test('should fill in missing starting steps when a starting `style()` value is not used', () {
          const steps = [
            animate(1000, style({'width': 999}))
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players[0].keyframes, [
            {'width': AUTO_STYLE, 'offset': 0},
            {'width': 999, 'offset': 1},
          ]);
        });

        test('should merge successive style() calls together before an animate() call', () {
          const steps = [
            style({'width': 0}),
            style({'height': 0}),
            style({'width': 200}),
            style({'opacity': 0}),
            animate(1000, style({'width': 100, 'height': 400, 'opacity': 1})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players[0].keyframes, [
            {'width': 200, 'height': 0, 'opacity': 0, 'offset': 0},
            {'width': 100, 'height': 400, 'opacity': 1, 'offset': 1},
          ]);
        });

        test('should not merge in successive style() calls to the previous animate() keyframe', () {
          const steps = [
            style({'opacity': 0}),
            animate(1000, style({'opacity': 0.5})),
            style({'opacity': 0.6}),
            animate(1000, style({'opacity': 1})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final keyframes = humanizeOffsets(players[0].keyframes, 4);

          expect(keyframes, [
            {'opacity': 0, 'offset': 0},
            {'opacity': 0.5, 'offset': 0.4998},
            {'opacity': 0.6, 'offset': 0.5002},
            {'opacity': 1, 'offset': 1},
          ]);
        });

        test('should support an easing value that uses cubic-bezier(...)', () {
          const steps = [
            style({'opacity': 0}),
            animate('1s cubic-bezier(.29, .55 ,.53 ,1.53)', style({'opacity': 1})),
          ];

          final player = invokeAnimationSequence(rootElement, steps)[0];
          final firstKeyframe = player.keyframes[0];
          final firstKeyframeEasing = firstKeyframe['easing'] as String;
          expect(firstKeyframeEasing.replaceAll(RegExp(r'\s+'), ''), 'cubic-bezier(.29,.55,.53,1.53)');
        });
      });

      describe('sequence()', () {
        test('should not produce extra timelines when multiple sequences are used within each other', () {
          const steps = [
            style({'width': 0}),
            animate(1000, style({'width': 100})),
            sequence([
              animate(1000, style({'width': 200})),
              sequence([
                animate(1000, style({'width': 300}))
              ]),
            ]),
            animate(1000, style({'width': 400})),
            sequence([
              animate(1000, style({'width': 500}))
            ]),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);

          final player = players[0];
          expect(player.keyframes, [
            {'width': 0, 'offset': 0},
            {'width': 100, 'offset': 0.2},
            {'width': 200, 'offset': 0.4},
            {'width': 300, 'offset': 0.6},
            {'width': 400, 'offset': 0.8},
            {'width': 500, 'offset': 1},
          ]);
        });

        test('should create a new timeline after a sequence if group() or keyframe() commands are used within', () {
          const steps = [
            style({'width': 100, 'height': 100}),
            animate(1000, style({'width': 150, 'height': 150})),
            sequence([
              group([
                animate(1000, style({'height': 200}))
              ]),
              animate(
                  1000,
                  keyframes([
                    style({'width': 180}),
                    style({'width': 200})
                  ])),
            ]),
            animate(1000, style({'width': 500, 'height': 500})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 4);

          final finalPlayer = players[players.length - 1];
          expect(finalPlayer.keyframes, [
            {'width': 200, 'height': 200, 'offset': 0},
            {'width': 500, 'height': 500, 'offset': 1},
          ]);
        });

        test('should push the start of a sequence if a delay option is provided', () {
          const steps = [
            style({'width': '0px'}),
            animate(1000, style({'width': '100px'})),
            sequence([
              animate(1000, style({'width': '200px'}))
            ], AnimationOptions(delay: 500)),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final finalPlayer = players[players.length - 1];
          expect(finalPlayer.keyframes, [
            {'width': '100px', 'offset': 0},
            {'width': '200px', 'offset': 1},
          ]);
          expect(finalPlayer.delay, 1500);
        });

        test('should allow a float-based delay value to be used', () {
          List<AnimationMetadata> steps = const [
            animate('.75s 0.75s', style({'width': '300px'}))
          ];

          var players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);

          var p1 = players.removeLast();
          expect(p1.duration, 1500);
          expect(p1.keyframes, [
            {'width': '*', 'offset': 0},
            {'width': '*', 'offset': 0.5},
            {'width': '300px', 'offset': 1},
          ]);

          steps = const [
            style({'width': '100px'}),
            animate('.5s .5s', style({'width': '200px'})),
          ];

          players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);

          p1 = players.removeLast();
          expect(p1.duration, 1000);
          expect(p1.keyframes, [
            {'width': '100px', 'offset': 0},
            {'width': '100px', 'offset': 0.5},
            {'width': '200px', 'offset': 1},
          ]);
        });
      });

      describe('substitutions', () {
        test('should allow params to be substituted even if they are not defaulted in a reusable animation', () {
          const myAnimation = animation([
            style({'left': '{{ start }}'}),
            animate(1000, style({'left': '{{ end }}'})),
          ]);

          const steps = [
            useAnimation(myAnimation, AnimationOptions(params: {'start': '0px', 'end': '100px'}))
          ];

          final players = invokeAnimationSequence(rootElement, steps, const AnimationOptions());
          expect(players.length, 1);
          final player = players[0];

          expect(player.keyframes, [
            {'left': '0px', 'offset': 0},
            {'left': '100px', 'offset': 1},
          ]);
        });

        test('should substitute in timing values', () {
          List<AnimationTimelineInstruction> makeAnimation(String exp, AnimationOptions options) {
            final steps = [
              const style({'opacity': 0}),
              animate(exp, const style({'opacity': 1})),
            ];
            return invokeAnimationSequence(rootElement, steps, options);
          }

          var players = makeAnimation('{{ duration }}', buildParams({'duration': '1234ms'}));
          expect(players[0].duration, 1234);

          players = makeAnimation('{{ duration }}', buildParams({'duration': '9s 2s'}));
          expect(players[0].duration, 11000);

          players = makeAnimation('{{ duration }} 1s', buildParams({'duration': '1.5s'}));
          expect(players[0].duration, 2500);

          players = makeAnimation('{{ duration }} {{ delay }}', buildParams({'duration': '1s', 'delay': '2s'}));
          expect(players[0].duration, 3000);
        });

        test('should allow multiple substitutions to occur within the same style value', () {
          const steps = [
            style({'borderRadius': '100px 100px'}),
            animate(1000, style({'borderRadius': '{{ one }}px {{ two }}'})),
          ];
          final players = invokeAnimationSequence(rootElement, steps, buildParams({'one': '200', 'two': '400px'}));
          expect(players[0].keyframes, [
            {'offset': 0, 'borderRadius': '100px 100px'},
            {'offset': 1, 'borderRadius': '200px 400px'},
          ]);
        });

        test('should substitute in values that are defined as parameters for inner areas of a sequence', () {
          const steps = sequence([
            sequence([
              sequence([
                style({'height': '{{ x0 }}px'}),
                animate(1000, style({'height': '{{ x2 }}px'}))
              ], AnimationOptions(params: {'x2': '{{ x1 }}3'})),
            ], AnimationOptions(params: {'x1': '{{ x0 }}2'})),
          ], AnimationOptions(params: {'x0': '1'}));

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);
          final player = players[0];
          expect(player.keyframes, [
            {'offset': 0, 'height': '1px'},
            {'offset': 1, 'height': '123px'},
          ]);
        });

        test('should substitute in values that are defined as parameters for reusable animations', () {
          const anim = animation([
            style({'height': '{{ start }}'}),
            animate(1000, style({'height': '{{ end }}'})),
          ]);

          const steps = sequence([
            sequence([
              useAnimation(anim, AnimationOptions(params: {'start': '{{ a }}', 'end': '{{ b }}'}))
            ], AnimationOptions(params: {'a': '100px', 'b': '200px'})),
          ], AnimationOptions(params: {'a': '0px'}));

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);
          final player = players[0];
          expect(player.keyframes, [
            {'offset': 0, 'height': '100px'},
            {'offset': 1, 'height': '200px'},
          ]);
        });

        test(
            'should throw an error when an input variable is not provided when invoked and is not a default '
            'value', () {
          expect(
              () => invokeAnimationSequence(rootElement, const [
                    style({'color': '{{ color }}'})
                  ]),
              throwsErrorMatching(RegExp('Please provide a value for the animation param color')));

          expect(
              () => invokeAnimationSequence(
                  rootElement,
                  const [
                    style({'color': '{{ start }}'}),
                    animate('{{ time }}', style({'color': '{{ end }}'})),
                  ],
                  buildParams({'start': 'blue', 'end': 'red'})),
              throwsErrorMatching(RegExp('Please provide a value for the animation param time')));

          // Angular passes `{color: undefined}` and `{color: null}`: both are
          // null in Dart.
          expect(
              () => invokeAnimationSequence(
                  rootElement,
                  const [
                    style({'color': '{{ color }}'})
                  ],
                  buildParams({'color': null})),
              throwsErrorMatching(RegExp('Please provide a value for the animation param color')));
        });
      });

      describe('keyframes()', () {
        test('should produce a sub timeline when `keyframes()` is used within a sequence', () {
          const steps = [
            animate(1000, style({'opacity': 0.5})),
            animate(1000, style({'opacity': 1})),
            animate(
                1000,
                keyframes([
                  style({'height': 0}),
                  style({'height': 100}),
                  style({'height': 50})
                ])),
            animate(1000, style({'height': 0, 'opacity': 0})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 3);

          final player0 = players[0];
          expect(player0.delay, 0);
          expect(player0.keyframes, [
            {'opacity': AUTO_STYLE, 'offset': 0},
            {'opacity': 0.5, 'offset': 0.5},
            {'opacity': 1, 'offset': 1},
          ]);

          final subPlayer = players[1];
          expect(subPlayer.delay, 2000);
          expect(subPlayer.keyframes, [
            {'height': 0, 'offset': 0},
            {'height': 100, 'offset': 0.5},
            {'height': 50, 'offset': 1},
          ]);

          final player1 = players[2];
          expect(player1.delay, 3000);
          expect(player1.keyframes, [
            {'opacity': 1, 'height': 50, 'offset': 0},
            {'opacity': 0, 'height': 0, 'offset': 1},
          ]);
        });

        test('should propagate inner keyframe style data to the parent timeline if used afterwards', () {
          const steps = [
            style({'opacity': 0}),
            animate(1000, style({'opacity': 0.5})),
            animate(1000, style({'opacity': 1})),
            animate(
                1000,
                keyframes([
                  style({'color': 'red'}),
                  style({'color': 'blue'})
                ])),
            animate(1000, style({'color': 'green', 'opacity': 0})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final finalPlayer = players[players.length - 1];
          expect(finalPlayer.keyframes, [
            {'opacity': 1, 'color': 'blue', 'offset': 0},
            {'opacity': 0, 'color': 'green', 'offset': 1},
          ]);
        });

        test('should feed in starting data into inner keyframes if used in an style step beforehand', () {
          const steps = [
            animate(1000, style({'opacity': 0.5})),
            animate(
                1000,
                keyframes([
                  style({'opacity': 0.8, 'offset': 0.5}),
                  style({'opacity': 1, 'offset': 1}),
                ])),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 2);

          final topPlayer = players[0];
          expect(topPlayer.keyframes, [
            {'opacity': AUTO_STYLE, 'offset': 0},
            {'opacity': 0.5, 'offset': 1},
          ]);

          final subPlayer = players[1];
          expect(subPlayer.keyframes, [
            {'opacity': 0.5, 'offset': 0},
            {'opacity': 0.8, 'offset': 0.5},
            {'opacity': 1, 'offset': 1},
          ]);
        });

        test('should set the easing value as an easing value for the entire timeline', () {
          const steps = [
            style({'opacity': 0}),
            animate(1000, style({'opacity': 0.5})),
            animate(
                '1s ease-out',
                keyframes([
                  style({'opacity': 0.8, 'offset': 0.5}),
                  style({'opacity': 1, 'offset': 1}),
                ])),
          ];

          final player = invokeAnimationSequence(rootElement, steps)[1];
          expect(player.easing, 'ease-out');
        });

        test('should combine the starting time + the given delay as the delay value for the animated keyframes', () {
          const steps = [
            style({'opacity': 0}),
            animate(500, style({'opacity': 0.5})),
            animate(
                '1s 2s ease-out',
                keyframes([
                  style({'opacity': 0.8, 'offset': 0.5}),
                  style({'opacity': 1, 'offset': 1}),
                ])),
          ];

          final player = invokeAnimationSequence(rootElement, steps)[1];
          expect(player.delay, 2500);
        });

        test('should not leak in additional styles used later on after keyframe styles have already been declared', () {
          const steps = [
            animate(1000, style({'height': '50px'})),
            animate(
                2000,
                keyframes([
                  style({'left': '0', 'top': '0', 'offset': 0}),
                  style({'left': '40%', 'top': '50%', 'offset': 0.33}),
                  style({'left': '60%', 'top': '80%', 'offset': 0.66}),
                  style({'left': 'calc(100% - 100px)', 'top': '100%', 'offset': 1}),
                ])),
            group([
              animate('2s', style({'width': '200px'}))
            ]),
            animate('2s', style({'height': '300px'})),
            group([
              animate('2s', style({'height': '500px', 'width': '500px'}))
            ]),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 5);

          final firstPlayerKeyframes = players[0].keyframes;
          expect(firstPlayerKeyframes[0]['width'], isNull);
          expect(firstPlayerKeyframes[1]['width'], isNull);
          expect(firstPlayerKeyframes[0]['height'], AUTO_STYLE);
          expect(firstPlayerKeyframes[1]['height'], '50px');

          final keyframePlayerKeyframes = players[1].keyframes;
          expect(keyframePlayerKeyframes[0]['width'], isNull);
          expect(keyframePlayerKeyframes[0]['height'], isNull);

          final groupPlayerKeyframes = players[2].keyframes;
          expect(groupPlayerKeyframes[0]['width'], AUTO_STYLE);
          expect(groupPlayerKeyframes[1]['width'], '200px');
          expect(groupPlayerKeyframes[0]['height'], isNull);
          expect(groupPlayerKeyframes[1]['height'], isNull);

          final secondToFinalAnimatePlayerKeyframes = players[3].keyframes;
          expect(secondToFinalAnimatePlayerKeyframes[0]['width'], isNull);
          expect(secondToFinalAnimatePlayerKeyframes[1]['width'], isNull);
          expect(secondToFinalAnimatePlayerKeyframes[0]['height'], '50px');
          expect(secondToFinalAnimatePlayerKeyframes[1]['height'], '300px');

          final finalAnimatePlayerKeyframes = players[4].keyframes;
          expect(finalAnimatePlayerKeyframes[0]['width'], '200px');
          expect(finalAnimatePlayerKeyframes[1]['width'], '500px');
          expect(finalAnimatePlayerKeyframes[0]['height'], '300px');
          expect(finalAnimatePlayerKeyframes[1]['height'], '500px');
        });

        test('should respect offsets if provided directly within the style data', () {
          const steps = animate(
              1000,
              keyframes([
                style({'opacity': 0, 'offset': 0}),
                style({'opacity': 0.6, 'offset': 0.6}),
                style({'opacity': 1, 'offset': 1}),
              ]));

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);
          final player = players[0];

          expect(player.keyframes, [
            {'opacity': 0, 'offset': 0},
            {'opacity': 0.6, 'offset': 0.6},
            {'opacity': 1, 'offset': 1},
          ]);
        });

        test('should respect offsets if provided directly within the style metadata type', () {
          const steps = animate(
              1000,
              keyframes([
                AnimationStyleMetadata({'opacity': 0}, 0),
                AnimationStyleMetadata({'opacity': 0.4}, 0.4),
                AnimationStyleMetadata({'opacity': 1}, 1),
              ]));

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);
          final player = players[0];

          expect(player.keyframes, [
            {'opacity': 0, 'offset': 0},
            {'opacity': 0.4, 'offset': 0.4},
            {'opacity': 1, 'offset': 1},
          ]);
        });
      });

      describe('group()', () {
        test('should properly tally style data within a group() for use in a follow-up animate() step', () {
          const steps = [
            style({'width': 0, 'height': 0}),
            animate(1000, style({'width': 20, 'height': 50})),
            group([
              animate('1s 1s', style({'width': 200})),
              animate('1s', style({'height': 500}))
            ]),
            animate(1000, style({'width': 1000, 'height': 1000})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 4);

          final player0 = players[0];
          expect(player0.duration, 1000);
          expect(player0.keyframes, [
            {'width': 0, 'height': 0, 'offset': 0},
            {'width': 20, 'height': 50, 'offset': 1},
          ]);

          final gPlayer1 = players[1];
          expect(gPlayer1.duration, 2000);
          expect(gPlayer1.delay, 1000);
          expect(gPlayer1.keyframes, [
            {'width': 20, 'offset': 0},
            {'width': 20, 'offset': 0.5},
            {'width': 200, 'offset': 1},
          ]);

          final gPlayer2 = players[2];
          expect(gPlayer2.duration, 1000);
          expect(gPlayer2.delay, 1000);
          expect(gPlayer2.keyframes, [
            {'height': 50, 'offset': 0},
            {'height': 500, 'offset': 1},
          ]);

          final player1 = players[3];
          expect(player1.duration, 1000);
          expect(player1.delay, 3000);
          expect(player1.keyframes, [
            {'width': 200, 'height': 500, 'offset': 0},
            {'width': 1000, 'height': 1000, 'offset': 1},
          ]);
        });

        test('should support groups with nested sequences', () {
          const steps = [
            group([
              sequence([
                style({'opacity': 0}),
                animate(1000, style({'opacity': 1}))
              ]),
              sequence([
                style({'width': 0}),
                animate(1000, style({'width': 200}))
              ]),
            ]),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 2);

          final gPlayer1 = players[0];
          expect(gPlayer1.delay, 0);
          expect(gPlayer1.keyframes, [
            {'opacity': 0, 'offset': 0},
            {'opacity': 1, 'offset': 1},
          ]);

          final gPlayer2 = players[1];
          expect(gPlayer1.delay, 0);
          expect(gPlayer2.keyframes, [
            {'width': 0, 'offset': 0},
            {'width': 200, 'offset': 1},
          ]);
        });

        test('should respect delays after group entries', () {
          const steps = [
            style({'width': 0, 'height': 0}),
            animate(1000, style({'width': 50, 'height': 50})),
            group([
              animate(1000, style({'width': 100})),
              animate(1000, style({'height': 100}))
            ]),
            animate('1s 1s', style({'height': 200, 'width': 200})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 4);

          final finalPlayer = players[players.length - 1];
          expect(finalPlayer.delay, 2000);
          expect(finalPlayer.duration, 2000);
          expect(finalPlayer.keyframes, [
            {'width': 100, 'height': 100, 'offset': 0},
            {'width': 100, 'height': 100, 'offset': 0.5},
            {'width': 200, 'height': 200, 'offset': 1},
          ]);
        });

        test('should respect delays after multiple calls to group()', () {
          const steps = [
            group([
              animate('2s', style({'opacity': 1})),
              animate('2s', style({'width': '100px'}))
            ]),
            animate(2000, style({'width': 0, 'opacity': 0})),
            group([
              animate('2s', style({'opacity': 1})),
              animate('2s', style({'width': '200px'}))
            ]),
            animate(2000, style({'width': 0, 'opacity': 0})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final middlePlayer = players[2];
          expect(middlePlayer.delay, 2000);
          expect(middlePlayer.duration, 2000);

          final finalPlayer = players[players.length - 1];
          expect(finalPlayer.delay, 6000);
          expect(finalPlayer.duration, 2000);
        });

        test('should push the start of a group if a delay option is provided', () {
          const steps = [
            style({'width': '0px', 'height': '0px'}),
            animate(1500, style({'width': '100px', 'height': '100px'})),
            group([
              animate(1000, style({'width': '200px'})),
              animate(2000, style({'height': '200px'}))
            ], AnimationOptions(delay: 300)),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final finalWidthPlayer = players[players.length - 2];
          final finalHeightPlayer = players[players.length - 1];

          expect(finalWidthPlayer.delay, 1800);
          expect(finalWidthPlayer.keyframes, [
            {'width': '100px', 'offset': 0},
            {'width': '200px', 'offset': 1},
          ]);

          expect(finalHeightPlayer.delay, 1800);
          expect(finalHeightPlayer.keyframes, [
            {'height': '100px', 'offset': 0},
            {'height': '200px', 'offset': 1},
          ]);
        });
      });

      describe('query()', () {
        test('should delay the query operation if a delay option is provided (1)', () {
          const steps = [
            style({'opacity': 0}),
            animate(1000, style({'opacity': 1})),
            query(
                'div',
                [
                  style({'width': 0}),
                  animate(500, style({'width': 200}))
                ],
                AnimationQueryOptions(delay: 200)),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final finalPlayer = players[players.length - 1];
          expect(finalPlayer.delay, 1200);
        });

        test('should throw an error when an animation query returns zero elements', () {
          const steps = [
            query('somethingFake', [
              style({'opacity': 0}),
              animate(1000, style({'opacity': 1}))
            ]),
          ];

          expect(() {
            invokeAnimationSequence(rootElement, steps);
          },
              throwsErrorMatching(RegExp(r'`query\("somethingFake"\)` returned zero elements\. \(Use '
                  r'`query\("somethingFake", \{ optional: true \}\)` if you wish to allow this\.\)')));
        });

        test('should allow a query to be skipped if it is set as optional and returns zero elements', () {
          const steps = [
            query(
                'somethingFake',
                [
                  style({'opacity': 0}),
                  animate(1000, style({'opacity': 1}))
                ],
                AnimationQueryOptions(optional: true)),
          ];

          expect(() {
            invokeAnimationSequence(rootElement, steps);
          }, returnsNormally);

          const steps2 = [
            query(
                'fakeSomethings',
                [
                  style({'opacity': 0}),
                  animate(1000, style({'opacity': 1}))
                ],
                AnimationQueryOptions(optional: true)),
          ];

          expect(() {
            invokeAnimationSequence(rootElement, steps2);
          }, returnsNormally);
        });

        test('should delay the query operation if a delay option is provided (2)', () {
          const steps = [
            style({'opacity': 0}),
            animate(1300, style({'opacity': 1})),
            query(
                'div',
                [
                  style({'width': 0}),
                  animate(500, style({'width': 200}))
                ],
                AnimationQueryOptions(delay: 300)),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          final fp1 = players[players.length - 2];
          final fp2 = players[players.length - 1];
          expect(fp1.delay, 1600);
          expect(fp2.delay, 1600);
        });
      });

      describe('timing values', () {
        test('should properly combine an easing value with a delay into a set of three keyframes', () {
          const steps = <AnimationMetadata>[
            style({'opacity': 0}),
            animate('3s 1s ease-out', style({'opacity': 1})),
          ];

          final player = invokeAnimationSequence(rootElement, steps)[0];
          expect(player.keyframes, [
            {'opacity': 0, 'offset': 0},
            {'opacity': 0, 'offset': 0.25, 'easing': 'ease-out'},
            {'opacity': 1, 'offset': 1},
          ]);
        });

        test('should allow easing values to exist for each animate() step', () {
          const steps = <AnimationMetadata>[
            style({'width': 0}),
            animate('1s linear', style({'width': 10})),
            animate('2s ease-out', style({'width': 20})),
            animate('1s ease-in', style({'width': 30})),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players.length, 1);

          final player = players[0];
          expect(player.keyframes, [
            {'width': 0, 'offset': 0, 'easing': 'linear'},
            {'width': 10, 'offset': 0.25, 'easing': 'ease-out'},
            {'width': 20, 'offset': 0.75, 'easing': 'ease-in'},
            {'width': 30, 'offset': 1},
          ]);
        });

        test('should produce a top-level timeline only for the duration that is set as before a group kicks in', () {
          const steps = <AnimationMetadata>[
            style({'width': 0, 'height': 0, 'opacity': 0}),
            animate('1s', style({'width': 100, 'height': 100, 'opacity': 0.2})),
            group([
              animate('500ms 1s', style({'width': 500})),
              animate('1s', style({'height': 500})),
              sequence([
                animate(500, style({'opacity': 0.5})),
                animate(500, style({'opacity': 0.6})),
                animate(500, style({'opacity': 0.7})),
                animate(500, style({'opacity': 1})),
              ]),
            ]),
          ];

          final player = invokeAnimationSequence(rootElement, steps)[0];
          expect(player.duration, 1000);
          expect(player.delay, 0);
        });

        test(
            'should offset group() and keyframe() timelines with a delay which is the current time of the previous '
            'player when called', () {
          const steps = <AnimationMetadata>[
            style({'width': 0, 'height': 0}),
            animate('1500ms linear', style({'width': 10, 'height': 10})),
            group([
              animate(1000, style({'width': 500, 'height': 500})),
              animate(2000, style({'width': 500, 'height': 500})),
            ]),
            animate(
                1000,
                keyframes([
                  style({'width': 200}),
                  style({'width': 500})
                ])),
          ];

          final players = invokeAnimationSequence(rootElement, steps);
          expect(players[0].delay, 0); // top-level animation
          expect(players[1].delay, 1500); // first entry in group()
          expect(players[2].delay, 1500); // second entry in group()
          expect(players[3].delay, 3500); // animate(...keyframes())
        });
      });

      describe('state based data', () {
        test('should create an empty animation if there are zero animation steps', () {
          const steps = <AnimationMetadata>[];

          final fromStyles = <StyleDataMap>[
            {'background': 'blue', 'height': 100},
          ];

          final toStyles = <StyleDataMap>[
            {'background': 'red'},
          ];

          final player = invokeAnimationSequence(rootElement, steps, const AnimationOptions(), fromStyles, toStyles)[0];
          expect(player.duration, 0);
          expect(player.keyframes, <StyleDataMap>[]);
        });

        test(
            'should produce an animation from start to end between the to and from styles if there are animate '
            'steps in between', () {
          const steps = <AnimationMetadata>[animate(1000)];

          final fromStyles = <StyleDataMap>[
            {'background': 'blue', 'height': 100},
          ];

          final toStyles = <StyleDataMap>[
            {'background': 'red'},
          ];

          final players = invokeAnimationSequence(rootElement, steps, const AnimationOptions(), fromStyles, toStyles);
          expect(players[0].keyframes, [
            {'background': 'blue', 'height': 100, 'offset': 0},
            {'background': 'red', 'height': AUTO_STYLE, 'offset': 1},
          ]);
        });

        test(
            'should produce an animation from start to end between the to and from styles if there are animate '
            'steps in between with an easing value', () {
          const steps = <AnimationMetadata>[animate('1s ease-out')];

          final fromStyles = <StyleDataMap>[
            {'background': 'blue'},
          ];

          final toStyles = <StyleDataMap>[
            {'background': 'red'},
          ];

          final players = invokeAnimationSequence(rootElement, steps, const AnimationOptions(), fromStyles, toStyles);
          expect(players[0].keyframes, [
            {'background': 'blue', 'offset': 0, 'easing': 'ease-out'},
            {'background': 'red', 'offset': 1},
          ]);
        });
      });
    });
  });
}

List<StyleDataMap> humanizeOffsets(List<StyleDataMap> keyframes, [int digits = 3]) {
  return [
    for (final keyframe in keyframes)
      keyframe..['offset'] = double.parse((keyframe['offset'] as num).toStringAsFixed(digits)),
  ];
}

List<AnimationTimelineInstruction> invokeAnimationSequence(
  Object element,
  Object steps, [
  AnimationOptions locals = const AnimationOptions(),
  List<StyleDataMap> startingStyles = const [],
  List<StyleDataMap> destinationStyles = const [],
  ElementInstructionMap? subInstructions,
]) {
  final driver = MockAnimationDriver();
  return Animation(driver, steps).buildTimelines(
    element,
    startingStyles,
    destinationStyles,
    locals,
    subInstructions,
  );
}

void validateAndThrowAnimationSequence(Object steps) {
  final driver = MockAnimationDriver();
  final errors = <RuntimeError>[];
  buildAnimationAst(driver, steps, errors, []);
  if (errors.isNotEmpty) {
    throw Exception(errors.join('\n'));
  }
}

List<String> getValidationWarningsForAnimationSequence(Object steps) {
  final driver = MockAnimationDriver();
  final warnings = <String>[];
  buildAnimationAst(driver, steps, [], warnings);
  return warnings;
}

AnimationOptions buildParams(Map<String, Object?> params) => AnimationOptions(params: params);
