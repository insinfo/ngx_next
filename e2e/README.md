# ngx_next browser end-to-end and visual verification

This package builds the demo apps of `apps/` in several ways, drives them in
Chrome and checks them:

- the DOM, with assertions in scripted flows;
- the console, where errors are failures;
- golden screenshots, compared with a tolerance;
- hydration, which must reuse the server-rendered DOM.

For three of the apps it also builds the same app written in Angular 22
(`angular_ref/`) and compares the normalized DOM and the screenshots.

It is a separate package so that ngx_next's own pubspec keeps only
`package:web` and `package:test`. It depends on ngx_next by path.

## Running

```sh
dart pub get                       # once, in e2e/
dart run e2e/bin/run.dart          # from the repository root
dart run bin/run.dart              # or from e2e/
```

| Option | What it does |
|---|---|
| `--app showcase,forms,router,extras` | Only these apps (default: all). |
| `--compiler dart2js,dart2wasm` | Only these compilers. |
| `--mode prod,dev,ssr,ssg,server,serverI18n` | Only these modes. |
| `--flow <substring>` | Only the flows whose name contains it. |
| `--update-goldens` | Rewrites `goldens/` from the dart2js prod run. |
| `--angular` | Also builds and compares the Angular reference apps. |
| `--work-dir <dir>` | Where the Angular apps are installed and built. |
| `--chrome <path>` | The Chrome binary (default: `$CHROME_EXECUTABLE` or the usual install locations). |
| `--headful` | Shows the browser. |
| `--tolerance <ratio>` | The largest ratio of differing pixels against a golden (default 0.001). |

The run writes `out/report.md` and `out/report.json`. For every snapshot it
also writes the screenshot, the normalized DOM and, when a comparison fails,
a diff image and a DOM diff. The exit code is 1 when a build or a flow
failed.

The repository's browser unit tests run separately with
`dart test -P browser` (see `dart_test.yaml` at the root).

### Requirements

- **Dart 3.6.0+.**
- **Chrome.** The driver is `package:playwright`, a native Dart port of
  Playwright. It drives the installed Chrome over CDP: no Node.js and no
  browser download.
- **Node.js and npm**, only for `--angular`. The reference apps are
  installed into the work directory (`npm install` runs when `package.json`
  changed) and built with the Angular CLI (`@angular/build:application`).
  `node_modules` is never committed.

## What is built

The `dart2js-prod` build is the reference. Its screenshots are the goldens,
and the other variants are compared with them.

| Variant | Build |
|---|---|
| `dart2js-prod` | The application output of `ngx build -c production --subresource-integrity` (dart2js `-O4 -Dngx.prod=true`, minified stylesheets, hashed names, critical CSS, the `@defer` chunks loaded with their integrity), served from `<out>/browser`. |
| `dart2js-dev` | `dart compile js -O1 --enable-asserts`, which keeps dev-mode checks such as checkNoChanges (NG0100). |
| `dart2wasm-prod` | The same with `--compiler dart2wasm` (`-O2 -Dngx.prod=true`, the module fetched with its integrity). |
| `dart2wasm-dev` | `dart compile wasm -O0 --enable-asserts` |
| `dart2js-ssg` | The router app only (`AppSpec.ssg`): `ngx build --server lib/main.server.dart --output-mode static`, whose server routes prerender `/login` and `/admin` (a redirect page) and leave the pages of the API to the client (`index.csr.html`). The harness serves `<route>/index.html`, else `index.csr.html`, as a static host; the flows that start on a prerendered page (`prerendered: true`) check its hydration. |
| `dart2js-server` | The router app only (`AppSpec.server`): the server output of `ngx build -c production,server` (the `server` configuration of its `ngx.json`: `lib/main.server.dart`, `"outputMode": "server"`, `"ssr": {"entry": "bin/app_server.dart"}`), built with `-De2e.server=true`, whose server routes prerender `/login` and `/admin` and render the others on request. The executable `<out>/server/server` runs (with `NG_ALLOWED_HOSTS=127.0.0.1`, on a free port) and serves everything: the harness is a reverse proxy in front of it (keeping the `Host` header) and answers only `/api`, which the server rendering calls too. Every flow checks the hydration of its page, and the navigation flow that the client reuses the API responses of the server (HTTP transfer cache). |
| `dart2js-serverI18n` | The extras app only (`AppSpec.serverI18n`): the server output of `ngx build -c production,server-i18n` (`localize` with the source locale, en-US, and French; `lib/main.server.dart` renders every page on request; `bin/app_server.dart`), built with `-De2e.localize=true` (the locale of each build, not the French `LOCALE_ID` of the other variants). One executable renders each locale in its own isolate, behind the same proxy as `dart2js-server`. Only the flows that name the mode run (`server-i18n`: `/fr/` in French, `/` redirected to `/en-US/` by the `Accept-Language` of the browser, in English, the pages hydrated). |
| `dart2js-ssr`, `dart2wasm-ssr` | `bin/server.dart` of the app, as a kernel snapshot, renders every page request with `renderApplication`. The prod client hydrates the page (`provideClientHydration(withEventReplay())`). |

The harness runs `ngx build` on each app first. The generated `*.ngx.dart`
files are not committed. The prod variants run `ngx build` with
`--browser web/main.dart` (the `index.html` of the apps has no script: the
build inserts it, as the Angular CLI does), then `ngx build` again, so that
the other variants compile the generated files of the default options.

`dart2js-dev` uses `-O1`, not `-O0`, because of a dart2js bug in Dart 3.6:
at `-O0`, `late final` fields with initializers and sentinel checks are
miscompiled (`t1.$and is not a function`).

## Reproducibility

Each flow runs in a fresh browser context with these settings:

- viewport 1000x800 and device scale factor 1;
- locale `en-US`, time zone UTC and light color scheme;
- animations finished before every snapshot;
- screenshots with `animations: 'disabled'` and the caret hidden;
- fixed Chrome rendering flags (sRGB, no LCD text, no GPU raster, no
  subpixel font positioning, hidden scrollbars; see `lib/src/chrome.dart`).

The apps only use system fonts: Helvetica/Arial and Menlo/monospace. The
goldens were taken on macOS with Chrome 158, so another OS or font set
needs `--update-goldens` first.

The DOM is normalized before it is compared:

- comments, scripts and styles are dropped;
- Angular's generated attributes are dropped (`_ngcontent-*`, `_nghost-*`,
  `ng-version`, `ng-reflect-*`, `ngh`, `jsaction`, ...);
- classes are sorted and style values are made canonical;
- form state is recorded as pseudo attributes (`:value`, `:checked`,
  `:selected`, `:disabled`);
- shadow roots are serialized as `#shadow-root`.

## Apps and flows

| App | Covers | Flows |
|---|---|---|
| `showcase` | Control flow (`@if`/`@for`/`@switch`/`@let`), signals, `input`/`output`/`model`, content projection, pipes, host bindings, OnPush, the three ViewEncapsulation modes, global and component SCSS, `@defer` code splitting, event replay | `initial`, `todos`, `counter`, `projection`, `defer`, `event-replay` (SSR only) |
| `forms` | Template-driven forms, reactive forms (FormArray, group validators), signal forms | `initial`, `template-driven`, `reactive`, `signal-forms` |
| `router` | Routes, a lazy route, a guard with a UrlTree redirect, route params, a resolver, `routerLinkActive`, titles, HttpClient against the harness's API (GET, PUT, 404), the HTTP transfer cache | `navigation`, `search`, `guard`, `http` |
| `extras` | i18n with a build-time French translation (`--translation`, `-Dngx.locale=fr`), ICU plural, translated attributes, French locale pipes, `animate.enter`/`animate.leave`, a legacy `@angular/animations` trigger, `@defer` on timer and `when` with prefetch, `@boundary`/`@error` | `initial`, `i18n-plural`, `animations`, `blocks` |

`showcase`, `forms` and `router` have Angular 22 reference apps.

The API of an app (`AppSpec.api`, e.g. the heroes of the router app) is
served by the harness under `/api/` and reset before every flow.

### Hydration check

An init script records the body's nodes before the client script runs.
Right after the first render the harness checks three things:

- no server node was replaced;
- the client added no node;
- no `ngh` attribute is left.

Subtrees with `ngSkipHydration` are left out of the check. Angular adds it
to ShadowDom components, and ngx_next also adds it to components with i18n
blocks.

## Known differences

Every known difference is declared in the app's spec (`lib/src/apps/`) with
its reason. Differences that are bugs are marked `bug: true`, and each bug
has a failing test in the repository.

- **`showcase`, Angular parity: List interpolation (intended).** Dart's
  `List.toString` gives `[b, c, d]`, where JavaScript gives `b,c,d`.
- **`showcase`, SSR (same as Angular).** After SSR, the ShadowDom
  component's styles stay unscoped in the head, as Angular 22's
  `DomRendererFactory2` leaves them in server mode.

## Not covered (yet)

- **SSR + hydration of dart2wasm clients.** The SSR variant uses the dart2js
  client.
- **Angular SSR parity.** The Angular reference apps are compared in the
  browser only.
- **i18n hydration (Angular's `withI18nSupport()`).** ngx_next does not have
  it yet, so components with i18n blocks are re-rendered on the client.
- **Firefox and Safari.**
