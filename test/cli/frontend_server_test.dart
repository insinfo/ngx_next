import 'package:ngx_next/src/cli/serve/frontend_server.dart';
import 'package:test/test.dart';

FrontendServerResult? feed(FrontendServerOutputParser p, List<String> lines) {
  FrontendServerResult? r;
  for (final l in lines) {
    final x = p.addLine(l);
    if (x != null) {
      expect(r, isNull, reason: 'only one result per answer');
      r = x;
    }
  }
  return r;
}

void main() {
  test('parses a successful compile answer with dependencies', () {
    final p = FrontendServerOutputParser()..reset(expectSources: true);
    final r = feed(p, [
      'result abc',
      'abc',
      '+file:///p/lib/a.dart',
      '-file:///p/lib/old.dart',
      'abc /p/out/app.dill 0',
    ])!;
    expect(r.crashed, isFalse);
    expect(r.outputFile, '/p/out/app.dill');
    expect(r.errorCount, 0);
    expect(r.added, ['file:///p/lib/a.dart']);
    expect(r.removed, ['file:///p/lib/old.dart']);
    expect(r.output, isEmpty);
  });

  test('collects diagnostics and the error count', () {
    final p = FrontendServerOutputParser()..reset(expectSources: true);
    final r = feed(p, [
      'stray line before the answer',
      'result k-1',
      "lib/a.dart:1:3: Error: Expected ';' after this.",
      'int x',
      'k-1',
      'k-1 /p/out/app.dill.incremental.dill 1',
    ])!;
    expect(r.errorCount, 1);
    expect(r.outputFile, '/p/out/app.dill.incremental.dill');
    expect(r.output, "lib/a.dart:1:3: Error: Expected ';' after this.\nint x\n");
  });

  test('output paths may contain spaces', () {
    final p = FrontendServerOutputParser()..reset(expectSources: true);
    final r = feed(p, ['result b', 'b', 'b /my dir/app.dill 0'])!;
    expect(r.outputFile, '/my dir/app.dill');
  });

  test('a reject is answered with a bare boundary', () {
    final p = FrontendServerOutputParser()..reset(expectSources: false);
    final r = feed(p, ['result r', 'r'])!;
    expect(r.errorCount, 0);
    expect(r.outputFile, isNull);
  });

  test('a bare boundary after the sources section is a crash', () {
    final p = FrontendServerOutputParser()..reset(expectSources: true);
    final r = feed(p, ['result c', 'Unhandled exception', 'c', 'c'])!;
    expect(r.crashed, isTrue);
    expect(r.output, contains('Unhandled exception'));
  });

  test('the parser is reusable across answers', () {
    final p = FrontendServerOutputParser()..reset(expectSources: true);
    expect(feed(p, ['result a', 'a', 'a /x.dill 0'])!.outputFile, '/x.dill');
    p.reset(expectSources: true);
    expect(feed(p, ['result b', 'b', 'b /y.dill 2'])!.errorCount, 2);
  });
}
