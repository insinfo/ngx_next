// Ported from angular/packages/compiler/test/i18n/serializers/placeholder_spec.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'package:ngx_next/src/compiler/i18n/serializers/placeholder.dart';
import 'package:test/test.dart';

void main() {
  group('PlaceholderRegistry', () {
    late PlaceholderRegistry reg;

    setUp(() {
      reg = PlaceholderRegistry();
    });

    group('tag placeholder', () {
      test('should generate names for well known tags', () {
        expect(reg.getStartTagPlaceholderName('p', {}, false), 'START_PARAGRAPH');
        expect(reg.getCloseTagPlaceholderName('p'), 'CLOSE_PARAGRAPH');
      });

      test('should generate names for custom tags', () {
        expect(reg.getStartTagPlaceholderName('my-cmp', {}, false), 'START_TAG_MY-CMP');
        expect(reg.getCloseTagPlaceholderName('my-cmp'), 'CLOSE_TAG_MY-CMP');
      });

      test('should generate the same name for the same tag', () {
        expect(reg.getStartTagPlaceholderName('p', {}, false), 'START_PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {}, false), 'START_PARAGRAPH');
      });

      test('should be case sensitive for tag name', () {
        expect(reg.getStartTagPlaceholderName('p', {}, false), 'START_PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('P', {}, false), 'START_PARAGRAPH_1');
        expect(reg.getCloseTagPlaceholderName('p'), 'CLOSE_PARAGRAPH');
        expect(reg.getCloseTagPlaceholderName('P'), 'CLOSE_PARAGRAPH_1');
      });

      test('should generate the same name for the same tag with the same attributes', () {
        expect(reg.getStartTagPlaceholderName('p', {'foo': 'a', 'bar': 'b'}, false), 'START_PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {'foo': 'a', 'bar': 'b'}, false), 'START_PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {'bar': 'b', 'foo': 'a'}, false), 'START_PARAGRAPH');
      });

      test('should generate different names for the same tag with different attributes', () {
        expect(reg.getStartTagPlaceholderName('p', {'foo': 'a', 'bar': 'b'}, false), 'START_PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {'foo': 'a'}, false), 'START_PARAGRAPH_1');
      });

      test('should be case sensitive for attributes', () {
        expect(reg.getStartTagPlaceholderName('p', {'foo': 'a', 'bar': 'b'}, false), 'START_PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {'fOo': 'a', 'bar': 'b'}, false), 'START_PARAGRAPH_1');
        expect(reg.getStartTagPlaceholderName('p', {'fOo': 'a', 'bAr': 'b'}, false), 'START_PARAGRAPH_2');
      });

      test('should support void tags', () {
        expect(reg.getStartTagPlaceholderName('p', {}, true), 'PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {}, true), 'PARAGRAPH');
        expect(reg.getStartTagPlaceholderName('p', {'other': 'true'}, true), 'PARAGRAPH_1');
      });
    });

    group('arbitrary placeholders', () {
      test('should generate the same name given the same name and content', () {
        expect(reg.getPlaceholderName('name', 'content'), 'NAME');
        expect(reg.getPlaceholderName('name', 'content'), 'NAME');
      });

      test('should generate a different name given different content', () {
        expect(reg.getPlaceholderName('name', 'content1'), 'NAME');
        expect(reg.getPlaceholderName('name', 'content2'), 'NAME_1');
        expect(reg.getPlaceholderName('name', 'content3'), 'NAME_2');
      });

      test('should generate a different name given different names', () {
        expect(reg.getPlaceholderName('name1', 'content'), 'NAME1');
        expect(reg.getPlaceholderName('name2', 'content'), 'NAME2');
      });
    });

    group('block placeholders', () {
      test('should generate placeholders for a plain block', () {
        expect(reg.getStartBlockPlaceholderName('if', []), 'START_BLOCK_IF');
        expect(reg.getCloseBlockPlaceholderName('if'), 'CLOSE_BLOCK_IF');
      });

      test('should generate placeholders for a block with spaces in its name', () {
        expect(reg.getStartBlockPlaceholderName('else if', []), 'START_BLOCK_ELSE_IF');
        expect(reg.getCloseBlockPlaceholderName('else if'), 'CLOSE_BLOCK_ELSE_IF');
      });
    });
  });
}
