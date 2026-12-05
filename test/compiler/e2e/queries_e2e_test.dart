// End-to-end: view and content queries (signal and decorator forms),
// compiled by the ngx builder and run with the server renderer.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:ngx_next/src/cli/build.dart';
import 'package:test/test.dart';

import 'fixture_support.dart';

void main() {
  late Directory dir;
  late List<String> out;

  setUpAll(() async {
    dir = setUpFixture('fixture_queries');
    final stats = Builder(BuildOptions(root: dir, dirs: const ['lib', 'bin'])).build();
    expect(stats.errors, 0, reason: 'ngx build reported errors: ${stats.diagnostics}');
    final run = await Process.run(Platform.resolvedExecutable, ['run', 'bin/main.dart'], workingDirectory: dir.path);
    if (run.exitCode != 0) {
      final gen = File('${dir.path}/lib/app.ngx.dart');
      fail('app failed (${run.exitCode}):\n${run.stdout}\n${run.stderr}\n'
          '${gen.existsSync() ? gen.readAsStringSync() : ''}');
    }
    // `print` ends lines with CRLF on Windows.
    out = (run.stdout as String).replaceAll('\r\n', '\n').split('---\n');
  });

  tearDownAll(() {
    if (Platform.environment['NGX_KEEP_E2E'] == null) dir.deleteSync(recursive: true);
  });

  test('view queries: refs, types, read options and signals', () {
    final r = out[0];
    expect(r, contains('inputs: a,b\n'));
    expect(r, contains('first: a\n'));
    expect(r, contains('items: s1,s2,x,y,t1,t2,nested,t3\n'));
    expect(r, contains('itemList: s1,s2,x,y,t1,t2,nested,t3\n'));
    expect(r, contains('named: s1\n'));
    expect(r, contains('missing: null\n'));
    expect(r, contains('itEl: s1\n'));
    expect(r, contains('tpl: true vcr: true\n'));
  });

  test('static queries resolve before ngOnInit, dynamic ones by ngAfterViewInit', () {
    final r = out[0];
    expect(r, contains('init: static=s1 dynamic=true\n'));
    expect(r, contains('viewInit: items=8\n'));
  });

  test('content queries: direct children, descendants and @if blocks', () {
    final r = out[0];
    expect(r, contains('tabs: t1,t2,t3\n'));
    expect(r, contains('deep: t1,t2,nested,t3\n'));
    expect(r, contains('firstTab: t1\n'));
    expect(r, contains('marker: div\n'));
    expect(r, contains('all: t1,t2,nested,t3\n'));
    expect(r, contains('firstItem: t1\n'));
    expect(r, contains('contentInit: t1,t2,nested,t3\n'));
    // The child template reads the signal queries.
    expect(r, contains('>3/4</p>'));
  });

  test('queries follow embedded views created and destroyed by control flow', () {
    final r = out[1];
    expect(r, contains('items: s1,y,z,w,t1,t2,nested\n'));
    expect(r, contains('itemList: s1,y,z,w,t1,t2,nested\n'));
    expect(r, contains('tabs: t1,t2\n'));
    expect(r, contains('deep: t1,t2,nested\n'));
    expect(r, contains('all: t1,t2,nested\n'));
    expect(r, contains('changes: 1\n'));
    expect(r, contains('>2/3</p>'));
  });

  test('ViewContainerRef read by a query renders a queried TemplateRef', () {
    final r = out[2];
    expect(r, matches(RegExp(r'<div [^>]*></div><b [^>]*>stamped</b>')));
    // Views from a foreign container do not change the queries.
    expect(r, contains('items: s1,y,z,w,t1,t2,nested\n'));
    expect(r, contains('changes: 1\n'));
  });
}
