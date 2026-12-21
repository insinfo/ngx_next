// Entry point of the Angular 22 side of benchmark/three_way: bootstraps the
// js-framework-benchmark app into <js-bench> (the first render that the
// cold-load measurement waits for), zoneless, then publishes the harness of
// bench.ts. The Dart side is ngx_app/web/main.dart.
import {provideZonelessChangeDetection} from '@angular/core';
import {bootstrapApplication} from '@angular/platform-browser';

import {installBench} from './bench';
import {JsBenchmarkApp} from './components';

bootstrapApplication(JsBenchmarkApp, {providers: [provideZonelessChangeDetection()]})
  .then(() => installBench('angular'))
  .catch((e: unknown) => console.error(e));
