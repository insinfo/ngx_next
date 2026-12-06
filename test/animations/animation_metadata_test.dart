// ngx tests (no Angular counterpart): the DSL builders are const classes so
// that animations can be declared in `@Component(animations: [...])`.
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

bool _isOpen(Object? fromState, Object? toState, Object? element, Map<String, Object?> params) => toState == 'open';

class _Annotation {
  const _Annotation(this.animations);
  final List<AnimationMetadata> animations;
}

@_Annotation([
  trigger('openClose', [
    state('open', style({'height': '200px'})),
    state('closed', style({'height': '100px'}), AnimationOptions(params: {'h': 1})),
    transition('open => closed', [animate('1s')]),
    transition(_isOpen, [
      group([
        query(':enter', [stagger(100, animateChild())], AnimationQueryOptions(optional: true)),
        animate(
            500,
            keyframes([
              style({'opacity': 0, 'offset': 0}),
              style({'opacity': 1, 'offset': 1})
            ])),
      ]),
      useAnimation(animation([style('*')]), AnimationOptions(delay: '1s')),
      sequence([
        style([
          '*',
          {'width': 0}
        ])
      ]),
    ]),
  ]),
])
class _Annotated {}

void main() {
  t.group('animation metadata', () {
    test('builders are usable in const contexts', () {
      const meta = _Annotation([
        trigger('t', [transition('* => *', animate(100))])
      ]);
      final trig = meta.animations.single as AnimationTriggerMetadata;
      expect(trig.type, AnimationMetadataType.trigger);
      expect(trig.name, 't');
      expect(trig.options, isNotNull);
      final tr = trig.definitions.single as AnimationTransitionMetadata;
      expect(tr.type, AnimationMetadataType.transition);
      expect(tr.expr, '* => *');
      expect((tr.animation as AnimationAnimateMetadata).timings, 100);
      expect(_Annotated, isNotNull);
    });

    test('builders produce the metadata types of Angular', () {
      expect(const style({'a': 1}).type, AnimationMetadataType.style);
      expect(const style({'a': 1}).offset, isNull);
      expect(const animate(1).styles, isNull);
      expect(const animateChild().type, AnimationMetadataType.animateChild);
      expect(const keyframes([]).type, AnimationMetadataType.keyframes);
      expect(const stagger(1, []).type, AnimationMetadataType.stagger);
      expect(const query('a', []).type, AnimationMetadataType.query);
      expect(const animation([]).type, AnimationMetadataType.reference);
      expect(const useAnimation(animation([])).type, AnimationMetadataType.animateRef);
      expect(const sequence([]).type, AnimationMetadataType.sequence);
      expect(const group([]).type, AnimationMetadataType.group);
      expect(const state('a', style('*')).type, AnimationMetadataType.state);
      expect(AnimationMetadataType.stagger.index, 12);
      expect(AUTO_STYLE, '*');
      expect(PRE_STYLE, '!');
    });
  });
}
