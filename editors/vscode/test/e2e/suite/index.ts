/** Entry point loaded by VS Code (`extensionTestsPath`). */

import * as fs from 'node:fs';
import * as path from 'node:path';

import {runRegisteredTests} from './harness';

export async function run(): Promise<void> {
  for (const file of fs.readdirSync(__dirname).filter((f) => f.endsWith('.test.js')).sort()) {
    require(path.join(__dirname, file));
  }
  const failures = await runRegisteredTests();
  if (failures > 0) {
    throw new Error(`${failures} e2e test(s) failed`);
  }
}
