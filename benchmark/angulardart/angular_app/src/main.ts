// benchmark/runtime/web/main.dart in Angular 22: runs the suite in the page
// opened by benchmark/angulardart/runtime_bench.dart and POSTs the results
// as JSON to `/results`.
import {isDevMode} from '@angular/core';

import {runSuite} from './suite';

async function main(): Promise<void> {
  const params = new URL(window.location.href).searchParams;
  const compiler = params.get('compiler') ?? 'unknown';
  const log = document.body.appendChild(document.createElement('pre'));
  const writeLine = (line: string) => (log.textContent += `${line}\n`);
  const mode = isDevMode() ? 'dev' : 'prod';
  writeLine(`Angular runtime benchmarks: ${compiler}, ${mode} mode`);
  let report: unknown;
  try {
    const results = await runSuite(Number(params.get('warmup') ?? '5'), Number(params.get('iterations') ?? '15'),
        params.get('filter'), writeLine);
    report = {platform: compiler, mode, userAgent: navigator.userAgent, results};
  } catch (e) {
    writeLine(`${e}\n${(e as Error).stack}`);
    report = {platform: compiler, error: `${e}\n${(e as Error).stack}`};
  }
  await fetch('/results', {method: 'POST', body: JSON.stringify(report)});
}

main();
