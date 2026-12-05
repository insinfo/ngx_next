// Port of angular/packages/language-service/src/outlining_spans.ts:
// folding ranges for control-flow and defer blocks (from the end of the
// block header to just before the closing brace), plus (ngx) elements whose
// start and end tags are on different lines.
library;

import '../compiler/parse_util.dart';
import '../compiler/render3/r3_ast.dart' as t;
import 'api.dart';
import 'template_analysis.dart';
import 'template_target.dart';

List<LsRange> getOutliningSpans(ComponentAnalysis a) {
  final out = <LsRange>[];
  walkTemplate(a.nodes, (n) {
    if (n case final t.BlockNode block) {
      if (n is t.IfBlock || n is t.SwitchBlockCase) return;
      ParseSourceSpan main = block.sourceSpan;
      if (n is t.ForLoopBlock) main = n.mainBlockSpan;
      if (n is t.DeferredBlock) main = n.mainBlockSpan;
      if (n is t.BoundaryBlock) main = n.mainBlockSpan;
      final start = block.startSourceSpan.end.offset;
      final end = main.end.offset - 1;
      if (end > start) out.add(a.range(start, end));
    } else if (n is t.Element) {
      // ngx extension: Angular leaves element folding to the HTML language
      // service, which does not run on inline templates in Dart files.
      final endSpan = n.endSourceSpan;
      if (endSpan == null || n.isSelfClosing || identical(endSpan, n.startSourceSpan)) return;
      final start = n.startSourceSpan.end.offset;
      final end = endSpan.start.offset;
      if (end > start) {
        final r = a.range(start, end);
        if (r.end.line > r.start.line) out.add(r);
      }
    }
  });
  return out;
}
