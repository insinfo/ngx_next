# Benchmarks

Two suites: the **compiler** (`ngx build` on synthetic apps, with an
Angular `ngc` comparison) and the **runtime** (js-framework-benchmark
operations and Angular's `tree` / `largetable` benchmarks, in the VM and in
the browser). Both are also compared with classic AngularDart (`ngdart`
and `ngx_dart`, see [AngularDart comparison](#angulardart-comparison)).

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

# Classic AngularDart (ngdart 8, ngx_dart 9) next to ngx_next: compiler and runtime.
dart run benchmark/angulardart/compiler_bench.dart [--sizes 100,1000,5000] [--runs 3] [--edits 5] [--work-dir <dir>]
dart run benchmark/angulardart/runtime_bench.dart [--compilers dart2js,dart2wasm] [--rounds 1] [--chrome <path>]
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

## AngularDart comparison

`benchmark/angulardart/` compares ngx_next with the two classic,
build_runner based AngularDart releases:

- **ngdart 8.0.0-dev.4** (compiler: ngcompiler 3.0.0-dev.3), the last
  community release of AngularDart, built on `dart:html`;
- **ngx_dart 9.0.0-dev.2** (compiler: ngx_compiler 9.0.0-dev.2), a fork of
  ngdart ported to `package:web`.

Both compile templates with build_runner 2.4.15 and package:analyzer.
They resolve on Dart 3.6.2 without `dependency_overrides` (analyzer 6.11.0,
build 2.4.2, build_resolvers 2.4.4, build_runner_core 8.0.0, source_gen
1.5.0, dart_style 2.3.8). The benchmark apps are packages with their own
pubspec, written to a work directory and resolved with
`dart pub get --offline` (falling back to `dart pub get`). ngx_next's own
pubspec gains no dependency.

### Compiler

`compiler_bench.dart` writes the synthetic app of the compiler benchmark
(`writeAngularDartApp` in `synthetic_app.dart`: same tree, files, feature
folders, class members, pipes and directive) in classic AngularDart syntax
for each framework. Only the framework's template and stylesheet builders
run. There is no build_web_compilers, so no DDC or dart2js.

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

Measured per framework and size, back to back (ngx_next, ngdart, ngx_dart)
so they see the same machine load:

- **Cold build:** `dart run build_runner build --delete-conflicting-outputs`
  after deleting `.dart_tool/build` (build script, asset graph and the
  generated files), median of 3. Reported both ways:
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
- **No-op build:** the same command with everything up to date.
- **Incremental:** a `build_runner watch` session with the four edits of
  `incremental_worker.dart` (template edit of a leaf component, class edit,
  comment edit and API edit of the shared pipes library), each repeated 5
  times, one second apart. Reported: build_runner's `Succeeded after` time
  of each rebuild (the equivalent of the in-process build time ngx's
  worker reports) and, in parentheses, the wall time from the file write
  to the end of the rebuild (adds the file watcher's latency). Edits are
  written atomically (a new file renamed over the source, as editors
  save); with in-place writes, rebuilds failed more often (the watcher can
  see the file between truncation and write).
- **Peak RSS of the process tree:** `TreeRssSampler` (`process_tree.dart`)
  polls `ps` every 100 ms and sums the RSS of the root process and all its
  descendants; the reported peak is the larger of that and the root's exact
  peak from `/usr/bin/time -l`. `dart run build_runner` runs the build
  script in an isolate of the same process, but compiles it in a separate
  frontend-server process, which `/usr/bin/time` alone would miss. For
  ngx_next (one process) the numbers are `build_bench.dart`'s.

#### Compiler results

Same machine (Apple M-series, 10 cores, macOS, Dart 3.6.2), with other
builds running on it: load averages of 9–10 during the 100-component run,
15 falling to 5 during the 1,000-component run and 5 rising to 18 during
the 5,000-component run (`uptime` before and after each size). The first
1,000-component run was visibly disturbed (ngx_dart's three cold builds:
39–51 s); the table shows its repeat. Cold builds are medians of 3, watch
edits medians of 5 (of 3 at 5,000 components, `--edits 3`; a 5,000
component shared-library rebuild takes one to two minutes). ngx_next's
numbers come from `build_bench.dart`, run back to back with the others.

Cold and no-op builds:

| Components | Framework | Cold: wall | Cold: build time | Build script compile | Cold peak RSS | No-op: wall | No-op: build time |
|---:|---|---:|---:|---:|---:|---:|---:|
| 100 | ngx_next | 129 ms | 104 ms | – | 65 MB | 111 ms | – |
| 100 | ngdart | 7.15 s | 3.60 s | 2.20 s | 683 MB | 1.76 s | 38 ms |
| 100 | ngx_dart | 8.92 s | 4.70 s | 2.50 s | 717 MB | 1.48 s | 38 ms |
| 1,000 | ngx_next | 1.04 s | 1.00 s | – | 153 MB | 908 ms | – |
| 1,000 | ngdart | 27.8 s | 23.6 s | 3.00 s | 712 MB | 1.63 s | 88 ms |
| 1,000 | ngx_dart | 23.3 s | 19.4 s | 2.20 s | 779 MB | 1.59 s | 75 ms |
| 5,000 | ngx_next | 3.81 s | 3.78 s | – | 540 MB | 2.73 s | – |
| 5,000 | ngdart | 71.2 s | 67.0 s | 2.30 s | 1,623 MB | 2.06 s | 167 ms |
| 5,000 | ngx_dart | 74.8 s | 70.0 s | 2.10 s | 1,796 MB | 3.11 s | 232 ms |

"Build time" is the time `ngx build` reports, or build_runner's
`Succeeded after` (the build phase, without the build script compile, the
asset graph and the process start). The wall time includes everything.

Incremental rebuilds (`ngx watch`'s builder / `build_runner watch`):

| Components | Framework | Template edit | Class edit | Shared library comment edit | Shared library API edit | Watch peak RSS |
|---:|---|---:|---:|---:|---:|---:|
| 100 | ngx_next | 2.9 ms | 2.3 ms | 0.8 ms | 29 ms | 68 MB |
| 100 | ngdart | 120 ms (442 ms) ¹ | 182 ms (448 ms) | 2.20 s (2.49 s) | 2.20 s (2.46 s) | 544 MB |
| 100 | ngx_dart | 158 ms (419 ms) | 121 ms (381 ms) | 1.80 s (2.10 s) | 1.90 s (2.20 s) | 634 MB |
| 1,000 | ngx_next | 20 ms | 12 ms | 12 ms | 447 ms | 195 MB |
| 1,000 | ngdart | 685 ms (966 ms) | 571 ms (832 ms) | 9.10 s (9.41 s) | 10.5 s (10.8 s) | 1,437 MB |
| 1,000 | ngx_dart | 228 ms (530 ms) ¹ | 197 ms (550 ms) | 9.50 s (9.85 s) | 10.8 s (11.1 s) | 1,709 MB |
| 5,000 | ngx_next | 48 ms | 38 ms | 38 ms | 1.68 s | 617 MB |
| 5,000 | ngdart | 528 ms (800 ms) ¹ | 410 ms (735 ms) | 52.7 s (53.0 s) | 94.0 s (94.4 s) | 3,377 MB |
| 5,000 | ngx_dart | 1.10 s (1.37 s) ¹ | 546 ms (815 ms) | 80.0 s (81.1 s) | 111 s (112 s) | 4,442 MB |

For build_runner: the `Succeeded after` time, and in parentheses the wall
time from the file write to the end of the rebuild.

¹ One rebuild of the session failed and is not in the median. In 4 of the
6 watch sessions above (6 of 8 with the disturbed first 1,000-component
run), one template-edit rebuild failed with `Invalid constant value` on an
entry of a component's `directives` list, in both frameworks.
The same edit succeeds in a new `build_runner build`, so it is a state
problem of build_runner's long-lived analysis driver, not of the edited
code. The script records the failure, repairs the build with an
unmeasured whitespace edit and makes another edit.

### Runtime

`runtime_bench.dart` runs the runtime suite for the three frameworks in
headless Chrome, back to back, and reports the bundle sizes:

- **ngx_next:** `benchmark/runtime/web/main.dart`, compiled exactly like
  `browser.dart` does (prod mode, `-Dngx.prod=true`).
- **ngdart / ngx_dart:** `benchmark/angulardart/app` (excluded from the
  repository's analysis), written to the work directory as a package with
  the `package:ngdart/` imports rewritten for ngx_dart, generated with
  `build_runner build` and compiled from `web/main.dart`. AngularDart's dev
  mode follows assertions, which `dart compile js -O4` drops: the apps run
  in prod mode (the page checks and reports it).

The components (`app/lib/components.dart`) have the markup, data and
operations of `runtime/components.dart`, in AngularDart idioms:

- `JsBenchmarkApp`: `*ngFor="let item of data; trackBy: itemById"` for the
  keyed rows (the original's `@for ... track item.id`);
- `TreeComponent`: `<tree *ngIf="data.right != null" [data]="data.right!">`,
  the same anchor plus embedded view as `@if`; `directives: [NgIf,
  TreeComponent]` for the recursion;
- `LargeTableComponent`: nested `*ngFor`s with a `trackByIndex` function
  (`track $index`).

The suite (`app/lib/suite.dart`) has the same benchmarks, setups, 5 warm-up
and 15 timed runs per benchmark, each in a fresh application, and reports
medians. Each run bootstraps with `runApp` (a new injector, `NgZone` and
`ApplicationRef`) on a new host element. The timed part is
`zone.run(op)`: the state change runs inside the app's zone, and when the
zone's turn ends `NgZone` emits `onMicrotaskEmpty` synchronously and
`ApplicationRef` runs `tick()`. That is what happens after a click handler
of the original apps, and it is the AngularDart way to run change
detection synchronously (`ApplicationRef.tick()` is `@protected`). After
the first run of each benchmark the suite checks the DOM (row, cell or node
counts, updated text), which proves that change detection ran inside the
timed part.

dart2wasm: ngdart is built on `dart:html`, which dart2wasm does not
support, so it only runs with dart2js. ngx_dart (on `package:web`)
compiles and runs with dart2wasm as well.

#### Runtime results

Same machine, headless Chrome 158, under the background load of other
builds (load average about 14–16 on 10 cores during the run). 3 rounds in
rotating order; medians of the 45 timed runs (3 x 15, each round after 5
warm-up runs), in milliseconds
(`dart run benchmark/angulardart/runtime_bench.dart --rounds 3`). Chrome
rounds `performance.now()` to 0.1 ms, so 0.0–0.2 ms values are coarse.

| Benchmark | ngx_next dart2js | ngdart dart2js | ngx_dart dart2js | ngx_next dart2wasm | ngx_dart dart2wasm |
|---|---:|---:|---:|---:|---:|
| create 1k rows | 3.9 | 2.8 | 3.0 | 5.5 | 4.7 |
| replace all 1k rows | 4.4 | 3.0 | 3.1 | 6.6 | 5.0 |
| partial update (every 10th of 1k) | 0.1 | 0.1 | 0.1 | 0.2 | 0.2 |
| select row | 0.1 | 0.0 | 0.0 | 0.1 | 0.1 |
| swap rows | 0.1 | 4.2 | 4.2 | 0.1 | 4.1 |
| remove row | 0.2 | 0.1 | 0.1 | 0.2 | 0.2 |
| create 10k rows | 39.4 | 29.8 | 31.6 | 59.3 | 51.7 |
| append 1k rows to 10k | 5.5 | 4.2 | 5.5 | 7.0 | 6.5 |
| clear 1k rows | 0.6 | 0.5 | 0.5 | 1.1 | 0.5 |
| clear 10k rows | 6.4 | 6.7 | 6.6 | 13.5 | 7.0 |
| tree: create (2047 nodes) | 3.7 | 1.7 | 1.8 | 3.9 | 2.7 |
| tree: update values | 0.5 | 0.3 | 0.3 | 0.5 | 0.3 |
| tree: destroy | 0.5 | 0.3 | 0.3 | 0.8 | 0.6 |
| tree: detect changes (no change) | 0.5 | 0.2 | 0.1 | 0.4 | 0.1 |
| largetable: create (200 x 40) | 7.2 | 5.9 | 6.3 | 8.2 | 8.5 |
| largetable: update | 1.9 | 1.6 | 1.6 | 2.6 | 2.5 |
| largetable: destroy | 1.3 | 0.8 | 0.9 | 0.8 | 0.7 |

Bundle size of the same benchmark app (the three benchmark components and
the suite; the harness uses `package:web` in all three):

| Bundle | Size | gzip -9 |
|---|---:|---:|
| ngx_next, dart2js `main.dart.js` | 214.4 KB | 69.4 KB |
| ngdart, dart2js `main.dart.js` | 220.7 KB | 65.3 KB |
| ngx_dart, dart2js `main.dart.js` | 163.8 KB | 52.4 KB |
| ngx_next, dart2wasm `main.wasm` + `main.mjs` | 254.3 + 20.0 KB | 88.9 + 4.7 KB |
| ngx_dart, dart2wasm `main.wasm` + `main.mjs` | 203.4 + 18.6 KB | 70.8 + 4.3 KB |

(gzip -9 is zlib level 9, `GZipCodec(level: 9)`.)

### What the numbers show

Compiler:

- **Cold builds:** ngx_next is 18–45x faster than build_runner's build
  phase alone (104 ms vs 3.6–4.7 s at 100 components, 3.8 s vs 67–70 s at
  5,000), and 19–69x faster in wall time. build_runner's wall time adds
  2–3 s to compile the build script (once per checkout or dependency
  change) and up to 4 s more for the asset graph and process start.
- **Memory:** a cold build_runner build peaks at 0.7–1.8 GB (3–11x
  ngx_next), and the watch sessions grow to 3.4 GB (ngdart) and 4.4 GB
  (ngx_dart) at 5,000 components, against 617 MB for ngx_next.
- **No-op builds are where build_runner wins.** Its no-op build phase takes
  38–232 ms: it only compares digests in its asset graph. Its wall time
  (1.5–3.1 s) is dominated by the process start and reading that graph.
  At 5,000 components ngdart's no-op (2.06 s wall) beats `ngx build`'s
  (2.73 s), which re-scans and re-emits every library (see the
  `TODO(compiler)` above about an on-disk cache); at 100 and 1,000
  components ngx_next is still faster (111 ms and 0.9 s vs 1.5–1.8 s).
- **Local edits:** a template or class edit costs build_runner 0.1–1.1 s
  (it rebuilds the edited library and the libraries whose resolved
  imports changed) against 2–48 ms for ngx_next, 11–79x less. With the
  file watcher's latency a build_runner rebuild takes 0.4–1.4 s from save
  to output.
- **Shared library edits:** any change to a library that every component
  imports, even a comment, makes build_runner rebuild every component
  (N + 2 outputs): its resolver invalidates every library whose transitive
  imports changed byte-wise. That is 53–80 s at 5,000 components, against
  38 ms for ngx_next, which compares the shape of the changed library and
  recompiles only that library. A real API change rebuilds everything in
  both: 94–111 s against 1.7 s.
- **ngdart and ngx_dart** compile at about the same speed; ngx_dart's
  `package:web` dependency is larger to analyze, and its watch sessions use
  more memory.

Runtime:

- **Classic AngularDart creates views faster.** With dart2js, ngdart is
  faster than ngx_next on every creation benchmark: 1k rows 2.8 vs 3.9 ms,
  10k rows 29.8 vs 39.4 ms, the tree 1.7 vs 3.7 ms, largetable 5.9 vs
  7.2 ms; and on change detection of the unchanged tree (0.2 vs 0.5 ms)
  and tree updates (0.3 vs 0.5 ms). Both compilers emit a specialized
  view class per template, but AngularDart's call the DOM directly, while
  ngx_next's go through its renderer interfaces (`renderer` /
  `nodeRenderer`, which also back the server DOM), one indirection per node
  operation; that is a likely contributor, not a measured cause.
  `TODO(runtime)`: profile the creation path (element and text creation,
  binding initialization) against these numbers.
- **ngx_next wins on keyed moves:** swapping two rows of 1k takes 0.1 ms
  against 4.2 ms in both AngularDart versions, whose `NgFor` (the classic
  `DefaultIterableDiffer`) apparently moves many more rows than the two
  that changed;
  ngx_next's `@for` reconciler is Angular's current one.
- **Clearing** 10k rows costs the same (6.4–6.7 ms). Updates, selection
  and removal are at or below Chrome's 0.1 ms timer resolution for all
  three.
- **dart2wasm:** ngx_dart also runs with dart2wasm and is faster there than
  ngx_next on most benchmarks (10k rows 51.7 vs 59.3 ms, clearing 10k rows
  7.0 vs 13.5 ms), except swapping rows (0.1 vs 4.1 ms) and creating the
  large table (8.2 vs 8.5 ms). Both are slower than with dart2js on most
  benchmarks.
- **Bundle size:** ngx_dart's bundle is the smallest (163.8 KB, 52.4 KB
  gzipped). ngx_next's (214.4 KB, 69.4 KB gzipped) is about the size of
  ngdart's (220.7 KB, 65.3 KB gzipped); gzipped, it is 6% larger than
  ngdart's and 32% larger than ngx_dart's.
