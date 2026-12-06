# Benchmarks

Two suites: the **compiler** (`ngx build` on synthetic apps, with an
Angular `ngc` comparison) and the **runtime** (js-framework-benchmark
operations and Angular's `tree` / `largetable` benchmarks, in the VM and in
the browser).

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

### Angular ngc comparison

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

- Cold builds: `ngx` is about 10x faster than `ngc` from 1,000
  components up, and needs 7.5–10x less memory.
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

Same machine; medians of 15 runs after 5 warm-up runs, in milliseconds.
Columns: Dart VM (server renderer), dart2js and dart2wasm (DOM renderer,
headless Chrome 158).

| Benchmark | VM (server DOM) | dart2js | dart2wasm |
|---|---:|---:|---:|
| create 1k rows | 0.88 | 3.5 | 5.4 |
| replace all 1k rows | 3.90 | 4.0 | 6.4 |
| partial update (every 10th of 1k) | 0.05 | 0.1 | 0.1 |
| select row | 0.04 | 0.1 | 0.1 |
| swap rows | 0.05 | 0.1 | 0.1 |
| remove row | 0.12 | 0.2 | 0.2 |
| create 10k rows | 26.46 | 33.3 | 61.3 |
| append 1k rows to 10k | 1.30 | 3.9 | 7.2 |
| clear 1k rows | 0.12 | 0.5 | 1.1 |
| clear 10k rows | 1.76 | 6.3 | 14.2 |
| tree: create (2047 nodes) | 2.02 | 3.6 | 3.9 |
| tree: update values | 0.49 | 0.5 | 0.5 |
| tree: destroy | 0.46 | 0.5 | 0.6 |
| tree: detect changes (no change) | 0.43 | 0.4 | 0.3 |
| largetable: create (200 x 40) | 7.16 | 7.0 | 8.3 |
| largetable: update | 1.19 | 1.9 | 2.6 |
| largetable: destroy | 0.31 | 1.3 | 0.8 |

What the numbers show:

- **Browser (dart2js and dart2wasm):** costs scale linearly with the number
  of rows, cells or nodes. dart2js is faster than dart2wasm on every
  creation benchmark. Each DOM call from Wasm crosses the JS boundary, and
  the runtime is dominated by DOM calls.
- **VM server DOM:** costs scale linearly too. `SParentNode` keeps its
  children in an intrusive doubly linked list, so `appendChild`,
  `insertBefore`, `removeChild` and sibling navigation are O(1). (With the
  previous `List`, clearing 10k rows took 57 ms and appending 1k rows to 10k
  took 16 ms.)
