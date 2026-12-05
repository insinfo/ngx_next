// Ported from angular/packages/compiler/test/ml_parser/inline_comment_spec.ts

import 'package:ngx_next/src/compiler/ml_parser/ast.dart' as html;
import 'package:ngx_next/src/compiler/ml_parser/parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/tags.dart';
import 'package:test/test.dart';

class _TestTagDefinition implements TagDefinition {
  @override
  bool get closedByParent => false;
  @override
  String? get implicitNamespacePrefix => null;
  @override
  bool get isVoid => false;
  @override
  bool get ignoreFirstLf => false;
  @override
  bool get canSelfClose => false;
  @override
  bool get preventNamespaceInheritance => false;
  @override
  bool isClosedByChild(String name) => false;
  @override
  TagContentType getContentType([String? prefix]) =>
      TagContentType.PARSABLE_DATA;
}

void main() {
  group('Inline comments in attributes', () {
    final parser = Parser((tagName) => _TestTagDefinition());

    test('should ignore single line comments between attributes', () {
      final source =
          '\n      <div \n        // comment 1\n        attr1="value1"\n        // comment 2\n        attr2="value2"\n      ></div>\n    ';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 2);
      expect(element.attrs[0].name, 'attr1');
      expect(element.attrs[1].name, 'attr2');
    });

    test('should ignore single line comments between inputs and outputs', () {
      final source =
          '\n      <div \n        // comment 1\n        [input]="value1"\n        // comment 2\n        (output)="handler()"\n      ></div>\n    ';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 2);
      expect(element.attrs[0].name, '[input]');
      expect(element.attrs[1].name, '(output)');
    });

    test('should ignore single line comments at the end of tag', () {
      final source = '<div attr1="value1" // comment \n    ></div>';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 1);
      expect(element.attrs[0].name, 'attr1');
    });

    test('should handle commented out attribute', () {
      final source = '<div /* attr1="value1" */ attr2="value2"></div>';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 1);
      expect(element.attrs[0].name, 'attr2');
    });

    test('should comment an attribute with a // on a new line', () {
      final source = '<div\n    // attr1="value1"\n    attr2="value2"></div>';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 1);
      expect(element.attrs[0].name, 'attr2');
    });

    test('should ignore multi-line comments between attributes', () {
      final source =
          '\n      <div \n        /* comment 1 */\n        attr1="value1"\n        /* \n           comment 2 \n           spanning multiple lines\n        */\n        attr2="value2"\n      ></div>\n    ';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 2);
      expect(element.attrs[0].name, 'attr1');
      expect(element.attrs[1].name, 'attr2');
    });

    test('should ignore multi-line comments at the end of tag', () {
      final source = '<div attr1="value1" /* comment */ ></div>';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 1);
      expect(element.attrs[0].name, 'attr1');
    });

    test('should handle * inside multi-line comments', () {
      final source =
          '<div attr1="value1" /* comment with * inside */ attr2="value2"></div>';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 2);
      expect(element.attrs[0].name, 'attr1');
      expect(element.attrs[1].name, 'attr2');
    });

    test('should maintain correct source spans with comments', () {
      final source = '<div attr1="a" /* comment */ attr2="b"></div>';
      final result = parser.parse(source, 'url');
      expect(result.errors.length, 0);
      final element = result.rootNodes.whereType<html.Element>().first;
      expect(element.attrs.length, 2);

      final attr1 = element.attrs[0];
      expect(attr1.name, 'attr1');
      expect(attr1.sourceSpan.start.offset, 5);
      expect(attr1.sourceSpan.end.offset, 14);

      final attr2 = element.attrs[1];
      expect(attr2.name, 'attr2');
      expect(attr2.sourceSpan.start.offset, 29);
      expect(attr2.sourceSpan.end.offset, 38);
    });
  });
}
