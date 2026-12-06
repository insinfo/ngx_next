// Port of angular/packages/animations/browser/test/render/timeline_animation_engine_spec.ts.
//
// Angular runs these specs in the browser only; here they run in the VM
// over the server DOM (`AnimationDom.platform`) with the MockAnimationDriver.
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/style_normalization/animation_style_normalizer.dart';
import 'package:ngx_next/src/animations/browser/render/animation_dom.dart';
import 'package:ngx_next/src/animations/browser/render/animation_driver.dart';
import 'package:ngx_next/src/animations/browser/render/shared.dart';
import 'package:ngx_next/src/animations/browser/render/timeline_animation_engine.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:ngx_next/src/animations/players/animation_player.dart';
import 'package:ngx_next/src/platform/server/dom.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

void describe(String name, void Function() body) => t.group(name, body);

final AnimationDom dom = AnimationDom.platform;

void main() {
  final defaultDriver = MockAnimationDriver();

  TimelineAnimationEngine makeEngine(Object? body, [AnimationDriver? driver, AnimationStyleNormalizer? normalizer]) {
    return TimelineAnimationEngine(
      body,
      driver ?? defaultDriver,
      normalizer ?? const NoopAnimationStyleNormalizer(),
    );
  }

  describe('TimelineAnimationEngine', () {
    late SDocument document;
    late SElement element;

    setUp(() {
      MockAnimationDriver.log = [];
      document = SDocument();
      element = SElement('div');
      document.body.appendChild(element);
    });

    tearDown(() => element.remove());

    test('should animate a timeline', () {
      final engine = makeEngine(getBodyNode(dom, document));
      const steps = [style({'height': 100}), animate(1000, style({'height': 0}))];
      expect(MockAnimationDriver.log.length, 0);
      invokeAnimation(engine, element, steps);
      expect(MockAnimationDriver.log.length, 1);
    });

    test('should not destroy timeline-based animations after they have finished', () {
      final engine = makeEngine(getBodyNode(dom, document));

      final log = <String>[];
      void Function() capture(String value) {
        return () {
          log.add(value);
        };
      }

      const steps = [style({'height': 0}), animate(1000, style({'height': 500}))];

      final player = invokeAnimation(engine, element, steps);
      player.onDone(capture('done'));
      player.onDestroy(capture('destroy'));
      expect(log, isEmpty);

      player.finish();
      expect(log, ['done']);

      player.destroy();
      expect(log, ['done', 'destroy']);
    });

    test('should normalize the style values that are animateTransitioned within an a timeline animation', () {
      final engine = makeEngine(getBodyNode(dom, document), defaultDriver, SuffixNormalizer('-normalized'));

      const steps = [style({'width': '333px'}), animate(1000, style({'width': '999px'}))];

      final player = invokeAnimation(engine, element, steps) as MockAnimationPlayer;
      expect(player.keyframes, [
        {'width-normalized': '333px-normalized', 'offset': 0},
        {'width-normalized': '999px-normalized', 'offset': 1},
      ]);
    });

    test('should normalize `*` values', () {
      final driver = SuperMockDriver();
      final engine = makeEngine(getBodyNode(dom, document), driver);

      const steps = [style({'width': '*'}), animate(1000, style({'width': '999px'}))];
      final player = invokeAnimation(engine, element, steps) as MockAnimationPlayer;
      expect(player.keyframes, [
        {'width': '*star*', 'offset': 0},
        {'width': '999px', 'offset': 1},
      ]);
    });
  });
}

/// [steps] is an [AnimationMetadata] or a `List<AnimationMetadata>`.
AnimationPlayer invokeAnimation(TimelineAnimationEngine engine, Object element, Object steps, [String id = 'id']) {
  engine.register(id, steps);
  return engine.create(id, element);
}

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

class SuperMockDriver extends MockAnimationDriver {
  @override
  String computeStyle(Object element, String prop, [String? defaultValue]) => '*star*';
}
