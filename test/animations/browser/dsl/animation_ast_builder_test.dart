// Port of angular/packages/animations/browser/test/dsl/animation_ast_builder_spec.ts.
//
// Mapping note: Angular compares the AST object literal with `toEqual`; the
// Dart AST nodes are classes, so their fields are compared one by one.
import 'package:ngx_next/src/animations/animation_metadata.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast.dart';
import 'package:ngx_next/src/animations/browser/dsl/animation_ast_builder.dart';
import 'package:ngx_next/src/animations/browser/testing/mock_animation_driver.dart';
import 'package:ngx_next/src/animations/errors.dart';
import 'package:test/test.dart' hide group;
import 'package:test/test.dart' as t show group;

void main() {
  t.group('buildAnimationAst', () {
    test('should build the AST without any errors and warnings', () {
      final driver = MockAnimationDriver();
      final errors = <RuntimeError>[];
      final warnings = <String>[];
      final animationAst = buildAnimationAst(
        driver,
        const AnimationQueryMetadata(
          'body',
          [
            AnimationAnimateMetadata(
              AnimateTimings(delay: 0, duration: 1000, easing: 'ease-in-out'),
              AnimationStyleMetadata({'backgroundColor': '#000'}, null),
            ),
          ],
          null,
        ),
        errors,
        warnings,
      );

      expect(errors, isEmpty);
      expect(warnings, isEmpty);

      expect(animationAst, isA<QueryAst>());
      final query = animationAst as QueryAst;
      expect(query.type.index, 11);
      expect(query.selector, 'body');
      expect(query.limit, 0);
      expect(query.optional, false);
      expect(query.includeSelf, false);
      expect(query.originalSelector, 'body');
      // `options: {}`
      expect(query.options, isNotNull);
      expect(query.options!.delay, isNull);
      expect(query.options!.params, isNull);

      expect(query.animation, isA<AnimateAst>());
      final animate = query.animation as AnimateAst;
      expect(animate.type.index, 4);
      expect(animate.timings.delay, 0);
      expect(animate.timings.duration, 1000);
      expect(animate.timings.easing, 'ease-in-out');
      expect(animate.timings.dynamic, false);
      expect(animate.options, isNull);

      expect(animate.style, isA<StyleAst>());
      final style = animate.style as StyleAst;
      expect(style.type.index, 6);
      expect(style.styles, [
        {'backgroundColor': '#000'}
      ]);
      expect(style.easing, isNull);
      expect(style.offset, isNull);
      expect(style.containsDynamicStyles, false);
      expect(style.options, isNull);
      expect(style.isEmptyStep, false);
    });
  });
}
