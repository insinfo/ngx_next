// The server as a real process: LSP framing over stdin/stdout, stray
// print()s kept off the protocol stream, cancellation of queued requests while
// a request blocks the isolate, and exit codes.
@Timeout(Duration(minutes: 2))
library;

import 'dart:io';

import 'package:ngx_next/src/language_server/json_rpc.dart';
import 'package:ngx_next/src/language_server/uri.dart';
import 'package:test/test.dart';

import '../compiler/e2e/fixture_support.dart';
import 'support/lsp_test_client.dart';

/// `dart test` runs from the package root.
final fakeServerSource = File('test/language_server/support/fake_server_main.dart').absolute.path;

void main() {
  late Directory tmp;
  late LspTestClient client;

  // The fake server compiled once to a kernel snapshot: spawning the source
  // would compile the whole language server in every process (seconds under
  // load), racing the request timeouts.
  late Directory snapshotDir;
  late String fakeServer;
  setUpAll(() async {
    snapshotDir = Directory.systemTemp.createTempSync('ngx_ls_snapshot_');
    fakeServer = '${snapshotDir.path}/fake_server.dill';
    final compile =
        await Process.run(Platform.resolvedExecutable, ['compile', 'kernel', fakeServerSource, '-o', fakeServer]);
    if (compile.exitCode != 0) fail('dart compile kernel failed:\n${compile.stdout}\n${compile.stderr}');
  });
  tearDownAll(() => deleteUsedDirectory(snapshotDir));

  setUp(() => tmp = Directory.systemTemp.createTempSync('ngx_ls_process_'));

  tearDown(() async {
    await client.close();
    await deleteUsedDirectory(tmp);
  });

  test('serves over stdio; print() output goes to stderr; clean shutdown exits 0', () async {
    final pkg = createPackage(tmp, 'app', {});
    // The fake service print()s from openFile when NGX_FAKE_PRINT is set.
    client = await LspTestClient.spawn(
      [fakeServer, '--stdio', '--diagnosticsDelay', '10'],
      environment: {'NGX_FAKE_PRINT': '1'},
    );

    final result = await client.initialize(workspaceFolders: [pkg.path]);
    expect((result['serverInfo']! as Map)['name'], 'ngx-language-server');
    final path = pathIn(pkg, 'lib/a.html');
    client.didOpen(path, '<p>unknownProp é😀</p>');
    final diagnostics = await client.diagnosticsFor(pathToUri(path));
    expect((diagnostics['diagnostics']! as List).single, containsPair('code', 'NG8002'));
    await client.shutdownAndExit();
    expect(await client.exitCode, 0);
    expect(client.stderrOutput.join(), contains('fake: openFile $path'));
  });

  test('a request queued behind a blocking one can be cancelled', () async {
    final pkg = createPackage(tmp, 'app', {});
    client = await LspTestClient.spawn([fakeServer]);
    await client.initialize(workspaceFolders: [pkg.path]);
    final path = pathIn(pkg, 'lib/a.html');
    client.didOpen(path, 'SLOW name');
    final slow = client.request('textDocument/hover', {'textDocument': textDocument(path), 'position': pos(0, 1)});
    // Sent while the server is blocked in the slow hover (300ms).
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final id = client.nextId();
    final queued = client.requestRaw('textDocument/hover', {'textDocument': textDocument(path), 'position': pos(0, 6)}, id);
    client.notify(r'$/cancelRequest', {'id': id});
    expect(await slow, isNotNull);
    final response = await queued;
    expect((response['error']! as Map)['code'], ErrorCodes.requestCancelled);
    await client.shutdownAndExit();
    expect(await client.exitCode, 0);
  });

  test('exits with 1 when stdin closes without shutdown, 64 on bad options', () async {
    client = await LspTestClient.spawn([fakeServer]);
    await client.initialize();
    await client.close();
    expect(await client.exitCode, 1);

    final bad = await Process.run(Platform.resolvedExecutable, [fakeServer, '--diagnosticsDelay', 'soon']);
    expect(bad.exitCode, 64);
    expect(bad.stderr, contains('Usage: ngx language-server'));
    final help = await Process.run(Platform.resolvedExecutable, [fakeServer, '--help']);
    expect(help.exitCode, 0);
    expect(help.stdout, contains('--logFile'));
  });
}
