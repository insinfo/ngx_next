# Benchmarks

Two suites: the **compiler** (`ngx build` on synthetic apps, with an
Angular `ngc` comparison) and the **runtime** (js-framework-benchmark
operations and Angular's `tree` / `largetable` benchmarks, in the VM and in
the browser). Both are also compared with Angular 22 (TypeScript) and
classic AngularDart (`ngdart` and `ngx_dart`), see
[Angular and AngularDart comparison](#angular-and-angulardart-comparison).
The [three-way benchmark](#three-way-benchmark) compares the production
JavaScript of one OnPush app built by Angular 22, by ngx_next with dart2js
and by ngx_next with dartforge (size, cold load, runtime).

```sh
# Compiler: 100, 1k and 5k components (cold, no-op and incremental builds).
dart run benchmark/compiler/build_bench.dart [--sizes 100,1000,5000] [--runs 3] [--edits 5] [--jit] [--keep] [--json]

# The same apps compiled by Angular's ngc (needs Node.js and npm; skips otherwise).
dart run benchmark/compiler/ngc_bench.dart [--sizes 100,1000,5000] [--angular-version 22] [--work-dir <dir>]

# Runtime, Dart VM, server renderer.
dart run -Dngx.prod=true benchmark/runtime/vm.dart [--iterations 15] [--warmup 5] [--filter <name>] [--json]

# Runtime, headless Chrome, DOM renderer (dart2js -O4 and dart2wasm, prod mode).
dart run benchmark/runtime/browser.dart [--compilers dart2js,dart2wasm] [--iterations 15] [--warmup 5] [--chrome <path>]

# Sass component styles in `ngx build` / `ngx watch`: .css vs .scss styleUrls (in process).
dart run benchmark/sass/styles_bench.dart [--sizes 100,1000] [--edits 5]

# Sass (the Dart Sass 1.108.2 port): one stylesheet, cold and warm compiles.
dart run benchmark/sass/compile_bench.dart <bootstrap>/scss/bootstrap.scss [--load-path <dir>] [--runs 10] [--style compressed] [--async]

# Stylesheet minification (the esbuild 0.28.2 CSS port) against esbuild; synthetic app builds per configuration.
dart run benchmark/styles/minify_bench.dart <file.css>... [--synthetic 1000] [--runs 20] [--warmup 5] [--esbuild <node_modules/esbuild>] [--node <path>]

# Angular 22 (TypeScript; needs Node.js and npm) and classic AngularDart (ngdart 8,
# ngx_dart 9) next to ngx_next: compiler and runtime.
dart run benchmark/angulardart/compiler_bench.dart [--sizes 100,1000,5000] [--frameworks ngx_next,angular,ngdart,ngx_dart] [--runs 3] [--edits 5] [--work-dir <dir>]
dart run benchmark/angulardart/runtime_bench.dart [--frameworks ngx_next,angular,ngdart,ngx_dart] [--compilers dart2js,dart2wasm] [--rounds 1] [--chrome <path>]

# End-to-end pipelines (type-checked, to JavaScript, dev server, editor loop) and
# which tool reports which template error.
dart run benchmark/angulardart/pipeline_bench.dart [--sizes 100,1000,5000] [--frameworks ngx_next,angular,ngdart] [--steps check,js,dev,ide] [--runs 3] [--js-runs <n>] [--edits 3] [--work-dir <dir>] [--json-out <file>]
dart run benchmark/angulardart/error_matrix.dart [--frameworks ngx_next,angular,ngdart] [--only <error id>,...] [--work-dir <dir>]

# Three-way: the same OnPush app in Angular 22 (ng build), ngx_next + dart2js (ngx build)
# and ngx_next + dartforge (dartforge-jsprod): JS size, cold load and runtime in headless Chrome (CDP).
dart run benchmark/three_way/three_way.dart build [--sides angular,dart2js,dartforge] [--node <dir>] [--dartforge <dartforge-jsprod>] [--allow-stale-dartforge]
dart run benchmark/three_way/three_way.dart measure [--sides ...] [--steps size,load,runtime] [--loads 15] [--rounds 3] [--warmup 5] [--iterations 15] [--filter <name>] [--chrome <path>] [--node <dir>]
dart run benchmark/three_way/three_way.dart report
```

## Compiler benchmark

### Methodology

`synthetic_app.dart` writes an ngx_next package of N components, one per
file, in feature folders of 50. Component *i* renders components
3i+1..3i+3, so the app is a tree of about log3(N) levels. The package
config resolves `ngx_next` to this checkout, so no `pub get` is needed.

Every template is about 40 lines and uses:

- control flow: `@if`/`@else`, `@for` with `track`, `$index`, `$last` and
  `@empty`, `@switch`, `@let`, and `@defer (on idle)` with `@placeholder`
  in every fifth component;
- property, attribute, class, style-unit and event bindings, including a
  key event and a template reference;
- three app pipes with arguments;
- a shared attribute directive with host bindings, applied to every
  component and to every list item.

Each component class has:

- a signal `input`, an `output` and signal state;
- two `computed` values;
- a `viewChild` query.

At 20 components, the generated app passes `dart analyze` and compiles with
dart2js.

`build_bench.dart` AOT-compiles `bin/ngx.dart` with `dart compile exe`.
That is the form `dart pub global activate` installs; pass `--jit` to use
`dart run bin/ngx.dart` instead. It then measures, for each size:

- **Cold build:** `ngx build --root <app>` in a new process after
  `ngx clean` (which also deletes the build cache). The script reports the
  median of 3 runs and the maximum peak RSS. Wall time includes process
  start. "Reported" is the time `ngx` prints itself, from scanning to the
  write of the build cache.
- **No-op build:** `ngx build` again in a new process, with every output
  already up to date. It loads the build cache
  (`.dart_tool/ngx/build_cache.bin`), stats the files the last build
  depended on and compiles nothing. **No-op `--no-cache`** is the same
  build without the cache: it re-scans and re-compiles every library and
  only skips the writes.
- **Incremental (watch):** what `ngx watch` does after a file changes.
  `incremental_worker.dart` (also AOT) keeps one `Builder`, runs
  `build(changedPaths: {file})` after each edit and reports the median of
  5 edits. A watch-mode build persists the build cache right after it
  returns (from the event loop, coalesced with the next build), so the
  times do not include that write. Four kinds of edit are measured:
  - a template edit in a leaf component;
  - a Dart-only edit in a component class;
  - a comment edit of the shared pipes library that every component
    imports (its API does not change);
  - an API edit of that library (a new public declaration).

  Its peak RSS includes the initial build.

Peak RSS comes from `/usr/bin/time -l` on macOS or `-v` on Linux.

### Results

Apple M-series, 10 cores, macOS, Dart 3.6.2, AOT `ngx`
(`dart run benchmark/compiler/build_bench.dart --runs 3`, with other
processes keeping a load average of about 8; cold builds vary by up to
±20% between runs under such load):

| Components | Source | Cold build (wall / reported) | Cold peak RSS | No-op build | No-op `--no-cache` | Incremental: template edit | Incremental: class edit | Incremental: shared library edit | Incremental: shared library API edit | Watch peak RSS |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 106 files, 254 KB | 122 ms / 104 ms | 65 MB | 17 ms | 84 ms | 2.4 ms | 2.2 ms | 0.6 ms | 28 ms | 62 MB |
| 1,000 | 1,006 files, 2.5 MB | 663 ms / 646 ms | 139 MB | 29 ms | 607 ms | 7.2 ms | 6.6 ms | 4.4 ms | 312 ms | 143 MB |
| 5,000 | 5,006 files, 12.4 MB | 3.78 s / 3.75 s | 471 MB | 113 ms | 4.57 s | 30 ms | 43 ms | 38 ms | 1.72 s | 479 MB |

What the numbers show:

- **Cold builds scale linearly** with the app.
- **No-op builds** in a new process cost about 3% of a cold build at
  5,000 components (113 ms wall, 41 MB peak RSS), against about 90%
  without the build cache (the `--no-cache` column, and 2.79 s for a
  3.08 s cold build before the cache existed).
  - Each build records in `.dart_tool/ngx/build_cache.bin` (1.6 MB at
    5,000 components) what it depended on and produced: every file it read
    (sources, dependencies and resources) with its stat and content
    fingerprint, the import/export/part graph with the shape fingerprint
    of every library, and the generated file, diagnostics and resources of
    every source.
  - A new `ngx build` loads it (about 5 ms at 5,000 components), lists the
    source directories to find created and deleted sources (about 18 ms),
    and stats the 10k files the last build read or wrote (about 17 ms). A
    file whose stat changed is hashed to tell an edit from a touch; files
    modified at or after the cache was written ("racily clean", as in git)
    are always verified by content.
  - Nothing changed, so nothing is scanned or compiled; the diagnostics of
    the last build are restored and printed as a fresh build prints them.
    When files changed, the build is incremental, with the cached graph
    and shapes (see below).
  - Writing the cache costs about 7 ms at 5,000 components. Interleaved
    runs of `ngx` with and without the cache showed no measurable
    difference in cold-build CPU time: keeping no generated code in memory
    offsets the recording, and peak RSS went down (540 MB to 471 MB at
    5,000 components).
  - The cache key covers the compiler (the stat of `ngx_next`'s `lib/`
    when run from source, of the executable or snapshot otherwise), the
    resolved package configuration and every build option that affects
    the output (including translation file contents and `SASS_PATH`): any
    change means a full build. `ngx build --no-cache` neither reads nor
    writes it; `ngx clean` deletes it.
- **Incremental rebuilds recompile only what a change can affect.**
  - `Builder.build(changedPaths:)` invalidates the changed libraries and
    every library reaching them through imports, exports or parts
    (`Program.invalidateChanged`); a changed template or stylesheet
    invalidates the libraries that read it.
  - The generated code and diagnostics of every other library are reused
    without touching the disk.
  - Like ngtsc's semantic dependency graph, the dependents are recompiled
    only when the *shape* of a changed library changed
    (`Program.shapeOf`: directives, declarations, signatures, field
    initializers, annotations; not function bodies, comments or
    positions). An edit inside a function body, or a comment, recompiles
    only the edited library, even when every component imports it.
  - An API edit of a library every component imports still recompiles the
    whole app (the "shared library API edit" column).
  - A build in a new process (`ngx build`, the first build of `ngx watch`
    or `ngx serve`) uses the same algorithm from the build cache: the
    cached graph finds the dependents of a changed library without loading
    them, and the cached shapes are the "before" shapes.

### Angular ngc comparison (template compiler only)

This compares `ngx build` with `ngc -p`, and they do not do the same
work: `ngc` type-checks the whole TypeScript program, including a
type-check block for every template, and emits JavaScript for every file;
`ngx build` parses declarations, compiles templates to typed Dart and
leaves type checking and JavaScript to the Dart tools. See
[What each tool does](#what-each-tool-does) and the
[end-to-end pipelines](#end-to-end-pipelines), which compare the same
results (type-checked, JavaScript, development server).

`ngc_bench.dart` writes the same app as an Angular project:

- the same templates, apart from `===` in place of `==`;
- the same classes, in TypeScript;
- `strictTemplates`.

It then runs `@angular/compiler-cli`'s `ngc -p tsconfig.json`, cold, no-op
and after the same three edits. The tsconfig enables TypeScript's
`incremental` mode. Angular keeps its own analysis cache only in-process,
in the CLI's watch mode. So the ngc "edit" numbers are a new process that
reuses TypeScript's `.tsbuildinfo`. They are not the equivalent of
`ngx watch`.

The script needs `node` and `npm` on the PATH and prints a skip message
otherwise.

#### Results

Same machine, Node v24.21.0, `@angular/compiler-cli` 22.3.2,
TypeScript 6.0.3 (`dart run benchmark/compiler/ngc_bench.dart --runs 3`),
next to the `ngx` numbers measured at the same time, under the same
background load, before the build cache (the "ngx no-op" column is the
current one, from the table above):

| Components | ngc cold | ngx cold | Speed-up | ngc peak RSS | ngx peak RSS | Memory |
|---:|---:|---:|---:|---:|---:|---:|
| 100 | 1.38 s | 96 ms | 14x | 539 MB | 65 MB | 8.3x less |
| 1,000 | 6.53 s | 660 ms | 9.9x | 1,478 MB | 153 MB | 9.7x less |
| 5,000 | 31.5 s | 3.08 s | 10.2x | 4,029 MB | 540 MB | 7.5x less |

| Components | ngc no-op | ngx no-op | ngc edit (template / class / shared) | ngx watch edit (template / class / shared) |
|---:|---:|---:|---:|---:|
| 100 | 1.38 s | 17 ms | 1.90 s / 1.38 s / 1.36 s | 2.9 ms / 2.6 ms / 0.8 ms |
| 1,000 | 6.43 s | 29 ms | 6.71 s / 6.70 s / 7.07 s | 16 ms / 11 ms / 7.3 ms |
| 5,000 | 42.9 s | 113 ms | 61.2 s / 32.1 s / 31.0 s | 38 ms / 38 ms / 36 ms |

- Cold builds: `ngx build` is about 10x faster than `ngc` from 1,000
  components up, and needs 7.5–10x less memory. That is the template
  compiler alone against a type checker and JavaScript emitter; with the
  Dart type checking and compilation it leaves out, the gap is much
  smaller (see [End-to-end pipelines](#end-to-end-pipelines)).
- The shared edit of both benchmarks is a comment in the shared pipes file
  (no API change), which `ngx watch` handles by recompiling that file
  only.
- The ngc edit numbers are new processes reusing `.tsbuildinfo`, not a
  watch session (see above), so they are not directly comparable with
  `ngx watch`. They show that a TypeScript incremental build does not help
  `ngc` here: every edit costs about as much as a cold build.

## Sass component styles benchmark

`benchmark/sass/styles_bench.dart` builds the synthetic app of the compiler
benchmark in process, once with every component styled by a `.css`
styleUrl and once by a `.scss` styleUrl that `@use`s a shared partial
(variables and a mixin; the same CSS once compiled):

- cold: first build, no build cache (Sass compiles every stylesheet);
- no-op: a build in a new `Builder` (a new `ngx build` process) with the
  build cache;
- no-op `--no-cache`: a build in a new `Builder` without the cache
  (everything compiled again, Sass included);
- stylesheet edit, class edit: watch-mode rebuilds after editing one
  component's stylesheet, or its Dart class;
- shared partial edit: the partial every component loads changed (every
  component recompiled).

Results (Dart 3.6.2, JIT, Apple Silicon, median of 5 edits):

| Components | Styles | Cold | No-op | No-op `--no-cache` | Stylesheet edit | Class edit | Shared partial edit |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | `.css` | 146 ms | 5.2 ms | 104 ms | 1.1 ms | 4.7 ms | — |
| 100 | `.scss` | 151 ms | 3.6 ms | 128 ms | 1.5 ms | 3.4 ms | 72 ms |
| 1,000 | `.css` | 712 ms | 24 ms | 660 ms | 5.6 ms | 8.1 ms | — |
| 1,000 | `.scss` | 953 ms | 18 ms | 898 ms | 6.1 ms | 8.7 ms | 534 ms |

- Compiling a component stylesheet with Sass costs about 0.25 ms (cold, 1,000
  components); a no-op build compiles no Sass (the build cache records every
  file each compilation read or probed), and an edit recompiles only the
  components whose stylesheets loaded (or probed) the edited file.

## Stylesheet minification benchmark

`benchmark/styles/minify_bench.dart` minifies stylesheets with ngx's port of
esbuild 0.28.2's CSS minifier (`lib/src/third_party/esbuild_css/`, what
`ngx build -c production` applies to component and global stylesheets) and,
given `--esbuild <dir>` (an installed `esbuild` npm package) and Node.js,
with esbuild itself (`buildSync` with `bundle`, `minify`, target `esnext`
and external `*`, as the Angular CLI bundles a stylesheet), in one Node
process. For each stylesheet it reports the minified size (raw, and gzip
level 6), the median time of `--runs` minifications after `--warmup`, with
and without a source map, and whether ngx's output is byte-identical to
esbuild's. `--synthetic N` adds the N component stylesheets of the compiler
benchmark's synthetic app (`.scss` styleUrls using a shared partial, as
compiled by Sass; minified one by one, as builds do) and full in-process
builds of that app without a configuration, with `production` and with
`development` (median of 3 interleaved builds without the build cache).

```sh
npm install esbuild@0.28.2 bootstrap@5 @angular/material@22
dart compile exe benchmark/styles/minify_bench.dart -o /tmp/minify_bench
/tmp/minify_bench --esbuild node_modules/esbuild --runs 30 --warmup 10 --synthetic 1000 \
  node_modules/bootstrap/dist/css/{bootstrap,bootstrap-grid,bootstrap-reboot,bootstrap-utilities}.css \
  node_modules/@angular/material/prebuilt-themes/{azure-blue,indigo-pink,deeppurple-amber}.css
```

Results (Dart 3.6.2 AOT, esbuild 0.28.2 on Node 24.21, Apple Silicon, one
run; the machine was shared, so timings vary by about ±30% between runs):

| Stylesheet | Input | Minified | gzip | ngx | ngx + map | esbuild | esbuild + map | Identical |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| bootstrap.css | 274.0 KB | 227.2 KB | 30.2 KB | 21.1 ms | 24.7 ms | 9.56 ms | 12.0 ms | yes |
| bootstrap-grid.css | 68.7 KB | 50.6 KB | 5.8 KB | 3.53 ms | 4.70 ms | 2.51 ms | 3.50 ms | yes |
| bootstrap-reboot.css | 11.9 KB | 10.1 KB | 3.1 KB | 0.37 ms | 0.59 ms | 0.56 ms | 0.75 ms | yes |
| bootstrap-utilities.css | 105.4 KB | 83.3 KB | 10.7 KB | 4.41 ms | 12.8 ms | 3.29 ms | 5.01 ms | yes |
| azure-blue.css | 7.2 KB | 6.7 KB | 1.3 KB | 0.16 ms | 0.29 ms | 0.70 ms | 0.75 ms | yes |
| indigo-pink.css | 108.2 KB | 101.4 KB | 9.3 KB | 8.03 ms | 9.03 ms | 2.43 ms | 4.82 ms | yes |
| deeppurple-amber.css | 108.8 KB | 101.8 KB | 9.4 KB | 5.45 ms | 11.9 ms | 3.54 ms | 4.52 ms | yes |
| synthetic app (1,000 stylesheets) | 112.3 KB | 84.0 KB | 97.7 KB | 6.04 ms | 9.68 ms | 376 ms | 454 ms | yes |

| Synthetic app, 1,000 components | Full build | Component styles in generated code |
|---|---:|---:|
| no configuration (styles as compiled) | 1,056 ms | 180.7 KB |
| `production` (minified) | 1,056 ms | 140.6 KB |
| `development` (inline source maps) | 1,058 ms | 908.2 KB |

- The output is byte-identical to esbuild's for every stylesheet (and for
  the 20 edge-case goldens and 1,307 `css_parser_test.go` expectations of
  `test/third_party/esbuild_css/`), so sizes are the CLI's.
- On large stylesheets the port takes 1.3–3× esbuild's time (native Go);
  on small ones it is faster, since a minification is a function call and
  not a round trip to the esbuild service process (about 0.5 ms each, which
  dominates the 1,000 component stylesheets).
- In a build, minification is part of each stylesheet's cached compilation:
  it costs a few milliseconds for 1,000 components, and nothing on a no-op
  build.

The test fixtures are regenerated with:

```sh
dart run tool/esbuild_css/extract_parser_tests.dart <esbuild checkout at v0.28.2>
node tool/esbuild_css/minify_goldens.cjs node_modules/esbuild
dart run tool/esbuild_css/shadow_css_fixture.dart node_modules/@angular/compiler   # @angular/compiler 22
```

## Runtime benchmark

### Methodology

`runtime/components.dart` holds the benchmark components, compiled by
`ngx build` like any component of the package.

- **`JsBenchmarkApp`:** the keyed Angular implementation of
  js-framework-benchmark (`frameworks/keyed/angular-cf`), with the same
  table markup, row data generator and operations.
- **`TreeComponent`:** Angular's `tree` benchmark, a recursive component
  rendering a complete binary tree of depth 10 (2047 nodes), with a
  `[style.background-color]` binding and two `@if`s per node.
- **`LargeTableComponent`:** Angular's `largetable` benchmark, 200 x 40
  cells in nested `@for`s, with a style binding and an interpolation per
  cell.

Like the Angular originals, they use plain fields and default change
detection.

`runtime/suite.dart` runs every benchmark 5 times to warm up, then 15
times timed. Each run has these steps:

1. Create a fresh application with the platform's real renderer and
   bootstrap the component on a new host element.
2. Run an untimed setup, such as rendering 1k rows before "swap rows".
3. Time one operation: the state change, then a synchronous
   `ApplicationRef.tick()`. Zone.js runs that tick after the click
   handlers of the originals.

What the timing covers:

- It measures the framework's scripting and DOM mutation work.
- It does not include browser style, layout or paint, which
  js-framework-benchmark measures through Chrome traces. The browser
  numbers are therefore lower bounds of the "total" js-framework-benchmark
  durations, and comparable to its "script" part.
- Chrome rounds `performance.now()` to 0.1 ms on pages that are not
  cross-origin isolated, so sub-millisecond browser results are coarse.

The two platforms:

- **`vm.dart`:** Dart VM (JIT), server renderer: the server DOM of
  `package:ngx_next/server.dart`, as used for SSR. Run it with
  `-Dngx.prod=true`, since without it the framework runs in dev mode.
- **`browser.dart`:** compiles `runtime/web/main.dart` with
  `dart compile js -O4` and `dart compile wasm`, both with
  `-Dngx.prod=true`. It then:
  1. serves the output from a local `HttpServer`;
  2. opens the page in headless Chrome (`--chrome`, `$CHROME_EXECUTABLE`
     or the usual install paths);
  3. waits for the page to POST its results back.

### Results

Same machine (load average 5–8 from other worktrees); medians in
milliseconds. Columns: Dart VM (server renderer; 30 runs after 5 warm-up
runs, `--iterations 30`, as the JIT numbers vary more under load),
dart2js and dart2wasm (DOM renderer, headless Chrome 158; 15 runs after 5
warm-up runs).

| Benchmark | VM (server DOM) | dart2js | dart2wasm |
|---|---:|---:|---:|
| create 1k rows | 0.75 | 2.6 | 4.7 |
| replace all 1k rows | 2.95 | 2.9 | 5.0 |
| partial update (every 10th of 1k) | 0.06 | 0.1 | 0.1 |
| select row | 0.05 | 0.1 | 0.1 |
| swap rows | 0.06 | 0.1 | 0.1 |
| remove row | 0.10 | 0.1 | 0.2 |
| create 10k rows | 14.89 | 23.4 | 49.3 |
| append 1k rows to 10k | 2.11 | 3.5 | 5.7 |
| clear 1k rows | 0.07 | 0.4 | 0.5 |
| clear 10k rows | 1.25 | 4.2 | 5.1 |
| tree: create (2047 nodes) | 1.25 | 2.2 | 3.3 |
| tree: update values | 0.46 | 0.3 | 0.4 |
| tree: destroy | 0.47 | 0.3 | 0.3 |
| tree: detect changes (no change) | 0.55 | 0.2 | 0.2 |
| largetable: create (200 x 40) | 4.05 | 4.2 | 7.2 |
| largetable: update | 1.10 | 0.8 | 2.0 |
| largetable: destroy | 0.29 | 0.6 | 0.6 |

What the numbers show:

- **Browser (dart2js and dart2wasm):** costs scale linearly with the number
  of rows, cells or nodes. dart2js is faster than dart2wasm on every
  creation benchmark. Each DOM call from Wasm crosses the JS boundary, and
  the runtime is dominated by DOM calls; the strings passed to them are
  converted between Dart and JS (the renderer keeps the JS strings of the
  templates' names and static values, see
  [Runtime](#what-the-numbers-show) below).
- **VM server DOM:** costs scale linearly too. `SParentNode` keeps its
  children in an intrusive doubly linked list, so `appendChild`,
  `insertBefore`, `removeChild` and sibling navigation are O(1). (With the
  previous `List`, clearing 10k rows took 57 ms and appending 1k rows to 10k
  took 16 ms.)

## Three-way benchmark

`benchmark/three_way/` measures one app built three ways, for the goals of
dartforge and ngx_next (in this order: dartforge faster than dart2js at
runtime, then faster than Angular TypeScript, then the smallest JavaScript
that keeps that speed):

| Side | Sources | Build |
|---|---|---|
| **Angular 22 (TS)** | `three_way/angular_app/src` | `ng build` (the `ng new` production configuration: `@angular/build:application`, esbuild, `optimization: true`, `outputHashing: all`, no source maps), zoneless |
| **ngx_next dart2js** | `three_way/ngx_app` | `ngx build --browser web/main.dart --configuration production`, which runs `dart compile js -O4 -Dngx.prod=true --no-source-maps` and writes `dist/three_way_bench/browser/` with `index.html` |
| **ngx_next dartforge** | the same `ngx build` output | `dartforge-jsprod web/main.dart -O4 -Dngx.prod=true` over the generated `*.ngx.dart`, written under the name of dart2js's script, next to the same `index.html` |

### The app

The same markup, logic and data model on both languages, line by line
(`angular_app/src/components.ts` and `ngx_app/lib/components.dart`):

- js-framework-benchmark's keyed Angular app (`frameworks/keyed/angular-cf`,
  `@for ... track item.id`) and its operations: create 1k and 10k rows,
  replace all rows, update every 10th row, select, swap two rows, remove
  one, append 1k rows to 10k, clear 1k and 10k rows;
- Angular's `tree` benchmark (a recursive component, two `@if`s per node,
  depth 10: 2047 nodes): create, update every value, destroy, and a check
  with no change;
- Angular's `largetable` benchmark (200 x 40 cells in nested `@for`s
  tracked by index, a style binding and an interpolation per cell): create,
  update, destroy.

Every component is **OnPush** (the default of Angular 22 and of ngx_next,
spelled out) with plain fields; the components that the harness changes
inject their own `ChangeDetectorRef`. The row labels come from the same
Park-Miller generator on both sides (`seed * 16807 % 2147483647`, exact in
doubles and in Dart integers), so the labels, and the DOM text, are the
same. Rows, tree nodes and table cells are classes on both sides.

`main` bootstraps the rows component into `<js-bench>` of `index.html`
(`bootstrapApplication`, zoneless) and publishes the harness
(`angular_app/src/bench.ts`, `ngx_app/lib/bench.dart`, the same steps) as
`window.threeWay`. The harness is part of the measured bundle on both sides
(about 150 lines of the same code).

### What is measured

- **Size:** raw, gzip -9 (zlib level 9, `GZipCodec`) and brotli (quality 11,
  text mode, through Node's `zlib`, since `dart:io` has no brotli) bytes,
  for the files that `index.html` loads up front (`<script src>` and
  `<link rel="modulepreload">`, the "initial" files) and for every `.js`
  file of the output (the "total"). For this app every side has a single
  file, so both are the same.
- **Cold load:** a fresh headless Chrome with a new profile (empty HTTP and
  code caches) per load; the page is the side's own `index.html` with a
  probe at the top of `<head>` (`load.html`). Times are relative to the
  navigation start (`performance.now()`):
  - **first render**: the first element child of `<js-bench>`, seen by a
    `MutationObserver` (download, parse, compile and `main`, up to the
    bootstrap's first DOM);
  - **FCP**: the first contentful paint (Paint Timing);
  - **script downloaded to render**: first render minus the end of the
    download of the last script (parse, compile and run of the bundle);
  - **JS heap after load**: `Runtime.getHeapUsage` after
    `HeapProfiler.collectGarbage`.

  The sides are interleaved (rotating order) and one load is thrown away
  first. The tables show the median and the 25th-75th percentiles.
- **Runtime:** for each round and side, a fresh headless Chrome (started
  with `--js-flags=--expose-gc`) opens `index.html`; `three_way.dart`
  drives `threeWay.run(name, warmup, iterations)` over the DevTools
  Protocol (`Runtime.evaluate`). Each run of a benchmark, in a fresh
  application (`createApplication`) on a new host element:
  1. untimed setup (for example 1k rows before "swap rows"), then a forced
     style and layout and a full GC (`gc()`);
  2. **script**: the state change, `markForCheck()` on the component and a
     synchronous `ApplicationRef.tick()` (what a template event listener
     and the zoneless scheduler do);
  3. **total**: script plus a forced style recalculation and layout
     (reading `document.body.offsetHeight`); no paint.

  The first run of each benchmark checks the DOM (row, cell or node counts,
  the updated texts), which proves that the timed tick rendered the change.
  Default: 3 rounds (in rotating side order) of 5 warm-up and 15 timed runs:
  45 samples per benchmark and side. The tables show the median, the
  interquartile range as a percentage of the median, the ratio to Angular
  and the geometric mean of the ratios.

The pages are served with `Cache-Control: no-store` and the COOP/COEP
headers of a cross-origin isolated page (the harness checks
`crossOriginIsolated`), so `performance.now()` has 5 µs resolution instead
of the 100 µs of the other browser suites. The same Chrome binary runs every
side. The load average before and after each step is recorded; on this
machine every heavy step runs alone (`build` and `measure` each under the
machine's lock).

### Running it

```sh
# Node.js (for the Angular side and brotli) from --node <dir> or $NODE_BIN, else the PATH.
dart run benchmark/three_way/three_way.dart build --node <node>/bin --dartforge <dartforge>/target/release/dartforge-jsprod
dart run benchmark/three_way/three_way.dart measure --node <node>/bin --loads 20 --rounds 3
```

`build` runs `npm ci` in `three_way/angular_app` (pinned versions:
`package.json` and `package-lock.json`; `npm install` writes the lock file
the first time), `ng build`, `ngx build` of `three_way/ngx_app` (a separate
package: `build` writes its `.dart_tool/package_config.json` from the
checkout's own, no `pub get`) and dartforge-jsprod. The served files go to
`three_way/out/build/<side>/` and the versions, binary hash and build times
to `three_way/out/build.json`. `measure` writes `three_way/out/results.json`
(every sample) and `three_way/out/report.md`. A side that fails to build,
load or run is listed under "Failures" with its message. `node_modules`,
`dist`, the generated code and `out` are not in git.

### Results

Apple M-series (10 cores, 16 GB), macOS, one session alone under the
machine's lock (load average 1.7 before the loads, 2.2-3.0 while Chrome ran
the suites). Angular 22.3.4 (@angular/build and CLI 22.3.2, TypeScript
6.0.3, esbuild 0.28.2, Node v24.21.0); Dart 3.6.2; headless Chrome
159.0.8154.108; dartforge-jsprod built 2026-12-20 00:46 from an
uncommitted tree (sha256 `2db54ee7...`; the checkout's HEAD was then
`2dacaec`). `three_way.dart measure --loads 20 --rounds 3`.

**The dartforge column measures an old compiler.** That binary predates
dartforge's folding of `bool.fromEnvironment` constants (bae107cb), so its
output keeps the development-mode code (the DevTools backend, NG0100's
`checkNoChanges`). The same `ngx_app` compiled by dartforge at 2dacaec1 is
287.0 KB raw (92.7 KB gzip) with none of it; its runtime has not been
measured here yet. `build` now refuses a dartforge-jsprod older than the
last commit of its checkout (`--allow-stale-dartforge` to measure one anyway).

Size (one file per side, so initial = total), KB and ratio to Angular:

| Side | Raw | gzip -9 | brotli 11 |
|---|---:|---:|---:|
| Angular 22 (TS) | 117.4 | 39.4 | 35.4 |
| ngx_next dart2js | 199.7 (1.70x) | 64.1 (1.63x) | 54.4 (1.54x) |
| ngx_next dartforge | 468.5 (3.99x) | 152.7 (3.87x) | 127.8 (3.61x) |

Cold load, median of 20 (25th-75th percentile), ms:

| Side | First render | FCP | Script downloaded to render | JS heap after load |
|---|---:|---:|---:|---:|
| Angular 22 (TS) | 34.2 (30.3-35.0) | 54.8 (48.3-59.2) | 12.3 (10.3-13.9) | 1018 KB |
| ngx_next dart2js | 35.3 (31.4-36.9) | 52.7 (47.6-57.7) | 15.0 (14.1-15.5) | 1325 KB |
| ngx_next dartforge | 49.9 (48.0-50.7) | 59.9 (57.6-66.1) | 28.3 (27.5-28.6) | 2269 KB |

Runtime, "script" (state change + `markForCheck` + tick), median ms of 45
runs and ratio to Angular (< 1 is faster):

| Benchmark | Angular 22 (TS) | ngx_next dart2js | ngx_next dartforge |
|---|---:|---:|---:|
| create 1k rows | 3.08 | 3.07 (1.00x) | 4.35 (1.41x) |
| replace all 1k rows | 5.30 | 4.94 (0.93x) | 6.50 (1.23x) |
| partial update (every 10th of 1k) | 0.210 | 0.190 (0.90x) | 0.270 (1.29x) |
| select row | 0.145 | 0.110 (0.76x) | 0.200 (1.38x) |
| swap rows | 0.165 | 0.135 (0.82x) | 0.250 (1.52x) |
| remove row | 0.200 | 0.145 (0.73x) | 0.555 (2.77x) |
| create 10k rows | 28.96 | 26.93 (0.93x) | 35.28 (1.22x) |
| append 1k rows to 10k | 4.06 | 3.53 (0.87x) | 5.86 (1.44x) |
| clear 1k rows | 1.91 | 1.92 (1.00x) | 2.09 (1.09x) |
| clear 10k rows | 24.89 | 24.30 (0.98x) | 26.32 (1.06x) |
| tree: create (2047 nodes) | 3.42 | 3.69 (1.08x) | 6.58 (1.92x) |
| tree: update values | 0.605 | 0.505 (0.83x) | 1.14 (1.88x) |
| tree: destroy | 1.27 | 1.28 (1.01x) | 1.94 (1.53x) |
| tree: detect changes (no change) | 0.020 | 0.020 (1.00x) | 0.025 (1.25x) |
| largetable: create (200 x 40) | 5.97 | 5.92 (0.99x) | 10.04 (1.68x) |
| largetable: update | 1.48 | 1.59 (1.07x) | 3.16 (2.14x) |
| largetable: destroy | 2.13 | 2.03 (0.95x) | 3.32 (1.56x) |
| **geometric mean** | 1.00x | 0.93x | 1.50x |

With the forced style and layout ("total"), the geometric means are 0.97x
(dart2js) and 1.22x (dartforge): layout is the same work on every side and
dilutes the differences (create 10k rows: 158.8 / 157.1 / 171.0 ms).
`out/report.md` has the interquartile ranges (2-11% for most benchmarks;
up to 150% for the 20-30 µs "detect changes", at the 5 µs timer
resolution).

What the numbers show:

- **dart2js vs Angular:** ngx_next with dart2js is faster or within 1% in
  15 of 17 operations (geometric mean 0.93x), slower in tree creation
  (1.08x) and the large table update (1.07x); its cold load is within the noise of
  Angular's (first render 1.03x, FCP 0.96x), with 1.23x the time from the
  script download to the render, 1.3x the heap and 1.5-1.7x the bytes.
- **dartforge** (this binary) is slower than dart2js in every operation
  (1.50x Angular, about 1.6x dart2js), most on the tree (1.9x), the large
  table update (2.1x) and "remove row" (2.8x), and produces 2.3x dart2js's bytes. Its output
  keeps the code under `if (ngDevModeEnabled)` and the DevTools backend
  (`const bool ngDevModeEnabled = !bool.fromEnvironment('ngx.prod')`:
  strings such as `ExpressionChangedAfterItHasBeenChecked`, NG0100 and
  `__ngx_devtools__` are in its bundle and not in dart2js's), though the
  page runs in prod mode: constant `-D` conditions are evaluated at runtime
  instead of removing the dead branches.

### Differences that remain

- **The language and its compiler are the comparison:** the same logic is
  TypeScript compiled by esbuild on one side and Dart compiled by dart2js
  or dartforge on the other (`int` arithmetic, `List` bounds checks unless
  `-O4` removes them, string interpolation, closures). dart2js and
  dartforge run at `-O4` (no implicit type checks, no index range checks),
  the production level that `ngx build` uses.
- **Module format:** Angular emits an ES module (`<script type="module">`),
  dart2js and dartforge a classic script with `defer`; both run after the
  document is parsed.
- **Framework defaults the app does not use:** each framework bundles what
  its `bootstrapApplication` and `createApplication` bring by default (in
  ngx_next, the location, title, meta and SEO services, see the TODO in
  `lib/src/platform/browser/bootstrap.dart`).
- **`tree: detect changes (no change)`** with OnPush only refreshes the
  root (the tree's inputs did not change): it measures the floor of a tick,
  not a full tree check as in the eager suites above.
- **No paint:** "total" stops at style and layout; js-framework-benchmark
  also counts paint (from Chrome traces). Cold load reports the first
  contentful paint.

## Angular and AngularDart comparison

`benchmark/angulardart/` compares ngx_next with Angular 22 (TypeScript)
and with the two classic, build_runner based AngularDart releases:

- **Angular 22** (@angular/core and @angular/compiler-cli 22.3.2,
  @angular/build 22.3.0, TypeScript 6.0.3, Node v24.21.0), installed with
  npm in the work directory; it needs `node` and `npm` on the PATH and is
  skipped otherwise;
- **ngdart 8.0.0-dev.4** (compiler: ngcompiler 3.0.0-dev.3), the last
  community release of AngularDart, built on `dart:html`;
- **ngx_dart 9.0.0-dev.2** (compiler: ngx_compiler 9.0.0-dev.2), a fork of
  ngdart ported to `package:web`.

Both AngularDart releases compile templates with build_runner 2.4.15 and
package:analyzer.
They resolve on Dart 3.6.2 without `dependency_overrides` (analyzer 6.11.0,
build 2.4.2, build_resolvers 2.4.4, build_runner_core 8.0.0, source_gen
1.5.0, dart_style 2.3.8). The benchmark apps are packages with their own
pubspec, written to a work directory and resolved with
`dart pub get --offline` (falling back to `dart pub get`). ngx_next's own
pubspec gains no dependency.

### Compiler

Two comparisons:

- **Template compiler only** (`compiler_bench.dart`, below): `ngx build`
  against `ngc -p` and against the AngularDart template builders. These
  tools do different amounts of work (see
  [What each tool does](#what-each-tool-does)), so these numbers say how
  fast each tool is, not how long it takes to get a checked or runnable
  app.
- **End-to-end pipelines** (`pipeline_bench.dart`, see
  [End-to-end pipelines](#end-to-end-pipelines)): the same results for
  all three frameworks: a type-checked app, a production JavaScript
  bundle, a development server, and the type-checked editor loop.

`compiler_bench.dart` writes the synthetic app of the compiler benchmark
(`writeAngularDartApp` in `synthetic_app.dart`: same tree, files, feature
folders, class members, pipes and directive) in classic AngularDart syntax
for each framework. Only the framework's template and stylesheet builders
run. There is no build_web_compilers, so no DDC or dart2js. For Angular it
uses the TypeScript app of `ngc_bench.dart` (same templates apart from
`===`, `strictTemplates`, TypeScript's `incremental` mode).

The frameworks' builder is `is_optional`: it only runs when a later
builder (build_web_compilers' module builders, in a normal app) reads its
outputs. Without those it never runs. Each app's `build.yaml` therefore
declares the same builder factories (`templatePlaceholder`,
`templateCompiler`, `stylesheetCompiler`) as a required root-package
builder and disables the original. The outputs stay in build_runner's
hidden cache, the frameworks' default (`build_to: cache`).

Differences between the ngx_next app and the AngularDart apps (the closest
AngularDart equivalent of each construct):

| ngx_next | ngdart / ngx_dart |
|---|---|
| `@if (loading()) {...} @else {...}` | two `*ngIf`s (`loading` / `!loading`); NgIf has no `else` |
| `@for (item of filtered(); track item.id; let i = $index, last = $last)` | `*ngFor="let item of filtered; trackBy: trackById; let i = index; let last = last"`, with a `trackById` method |
| `@empty` | `<li *ngIf="filtered.isEmpty">` |
| `@switch` / `@case` / `@default` | `<div [ngSwitch]>` with `*ngSwitchCase` / `*ngSwitchDefault`; one extra `<div>`, since AngularDart only allows `*` bindings on `<ng-container>` |
| `@let doubled = items().length * 2;` | the expression inline: `{{ items.length * 2 }}` |
| `@defer (on idle) {...} @placeholder {...}` in every fifth component | dropped: the child is rendered directly (ngdart 8 removed `@deferred`) |
| `{{ title() \| truncate:24 }}` | `{{ $pipe.truncate(title, 24) }}` (ngdart 7 removed the `\|` pipe syntax) |
| signal reads `title()` | field reads `title` |
| `input('...')`, `output<Item>()` | `@Input() String title`, `@Output() Stream<Item> get picked` backed by a `StreamController<Item>` |
| `signal(...)` state | plain fields |
| `computed` `filtered` / `total` | a getter memoized until `search()` changes the query / a plain getter |
| `viewChild<ElementRef<Object>>('list')` | `@ViewChild('list') HtmlElement? list` (ngdart, `dart:html`) / `HTMLElement? list` (ngx_dart, `package:web`) |
| `imports: [...]` | `directives: [children, NgFor, NgIf, NgSwitch, NgSwitchWhen, NgSwitchDefault, TooltipDirective]`, `pipes: [...]` |
| directive `host: {...}`, `input('')` | `@HostBinding('attr.data-tooltip')`, `@HostListener`, `@Input()` |
| `search(String value)` | `search(String? value)` (`dart:html`'s `InputElement.value` is nullable) |

At 20 components both generated apps pass `dart analyze` (no errors) and
compile with dart2js.

Measured per framework and size, back to back within a session (with
ngx_next as a reference in every session):

- **Cold build:** for Angular, `ngc -p tsconfig.json` without its output
  and `.tsbuildinfo` (wall time, as `ngc_bench.dart`). For AngularDart,
  `dart run build_runner build --delete-conflicting-outputs` after deleting
  `.dart_tool/build` (build script, asset graph and the generated files).
  Median of 3 for both. build_runner is reported both ways:
  - the wall time of the command, which includes generating and compiling
    the build script (a one-time cost after `pub get` or a dependency
    change; shown separately), building the asset graph and starting the
    process;
  - build_runner's own `Succeeded after` time (the build phase alone).
    The analyzer's SDK summary (about 2 s) is built in this phase on the
    first cold run only; it lives in `.dart_tool/build_resolvers`.

  build_runner itself is compiled before the first measurement
  (`dart run build_runner help`), so `dart run`'s own snapshot compile is
  not included.
- **No-op build:** the same command with everything up to date (for ngc,
  a new process reusing `.tsbuildinfo`).
- **Incremental, Angular:** an `ngc -p tsconfig.json --watch --diagnostics`
  session, Angular's own watch mode for the compiler alone (the CLI's
  `ng build --watch` / `ng serve` also bundle with esbuild, which neither
  `ngx watch` nor `build_runner watch` without build_web_compilers does).
  Reported: the `Total time` ngc prints after each compilation (two
  significant digits), and the wall time from the file write to
  `Compilation complete`, which adds the watcher's latency and ngc's
  250 ms debounce. At 5,000 components it needs more than Node's default
  heap (see the results).
- **Incremental, AngularDart:** a `build_runner watch` session with the
  four edits of `incremental_worker.dart` (template edit of a leaf
  component, class edit, comment edit and API edit of the shared pipes
  library), each repeated 5 times (3 at 5,000 components), one second
  apart; the Angular session makes the same edits. Reported:
  build_runner's `Succeeded after` time of each rebuild (the equivalent of
  the in-process build time ngx's worker reports) and, in parentheses, the
  wall time from the file write to the end of the rebuild (adds the file
  watcher's latency). Edits are written atomically (a new file renamed over the source, as editors
  save; the same for ngc); with in-place writes, build_runner rebuilds
  failed more often (the watcher can see the file between truncation and
  write).
- **Peak RSS of the process tree:** `TreeRssSampler` (`process_tree.dart`)
  polls `ps` every 100 ms and sums the RSS of the root process and all its
  descendants; the reported peak is the larger of that and the root's exact
  peak from `/usr/bin/time -l`. `dart run build_runner` runs the build
  script in an isolate of the same process, but compiles it in a separate
  frontend-server process, which `/usr/bin/time` alone would miss. For
  ngx_next (one process) the numbers are `build_bench.dart`'s; ngc runs in
  one Node process.

#### Compiler results (template compiler only)

Same machine (10 cores), median of 3 cold runs. Builds and tests of
other worktrees ran at the same time, so the load average was never
low. Each session measured its frameworks back to back, size by size, but
the rows come from four sessions:

- ngdart and ngx_dart: one session (load average 3.5–8.8);
- Angular at 100 and 1,000 components: one session (load average
  8.6–14);
- Angular at 5,000 components: two sessions (load average 10–22, see
  note ²);
- ngx_next: re-measured after the last merge of `main`, all sizes in one
  session (load average 3.9–6.6).

Every Angular and AngularDart session also ran ngx_next as a reference.
Its results moved with the load: at 5,000 components, over seven
sessions, the cold build took 3.2–4.5 s, a template edit 25–52 ms and the
shared API edit 1.45–4.1 s. Run back to back at a load of 4–5, the
revisions before and after the merge gave the same times (cold 3.1–3.3 s,
template edit 26–29 ms).

Build times (wall time of the command; for build_runner also its own
`Succeeded after` time and the build script compile that the wall time
includes; for ngx_next, `build_bench.dart`'s reported time):

| Components | Framework | Cold: wall | Cold: build time | Build script compile | Cold peak RSS | No-op: wall | No-op: build time |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | ngx_next | 97 ms | 80 ms | – | 68 MB | 21 ms (97 ms `--no-cache`) | – |
| 100 | Angular 22 (`ngc`) | 1.82 s | – | – | 542 MB | 1.56 s | – |
| 100 | ngdart | 10.6 s | 5.70 s | 2.10 s | 737 MB | 1.41 s | 35 ms |
| 100 | ngx_dart | 7.88 s | 4.50 s | 2.00 s | 732 MB | 1.50 s | 40 ms |
| 1,000 | ngx_next | 661 ms | 644 ms | – | 144 MB | 27 ms (621 ms `--no-cache`) | – |
| 1,000 | Angular 22 (`ngc`) | 10.0 s | – | – | 1,506 MB | 13.0 s | – |
| 1,000 | ngdart | 19.6 s | 15.8 s | 2.10 s | 728 MB | 2.11 s | 129 ms |
| 1,000 | ngx_dart | 20.3 s | 16.8 s | 2.10 s | 756 MB | 1.54 s | 80 ms |
| 5,000 | ngx_next | 3.96 s | 3.93 s | – | 482 MB | 96 ms (4.35 s `--no-cache`) | – |
| 5,000 | Angular 22 (`ngc`) ² | 69.6 s | – | – | 3,139 MB | 88.8 s | – |
| 5,000 | ngdart | 69.6 s | 64.0 s | 2.30 s | 1,616 MB | 3.24 s | 300 ms |
| 5,000 | ngx_dart | 65.4 s | 61.0 s | 1.90 s | 1,792 MB | 2.18 s | 160 ms |

Incremental rebuilds in watch mode, median of 5 edits (3 at 5,000
components). For build_runner and ngc: the build tool's own time, and in
parentheses the wall time from the file write to the end of the rebuild.
For ngx_next: the in-process rebuild time `build_bench.dart` reports.

| Components | Framework | Template edit | Class edit | Shared library comment edit | Shared library API edit | Watch peak RSS |
|---:|---|---:|---:|---:|---:|---:|
| 100 | ngx_next | 3.0 ms | 2.8 ms | 0.6 ms | 32 ms | 66 MB |
| 100 | Angular 22 (`ngc --watch`) | 246 ms (510 ms) | 248 ms (510 ms) | 992 ms (1.25 s) | 681 ms (935 ms) | 1,111 MB |
| 100 | ngdart | 122 ms (485 ms) ¹ | 103 ms (459 ms) | 907 ms (1.27 s) | 1.10 s (1.40 s) | 585 MB |
| 100 | ngx_dart | 189 ms (555 ms) | 117 ms (472 ms) | 1.00 s (1.34 s) | 1.20 s (1.53 s) | 640 MB |
| 1,000 | ngx_next | 7.3 ms | 6.8 ms | 4.2 ms | 332 ms | 148 MB |
| 1,000 | Angular 22 (`ngc --watch`) | 3.60 s (3.89 s) | 6.70 s (6.97 s) | 14.0 s (14.5 s) | 12.0 s (12.5 s) | 2,911 MB |
| 1,000 | ngdart | 294 ms (661 ms) ¹ | 282 ms (632 ms) | 9.10 s (9.43 s) | 10.5 s (10.9 s) | 1,387 MB |
| 1,000 | ngx_dart | 177 ms (542 ms) ¹ | 163 ms (526 ms) | 8.60 s (8.93 s) | 10.3 s (10.7 s) | 1,693 MB |
| 5,000 | ngx_next | 43 ms | 46 ms | 32 ms | 3.21 s | 486 MB |
| 5,000 | Angular 22 (`ngc --watch`) ² | 39 s | 21 s | out of memory | out of memory | over 4 GB (heap limit) |
| 5,000 | ngdart | 867 ms (1.13 s) | 447 ms (740 ms) | 41.9 s (42.2 s) | 45.6 s (46.0 s) | 3,918 MB |
| 5,000 | ngx_dart | 442 ms (807 ms) ¹ | 383 ms (680 ms) | 56.1 s (56.3 s) | 57.7 s (58.0 s) | 4,513 MB |

¹ One of the rebuilds of this kind failed during the session with
`Invalid constant value` (or `Could not resolve`) in a generated file and
was repaired by an unmeasured follow-up edit, so the median comes from the
successful rebuilds. This happened in 4 of the 6 AngularDart watch
sessions, always on a template edit. It is a build_runner watch problem,
not a measurement artifact: the next save succeeds.

² At 5,000 components `ngc --watch` ran out of memory (`FATAL ERROR:
Ineffective mark-compacts near heap limit ... JavaScript heap out of
memory`) in both sessions:

- with Node's default heap limit (4.2 GB on this machine), after the
  initial compilation (94 s) and six rebuilds: template edits of 77, 39
  and 25 s, class edits of 15, 38 and 21 s (`Total time`; the medians are
  in the table). The times include garbage collection near the heap
  limit. It crashed on the first shared library edit;
- with `NODE_OPTIONS=--max-old-space-size=8192` as well.

The cold and no-op Angular rows at 5,000 components come from the 8 GB
session. Its cold runs took 52.6, 69.6 and 128.3 s, while the load
average went up to 22.

At 1,000 components the `ngc --watch` rebuilds varied widely (template
edits 2.1–4.7 s, shared library comment edits 12–28 s) as the process
grew towards Node's heap limit (2.9 GB RSS).

A new `ngc` process with an up-to-date `.tsbuildinfo` (the no-op row) was
not faster than a cold build at 1,000 and 5,000 components in these
sessions, and its peak RSS was higher (4.2 GB at 5,000 components).

#### What each tool does

| | `ngx build` (ngx_next) | `ngc -p` (Angular) | `build_runner build` (ngdart's ngcompiler) |
|---|---|---|---|
| Reads the sources | Its own structural Dart scanner: imports, exports, declarations, members and annotation arguments. Function bodies are skipped (matched brackets), no Dart expression outside metadata is parsed. | The whole TypeScript program: every source file and the `.d.ts` files of the libraries it uses. | package:analyzer: each library with a component is resolved to the analyzer's element model, with summaries of everything it imports. |
| Resolves the program's types | No. It only resolves names through the import/export graph (which class `Cmp4` or `TruncatePipe` in `imports:` is). | Yes: a full TypeScript type check of every file (`strict`). | Yes, to read the metadata (types of inputs and members), but it does not report Dart type errors. |
| Template structure (syntax, unknown elements, properties, inputs and pipes, `exportAs`, control-flow and `@defer` rules) | Checked (DOM schema and the directives in scope), errors at the template. | Checked, errors at the template. | Checked, errors at the template. |
| Types in template expressions (members, operands, input and `$event` types, nullability, arguments) | Not checked by the build. Templates become typed Dart (inferred template variables, type constructors for generic directives) that the Dart type checker checks later. The build records the template span of each generated expression, binding, listener, pipe call and input assignment in a sidecar map (`.dart_tool/ngx/template_maps`), so `ngx check` and `ngx serve` report those errors at the template; `dart analyze` and `dart compile` alone report them in the generated `.ngx.dart` file. | Checked: a type-check block per template (`strictTemplates`), errors at the template. | Not checked by the build either. Templates become Dart, checked later in the generated `.template.dart`; `$event` types and some nullable accesses are not checked at all. |
| Output | `*.ngx.dart` (Dart source) | One `.js` file per source file (ES2022, not bundled) | `*.template.dart` (Dart source) |
| Type checking and JavaScript, after it | `ngx check` (the build, then `dart analyze` or the Dart front end, errors mapped to the template), `dart analyze` (type check, lints), `dart compile js` (dart2js), `ngx serve` (DDC through frontend_server, or dart2js; both run the Dart front end, which type-checks) | Done (`ng build` / `ng serve` bundle with esbuild, and run `ngc`'s compilation themselves) | `dart analyze`; dart2js or DDC (build_web_compilers, `webdev serve`) |

So `ngx build` alone is closer to "parse + template compile" than to
`ngc -p`. The Dart type checking that `ngc` does in the same process is
done by `dart analyze`, by the analysis server in an editor, or by the
front end of the Dart compilers; `ngx check` is the build plus one of
those, in one command, with `ngc`'s error locations.

The `ngx language-server` (editor) adds some checks the build does not
run: missing required inputs (NG8008), unknown members read by a
template (NGX2339, from its own lightweight type model), invalid
banana-in-box (NG8101) and unused standalone imports (NG8113).

#### Template errors: which tool reports them

`error_matrix.dart` injects one error at a time into component 1 of the
20-component synthetic app (the same error in the three syntaxes) and
runs each tool. "template" means the error is reported at the template
(the inline template in the `.dart` / `.ts` file); `.ngx.dart` and
`.template.dart` mean it is reported in the generated file, not mapped
back to the template. "build fails" means the template compiler already
failed (the later tools are not meaningful).

| Injected error | `ngx build` | ngx_next: `dart analyze`, `dart compile js` | ngx_next: `ngx serve` (DDC, dart2js) | ngx_next: `ngx check` (analyzer, cfe) | Angular: `ngc -p` | ngdart: `build_runner build` | ngdart: `dart analyze`, `dart compile js` |
|---|---|---|---|---|---|---|---|
| expression syntax (`{{ title( }}`) | template | build fails | template | template | template | template | build fails |
| unknown component member (`{{ missingMember() }}`) | – | `.ngx.dart` | template | template | template | – | `.template.dart` |
| unknown property of a `@for` item (`{{ item.missing }}`) | – | `.ngx.dart` | template | template | template | – | `.template.dart` |
| wrong operand type (`{{ title() - 1 }}`, a string) | – | `.ngx.dart` | template | template | template | – | `.template.dart` |
| access through a nullable value (`{{ list().nativeElement }}`) | – | `.ngx.dart` | template | template | template | – | – |
| wrong input type (`[title]="42"` for a `String` input) | – | `.ngx.dart` | template | template | template | – | `.template.dart` |
| unknown input of a child component (`[nope]`) | template | build fails | template | template | template | template | build fails |
| unknown DOM property (`<footer [fooBar]>`) | template | build fails | template | template | template | template | build fails |
| unknown element (`<app-missing>`) | template | build fails | template | template | template | template | build fails |
| wrong `$event` type (`(picked)="search($event)"`, an `Item` to a `String`) | – | `.ngx.dart` | template | template | template | – | – |
| wrong argument count (`(click)="toggle(1)"`) | – | `.ngx.dart` | template ¹ | template | template | – | `.template.dart` |
| unknown pipe (`{{ title() \| nope }}`) | template | build fails | template | template | template | template | build fails |
| wrong pipe argument type (`truncate:'x'`, an `int` parameter) | – | `.ngx.dart` | template | template | template | – | `.template.dart` |
| type error in the class, outside the template (`int bad = 'x'`) | – | the class | the class | the class | the class | – | the class |

¹ Dart 3.6.2's DDC throws (`Unsupported invalid type InvalidType`) on the
generated listener closure after the front end reported the error, and
frontend_server exits. `ngx serve` reports the front end's error at the
template and the crash as a build error (its stderr, and the component's
source file), keeps serving the last good build, and starts a new
frontend_server on the next change. With dart2js (`ngx serve --compiler
dart2js`) there is no crash.

`ngx serve` and `ngx check` report a Dart diagnostic found in generated code
as Angular does: the tool's message at the template expression, binding,
listener or pipe argument it comes from, with a code frame of the template,
`Error occurs in the template of component …` and the generated location
as secondary information:

```
$ ngx check --checker cfe
lib/feature_0000/cmp_0001.dart:42:36: error: Too many positional arguments: 0 allowed, but 1 found.
    <button type="button" (click)="toggle(1)" [disabled]="loading()">Toggle</button>
                                   ^^^^^^^^^
Try removing the extra positional arguments.
Error occurs in the template of component Cmp1 lib/feature_0000/cmp_0001.dart:51:7.
Reported by cfe in the generated code at lib/feature_0000/cmp_0001.ngx.dart:130:48.
ngx check: 1 errors, 0 warnings (ngx build 285 ms, Dart front end 328 ms)
```

(`ngx check` with the analyzer reports the same error at the extra
argument, `1`, with the analyzer's message and code.)

The build writes, for each generated library, a map of the template spans
of its code (`.dart_tool/ngx/template_maps/<path>.ngx.dart.map`: binary,
per span the generated range and the template range as delta-encoded
LEB128 numbers, and the fingerprint of the generated file it describes).
The generated code itself is unchanged (the Dart tools read the same
bytes, so their times and the JavaScript are unaffected). For the
100-component app the maps are 124 KB next to 1.75 MB of generated code
(7%; 1.24 MB for 17.5 MB at 1,000 components; the same spans as JSON
were 3x larger). Recording the spans and writing the maps adds 10–15% to
the template compiler's own time (about 10 ms at 100 components, 50–80 ms
at 1,000, measured in process), 6–8% of a cold `ngx build`. The language server
shows the mapped errors of the last `ngx serve` or `ngx check` run in the
editor while the file is unchanged.

What this shows:

- Every error `ngc` reports is also reported for ngx_next, at the same
  place, by `ngx check` or `ngx serve`: `ngx build` checks the template
  structure, the Dart type checker the types, and the template maps give
  the type errors their template location.
- `dart analyze` and `dart compile js` alone (and the analysis server in
  an editor) still report template type errors in the generated
  `.ngx.dart` code: the message names the member and types, but the
  location is generated code. `ngx watch` runs no Dart type checker
  (`TODO(watch)` in `lib/src/cli/build.dart`: a resident type checker in
  watch mode).
- ngdart's `build_runner build` checks the same template structure as
  `ngx build` and no types either: its type errors are also reported in
  generated code (`.template.dart`), and it misses some entirely
  (`$event` types, a nullable access), since its generated code is less
  precisely typed.

#### End-to-end pipelines

`pipeline_bench.dart` takes the synthetic apps (the ngx_next, Angular and
ngdart flavors above) to the same end point with each framework's usual
tools:

- **Type-checked, cold** (`check`):
  - ngx_next: `ngx build`, then `dart analyze` of the whole package with
    a new, empty analysis cache (`--cache`). "Warm" is `dart analyze`
    again with that cache, as on a developer machine or a CI run that
    keeps the cache. Then `ngx check`, the same two steps in one command
    with the template type errors reported at the template, after
    `ngx clean` with an empty analysis cache (`--analysis-cache`), and
    warm (build cache and analysis cache, nothing changed); and
    `ngx check --checker cfe` after `ngx clean`: the build, then the Dart
    front end (frontend_server, VM target) over the generated libraries
    and what they import (no lints, no cache).
  - Angular: `ngc -p tsconfig.json` (type check and JavaScript emit), the
    same with `noEmit` (type check only; templates are still checked: an
    injected template error still fails it), and TypeScript's `tsc -p`
    with `noEmit` (no template type checking). No `.tsbuildinfo`.
  - ngdart: `build_runner build` (build script already compiled; asset
    graph and generated files deleted; the generated files written to the
    source tree, so the analyzer sees them), then `dart analyze` with an
    empty cache, and warm.
- **JavaScript for production, cold** (`js`): ngx_next and ngdart run
  their build, then `dart compile js -O4 web/main.dart`; Angular runs
  `ng build` (application builder, production configuration:
  optimization, no source maps; the Angular CLI's disk cache deleted
  first). Sizes count every `.js` file of the output (gzip: level 9).
- **Development server** (`dev`): a cold start, then the four edits of
  the compiler benchmark (template edit of a leaf component, class edit,
  comment edit and API edit of the shared pipes library), 3 of each:
  - ngx_next: `ngx serve` with its default compiler, DDC: `ngx build` in
    process, then a resident Dart SDK frontend_server
    (`--target dartdevc`, incremental; its front end type-checks the
    program like every Dart compiler) that keeps the AMD modules in
    memory. The DDC SDK module, compiled once per SDK version and cached
    in `.dart_tool/ngx/serve`, is copied in before each cold start (its
    first compile is not measured). Measured with `ngx serve`'s own log:
    `initial ddc build done in …` and `rebuilt in … (ngx …, ddc …)`,
    printed when the new modules are in memory, ready to serve.
  - Angular: `ng serve` (development configuration, the CLI's disk cache
    deleted before each cold start), to `Application bundle generation
    complete.`
  - ngdart: `build_runner watch` with build_web_compilers 4.1.1 and the
    framework's own builder (the standard AngularDart setup, what
    `webdev serve` runs; DDC modules), to `Succeeded after`.

  The cell is the wall time from the (atomic) file write to that line,
  which includes the file watcher's latency and debounce; in
  parentheses, the build time the tool prints. Cold start: median of the
  sessions (3; 2 at 5,000 components); edits: median of 3, in the first
  session.
- **Type-checked editor loop** (`ide`, Dart only): the builder in watch
  mode (`ngx watch`, or `build_runner watch` writing to the source tree)
  next to the Dart analysis server (`dart language-server
  --protocol=analyzer`, the package as analysis root, an empty cache), as
  an editor runs them. Per edit: the wall time from the file write to the
  end of the rebuild, and to the end of the analysis server's
  re-analysis after it (the last `server.status` with
  `isAnalyzing: false` after the generated file was written, once the
  server has been idle for 1.5 s). Angular's editor loop (the language
  service) is not measured.

Peak RSS is the peak of the whole process tree of each command
(`TreeRssSampler`), the largest over the commands of a pipeline. In the
editor loop the builder and the analysis server run at the same time;
their peaks are given separately.

##### Results

Same machine (Apple M-series, 10 cores, 16 GB of RAM), Dart 3.6.2, Node
v24.21.0, @angular/compiler-cli 22.3.2, @angular/build 22.3.0, TypeScript
6.0.3, ngdart 8.0.0-dev.4 with build_runner 2.4.15 and
build_web_compilers 4.1.1, after merging `main` at 714da9e. Two sessions,
each running the three frameworks back to back, size by size:

- 100 and 1,000 components: `--runs 3` (load average 4–20 from other
  worktrees' builds and tests);
- 5,000 components: `--runs 2`, without the `js` step (load average
  5–13). The machine has 16 GB; at this size the analysis server,
  build_runner, frontend_server and the analyzer reach 3–8 GB and macOS used swap,
  so the 5,000-component rows are less precise than the others (two cold
  starts of `ngx serve` took 135 s and 246 s, for example).

The `js` step is not measured at 5,000 components: dart2js needed 2.6 GB
at 1,000 components (and 46 s; 3.3 GB and 62.5 s before the generated code
was reduced ³), and grows with the program.

`ng serve` failed at 5,000 components (see the note under the table).

Type-checked, cold (median wall time; for two-step pipelines, the sum of
the medians):

| Components | Pipeline | Time | Peak RSS |
|---:|---|---:|---:|
| 100 | ngx_next: `ngx build` + `dart analyze`, empty cache ³ | 125 ms + 4.38 s = **4.51 s** | 993 MB |
| 100 | ngx_next: `ngx build` + `dart analyze`, warm cache ³ | 125 ms + 789 ms = **914 ms** | 272 MB |
| 100 | ngx_next: `ngx check`, empty caches ² ³ | **4.51 s** | 1,083 MB |
| 100 | ngx_next: `ngx check`, warm caches ² ³ | **796 ms** | 312 MB |
| 100 | ngx_next: `ngx check --checker cfe` ² ³ | **793 ms** | 303 MB |
| 100 | Angular: `ngc -p` (type check + JS emit) | **1.81 s** | 536 MB |
| 100 | Angular: `ngc -p`, `noEmit` (type check only) | **1.35 s** | 504 MB |
| 100 | Angular: `tsc -p`, `noEmit` (no template type checking) | 457 ms | 297 MB |
| 100 | ngdart: `build_runner build` + `dart analyze`, empty cache | 6.53 s + 4.95 s = **11.5 s** | 1,049 MB |
| 100 | ngdart: `build_runner build` + `dart analyze`, warm cache | 6.53 s + 898 ms = **7.43 s** | 508 MB |
| 1,000 | ngx_next: `ngx build` + `dart analyze`, empty cache ³ | 956 ms + 17.8 s = **18.8 s** | 1,527 MB |
| 1,000 | ngx_next: `ngx build` + `dart analyze`, warm cache ³ | 956 ms + 1.38 s = **2.34 s** | 394 MB |
| 1,000 | ngx_next: `ngx check`, empty caches ² ³ | **18.8 s** | 1,684 MB |
| 1,000 | ngx_next: `ngx check`, warm caches ² ³ | **1.44 s** | 441 MB |
| 1,000 | ngx_next: `ngx check --checker cfe` ² ³ | **5.51 s** | 935 MB |
| 1,000 | Angular: `ngc -p` (type check + JS emit) | **8.05 s** | 1,495 MB |
| 1,000 | Angular: `ngc -p`, `noEmit` (type check only) | **4.68 s** | 1,048 MB |
| 1,000 | Angular: `tsc -p`, `noEmit` (no template type checking) | 993 ms | 431 MB |
| 1,000 | ngdart: `build_runner build` + `dart analyze`, empty cache | 18.4 s + 19.9 s = **38.4 s** | 1,673 MB |
| 1,000 | ngdart: `build_runner build` + `dart analyze`, warm cache | 18.4 s + 2.05 s = **20.5 s** | 686 MB |
| 5,000 | ngx_next: `ngx build` + `dart analyze`, empty cache | 4.47 s + 115.2 s = **119.7 s** | 4,669 MB |
| 5,000 | ngx_next: `ngx build` + `dart analyze`, warm cache | 4.47 s + 9.74 s = **14.2 s** | 846 MB |
| 5,000 | Angular: `ngc -p` (type check + JS emit) | **32.1 s** | 4,025 MB |
| 5,000 | Angular: `ngc -p`, `noEmit` (type check only) | **17.2 s** | 3,234 MB |
| 5,000 | Angular: `tsc -p`, `noEmit` (no template type checking) | 2.75 s | 856 MB |
| 5,000 | ngdart: `build_runner build` + `dart analyze`, empty cache | 58.8 s + 82.1 s = **140.9 s** | 6,067 MB |
| 5,000 | ngdart: `build_runner build` + `dart analyze`, warm cache | 58.8 s + 13.7 s = **72.5 s** | 1,592 MB |

² Added in a later session (`ngx check` did not exist before). `ngx
check` costs what its two steps cost: the template maps are written by the build
(10–15% of the template compiler's time, see the error matrix above) and
read only for the diagnostics. `--checker cfe` runs the Dart front end
without the analyzer's lints and caches: at 100 components it is faster
than `ngc -p` with `noEmit` (0.79 s vs 1.35 s), at 1,000 slower (5.51 s
vs 4.68 s) but faster than `ngc -p` with emit (8.05 s), and in both cases
5.5x and 3.2x faster than the analyzer without a cache.

³ The ngx_next rows at 100 and 1,000 components (here and in the tables
below) were measured again after the generated view code was reduced
(shared creation instructions, one closure per listener, embedded views
without a class; see [Generated code](#generated-code)), in a later
session (Dart 3.6.2, `--runs 3`, load average 4–5, Node not available:
`ngc`, `ng` and build_runner not re-run). In that session, the code
before and after the change, back to back at 1,000 components: `dart
analyze` with an empty cache 17.6 s before and 16.1 s after, dart2js
62.5 s and 45.1 s (peak RSS 3.3 GB and 2.6 GB), JavaScript 11,525 KB
(1,138 KB gzipped) and 7,756 KB (900 KB), `ngx serve`'s cold start
14.6 s and 13.6 s (18.6 s in the run of the table: it varies by a few
seconds from run to run) and its API edit of the shared library 18.4 s
and 16.6 s (peak RSS 3.5 GB and 3.1 GB). `ngx build` itself is slower than in the first
session (0.96 s vs 0.73 s) because it now also records the template
spans (see the error matrix).

- "Warm" means nothing changed since the analysis cache was written, the
  best case of the analyzer's cache. `ngc`'s equivalent, a new process
  with an up-to-date `.tsbuildinfo`, was not faster than a cold build in
  the template compiler comparison above.
- `tsc` alone (no templates) takes 0.5–2.8 s: most of `ngc`'s time is
  Angular's own work, the template type-check blocks included.
- The empty-cache `dart analyze` first builds summaries of the Dart SDK
  and of ngx_next, then analyzes the sources and the generated
  `.ngx.dart` files (about 6x the size of the sources: 1.5 MB for the
  254 KB of the 100-component app).

JavaScript for production, cold:

| Components | Pipeline | Time | Peak RSS | JavaScript (gzip) |
|---:|---|---:|---:|---:|
| 100 | ngx_next: `ngx build` + `dart compile js -O4` ³ | 95 ms + 7.62 s = **7.72 s** | 805 MB | 946 KB (154 KB) |
| 100 | Angular: `ng build` (production) | **2.56 s** | 825 MB | 466 KB (70 KB) |
| 100 | ngdart: `build_runner build` + `dart compile js -O4` | 6.42 s + 6.95 s = **13.4 s** | 698 MB | 987 KB (94 KB) |
| 1,000 | ngx_next: `ngx build` + `dart compile js -O4` ³ | 875 ms + 45.1 s = **46.0 s** | 2,602 MB | 7,756 KB (900 KB) |
| 1,000 | Angular: `ng build` (production) | **9.35 s** | 2,168 MB | 3,414 KB (265 KB) |
| 1,000 | ngdart: `build_runner build` + `dart compile js -O4` | 18.7 s + 55.5 s = **74.1 s** | 2,893 MB | 8,773 KB (505 KB) |

- dart2js is a whole-program optimizing compiler; `ng build` is
  TypeScript's per-file emit plus esbuild. ngx_next is compiled in its
  production mode (`-Dngx.prod=true`), and the sizes include the deferred
  parts of the `@defer` blocks (68 files at 1,000 components), as
  Angular's include its lazy chunks (ngdart has no `@defer`). The first
  session's ngx_next rows counted `main.dart.js` only, in development
  mode. The ngx_next JavaScript is 2.2x (100 components) to 3.4x (1,000)
  Angular's gzipped size and 1.6–1.8x ngdart's for the same templates:
  per additional component about 7.6 KB (0.8 KB gzipped), against 3.3 KB
  (0.2 KB) for Angular and 8.6 KB (0.5 KB) for ngdart (the generated
  views compile to more code than Angular's template functions; emitting
  template functions was measured and rejected, see
  [Generated code](#generated-code)).

##### Generated code

The generated views are most of the JavaScript of the synthetic apps.
Their size at 100 components, change by change (dart2js `-O4`, production
mode, every output file; the JavaScript column of the table above):

| Generated code | JavaScript (gzip) |
|---|---:|
| Before | 1,318 KB (178 KB) |
| The views' `late` fields trusted (`@pragma('dart2js:late:trust')`: each is assigned in the creation pass before any read) | 1,175 KB (173 KB) |
| One closure per DOM listener (`View.listen` marks the view dirty, reports errors and turns a `false` result into `preventDefault()`, as Angular's `wrapListener`) | 1,148 KB (168 KB) |
| Shared creation instructions (`appendElement`, `appendText`, `appendAnchor`; static attributes as constant lists), signal inputs written through `applyValueUntracked` | 1,080 KB (165 KB) |
| Child components, output subscriptions and pure pipes created through shared helpers | 1,022 KB (158 KB) |
| Embedded views without static bindings as a creation function (`StaticEmbeddedView`), not a class | 957 KB (155 KB) |
| `@for` item factories as static functions, trivial `track` functions shared | 953 KB (154 KB) |
| One call registers and creates an element's only directive | 946 KB (154 KB) |

The generated source went from 1.75 MB to 1.53 MB, the runtime benchmark
did not change (see [Runtime](#runtime)), and the template type errors
are the same (the error matrix above). The analyzer's time follows the
number of generated libraries and classes more than their size (without
the generated libraries, `dart analyze` of the 1,000-component app takes
about 4 s of 17 s), so it improved less (8% at 1,000 components, ³).
###### Template functions: measured and rejected

Angular compiles a template to one function per view with instructions
over constant arrays (`ɵɵelementStart`, `consts`) and keeps the view state
in an array (the `LView`); ngx_next emits one class per component view
and per embedded view with bindings, and a typed field per binding. The
Angular shape was prototyped by hand on the synthetic component (a small
experimental runtime, replicated to 100 and 1,000 components; the types
the generator cannot name, a `@for` item or a pipe's result, kept
checked through `ngxWitness`-style expressions in a branch that never
runs). Template type errors were still reported and the server-rendered
HTML was byte for byte the same. It was measured in two variants:
create/update as top-level functions over a `List<Object?>` of slots
(*functions*), and the same in one stateless `const` class per template
(*template classes*, the smaller one once minified).

Development, 1,000 components (one job at a time; the current shape's
cells give the runs paired with the variants):

| | Current shape | Functions | Template classes |
|---|---:|---:|---:|
| Cold `dart analyze` | 14.6–17.5 s | 11.4–12.0 s | 12.1–13.0 s |
| DDC cold compile (frontend_server, as `ngx serve`) | 15.4–16.3 s | 11.1 s | 11.9 s |
| DDC, shared library API edit (2,005 modules) | 13.5–14.2 s | 9.2 s | 10.1 s |
| DDC, template edit of a leaf component | ~20 ms | ~20 ms | ~20 ms |
| DDC output | 122.0 MB | 76.7 MB | 80.8 MB |
| frontend_server peak RSS | 1.91–1.96 GB | 1.24 GB | 1.49 GB |

Production (dart2js `-O4`, production mode, every output file):

| | Current shape | Functions | Template classes |
|---|---:|---:|---:|
| 100 components: JavaScript (gzip) | 945 KB (153 KB) | 819 KB (157 KB) | 786 KB (147 KB) |
| 1,000 components: JavaScript (gzip) | 7,755 KB (897 KB) | 6,477 KB (947 KB) | 6,158 KB (847 KB) |
| 1,000 components: dart2js time / peak RSS | 40.4 s / 2.69 GB | 25.0 s / 1.81 GB | 27.1 s / 1.85 GB |

Runtime (benchmark/runtime with its views rewritten by hand as template
classes; headless Chrome, 4 alternating rounds of 30 iterations, median
of the medians):

| | Current shape | Template classes | |
|---|---:|---:|---:|
| dart2js create 10k rows | 22.8 ms | 27.9 ms | +22% (every round) |
| dart2js append 1k to 10k | 2.93 ms | 3.12 ms | +7% |
| dart2js tree create | 2.30 ms | 2.50 ms | +9% (noisy) |
| dart2js create 1k, clear, swap, update, largetable update | | | unchanged |
| dart2wasm create 10k, create 1k | | | unchanged |
| dart2wasm largetable update | 1.80 ms | 1.90 ms | +5% |

Without the generic `ctx` cast in the view constructor, create 10k was
still 16–18% slower. The likely cause is the extra object per view (the
slot list) and the garbage collection it brings at 10,000 rows: a Dart
object cannot hold an inline array, as the `LView` is the view in Ivy.

The analyzer's cost is in declarations: on the 1,000-component app, four
empty classes more per component cost 1.1 s and one class with 80
fields 1.5 s, against 0.5 s for doubling an update body (about 60
statements); emptying every template (definitions, imports and debug
info kept) leaves 7.3 s of 15.9 s, the rest being the type check of the
template expressions, which any shape keeps. Removing unused imports,
explicit types on the generated top-level declarations and inferred
fields, and dropping the debug info did not change it beyond the noise
(±0.4 s); importing the 17 `CommonModule` libraries in every library
costs 0.7 s (about 4%).

Conclusion: not adopted. Development builds gain 20–30% (analyzer, DDC)
and dart2js 33% of its time and memory, but the gzipped production
JavaScript only 6% (and the *functions* variant grows it 6%: unique
function names and tear-off tables compress worse than repeated
minified method names), and row creation, where ngx_next is faster than
Angular today, loses 16–22%. Emitting a different shape only for
development builds would make development and production run different
generated code (Angular emits the same code in both modes). A possible
next experiment, not done: keep generated classes with typed fields for
`@for` bodies (the per-row path) and template functions elsewhere, or
merge the slot list into the view's own allocation; it would have to
measure the analyzer, DDC and sizes again, since part of the gain comes
from removing those classes.

Development server (wall time from the file write to the rebuilt output;
in parentheses, the build time the tool reports):

| Components | Dev server | Cold start | Template edit | Class edit | Shared library comment edit | Shared library API edit | Peak RSS |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | ngx_next: `ngx serve` (DDC) ³ | 2.06 s | 238 ms (81 ms) | 238 ms (82 ms) | 163 ms (6 ms) | 1.62 s (1.46 s) | 633 MB |
| 100 | Angular: `ng serve` | 2.22 s | 228 ms (112 ms) | 222 ms (106 ms) | 907 ms (790 ms) | 1.21 s (1.09 s) | 1,355 MB |
| 100 | ngdart: `build_runner watch` + build_web_compilers (DDC) | 23.7 s | 1.08 s (760 ms) | 1.13 s (850 ms) | 2.85 s (2.50 s) | 4.00 s (3.70 s) | 1,034 MB |
| 1,000 | ngx_next: `ngx serve` (DDC) ³ | 18.6 s | 288 ms (131 ms) | 289 ms (131 ms) | 186 ms (30 ms) | 16.7 s (16.0 s) | 3,114 MB |
| 1,000 | Angular: `ng serve` | 8.68 s | 588 ms (469 ms) | 582 ms (461 ms) | 6.61 s (6.49 s) | 9.60 s (9.48 s) | 4,512 MB |
| 1,000 | ngdart: `build_runner watch` + build_web_compilers (DDC) | 57.4 s | 4.15 s (3.80 s) | 4.25 s (3.90 s) | 19.9 s (19.5 s) | 33.6 s (33.3 s) | 2,103 MB |
| 5,000 | ngx_next: `ngx serve` (DDC) | 190.5 s | 687 ms (590 ms) | 602 ms (539 ms) | 530 ms (412 ms) | 196.6 s (196.4 s) | 8,325 MB |
| 5,000 | Angular: `ng serve` | 39.0 s | (3.31 s) ¹ | (3.17 s) ¹ | failed ¹ | not measured ¹ | 6,581 MB |
| 5,000 | ngdart: `build_runner watch` + build_web_compilers (DDC) | 281.5 s | 70.5 s (70.0 s) | 145.7 s (145.0 s) | 157.2 s (156.0 s) | 318.4 s (318.0 s) | 4,825 MB |

¹ At 5,000 components `ng serve` (Node's default heap) started in 39 s
and rebuilt each template and class edit in 3.1–3.4 s (the reported
time; this session's wall times were lost with the failure). The first
shared library edit then ended with `Application bundle generation
failed.` after 39 s, without a diagnostic, and the session stopped
(peak RSS 6.6 GB; `ngc --watch` ran out of memory at this size too, see
above). The earlier 5,000-component session also stopped on a failed
rebuild.

- `ngx serve`'s cold start is `ngx build` plus a full DDC compile of
  every library to its own module (10,344 modules at 5,000 components:
  `ngx` 5–10 s, DDC 130–236 s in the two runs). An API change of a
  library that every component imports recompiles all of its dependents
  in frontend_server, which is why that column grows with the app.
- A comment (or function body) edit of that library recompiles one
  library in `ngx` (its shape did not change) and one module in
  frontend_server; `ng serve` and build_runner rebuild every dependent
  component.

Type-checked editor loop (per edit: wall time to the end of the rebuild /
to the end of the analysis server's re-analysis):

| Components | Loop | Initial analysis | Template edit | Class edit | Shared library comment edit | Shared library API edit | Peak RSS (builder + analysis server) |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | ngx_next: `ngx watch` + analysis server ³ | 5.12 s | 173 ms / 299 ms | 174 ms / 298 ms | 166 ms / 214 ms | 249 ms / 1.52 s | 73 MB + 906 MB |
| 100 | ngdart: `build_runner watch` + analysis server | 5.11 s | 434 ms / 698 ms | 493 ms / 542 ms | 2.40 s / 2.57 s | 3.00 s / 3.57 s | 547 MB + 968 MB |
| 1,000 | ngx_next: `ngx watch` + analysis server ³ | 20.1 s | 194 ms / 334 ms | 187 ms / 328 ms | 176 ms / 216 ms | 1.90 s / 13.3 s | 188 MB + 1,485 MB |
| 1,000 | ngdart: `build_runner watch` + analysis server | 21.6 s | 547 ms / 759 ms | 530 ms / 624 ms | 9.40 s / 9.99 s | 12.8 s / 16.4 s | 1,110 MB + 1,651 MB |
| 5,000 | ngx_next: `ngx watch` + analysis server | 102.7 s | 206 ms / 1.14 s | 200 ms / 983 ms | 192 ms / 421 ms | 3.58 s / 85.1 s | 552 MB + 4,785 MB |
| 5,000 | ngdart: `build_runner watch` + analysis server | 96.7 s | 1.03 s / 1.98 s | 736 ms / 1.12 s | 48.8 s / 53.6 s | 72.0 s / 106.4 s | 3,052 MB + 5,272 MB |

- The analysis server is most of the time and memory of this loop:
  `ngx watch` itself stays at 70–552 MB.

### Runtime

`runtime_bench.dart` runs the runtime suite for the four frameworks in
headless Chrome, back to back, and reports the bundle sizes:

- **ngx_next:** `benchmark/runtime/web/main.dart`, compiled exactly like
  `browser.dart` does (prod mode, `-Dngx.prod=true`).
- **ngdart / ngx_dart:** `benchmark/angulardart/app` (excluded from the
  repository's analysis), written to the work directory as a package with
  the `package:ngdart/` imports rewritten for ngx_dart, generated with
  `build_runner build` and compiled from `web/main.dart`. AngularDart's dev
  mode follows assertions, which `dart compile js -O4` drops: the apps run
  in prod mode (the page checks and reports it).
- **Angular 22:** `benchmark/angulardart/angular_app` (TypeScript), written
  to the work directory as an Angular CLI project and built for
  production with `ng build` (the `@angular/build:application` builder:
  esbuild, `optimization: true`, no source maps, no output hashing).

The Angular components (`angular_app/src/components.ts`) are the
TypeScript originals of `runtime/components.dart`: js-framework-benchmark's
`angular-cf` app (`@for ... track item.id`) and Angular's `tree` and
`largetable` benchmarks, with plain fields. Differences:

- Angular 22 made `OnPush` the default change detection strategy. The
  originals rely on checking every component (mutated plain fields, then
  a tick), so the components declare `ChangeDetectionStrategy.Eager` (the
  former `Default`), the strategy of the Dart versions.
- Angular 22 applications are zoneless by default, and so is the suite
  (`createApplication` with `provideZonelessChangeDetection()`, no
  zone.js). Without zone.js `ApplicationRef.tick()` only refreshes views
  marked dirty, so the timed part is the state change, `markForCheck()` on
  the component and `ApplicationRef.tick()`: what a template event
  listener of the originals does (it marks its component dirty) before
  the scheduler ticks.
- The row labels come from a seeded mulberry32 generator instead of
  Dart's `Random(42)`: the same word lists and distribution, other words.

The AngularDart components (`app/lib/components.dart`) have the markup,
data and operations of `runtime/components.dart`, in AngularDart idioms:

- `JsBenchmarkApp`: `*ngFor="let item of data; trackBy: itemById"` for the
  keyed rows (the original's `@for ... track item.id`);
- `TreeComponent`: `<tree *ngIf="data.right != null" [data]="data.right!">`,
  the same anchor plus embedded view as `@if`; `directives: [NgIf,
  TreeComponent]` for the recursion;
- `LargeTableComponent`: nested `*ngFor`s with a `trackByIndex` function
  (`track $index`).

The suites (`app/lib/suite.dart`, `angular_app/src/suite.ts`) have the
same benchmarks, setups, 5 warm-up and 15 timed runs per benchmark, each
in a fresh application, and report medians. In AngularDart each run
bootstraps with `runApp` (a new injector, `NgZone` and `ApplicationRef`)
on a new host element. The timed part is `zone.run(op)`: the state change
runs inside the app's zone, and when the zone's turn ends `NgZone` emits
`onMicrotaskEmpty` synchronously and `ApplicationRef` runs `tick()`. That
is what happens after a click handler of the original apps, and it is the
AngularDart way to run change detection synchronously
(`ApplicationRef.tick()` is `@protected`). After the first run of each
benchmark both suites check the DOM (row, cell or node counts, updated
text), which proves that change detection ran inside the timed part.

dart2wasm: ngdart is built on `dart:html`, which dart2wasm does not
support, so it only runs with dart2js. ngx_dart (on `package:web`)
compiles and runs with dart2wasm as well.

#### Runtime results

One session, after the runtime work described under
[Runtime](#what-the-numbers-show) below, in headless Chrome 158 on the
same machine. The load average was 8.8 before and 7.7 after, from other
worktrees' builds. 3 rounds in rotating order. The table shows the
medians of the 45 timed runs (3 x 15, each round after 5 warm-up runs),
in milliseconds (`dart run benchmark/angulardart/runtime_bench.dart
--rounds 3`). Chrome rounds `performance.now()` to 0.1 ms, so values of
0.0–0.2 ms are coarse.

| Benchmark | ngx_next dart2js | Angular 22 (esbuild) | ngdart dart2js | ngx_dart dart2js | ngx_next dart2wasm | ngx_dart dart2wasm |
|---|---:|---:|---:|---:|---:|---:|
| create 1k rows | 2.7 | 3.2 | 2.9 | 3.0 | 4.7 | 4.8 |
| replace all 1k rows | 3.0 | 3.6 | 3.0 | 3.0 | 5.0 | 4.9 |
| partial update (every 10th of 1k) | 0.1 | 0.1 | 0.1 | 0.1 | 0.1 | 0.1 |
| select row | 0.1 | 0.1 | 0.1 | 0.1 | 0.1 | 0.1 |
| swap rows | 0.1 | 0.1 | 4.2 | 4.2 | 0.1 | 4.1 |
| remove row | 0.1 | 0.1 | 0.1 | 0.1 | 0.2 | 0.2 |
| create 10k rows | 24.7 | 29.9 | 29.7 | 31.0 | 49.6 | 50.8 |
| append 1k rows to 10k | 3.4 | 4.6 | 4.3 | 5.2 | 5.7 | 6.7 |
| clear 1k rows | 0.4 | 0.4 | 0.5 | 0.5 | 0.5 | 0.6 |
| clear 10k rows | 4.3 | 4.9 | 6.6 | 6.6 | 5.4 | 6.9 |
| tree: create (2047 nodes) | 2.2 | 3.3 | 1.7 | 1.8 | 3.4 | 2.7 |
| tree: update values | 0.3 | 0.5 | 0.3 | 0.3 | 0.4 | 0.3 |
| tree: destroy | 0.3 | 0.4 | 0.3 | 0.3 | 0.3 | 0.5 |
| tree: detect changes (no change) | 0.2 | 0.3 | 0.2 | 0.2 | 0.2 | 0.1 |
| largetable: create (200 x 40) | 4.1 | 5.5 | 5.9 | 6.2 | 7.1 | 8.7 |
| largetable: update | 0.8 | 1.0 | 1.6 | 1.5 | 2.0 | 2.5 |
| largetable: destroy | 0.6 | 0.7 | 0.8 | 0.8 | 0.6 | 0.7 |

Before that work (main at 80cb719, same command, load average 10.1
before and 6.5 after), ngx_next took 3.9 / 39.8 ms to create 1k / 10k
rows with dart2js (57.3 ms with dart2wasm), 6.7 ms to clear 10k rows
(12.2 ms), 3.7 ms to create the tree, 0.5 ms to check the unchanged tree,
7.7 ms to create the large table and 2.2 ms to update it; the other
frameworks' numbers were within the noise of the ones above.

Bundle sizes of the same benchmark app (the three benchmark components
and the suite; the Dart harnesses use `package:web`; the Angular build
has no lazy chunks):

| Bundle | Size | gzip -9 |
|---|---:|---:|
| ngx_next, dart2js `main.dart.js` | 212.5 KB | 68.8 KB |
| Angular 22, `ng build` `main.js` | 119.1 KB | 40.0 KB |
| ngdart, dart2js `main.dart.js` | 220.7 KB | 65.3 KB |
| ngx_dart, dart2js `main.dart.js` | 163.8 KB | 52.4 KB |
| ngx_next, dart2wasm `main.wasm` + `main.mjs` | 253.3 + 20.2 KB | 88.7 + 4.7 KB |
| ngx_dart, dart2wasm `main.wasm` + `main.mjs` | 203.4 + 18.6 KB | 70.8 + 4.3 KB |

(gzip -9 is zlib level 9, `GZipCodec(level: 9)`.)

### What the numbers show

Compiler, template compiler only (`compiler_bench.dart`; what each tool
costs by itself, not how long it takes to get a type-checked or runnable
app, see [End-to-end pipelines](#end-to-end-pipelines)):

- **Cold builds:** ngx_next is 15–19x faster than Angular's `ngc` in wall
  time (97 ms vs 1.82 s at 100 components, 3.96 s vs 69.6 s at 5,000).
  Against build_runner it is 16–71x faster than the build phase alone and
  16–109x faster in wall time. build_runner's wall time adds about 2 s to
  compile the build script (once per checkout or dependency change) and
  2–3 s more for the asset graph and process start.
- **Memory:** a cold build peaks at 68–482 MB for ngx_next, 0.5–3.1 GB
  for `ngc` and 0.7–1.8 GB for build_runner. In watch mode ngx_next stays
  at 66–486 MB. `ngc --watch` grows to 1.1 GB at 100 components and
  2.9 GB at 1,000, and runs out of memory at 5,000, even with an 8 GB
  heap. build_runner watch grows to 3.9 GB (ngdart) and 4.5 GB (ngx_dart)
  at 5,000.
- **No-op builds:** with its build cache, ngx_next finishes in 21–96 ms.
  build_runner's own no-op phase takes 35–300 ms (it compares digests in
  its asset graph), but its wall time is 1.4–3.2 s (process start, reading
  the graph). A new `ngc` process is not faster than a cold one (1.56 s at
  100 components, 88.8 s at 5,000).
- **Local edits:** a template or class edit costs ngx_next 3–46 ms. It
  costs build_runner 0.1–0.9 s, or 0.5–1.1 s from save to output; it
  rebuilds the edited library and the libraries whose resolved imports
  changed. `ngc --watch` takes 0.25 s at 100 components, 3.6–6.7 s at
  1,000 and 15–77 s at 5,000 (near its heap limit, before it crashed).
- **Shared library edits:** any change to a library that every component
  imports, even a comment, makes build_runner rebuild every component
  (N + 2 outputs): 42–56 s at 5,000 components. `ngc --watch` takes 1.0 s
  at 100 components and 14 s at 1,000. ngx_next takes 0.6–32 ms: it
  compares the shape of the changed library and recompiles only that
  library. A real API change rebuilds every dependent library in all
  three: 3.2 s for ngx_next at 5,000 components, against 46–58 s for
  build_runner (`ngc`: 12 s at 1,000).
- **ngdart and ngx_dart** compile at about the same speed. ngx_dart's
  `package:web` dependency is larger to analyze, and its watch sessions use
  more memory.

Compiler, end to end ([End-to-end pipelines](#end-to-end-pipelines): the
same result for every framework; the gap of the template compiler alone
does not carry over):

- **Type-checked, cold:** `ngx build` + `dart analyze` with an empty
  analysis cache (a fresh CI machine) is 2.3–3.7x *slower* than `ngc -p`
  (4.5 s vs 1.8 s at 100 components, 18.8 s vs 8.1 s at 1,000, 120 s vs
  32 s at 5,000). `ngx build` is 3–5% of that time; the rest is the Dart
  analyzer, which also re-reads the SDK and ngx_next and checks the
  generated code. With a warm analysis cache and nothing changed it is
  faster than `ngc`, even with `noEmit` (0.91 s vs 1.35 s, 2.3 s vs
  4.7 s, 14 s vs 17 s), because the analyzer's cache works where a new
  `ngc` process with `.tsbuildinfo` does not. Against ngdart it is faster
  in every case: build_runner alone takes 6.5–59 s. `ngx check` runs the
  same two steps in one command and reports the template type errors at
  the template, as `ngc` does; with the Dart front end as the type checker
  (`--checker cfe`, no cache needed) a cold check takes 0.79 s at 100
  components and 5.51 s at 1,000 (vs `ngc -p` `noEmit`: 1.35 s and
  4.68 s).
- **Production JavaScript:** dart2js dominates, and the ngx_next pipeline
  is 3.0x (100 components) to 4.9x (1,000) *slower* than `ng build`
  (7.7 s vs 2.6 s, 46 s vs 9.4 s), needs more memory (2.6 GB vs 2.2 GB at
  1,000) and produces 2.2–3.4x Angular's gzipped JavaScript. At 1,000
  components it is faster than ngdart's pipeline (74 s, whose dart2js
  step alone took 55.5 s in the first session) but produces 1.8x its
  gzipped JavaScript.
- **Development server:** `ngx serve` (DDC, type-checked by the Dart front
  end) starts about as fast as `ng serve` at 100 components (2.1 s vs
  2.2 s) and 2.1x slower at 1,000 (18.6 s vs 8.7 s; 190 s vs 39 s at
  5,000), since DDC compiles every library to its own module. After that
  it is as fast or faster for most edits: template and class edits take
  the same time as Angular's at 100 components (0.24 s), half of it at
  1,000 (0.29 s vs 0.59 s) and about a fifth at 5,000 (0.6–0.7 s vs
  3.2–3.3 s reported); a comment or function-body edit of a library
  that every component imports is ready in 0.16–0.53 s, against
  0.9–6.6 s for `ng serve`, because
  `ngx` and frontend_server recompile only that library. A real API
  change of that library is 1.3–1.7x slower than `ng serve` (17 s vs
  9.6 s at 1,000 components; 197 s at 5,000, where `ng serve` failed),
  as frontend_server recompiles every dependent library. It uses less
  memory than `ng serve` up to 1,000 components (0.6 GB vs 1.4 GB, 3.1 GB
  vs 4.5 GB) and 8.3 GB at 5,000. ngdart's build_runner and
  build_web_compilers are slower than both at every size.
- **Editor loop:** with `ngx watch` and the Dart analysis server running,
  a template or class edit is type-checked 0.2–0.35 s after the save up
  to 1,000 components (about 1 s at 5,000), and a comment edit of the
  shared library 0.2–0.4 s (ngdart: 2.6–54 s). An API edit of the shared
  library takes the analysis server 1.5–85 s; `ngx watch`'s own part is
  0.2–3.6 s.
- **Memory:** `ngx build`'s 7–10x lower memory does not carry over to the
  pipelines: the Dart tools around it peak at 1–4.7 GB (`dart analyze`),
  2.6 GB at 1,000 components (dart2js), 3.1–8.3 GB (frontend_server in
  `ngx serve`) and 0.9–4.8 GB (analysis server), the same range as
  Angular's (0.5–4.5 GB, 6.6 GB for `ng serve` at 5,000).
- **Errors:** the Dart tools report every template error `ngc` reports,
  but type errors in templates point into the generated `.ngx.dart`, and
  `ngx build` alone reports only structural errors, no type errors (see
  [the error matrix](#template-errors-which-tool-reports-them)).

So ngx_next is fast where it does its own work (template compilation,
and incremental rebuilds that recompile only libraries whose shape
changed), and where the Dart tools behind it are incremental too (the
editor loop, `ngx serve` after the cold start). Cold type checking,
production JavaScript and cold starts of the dev server are bound by the
Dart analyzer, dart2js and DDC, and there ngx_next is slower than Angular
today.

Runtime:

- **dart2js:** ngx_next is now the fastest of the four on creation, except
  the tree: 1k rows 2.7 ms (Angular 3.2, ngdart 2.9), 10k rows 24.7 ms
  (29.9, 29.7), the large table 4.1 ms (5.5, 5.9), appending 1k rows
  3.4 ms (4.6, 4.3), clearing 10k rows 4.3 ms (4.9, 6.6) and updating the
  large table 0.8 ms (1.0, 1.6). The tree is faster than Angular's
  (2.2 vs 3.3 ms) but slower than both AngularDarts' (1.7–1.8 ms); its
  updates, destruction and unchanged checks are at their level (0.2–0.3
  ms).
- **What was measured and changed** (CPU profiles of each benchmark in
  headless Chrome, the generated JS, and A/B runs of each change; the
  commit messages have the before/after numbers):
  - *Casts in the renderer:* about 15% of creating 10k rows went to
    dart2js checks of the casts to `package:web` types (`as web.Node`,
    interceptor-based). The renderer's DOM methods trust them
    (`dart2js:as:trust`), as do the repeater and the loop variable cast,
    whose values come from the typed collection.
  - *Template check on each append:* `appendChild` / `insertBefore` check
    for a `<template>` parent (Angular's `isTemplateNode`). Comparing
    `nodeName` costs 16 ns, `'content' in node` 44 ns (a miss through the
    whole prototype chain, megamorphic across element types); dart2wasm
    tests the property with a converted-once name instead.
  - *Megamorphic view state:* every generated view is its own JS class, so
    the base-class code that change detection, insertion and destruction
    run for every view (flags, consumer, containers, components...) made
    megamorphic property accesses: 0.22 ms vs 0.10 ms for the same
    traversal with the state in one class (JS microbenchmark). The state
    moved to a single `_ViewData` class, as ngdart's `ViewData`: one
    megamorphic load per method. This halved tree checks and large table
    updates.
  - *Allocations per view:* the node walks of insertion and removal used
    `sync*` generators; the reactive consumer was allocated per view (now
    borrowed from a pool for each refresh and kept only by views that
    read a signal, as Angular's `getOrBorrowReactiveLViewConsumer`);
    `@if` / `@switch` branch factories were bound closures created per
    container (now static generated functions taking the host view).
  - *Bookkeeping per view:* the change detection scheduler was looked up
    through the view tree on each insertion (now cached); the renderer's
    `begin()` / `end()` ran per refreshed view (now per checked root, as
    Angular's `detectChangesInternal`); after-content / after-view hooks
    were tested per instance on every check (now a bit mask computed
    once); removal read the parent node before `removeChild` (now
    `node.remove()`, as Angular).
  - *Styles:* removing an inline style property costs about 100 ns even
    when the element has none; a `[style.x]` binding's first update to an
    empty value (half the cells of the striped table) skips it when the
    element has no `style` attribute.
  - *dart2wasm:* converting a Dart string to JS copies it character by
    character across the boundary (about 16% of creating rows); the
    renderer keeps the JS strings of tag, attribute, class, style and
    event names and static attribute values (bounded caches). The
    repeater's casts to `ForView<View, T>` were full generic subtype tests
    (12% of the large table update); it now uses a non-generic interface.
  - *Hypotheses that did not hold:* the renderer indirection itself
    (dart2js devirtualizes the calls; the cost was in the casts and the
    template check), dev-mode code in prod builds (tree-shaken), hydration
    and animation hooks (tree-shaken when unused).
- **Remaining gaps:** creating the tree is still 30% slower than
  AngularDart (2.2 vs 1.7 ms with dart2js, 3.4 vs 2.7 ms with dart2wasm):
  per node, ngx_next creates a `ComponentRef` and a node injector (the
  Angular model; ngdart instantiates child components directly) and
  allocates the lists of its containers, components and root nodes. The
  next candidate is cloning prototype DOM for static template subtrees
  (cloneNode plus navigation took 11 ms against 15–18 ms for
  createElement in a raw JS test of 10k rows); it has to stay out of
  hydration, directives, i18n and animations, so it is a compiler and
  renderer feature of its own. With dart2wasm, ngx_dart is still ahead on
  the tree (create, update and unchanged check).
- **Keyed moves:** swapping two rows of 1k takes 0.1 ms in ngx_next and
  Angular, and 4.1–4.2 ms in both AngularDart versions. Their `NgFor` (the
  classic `DefaultIterableDiffer`) makes far more DOM moves than the two
  needed. ngx_next's `@for` reconciler is Angular's current one.
- Updates, selection and removal are at or below Chrome's 0.1 ms timer
  resolution for all four.
- **dart2wasm:** ngx_next is now at or ahead of ngx_dart on rows (10k rows
  49.6 vs 50.8 ms, clearing them 5.4 vs 6.9 ms) and the large table
  (create 7.1 vs 8.7 ms, update 2.0 vs 2.5 ms), and behind on the tree.
  Both are slower than with dart2js on most benchmarks.
- **Bundle size:** Angular's `main.js` is the smallest (119.1 KB, 40.0 KB
  gzipped). Gzipped, ngx_next's dart2js bundle (212.5 KB, 68.8 KB) is 72%
  larger than Angular's, 5% larger than ngdart's (65.3 KB) and 31% larger
  than ngx_dart's (52.4 KB). Attributing the minified output to its
  sources (source map) shows 32 KB of ngx_next code, 9 KB of benchmark
  code, the harness's `Uri.parse` (13 KB, as in the AngularDart
  harnesses), the Dart runtime (type representation, async, collections)
  and 57 KB the map leaves unattributed (class and type tables,
  constants). About 5.7 KB gzipped (18 KB
  minified) comes from services every application registers although this
  one never injects them: the location services (`Location`,
  `PathLocationStrategy`, `BrowserPlatformLocation`, `ViewportScroller`;
  4.4 KB gzipped with the stream and `RegExp` code they bring),
  `TransferState` (JSON decoding, 1 KB) and `Title` / `Meta` / `Seo`.
  Angular declares them `providedIn: 'root'`, so they are only bundled
  when injected; Dart `Type` tokens carry no static metadata the injector
  could find, so ngx_next registers their defaults at bootstrap
  (`TODO(runtime)` in `platform/browser/bootstrap.dart`).
