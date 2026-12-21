# ngx_next

**The next-generation, high-performance Angular for Dart.**

ngx_next is a port of modern Angular (v22: signals, zoneless change
detection, built-in control flow, SSR) to Dart. It comes with an
ahead-of-time template compiler written from scratch, with no dependencies.

> **Status: pre-alpha, under active development.** APIs and generated code will change.
> It is not ready for production use yet. See [Roadmap](#roadmap).

## Why

AngularDart stopped following Angular years ago, and its toolchain relies on
`build_runner` and `package:analyzer`, which are slow and memory-hungry. ngx_next
starts over from current Angular sources and is designed around a few goals:

- **Full Angular parity.** Anything you can do in Angular TypeScript, you should be able
  to do in ngx_next: signals, `input()`/`output()`/`model()`, `@if`/`@for`/`@switch`/
  `@defer`/`@let`/`@boundary`, DI, pipes, directives, host bindings, queries, content projection,
  view encapsulation, SSR and hydration.
- **Faster than Angular TypeScript.** The goal is shorter compile times and lower memory use, both
  while compiling and at runtime. Not there yet for compiling: `ngx build` alone is much faster
  than `ngc`, but it does not type-check, and a cold type-checked build (`ngx check`: `ngx build` +
  `dart analyze`) or a production JavaScript build is still slower than Angular's (`ngx check
  --checker cfe`, the Dart front end without the analyzer, is faster than `ngc` at 100 components,
  not at 1,000; see
  [End-to-end pipelines](benchmark/README.md#end-to-end-pipelines)).
- **No build_runner, no analyzer.** The `ngx` CLI uses its own lightweight Dart
  scanner and reads only the declarations it needs. It produces plain `*.ngx.dart`
  libraries that `dart run`, `dart compile js` / `wasm` and `dart compile exe` consume directly.
- **Minimal dependencies.** The runtime depends only on [`package:web`](https://pub.dev/packages/web),
  and the tests use [`package:test`](https://pub.dev/packages/test).
- **Broad SDK support.** It works on Dart **3.6.0** up to the latest 3.x releases.
- **First-class SEO and SSR:**
  - server rendering without a browser DOM;
  - `Title`, `Meta` and `Seo` services (canonical, robots, hreflang, JSON-LD);
  - `TransferState`;
  - stability tracking with `PendingTasks`;
  - allowed-hosts validation.

## How it works

```
 your_component.dart ──► ngx CLI ──► your_component.ngx.dart ──► dart compile js / exe / wasm
   (@Component, signals)   │
                           ├─ Dart scanner (no analyzer): classes, annotations, imports/exports
                           ├─ Angular template parser (ml_parser + expression parser, ported)
                           ├─ render3 template transform (control flow, @defer, @let, ...)
                           ├─ ShadowCss style encapsulation (ported)
                           └─ view generator: typed Dart view classes per template
```

Instead of Ivy's instruction arrays (`LView`/`TView`), each template compiles to a
**typed Dart class**. Its fields hold the DOM nodes and previous binding values, and it
has `createView()`/`updateView()` methods. Dart's type inference gives template
variables (`@for` items, `@if ... as x`, `@let`) their static types, so the
Dart tools type-check templates without a separate type checker. `ngx build`
itself checks template structure (syntax, unknown elements, properties and
pipes) but not types: type errors in template expressions are found by the Dart
type checker in the generated `.ngx.dart` file. The build records where each
generated expression, binding, listener and pipe call comes from (a sidecar map
in `.dart_tool/ngx/template_maps`, the generated code is unchanged), so
`ngx check` (the build, then `dart analyze` or the Dart front end), `ngx watch --check`, `ngx serve`
and the language server report those errors at the template, as Angular's
`ngc` does; `dart analyze` and `dart compile` alone still report them in the
generated file (see [benchmark/README.md](benchmark/README.md#what-each-tool-does)).

The runtime ports Angular's change-detection semantics as they are:
- the `RefreshView`/`HasChildViewsToRefresh`/`Dirty` flags;
- targeted vs. global modes;
- a reactive view consumer for signals;
- `checkNoChanges` in dev mode;
- zoneless scheduling;
- `afterNextRender`/`afterEveryRender` phases.

## Example

The built-in control flow (`@if`, `@for`, `@switch`) needs no imports and no
`trackBy` method. A static list:

```dart
import 'package:ngx_next/core.dart';

class Task {
  Task(this.id, this.title);
  final int id;
  final String title;
}

@Component(
  selector: 'task-list',
  template: '''
    @for (task of tasks; track task.id) {
      <li>{{ $index + 1 }} - {{ task.title }}</li>
    } @empty {
      <p>No tasks.</p>
    }
  ''',
)
class TaskList {
  final tasks = [Task(1, 'Write the template'), Task(2, 'Run ngx build')];
}
```

A reactive to-do list with signals. Only the bindings that read a changed
signal are updated:

```dart
import 'package:ngx_next/core.dart';

class Todo {
  const Todo(this.id, this.text, {this.done = false});
  final int id;
  final String text;
  final bool done;
  Todo toggled() => Todo(id, text, done: !done);
}

@Component(
  selector: 'todo-list',
  template: '''
    <h1>{{ title() }}</h1>
    <input #box (keyup.enter)="add(box.value); box.value = ''">
    @for (todo of todos(); track todo.id) {
      <li [class.done]="todo.done" (click)="toggle(todo)">{{ todo.text }}</li>
    } @empty {
      <p>Nothing to do.</p>
    }
    <p>{{ remaining() }} remaining</p>
  ''',
)
class TodoList {
  final title = input('Todos');
  final todos = signal(<Todo>[]);
  late final remaining = computed(() => todos().where((t) => !t.done).length);

  void add(String text) => todos.update((l) => [...l, Todo(l.length, text)]);
  void toggle(Todo t) => todos.update((l) => [for (final x in l) x == t ? x.toggled() : x]);
}
```

Signals are optional. The classic style also works: `*ngIf` / `*ngFor` from
`package:ngx_next/common.dart` and plain mutable fields. Template event
handlers mark the view for check, so mutating a field in a handler updates
the page without zones (as in zoneless Angular). Changes made outside the
template, such as in a timer or an HTTP callback, need a signal or
`ChangeDetectorRef.markForCheck()`. With zone-based change detection
(`provideZoneChangeDetection()`), an `NgZone` built on Dart zones runs change
detection whenever a callback that started in the application (timer, future,
stream, event listener) finishes, and that refreshes the components that are
`eager` (see below).

### Change detection strategy

As in Angular 22, a component without `changeDetection` is `OnPush`: it is
checked when an input changes, an event of its template fires, a signal its
template reads changes or `markForCheck()` is called. The former default, which
checks the component in every change detection, is
`changeDetection: ChangeDetectionStrategy.eager` (Angular's `Eager`, formerly
`Default`). Components of the AngularDart dialect are checked always, as in
ngdart.

- `ngx migrate change-detection-eager` is Angular 22's migration of the same
  name: it adds `changeDetection: ChangeDetectionStrategy.eager` to the
  components of a package that do not set it, so that they keep behaving as
  before (`--dry-run` shows the changes).
- `"defaultChangeDetection": "eager"` in `ngx.json` (or in one of its
  `configurations`) makes every component without `changeDetection` eager.
  Angular has no such option; it helps a package moved from AngularDart, until
  its components are made OnPush one by one.

```dart
import 'package:ngx_next/common.dart';
import 'package:ngx_next/core.dart';

@Component(
  selector: 'task-list',
  imports: [CommonModule],
  template: '''
    <ul *ngIf="tasks.isNotEmpty">
      <li *ngFor="let task of tasks; let i = index">{{ i + 1 }} - {{ task.title }}</li>
    </ul>
    <p *ngIf="tasks.isEmpty">No tasks.</p>
    <button (click)="add('New task')">add</button>
  ''',
)
class TaskList {
  final tasks = [Task(1, 'Write the template'), Task(2, 'Run ngx build')];

  void add(String title) => tasks.add(Task(tasks.length + 1, title));
}
```

### Compile

```sh
dart pub global activate --source path .   # or add ngx_next as a dev dependency
ngx build            # compile all components into *.ngx.dart
ngx build -c production   # minified stylesheets (see Styles)
ngx build            # with "browser" in ngx.json: also the application, in dist/ (see Application output)
ngx watch            # incremental rebuilds (development configuration: stylesheet source maps)
ngx watch --check    # ... type-checking the templates after each build (the Dart front end, kept running)
ngx check            # build, then type-check with the Dart SDK: template type errors at the template
ngx check --checker cfe   # the same with the Dart front end (faster; no lints, no web-only libraries)
ngx clean            # remove generated files
```

### Template diagnostics

The build reports Angular's [extended diagnostics](https://angular.dev/extended-diagnostics) (unused `@let`,
uninvoked signals, missing structural directives, unused `imports`, ...) and fails when a required input is not set
(NG8008). As in Angular's `extendedDiagnostics` compiler option, each check is a `warning` (the default), an
`error` or `suppress`ed, in `ngx.json`:

```json
{
  "extendedDiagnostics": {
    "defaultCategory": "warning",
    "checks": { "unusedLetDeclaration": "error", "unusedStandaloneImports": "suppress" }
  }
}
```

`"strictUnclaimedEventNames": true` also reports, on the elements with directives, the events that look like a
misspelled output (NG8030), as the Angular option of that name. `"enableTemplateSourceLocations": true` (Angular's
too) gives every element a `data-ng-source-location` attribute with the file and position of its tag in the template,
for tools that go from the page to the source; set it in the `development` configuration.
`"i18nNormalizeLineEndingsInICUs": true` (Angular's too) normalizes the CRLF line endings of the ICU expressions of
template files, so that the legacy ids of their messages (XLIFF, XMB) do not depend on them.

Unknown elements and properties are errors (NG8001, NG8002). `schemas: [customElementsSchema]` in `@Component` allows
custom elements and any property on them; `noErrorsSchema` allows everything.

`nullishCoalescingNotNullable` and `optionalChainNotNullable` are accepted but not reported: they need the static
types of the expressions, which the build does not compute. Components of the AngularDart dialect are not checked.

### Styles (CSS, SCSS, Sass, Less)

Component styles can be written in CSS, SCSS, the indented Sass syntax or Less, as with the Angular CLI. They are
compiled in process by the bundled ports of Dart Sass and of less.js 4.9.1 (no Node.js), before view encapsulation:

```dart
@Component(
  selector: 'app-card',
  templateUrl: 'card.html',
  styleUrl: 'card.scss',                    // or styleUrls: ['card.scss', 'extra.less']
  styles: [r'.title { color: $brand; }'],   // inline: compiled as `inlineStyleLanguage`
)
class Card {}
```

- `styleUrl`/`styleUrls` ending in `.scss`, `.sass` or `.less` are compiled; `.css` is used as is.
- **sass_builder compatibility rule** (for AngularDart apps that used `sass_builder`): a `.css` style URL whose file
  does not exist (or was generated by ngx) is compiled from the `.scss` (or else `.sass`, or else `.less`) file next to
  it, `styleUrls: ['card.css']` → `card.scss`. A real `.css` file always wins.
- Inline `styles` and inline-template `<style>` elements use `inlineStyleLanguage` (default `css`); `<style>` in an
  external template file is CSS, as in the CLI.
- Loads resolve as in the Angular CLI application builder: relative paths with partials (`_x.scss`), extensions and
  `_index` files; Dart `package:` URLs (`@use 'package:ui/theme'`, through the package configuration); npm packages in
  `node_modules` (package.json `exports` with the `sass`/`style` conditions, `sass`/`style` fields, deep imports;
  `pkg:` URLs); the include paths; then `SASS_PATH`. The `~` prefix is not supported (removed in the CLI).
- **Less** ([lib/src/third_party/less](lib/src/third_party/less/README.md)) has the options of the CLI: the defaults of
  Less, with `rewriteUrls: 'all'`. Its imports are looked for relative to the file, in the include paths and in
  `node_modules` (also with the `less` condition of `exports`), and can be `package:` URLs. What needs to run JavaScript,
  `@plugin` and inline JavaScript (`` `...` ``), is an error, and `http:` imports are not fetched. The warnings of Less
  are not reported, as in the CLI.
- `@import`s of stylesheets that Sass and Less leave (`@import 'x.css'`, `@import url(x)`, and all those of a `.css`
  file) are bundled as the CLI does with esbuild, with their conditions (`layer()`, `supports()`, media queries):
  relative files, files of `node_modules` packages and of Dart packages (`package:`), in CSS, Sass or Less, and
  `data:text/css` URLs. Absolute and root-relative ones stay, and so do the ones not found, with a warning (an error in
  the CLI) unless `web/` has the file.
- `url()` (images, fonts) resolves as in the CLI: against the stylesheet that has it (a Sass partial too), then in
  `node_modules`; `package:` URLs name files of Dart packages. The file is copied to `web/media/<name>-<hash>` (the
  names of the CLI) and the URL rewritten; a file in `web/` is not copied, its URL is made relative to the document.
  In a package without `web/` (a library) the file is embedded as a `data:` URL, as ng-packagr does. Root-relative,
  absolute and `#id` URLs are left as they are, and so is a URL whose file is not found, with a warning (an error in
  the CLI) unless `web/` has it: it is then relative to the document, as in AngularDart. Copies that are no longer used
  are removed by the next build, and all of them by `ngx clean`; other files of `web/media/` are never touched.
- What the supported browsers do not have is converted as the CLI does with esbuild: nested rules, newer colors and
  gradients, media ranges, `inset`; and the vendor prefixes they need are added (`-webkit-user-select`...). The browsers
  are those of the project's [browserslist](https://github.com/browserslist/browserslist) configuration
  (`.browserslistrc`, `browserslist` or package.json, or `"browserslist"` in `ngx.json`), with queries like
  `last 2 versions`, `> 0.5%` or `baseline widely available`; or else those of Angular 22 (Chrome, Edge and Firefox
  119, Safari 17). `"browserslist": []` leaves the CSS as it is. `extends`, the usage by country (`> 1% in US`) and
  `supports` (except `supports es6-module`) are not supported. ngx warns, as the CLI does, about the browsers that
  Angular does not support.
- Errors and warnings (`@warn`, `@debug`, deprecations) are reported at their file, line and column, including
  inline styles (mapped into the Dart file), by `ngx build`/`watch`/`serve` and the language server. Deprecation
  warnings of `node_modules`, include-path and `SASS_PATH` stylesheets are hidden (`quietDeps`).
- Global stylesheets: every non-partial `web/*.scss`/`*.sass`/`*.less` is compiled to the `.css` file next to it (link
  `styles.css` from `index.html`). `ngx build`/`watch` write it (marked as generated, removed by `ngx clean`),
  `ngx serve` serves it from memory and hot-swaps it; partials are never emitted.
  Less has no partials of its own: name the files that are only imported with a `_` too (`@import '_vars'`), or keep
  them out of `web/`.
- With external runtime styles (`ngx serve`), `.scss`/`.sass`/`.less` style URLs are served as compiled CSS.
- Builds recompile a component when its stylesheet, any stylesheet it loads, or any file the resolution probed
  (including files that did not exist, so creating a partial that shadows a package invalidates it) changes; the
  build cache records them, and the style options are part of its key.

Options go in `ngx.json` at the package root (names of the CLI's `angular.json` options), or on the command line
(`ngx build|watch|serve --inline-style-language scss --style-include-path lib/styles`):

```json
{
  "inlineStyleLanguage": "scss",
  "stylePreprocessorOptions": {
    "includePaths": ["lib/styles"],
    "sass": {
      "silenceDeprecations": ["import"],
      "fatalDeprecations": [],
      "futureDeprecations": []
    }
  }
}
```

`ngx new my_app --style scss` (or `sass`, `less`) creates a project set up this way. Every project of `ngx new` is an
application (`"browser": "web/main.dart"` in its `ngx.json`, `/dist` in its `.gitignore`): `ngx build` writes it
ready to publish (see [Application output](#application-output)). As `ng new --ssr`, `ngx new my_app --ssr` also
creates the server application (`lib/main.server.dart`, the server routes of `lib/app.routes.server.dart`, the
client with `provideClientHydration`), the server of the engine (`bin/server.dart`) and the `ngx.json` of the
server output (`"outputMode": "server"`, `"ssr": {"entry": "bin/server.dart"}`, `"security": {"allowedHosts": []}`;
see [The server output](#the-server-output)); without `--ssr` the project renders in the browser only.

#### Minification and source maps

Stylesheets can be minified and source-mapped as the Angular CLI does with esbuild, by an in-process port of
esbuild 0.28.2's CSS pipeline ([lib/src/third_party/esbuild_css](lib/src/third_party/esbuild_css/README.md); its
output is byte-identical to esbuild's on Bootstrap 5 and the Angular Material themes). The options are the CLI's:

```json
{
  "optimization": { "styles": { "minify": true, "removeSpecialComments": true, "inlineCritical": false } },
  "sourceMap": { "styles": true, "hidden": false, "vendor": false, "sourcesContent": true },
  "configurations": {
    "production": { "optimization": true, "sourceMap": false },
    "development": { "optimization": false, "sourceMap": true }
  }
}
```

- `optimization` is `true`/`false` or an object (`styles` is `true`/`false` or `{minify, removeSpecialComments,
  inlineCritical}`; `scripts` and `fonts` are for the [application output](#application-output)), `sourceMap` is
  `true`/`false` or `{scripts, styles, hidden, vendor, sourcesContent}`; both default to `false`, so a plain `ngx build`
  writes the stylesheets as compiled, except those converted for the browsers. (The CLI defaults `optimization` to
  `true`.)
- Configurations: `ngx build|watch|serve -c production` (or `--configuration=a,b`, applied in order) apply
  `configurations.<name>` over the top-level options, like `angular.json` target configurations. `production`
  (minified, no source maps) and `development` (source maps, not minified) are built in unless `ngx.json` defines
  them. `ngx watch` and `ngx serve` use `development` by default, `ngx build` no configuration.
  `--[no-]optimization` and `--[no-]source-map` override everything.
- **Minification** (`minify`) applies to component stylesheets before view encapsulation (ShadowCss handles the
  minified CSS exactly like Angular's) and to global stylesheets. Legal comments (`/*! ... */`, `@license`) move to
  the end of component stylesheets; in global stylesheets they stay in place, or are removed with
  `removeSpecialComments`, as in the CLI. CSS syntax warnings of the minifier are reported.
- **Source maps** (`sourceMap.styles`): component stylesheets get an inline `data:` URL map (they are inlined into
  the generated code; the CLI links a file), global stylesheets a `web/styles.css.map` file linked by a
  `sourceMappingURL` comment, which `ngx serve` serves at `/styles.css.map`. Maps go through Sass (`@use`
  partials, modules) and Less to the sources, which are package-relative (`lib/card.scss`, `web/styles.scss`, inline styles
  as `lib/card.dart?class=Card&order=0`, other Dart packages as `packages/<name>/...`; never absolute paths), with
  their contents unless `sourcesContent: false`. `hidden` drops the comment of global stylesheets and the maps of
  component stylesheets (as the CLI does). `vendor`: third-party stylesheets (in `node_modules` or other Dart
  packages) are mapped through their own `sourceMappingURL` maps only with `vendor: true`, and are otherwise listed
  in the map's `x_google_ignoreList` (the CLI applies `vendor` to script maps only).
- Not minifying, the stylesheets are printed like the CLI's development builds (esbuild's formatting, with a
  `/* lib/card.scss */` file comment).
- `inlineCritical` inlines the critical CSS (Beasties) in the `index.html` of the
  [application output](#application-output).
- Processed stylesheets are cached like compiled ones: a no-op build processes nothing.

### Application output

With the entry point of the application in `ngx.json` (`"browser"`, the option of `angular.json`), or with
`--browser web/main.dart`, `ngx build` also does what `ng build` does: it compiles the application with dart2js
and writes a folder ready to publish, with its `index.html`:

```
dist/<pubspec name>/
  3rdpartylicenses.txt          the licenses of the packages in the application, and of the Dart SDK
  browser/
    index.html                  web/index.html with the files of the build
    main-<hash>.js              the application
    chunk-<hash>.js             the code of the @defer blocks (dart2js part files)
    styles-<hash>.css           the global stylesheets index.html links
    media/<name>-<hash>.<ext>   the files the stylesheets reference with url()
    favicon.ico, ...            the other files of web/ (assets)
```

Without `"browser"` (packages that are not applications, tests), `ngx build` only generates the `*.ngx.dart`
files, as before; `--codegen-only` does that for an application too. The default configuration is then
`"defaultConfiguration"` of `ngx.json`, else `production` (minified stylesheets, `-O4` and `-Dngx.prod=true`,
hashed names, no source maps), as with the `angular.json` of `ng new`; `-c development` gives source maps,
assertions and the names without hashes. The `*.ngx.dart` files are generated with the options of that
configuration (as with `ngx build -c production`); `ngx serve` and `ngx watch` generate them again with theirs.

The options are those of the Angular CLI application builder, in `ngx.json` (and its configurations) or on the
command line:

```json
{
  "browser": "web/main.dart",
  "outputPath": "dist/my_app",
  "outputHashing": "all",
  "baseHref": "/my-app/",
  "deployUrl": "https://cdn.example.com/",
  "subresourceIntegrity": true,
  "crossOrigin": "anonymous",
  "extractLicenses": true,
  "index": "web/index.html",
  "assets": ["web/favicon.ico", {"glob": "**/*", "input": "public", "output": "/"}]
}
```

- `outputPath` is a path or `{base, browser, media}` (default `dist/<pubspec name>`, with `browser` and `media`);
  it is emptied first (`deleteOutputPath`, default `true`), and `ngx clean` removes it.
- `outputHashing`: `none` (the default), `all`, `bundles` (scripts and stylesheets) or `media`. Chunks are always
  named `chunk-<hash>.js`, as in the CLI.
- `index` is a path, `{input, output, preloadInitial}` or `false`. In `index.html`, the elements that load the
  application as `ngx serve` serves it (`<script defer src="main.dart.js">`) and the global stylesheets of `web/`
  (`<link rel="stylesheet" href="styles.css">`) are updated with the names of the build; what the page does not
  reference is inserted, as the CLI does (an `index.html` without scripts, like those of Angular, also works). As
  in the CLI, the tags are written again (`defer` becomes `defer=""`), `baseHref` sets `<base href>`, and the
  source locale of `i18n` sets `lang` and `dir`. Self-closing elements other than the void ones are errors.
- `deployUrl` goes in front of the URLs of `index.html` and of the files the stylesheets reference.
- `subresourceIntegrity` adds `integrity` (and `crossorigin`) to the script and the stylesheets, and a script
  that gives dart2js' loader of `@defer` chunks (`dartDeferredLibraryLoader`) their integrity: dart2js loads them
  with classic scripts, which the import map of the CLI does not cover.
- `assets` has the forms of the CLI (paths, or `{glob, input, output, ignore, followSymlinks}`). Without it, the
  assets are the files of `web/` other than Dart, Sass and Less sources: `web/` is the `public/` of a Dart
  application.
- `optimization.scripts` compiles with `-O4` and `-Dngx.prod=true` (the CLI defines `ngDevMode` as false), else
  `-O1 --enable-asserts`. `-O4` trusts the types (dart2js omits the checks of implicit casts and of bounds): a
  program that relies on catching the `TypeError` of a failed cast should use a lower level, with the extension
  `"compilerOptions": {"optimizationLevel": 2}`. `sourceMap.scripts` writes the source maps of dart2js with the
  sources by their path in the package (`web/main.dart`, `packages/<name>/...`), with their contents unless
  `sourcesContent` is false, the SDK and the packages from pub in `x_google_ignoreList`, and a Debug ID (as the
  CLI 22 does); `hidden` leaves out the comments.
- `extractLicenses` (default `true`; `false` in `development`) writes `3rdpartylicenses.txt` with the packages
  dart2js compiled: the SPDX identifier of their license file when it is a common license, else
  `SEE LICENSE IN <file>`.
- `optimization.styles.inlineCritical` puts the critical CSS of the page in `index.html` (Beasties, with the options
  of the CLI: the rules the page uses, the stylesheets then loaded without blocking, with a `<noscript>` fallback).
  The critical CSS is always compressed (the port of Beasties has no other serialization).
- `optimization.fonts.inline` downloads the stylesheets of Google Fonts and Adobe Fonts that `index.html` links and
  inlines them, with a `preconnect` (cached in `.dart_tool/ngx/cache`, through `HTTPS_PROXY`).
- The nonce of an `ngCspNonce` attribute goes on the inline scripts and styles and on the stylesheet links, as in the
  CLI. `security.autoCsp` (`true` or `{"unsafeEval": true}`) adds a hash-based strict Content Security Policy in a
  `<meta>`, loading the scripts with an inline loader, as the CLI does (with `'wasm-unsafe-eval'` for dart2wasm).
- `serviceWorker` (`true`: `ngsw-config.json` at the package root, or a path) writes `ngsw.json` for the files of the
  output, and the scripts of the service worker of ngx_next (`ngsw-worker.js`, `safety-worker.js`,
  `worker-basic.min.js`), compiled once per SDK in `.dart_tool/ngx/ngsw`. Index preloads are then off, as in the CLI.
- `localize` (`true`, the locales of `i18n`, or some of them; `--localize` on the command line) compiles the
  application once per locale, with its translations and its locale data, into `browser/<subPath>/`, each with its
  `index.html` (`lang`, `dir` and the base href of the locale: its `baseHref`, else `<subPath>/` after `baseHref`),
  its assets and its service worker.
- `"compiler": "dart2wasm"` (an extension of ngx; the browser needs WasmGC) writes `main-<hash>.wasm`, the support
  module `main-<hash>.mjs` (preloaded) and the script that loads them, `main-<hash>.js`, which `index.html` loads as
  the one of dart2js; with `subresourceIntegrity`, the module is fetched with its integrity and the support module
  is covered by its preload or by the import map. `optimization.scripts` compiles with `-O2`, else `-O0`.
- Extensions of ngx: `compiler` (`dart2js`, `dart2wasm`) and `compilerOptions.optimizationLevel`; `-D<name>=<value>`.
- The table of the files is the CLI's, with the module of dart2wasm; the estimated transfer sizes are those of gzip
  (the CLI uses Brotli).

The server output (`outputMode: "server"`, `ssr`) is described in [The server output](#the-server-output).
Not applicable to Dart: `polyfills`,
`tsConfig`, `aot`, `loader`, `conditions`, `externalDependencies`, `fileReplacements`, `define` (`-D` defines
`String.fromEnvironment` constants instead). Not done: `budgets`, `statsJson`, `namedChunks`, `styles`/`scripts`
(global stylesheets are those of `web/`), dart2wasm with a dart2js fallback.

#### Prerendering (SSG)

As with the Angular CLI, `ngx build` prerenders the pages of the application with its server application
(`renderApplication`): `"server"` names the library that has it, as a top-level `serverApplication` (what Angular's
`main.server.ts` exports), and `"prerender": true` prerenders the routes of the router configuration without
parameters:

```dart
// lib/main.server.dart
import 'package:ngx_next/server.dart';

final serverApplication = ServerApplication(AppNgDef, providers: [
  ...appProviders,
  provideClientHydration([withEventReplay()]),
  provideServerRendering(features: [withRoutes(serverRoutes)]),
]);

const serverRoutes = [
  ServerRoute(path: '', renderMode: RenderMode.client),
  ServerRoute(path: 'about', renderMode: RenderMode.prerender, headers: {'Cache-Control': 'max-age=3600'}),
  ServerRoute(path: 'heroes/:id', renderMode: RenderMode.prerender, getPrerenderParams: heroIds),
  ServerRoute(path: '**', renderMode: RenderMode.client),
];
```

```json
{"browser": "web/main.dart", "server": "lib/main.server.dart", "outputMode": "static"}
```

- `prerender` is `true`, `{"routesFile": "routes.txt", "discoverRoutes": false}` (the routes of a file, one per line)
  or `{"format": "file"}` (`/about` in `about.html` instead of `about/index.html`); `appShell: true` prerenders the
  route `shell` as the page of the others.
- `"outputMode": "static"` prerenders the routes of the server routes (`withRoutes`, from `@angular/ssr`) whose
  `renderMode` is `RenderMode.prerender`, the parameterized ones with the parameters of `getPrerenderParams` (which runs
  in the injection context of the route), and writes the redirects of the router configuration as redirect pages (a
  meta refresh), as the CLI does. `withAppShell(component)` adds the application shell. `RenderMode.server` is an error
  in the static output.
- The client page is then `index.csr.html` (with the `ngcm` attribute, so that hydration does not warn), and `/`, when
  prerendered, `index.html`. The pages are rendered at `http://localhost` with the page of the server
  (`index.html` with the event dispatch contract), get their critical CSS, and hydrate in the browser when the
  application provides it (`provideClientHydration`). A page whose guards or redirects end elsewhere is a redirect
  page. `prerendered-routes.json` (at the root of the output) lists the routes with their `headers`.
- The prerendering runs in a program that `ngx build` generates in `.dart_tool/ngx/prerender/` and runs with the Dart
  VM, with the constants of the compilation (`-Dngx.prod=true`, the locale, `-D`); with `localize`, once per locale.
- The command line has `--server`, `--[no-]prerender`, `--[no-]app-shell` and `--output-mode`.

#### The server engine

`package:ngx_next/ssr.dart` is the engine of `@angular/ssr` (`AngularAppEngine`, `AngularServerApp`): for each request,
it matches the route of the server routes and answers with a redirect (`redirectTo`, with the status of the route), the
prerendered page (with its `ETag`, and `304 Not Modified`), the client page (`RenderMode.client`), or the page
rendered for the request (`RenderMode.server`, which reads `REQUEST` and sets the status and headers of `RESPONSE_INIT`;
a navigation of the application elsewhere is a redirect). The page is rendered as the response is read, with its
critical CSS, and the application is destroyed when the request is aborted or the response is cancelled. With several
locales, the engine picks the application of the locale of the URL, and redirects `/` with `Accept-Language`. Its
`Request`, `Response` and `Headers` are those of Fetch, so that the engine runs with any server;
`package:ngx_next/ssr_io.dart` is the adapter of `dart:io` (`@angular/ssr/node`):

```dart
// bin/server.dart (Angular's server.ts)
import 'dart:async';
import 'dart:io';
import 'package:ngx_next/ssr_io.dart';

Future<void> main() async {
  // The executable is in <outputPath>/server; the browser output next to it.
  final browserDistFolder = File(Platform.resolvedExecutable).parent.parent.uri.resolve('browser').toFilePath();
  final staticFiles = StaticFiles(browserDistFolder, maxAge: const Duration(days: 365), index: null, redirect: false);
  final engine = AngularIoAppEngine();
  final port = int.parse(Platform.environment['PORT'] ?? '4000');
  final server = HttpServer.listenOn(await AngularServerSocket.bind(InternetAddress.anyIPv4, port));
  print('Server listening on http://localhost:${server.port}');
  await for (final request in server) {
    unawaited(() async {
      try {
        if (await staticFiles.handle(request)) return;
        final response = await engine.handle(request);
        if (response != null) return await writeResponseToHttpResponse(response, request.response);
        request.response.statusCode = HttpStatus.notFound;
      } catch (error, stackTrace) {
        // Express's error handler (`.catch(next)` in server.ts): logged, 500.
        stderr.writeln('$error\n$stackTrace');
        request.response.statusCode = HttpStatus.internalServerError;
        request.response.write('Internal Server Error');
      }
      await request.response.close();
    }());
  }
}
```

`StaticFiles` serves the browser output as Express's `express.static` does (`Cache-Control`, `ETag`,
`Last-Modified`, `304`, ranges; dot files and `..` are refused). `AngularServerSocket` follows the connections of
the server, so that a request is aborted (and its rendering stopped) when its client goes away: `dart:io` reports
it to no one else.

Security, as in Angular: the engine answers `400 Bad Request` to a request whose host (its URL, `Host`,
`X-Forwarded-Host`) is not in `allowedHosts` (against SSRF; `*.example.com` allows the subdomains, `*` every host,
with a warning), and validates the proxy headers (`X-Forwarded-Port`, `-Proto`, `-Prefix`). Proxy headers
(`Forwarded`, `X-Forwarded-*`) are ignored, with a warning, unless `trustProxyHeaders` allows them (`true`, or the
list of the headers). `AngularIoAppEngine` reads both from `NG_ALLOWED_HOSTS` and `NG_TRUST_PROXY_HEADERS` when its
options do not have them; it tells HTTPS by its `secure` argument, and does not use `HttpRequest.requestedUri`,
which trusts the proxy headers.

The manifests of the engine (the pages, the routes, the server application) are those of `ngx build` (see
[The server output](#the-server-output)). Not done: HTTP/2.

Errors, as in Angular: an error of the rendering fails `engine.handle` (the server answers `500`, as Express does
for server.ts), and an error in the body of a response being written ends it with `Internal server error.`. An
error nobody handles, such as an HTTP request of the application without an error callback that fails while the
page is rendered, or a future or a timer that fails, does not end the server: creating `AngularIoAppEngine`
attaches the global error handlers (Angular's `attachNodeGlobalErrorHandlers`), and the program of the server that
`ngx build` and `ngx serve` generate runs `main` in a zone that logs these errors to stderr
(`uncaughtException <error>` and its stack trace), the page being rendered as without them. Before the engine is
created, they end the process, as in Node. Node tells `unhandledRejection` from `uncaughtException`; Dart gives
both to the same zone handler, so both are logged as `uncaughtException`.

#### The server output

With `"outputMode": "server"`, `ngx build` writes the server of the application, as the Angular CLI does:

```json
{
  "browser": "web/main.dart",
  "server": "lib/main.server.dart",
  "outputMode": "server",
  "ssr": {"entry": "bin/server.dart"},
  "security": {"allowedHosts": ["example.com"]}
}
```

```text
dist/<project>/
  browser/          the browser output: index.csr.html, the prerendered pages, the scripts, the assets
  server/
    server          the executable of the server (server.exe on Windows)
    index.server.html
  prerendered-routes.json
```

- The routes of the server routes with `RenderMode.prerender` are prerendered (with the parameters of
  `getPrerenderParams`; the others are rendered by the server, or by the client with
  `fallback: PrerenderFallback.client`, or are not found with `PrerenderFallback.none`). The server serves the
  prerendered pages (with their `ETag` and their headers), renders the `RenderMode.server` routes for each request,
  answers the `RenderMode.client` routes with `index.csr.html`, and the redirects of the router with a redirect.
- `ssr.entry` is the program of the server (Angular's `server.ts`; see [The server engine](#the-server-engine)):
  `ngx build` generates the manifests of the engine (the pages, the route tree, the critical CSS stylesheets, the CSP
  nonce of `index.html`, `security.allowedHosts`, the base href) and a program that sets them and runs the `main` of
  `ssr.entry`, and compiles it with `dart compile exe`. Run it with `PORT=4000 dist/<project>/server/server`.
- The executable runs on the operating system and the architecture of the machine that built it (`dart compile exe`
  of Dart 3.6 does not cross-compile): build on the platform of the server, or in its container.
- `"ssr": {"entry": ...}` without `outputMode` writes the server too, without prerendering (unless `prerender` is
  on); the routes are then read from the application at the first request. `outputPath.server` names the
  directory of the server. The command line has `--ssr` / `--no-ssr` and `--output-mode server`.
- While the pages are prerendered, the program of `ssr.entry` runs (with the manifests of the build, on a free port
  of `127.0.0.1`), as the CLI starts the server: the requests of the application to the API of the server (relative
  URLs) work during the prerendering, and are made to that server.

A localized application (`localize`) has one server application per locale, as in the CLI: the pages of each
locale (prerendered with its base href, `server/<subPath>/index.server.html`), its route tree, its locale data, and
an engine manifest with the supported locales by their sub-path. The engine renders a request with the application of
the locale of its URL (`/fr/...`) and redirects `/` to the locale of `Accept-Language` (with
`Vary: X-Forwarded-Prefix, Accept-Language`). There is still one executable: the translations of a Dart program are
constants of its compilation (`-Dngx.locale`), so with several locales the executable is compiled with every
translation and `-Dngx.i18nLocalePerIsolate=true`, and each locale is rendered in its own isolate of the server,
started by the first request of the locale (the CLI imports `<subPath>/main.server.mjs` then). The server of
`ssr.entry`, its static files and the engine stay in the main isolate; a request and its response go between the
isolates as messages (body chunks, abort, cancellation and back pressure included), whose strings are shared, not
copied. The `requestContext` of `engine.handle` and the hooks of the engine are sent to the isolate of the locale: they
must be sendable between isolates (no sockets, ports or native resources). With one locale, the application is in
the main isolate, compiled with `-Dngx.locale`. In the browser, `i18nLocale` stays a constant: the bundles of each
locale are the same as before.

Not done yet: a portable kernel output (`dart compile kernel`) as an alternative to the executable.

#### Deep links on the server

As the Angular documentation says, the server must answer the URLs of the routes of the application
(`/users/42`) with `index.html`: configure the fallback route or the 404 page of the server to `index.html`, so
that the application is served for deep links and the router displays the right route (some servers call this
"Single-Page Application" mode). With the routes prerendered (`outputMode: "static"`), the fallback is
`index.csr.html` instead of `index.html`, which may be the prerendered page of `/`, and a prerendered route is
`<route>/index.html`. The 404 pages of the router need no configuration. ngx writes no configuration file for
servers, as the Angular CLI does not.

### Translations and locales (i18n)

The locales of the project and their translations (XLIFF 1.2 or 2.0, XTB, JSON or ARB, written by translators from
the messages of `ngx extract-i18n`) are options of `ngx.json`, with the names and values of `angular.json`:

```json
{
  "i18n": {
    "sourceLocale": "pt",
    "locales": {
      "fr": "i18n/messages.fr.xlf",
      "es-419": {"translation": ["i18n/es.xlf", "i18n/es-419.json"], "subPath": "es"}
    }
  },
  "localize": true,
  "i18nMissingTranslation": "error"
}
```

In an application (`"browser"`, see [Application output](#application-output)), `ngx build` with `"localize"`
writes the application of each locale in `dist/<name>/browser/<subPath>/`, as `ng build` does. In other packages,
`ngx build --localize web/main.dart` (deprecated) compiles the application with dart2js once per locale, into `build/i18n/pt/`,
`build/i18n/fr/` and `build/i18n/es/`. Each one only has the translations of its locale, its `LOCALE_ID`, and its locale
data registered (that of `pt` for `pt-BR`, with a warning, as in the CLI). `"localize": ["fr"]`, for example in a
configuration, builds some of them. `--translation fr=messages.fr.xlf` does it without a configuration file.

`ngx serve` serves one of the locales, as `ng serve` does: with `"localize": ["fr"]` in a configuration named `fr`,
`ngx serve -c fr`. The pages of `--ssr` are in that locale too, and changes of the translation files are compiled like
those of the sources. `-D<name>=<value>` (also an option of `ngx serve`) defines a constant of `String.fromEnvironment`.

An application that is not built per locale registers the data of the locales it uses. There is a library for each locale
of `@angular/common/locales`:

```dart
import 'package:ngx_next/common.dart';
import 'package:ngx_next/locales/pt.dart';

void main() {
  registerLocaleData(localePt, 'pt', localePtExtra);
  bootstrapApplication(AppNgDef, providers: [ValueProvider(LOCALE_ID, 'pt')]);
}
```

### Packages developed together

`ngx serve` also watches the `lib/` of the packages the application depends on by `path:` (and of those of its
workspace), and recompiles the application when they change. It builds the components of the application only: run
`ngx watch` in a library with components, whose `.ngx.dart` files are then picked up as it writes them.

When only templates or styles of components changed, the page is not reloaded: the views of the components are
recreated in place and the application keeps its state (`replaceMetadata`, Angular's hot module replacement). It works
with DDC, the default compiler, and with DartForge. Any other change reloads the page.

The SDK module of DDC (`dart_sdk.js`) is compiled once per SDK version for all the projects of the user, in `ngx` in
the cache directory of the system, or in `NGX_CACHE_DIR`.

### Development with DartForge (experimental)

`ngx serve --compiler dartforge` compiles the application with [DartForge](https://github.com/insinfo/dartforge), a
native Dart compiler, instead of DDC. `ngx serve` watches the sources and asks a resident `dartforge dev --protocol` for each compilation, and serves the ES modules it writes. The executable
is the one of `--dartforge <file>`, of the `DARTFORGE` environment variable, or the one on the `PATH`. A revision
DartForge refuses is reported like any other error, and the last good build stays served.

The templates are compiled by DartForge's native generator too (`dartforge ngx --protocol`, resident), which writes
the `*.ngx.dart` files byte for byte as `ngx build` does, several times faster, with its warnings. What it does not
support yet it refuses by library, and `ngx build` compiles those; `ngx build` also does everything when the
DartForge executable has no generator, and when the translations of `localize` or style options of the command line
(`--inline-style-language`, `--style-include-path`, `--optimization`, `--source-map`) are given.

### Proxy and HTTPS in development

`ngx serve --ssr bin/server.dart` also runs the server program, which renders the pages, and runs it again after each
change. With a server application (`"server"` in `ngx.json`) and SSR on (`--ssr`, `"ssr"`, `"outputMode"` or
`"prerender"`, as `ng serve` decides it), the program runs with the engine, as the dev server of the CLI runs
`server.ts`: the program of `ssr.entry` (or, without one, a server of the engine alone) with the manifests of
development (the `index.html` of the build, the routes read from the application at the first request, every route
rendered on request, prerendered ones too), answering the host of the dev server and the hosts of
`security.allowedHosts`. `--no-ssr` turns it off. The program is compiled incrementally and starts in a new process, so it never keeps the state of the previous
code; from an edit to the page rendered with it takes about 0.3 s for the `ngx new` app. A program that uses
`Platform.script` runs from source instead, which takes about a second more.

`ngx serve --proxy-config proxy.conf.json` forwards requests to back ends, with the JSON configuration of `ng serve`
(comments and trailing commas are allowed):

```json
{
  "/api": {"target": "http://localhost:3000", "changeOrigin": true, "pathRewrite": {"^/api": ""}},
  "/live/**": {"target": "http://localhost:3000", "ws": true}
}
```

Keys are prefixes, globs or (starting with `^`) regular expressions; the first that matches wins. The list form with
`context` works too. Options: `target`, `changeOrigin`, `secure`, `ws`, `xfwd`, `headers`, `auth`, `pathRewrite`,
`prependPath`, `ignorePath`, `autoRewrite`, `hostRewrite`, `protocolRewrite`, `cookieDomainRewrite`,
`cookiePathRewrite` and `proxyTimeout`. JavaScript configuration files are not supported.

`ngx serve --ssl` serves over HTTPS, with `--ssl-cert` and `--ssl-key` or else a self-signed certificate that the
browser asks to accept (generated in `.dart_tool/ngx/ssl`, valid for 30 days). These options can be in `ngx.json`
too, also by configuration:

```json
{"serve": {"port": 4200, "host": "localhost", "open": true, "ssl": true, "proxyConfig": "proxy.conf.json"}}
```

### Bootstrap in the browser

```dart
import 'package:ngx_next/browser.dart';
import 'app.ngx.dart';

void main() => bootstrapApplication(AppNgDef);
```

### Render on the server

```dart
import 'package:ngx_next/server.dart';
import 'app.ngx.dart';

Future<String> handle(String url) => renderApplication(
      AppNgDef,
      document: indexHtml,
      url: url,
      allowedHosts: ['example.com'],
    );
```

The application can read the request and set the status and the headers of the response, when the server provides
them:

```dart
final response = ResponseInit();
final html = await renderApplication(AppNgDef, document: indexHtml, url: url, request: request, responseInit: response);
httpResponse.statusCode = response.status ?? 200;

// In the application (null in the browser):
inject<ResponseInit?>(RESPONSE_INIT)?.status = 404;
```

`CriticalCss` puts in each page the rules of its stylesheets that the page uses, as `@angular/ssr` does, so that the
browser shows it without waiting for them:

```dart
final criticalCss = CriticalCss({'styles.css': File('web/styles.css').readAsStringSync()});
final html = criticalCss.inline(await renderApplication(AppNgDef, document: indexHtml, url: url));
```

### Code splitting with `@defer`

As in Angular, the dependencies of a `@defer` block are loaded when the block triggers
(or prefetches) instead of with the application, when all of these hold:

- the component lists them directly in its `imports` (not through an importable array) and they are
  declared in another library;
- the template uses them only in `@defer` main blocks (not outside of them, nor in their
  `@placeholder` / `@loading` / `@error` blocks);
- the import directive bringing them into the component's library is used for nothing else: none of the
  names it imports (its prefix, for a prefixed import) appears elsewhere in the library or its parts, in
  code, type annotations or string interpolations alike. Use a dedicated import, e.g. `import 'chart.dart'
  show Chart;`, for a dependency that should be split.

```dart
import 'chart.dart' show Chart; // only `@defer` uses Chart: loaded with the block

@Component(
  selector: 'app-root',
  imports: [Chart],
  template: '@defer (on viewport) { <app-chart /> } @placeholder { <p>chart</p> }',
)
class App {}
```

The generated library then imports the dependency's generated library `deferred as`, and the block's
dependency function calls its `loadLibrary()` and registers its injectables before rendering the main
content (Angular's dynamic `import()`). With incremental hydration, the server loads it before rendering
the main content of a block with `hydrate` triggers, and the client before hydrating the block.

Bundle size: dart2js emits one part file (`main.dart.js_1.part.js`, ...) per set of deferred libraries,
next to `main.dart.js`, with the code only reachable through them: the views, definitions and classes of
the components, directives and pipes, and what only they use. Serve the part files with the main script.
`ngx serve` handles them with dart2js; DDC (development) compiles one module per library, and dart2wasm
(Dart 3.6) keeps deferred libraries in the main module, loaded with the application.

### Migrating from AngularDart

AngularDart applications (`ngdart`, `ngforms`, `ngrouter` and the `ngx_dart` forks) compile with ngx after an
import rewrite (`package:ngdart/` → `package:ngx_next/compat/ngdart/`): their components keep AngularDart
semantics and work next to Angular-style ones. See
[Migrating from AngularDart](doc/migrating_from_angulardart.md).

## Project layout

| Path | Contents |
|---|---|
| `lib/core.dart` | Public API: annotations, DI, signals, authoring (`input`/`output`/`model`), `ApplicationRef`, `TransferState`, SEO |
| `lib/browser.dart` | Browser platform: `DomRenderer` (via `package:web`), `bootstrapApplication` |
| `lib/server.dart` | Server platform: lightweight server DOM, `renderApplication` |
| `lib/animations.dart` | Legacy animation DSL (`trigger`, `state`, `transition`, ...), players, `AnimationBuilder` |
| `lib/animations_browser.dart` | Animation engine, drivers and `provideAnimations()` / `provideAnimationsAsync()` / `provideNoopAnimations()` |
| `lib/animations_testing.dart` | `MockAnimationDriver` and `MockNativeAnimationPlatform` for tests |
| `lib/testing.dart` | Testing library: `TestBed`, `ComponentFixture`, `DebugElement`/`By`, `fakeAsync`, `DeferBlockFixture` (VM and browser) |
| `lib/router_testing.dart` | `RouterTestingHarness` |
| `lib/elements.dart` | Angular Elements: components as custom elements (browser) |
| `lib/runtime.dart` | Internal API used by generated code |
| `lib/src/core/` | DI (R3Injector port), signals, view runtime and change detection, list reconciliation, scheduler |
| `lib/src/compiler/` | Ported Angular compiler: markup and expression parsers, schema, render3 transform, ShadowCss, directive matching |
| `lib/src/compiler/dart_scanner/` | Dependency-free Dart declaration scanner (replaces `package:analyzer`) |
| `lib/src/compiler/ngx/` | Program model, metadata extraction, library emitter |
| `lib/src/compiler/codegen/` | Template expression translator and view generator |
| `lib/src/common/` | `@angular/common` port: pipes, directives, i18n |
| `lib/locales/` | Locale data (CLDR) of every locale of Angular, one library each |
| `bin/ngx.dart` | The `ngx` CLI |
| `benchmark/` | Compiler (`ngx build`, `ngc` comparison) and runtime benchmarks, see [benchmark/README.md](benchmark/README.md) |

## Roadmap

Done or mostly done:
- [x] Template, expression and markup parsers (ported from Angular v22)
- [x] Dart scanner, program model, metadata extraction, incremental build and watch
- [x] DI, signals, `input`/`output`/`model`, lifecycle hooks
- [x] Change detection runtime: OnPush/eager, zoneless scheduler, `checkNoChanges`, after-render hooks
- [x] `NgZone` on Dart zones and `provideZoneChangeDetection()` (hybrid scheduling, coalescing, zone stability)
- [x] Control-flow runtime (`@if`/`@switch`/`@for` with Angular's reconciliation algorithm)
- [x] SSR: `renderApplication`, `TransferState`, SEO services, allowed hosts
- [x] View encapsulation (`emulated`, `none`, `shadowDom`, `experimentalIsolatedShadowDom`) with ShadowCss, and
      component styles management: usage counting, SSR style reuse (`ng-app-id`), CSP nonce, CSS variable namespacing
- [x] View generator (templates → typed Dart view classes), library packages compiled ahead of their users
- [x] `@angular/common` pipes, directives and locale data
- [x] Queries (`viewChild`, `contentChildren`, ...)
- [x] Host directives (`hostDirectives: [HostDirective(Dir, inputs: ['value: alias'])]`), and `createComponent` with
      `directives` and `inputBinding`/`outputBinding`/`twoWayBinding`
- [x] Forms: template-driven, reactive and signal forms, also bound to dynamically created
      components (`inputBinding('formField', ...)`)
- [x] `@defer`: placeholder/loading/error blocks, `minimum`/`after`, all triggers and prefetching, code
      splitting of the block dependencies with deferred imports (see [Code splitting with `@defer`](#code-splitting-with-defer))
- [x] Error boundaries: `@boundary`/`@error` blocks (`$error`, `$reset`, `when` conditions), the `onError`
      option of `createComponent`/`createEmbeddedView` and `ErrorHandler.onViewError`, with SSR, hydration and i18n;
      `@content` blocks need foreign components, which Angular does not export publicly yet
- [x] Sanitization
- [x] Router, with error boundaries (`withErrorBoundaries`, `errorComponent`) and route resources
      (`withRouterResources`, `resources: (ctx) => {...}`), and navigation on the browser's Navigation API
      (`withExperimentalPlatformNavigation`, `PlatformNavigation`)
- [x] Dev server, language service and VS Code extension, DevTools
- [x] i18n in templates: `i18n`/`i18n-<attr>`, ICU messages, runtime (`loadTranslations`) and
      compile-time translation, per-locale builds (`ngx build --localize`)
- [x] Testing library (`TestBed`, `ComponentFixture`, `DirectiveFixture`, `DebugElement`, `fakeAsync`,
      `DeferBlockFixture`, `RouterTestingHarness`, `overrideComponent`, `overrideProvider`, `waitForAsync`)
- [x] Event manager plugins (`EventManagerPlugin`, `provideEventManagerPlugins`)
- [x] Application initializers (`provideAppInitializer`, `ApplicationInitStatus`)
- [x] Development checks: slow or oversized images (NG0913), and change detection, rendering and injection
      profiles in the Performance panel of Chrome DevTools (`enableProfiling()`), signals shown by value in
      the console, and `enableDebugTools`
- [x] `Testability` for end-to-end test tools (`provideProtractorTestingSupport`)
- [x] Platforms (`platformBrowser`, `createPlatform`), environment injectors and initializers, `rxjs-interop` on
      Dart streams (`takeUntilDestroyed`, `outputToStream`, `streamResource`)
- [x] Angular Elements (`createCustomElement`)
- [x] `NgOptimizedImage` and its image loaders
- [x] Compiler and runtime benchmarks ([benchmark/README.md](benchmark/README.md))
- [x] Non-destructive hydration (`provideClientHydration()`), incremental hydration (`hydrate` triggers of
      `@defer`), event replay (`withEventReplay()`) and i18n blocks (`withI18nSupport()`)
- [x] SCSS / Sass / Less component and global stylesheets (Angular CLI importers, `inlineStyleLanguage`,
      `stylePreprocessorOptions`), compiled in process by ports of Dart Sass and less.js
- [x] Stylesheet minification and source maps (`optimization.styles`, `sourceMap`, `-c production|development`) by
      a port of esbuild's CSS minifier; critical CSS inlining in server-side rendering (`CriticalCss`)
- [x] Animations: `animate.enter` / `animate.leave` (removal deferred until leave animations end), and legacy
      `@angular/animations` triggers (`[@trigger]`, `(@trigger.done)`, `[@.disabled]`, `AnimationBuilder`) with
      `provideAnimations()`, `provideAnimationsAsync()` (deferred loading) and `provideNoopAnimations()`

In progress or not started:
- [x] Application output of `ngx build` (`browser`): `dist/<name>/browser` with `index.html`, hashed names,
      `baseHref`, `deployUrl`, subresource integrity, assets, licenses, script source maps
- [x] Application output: critical CSS and inlined fonts in `index.html`, CSP nonce, auto-CSP, service worker,
      one output per locale, dart2wasm
- [x] Prerendering (SSG) in the application output: `server`, `prerender`, `appShell`, `outputMode: "static"`, the
      server routes of `@angular/ssr` (`ServerRoute`, `RenderMode`, `getPrerenderParams`, `withAppShell`)
- [ ] The server output (`outputMode: "server"`, the server engine of `@angular/ssr`), and other smaller APIs

## Development

```sh
dart pub get
dart analyze
dart test
```

## License

MIT. Portions are derived from [Angular](https://github.com/angular/angular), © Google LLC,
under the MIT License. See [LICENSE](LICENSE).
