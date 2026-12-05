/**
 * Runs the e2e suite in a downloaded VS Code with the Dart extension (a
 * declared dependency of this extension) and the fixture package in
 * test-workspace/ opened.
 *
 *   npm run test:e2e
 *
 * Environment: VSCODE_VERSION (default "stable"), DART (default "dart" from
 * PATH). On Linux CI run under xvfb-run.
 */

import * as cp from 'node:child_process';
import * as path from 'node:path';

import {downloadAndUnzipVSCode, resolveCliArgsFromVSCodeExecutablePath, runTests} from '@vscode/test-electron';

/** editors/vscode (this file runs from out/test/e2e). */
const extensionDevelopmentPath = path.resolve(__dirname, '../../..');
const workspace = path.join(extensionDevelopmentPath, 'test/e2e/test-workspace');
const isWindows = process.platform === 'win32';

function run(command: string, args: string[], cwd?: string): void {
  const result = cp.spawnSync(command, args, {cwd, stdio: 'inherit', shell: isWindows});
  if (result.status !== 0) {
    throw new Error(`${command} ${args.join(' ')} failed (${result.error ?? `exit code ${result.status}`})`);
  }
}

async function main(): Promise<void> {
  // The server runs `dart run ngx_next:ngx language-server` in the fixture
  // package, which depends on this repository's ngx_next by path.
  run(process.env['DART'] ?? 'dart', ['pub', 'get'], workspace);

  const vscodeExecutablePath = await downloadAndUnzipVSCode(process.env['VSCODE_VERSION'] ?? 'stable');
  // Same extensions directory runTests uses (.vscode-test/extensions).
  const [cli, ...cliArgs] = resolveCliArgsFromVSCodeExecutablePath(vscodeExecutablePath);
  run(cli, [...cliArgs, '--install-extension', 'Dart-Code.dart-code']);

  await runTests({
    vscodeExecutablePath,
    extensionDevelopmentPath,
    extensionTestsPath: path.join(__dirname, 'suite', 'index'),
    launchArgs: [
      workspace,
      // Not --disable-extensions: Dart-Code is an extensionDependency.
      '--disable-workspace-trust',
      '--disable-gpu',
      '--no-sandbox',
      '--disable-dev-shm-usage',
    ],
  });
}

main().catch((err) => {
  console.error('Failed to run the e2e tests:', err);
  process.exit(1);
});
