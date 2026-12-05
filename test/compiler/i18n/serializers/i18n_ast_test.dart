// Ported from angular/packages/compiler/test/i18n/serializers/i18n_ast_spec.ts
//
// Copyright Google LLC All Rights Reserved.
//
// Use of this source code is governed by an MIT-style license that can be
// found in the LICENSE file at https://angular.dev/license

import 'package:ngx_next/src/compiler/i18n/digest.dart';
import 'package:ngx_next/src/compiler/i18n/extractor_merger.dart';
import 'package:ngx_next/src/compiler/i18n/i18n_ast.dart' as i18n;
import 'package:ngx_next/src/compiler/ml_parser/html_parser.dart';
import 'package:ngx_next/src/compiler/ml_parser/lexer.dart';
import 'package:ngx_next/src/compiler/parse_util.dart';
import 'package:test/test.dart';

/// TS `_extractMessages` of i18n_parser_spec.ts.
List<i18n.Message> _extractMessages(
  String html, [
  List<String> implicitTags = const <String>[],
  Map<String, List<String>> implicitAttrs = const <String, List<String>>{},
  bool preserveSignificantWhitespace = true,
]) {
  final htmlParser = HtmlParser();
  final parseResult =
      htmlParser.parse(html, 'extractor spec', const TokenizeOptions(tokenizeExpansionForms: true));
  if (parseResult.errors.length > 1) {
    throw StateError('unexpected parse errors: ${parseResult.errors.join('\n')}');
  }

  return extractMessages(
    parseResult.rootNodes,
    implicitTags,
    implicitAttrs,
    preserveSignificantWhitespace,
  ).messages;
}

class _RecurseVisitor extends i18n.RecurseVisitor {
  int textCount = 0;
  int phCount = 0;
  int icuPhCount = 0;

  @override
  Object? visitText(i18n.Text text, [Object? context]) {
    textCount++;
    return null;
  }

  @override
  Object? visitPlaceholder(i18n.Placeholder ph, [Object? context]) {
    phCount++;
    return null;
  }

  @override
  Object? visitIcuPlaceholder(i18n.IcuPlaceholder ph, [Object? context]) {
    icuPhCount++;
    return null;
  }
}

void main() {
  group('i18n AST', () {
    group('CloneVisitor', () {
      test('should clone an AST', () {
        final messages = _extractMessages(
          '<div i18n="m|d">b{count, plural, =0 {{sex, select, male {m}}}}a</div>',
        );
        final nodes = messages[0].nodes;
        final text = serializeNodes(nodes).join('');
        expect(
          text,
          'b<ph icu name="ICU">{count, plural, =0 {[{sex, select, male {[m]}}]}}</ph>a',
        );
        final visitor = i18n.CloneVisitor();
        final cloneNodes = [for (final n in nodes) n.visit(visitor)! as i18n.Node];
        expect(serializeNodes(nodes), serializeNodes(cloneNodes));
        for (var i = 0; i < nodes.length; i++) {
          // TS `toEqual` (deep equality): same type, same serialization and same span.
          expect(cloneNodes[i].runtimeType, nodes[i].runtimeType);
          expect(serializeNodes([cloneNodes[i]]), serializeNodes([nodes[i]]));
          expect(cloneNodes[i].sourceSpan, same(nodes[i].sourceSpan));
          expect(cloneNodes[i], isNot(same(nodes[i])));
        }
      });
    });

    group('RecurseVisitor', () {
      test('should visit all nodes', () {
        // TS passes `null!` spans; Dart spans are non-nullable, so an empty span is used.
        final file = ParseSourceFile('', '');
        final loc = ParseLocation(file, 0, 0, 0);
        final span = ParseSourceSpan(loc, loc);
        final visitor = _RecurseVisitor();
        final container = i18n.Container(
          [
            i18n.Text('', span),
            i18n.Placeholder('', '', span),
            i18n.IcuPlaceholder(i18n.Icu('', '', {}, span), '', span),
          ],
          span,
        );
        final tag = i18n.TagPlaceholder('', {}, '', '', [container], false, span, null, null);
        final icu = i18n.Icu('', '', {'tag': tag}, span);

        icu.visit(visitor);
        expect(visitor.textCount, 1);
        expect(visitor.phCount, 1);
        expect(visitor.icuPhCount, 1);
      });
    });
  });
}
