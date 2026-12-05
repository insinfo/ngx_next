// Ported from angular/packages/compiler/test/shadow_css/process_rules_spec.ts

import 'package:ngx_next/src/compiler/shadow_css.dart';
import 'package:test/test.dart';

/// Structural view of a [CssRule] (jasmine's `toEqual` compares fields).
List<Object> _fields(CssRule rule) =>
    <Object>[rule.selector, rule.content, rule.isBlock];

void main() {
  group('ShadowCss, processRules', () {
    group('parse rules', () {
      List<List<Object>> captureRules(String input) {
        final result = <CssRule>[];
        processRules(input, (cssRule) {
          result.add(cssRule);
          return cssRule;
        });
        return result.map(_fields).toList();
      }

      test('should work with empty css', () {
        expect(captureRules(''), isEmpty);
      });

      test('should capture a rule without body', () {
        expect(captureRules('a;'), [_fields(const CssRule('a', '', false))]);
      });

      test('should capture css rules with body', () {
        expect(captureRules('a {b}'), [_fields(const CssRule('a', 'b', true))]);
      });

      test('should capture css rules with nested rules', () {
        expect(captureRules('a {b {c}} d {e}'), [
          _fields(const CssRule('a', 'b {c}', true)),
          _fields(const CssRule('d', 'e', true)),
        ]);
      });

      test('should capture multiple rules where some have no body', () {
        expect(captureRules('@import a ; b {c}'), [
          _fields(const CssRule('@import a', '', false)),
          _fields(const CssRule('b', 'c', true)),
        ]);
      });
    });

    group('modify rules', () {
      test('should allow to change the selector while preserving whitespaces',
          () {
        expect(
          processRules(
            '@import a; b {c {d}} e {f}',
            (CssRule cssRule) =>
                CssRule('${cssRule.selector}2', cssRule.content, false),
          ),
          '@import a2; b2 {c {d}} e2 {f}',
        );
      });

      test('should allow to change the content', () {
        expect(
          processRules(
            'a {b}',
            (CssRule cssRule) =>
                CssRule(cssRule.selector, '${cssRule.content}2', false),
          ),
          'a {b2}',
        );
      });
    });
  });
}
