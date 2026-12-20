# Less compiler (ported)

Origin: [less.js](https://github.com/less/less.js) version **4.9.1** (the Angular
22 CLI accepts `^4.2.0`), by Alexis Sellier and the Less contributors, under the
Apache License 2.0 in [LICENSE](LICENSE). The ngx_next-facing API is
[`less.dart`](less.dart) (`render`, `LessOptions`, `LessFiles`, `LessError`); the
compiler uses it through `lib/src/compiler/styles/stylesheet_compiler.dart`, with
the files of `lib/src/compiler/styles/less_files.dart`.

## Layout

| Dart | less.js source (`packages/less/lib/`) |
|---|---|
| `less.dart` | `less/render.js`, `less/parse.js`, `less/parse-tree.js`, `less/default-options.js` |
| `contexts.dart`, `constants.dart`, `utils.dart`, `logger.dart`, `less_error.dart` | the files of the same name in `less/` |
| `deprecation.dart` | `less/deprecation.js` |
| `import_manager.dart`, `transform_tree.dart` | `less/import-manager.js`, `less/transform-tree.js` |
| `environment/file_manager.dart` | `less/environment/abstract-file-manager.js`, `less-node/file-manager.js` |
| `parser/*.dart` | `less/parser/*.js` |
| `tree/*.dart` | `less/tree/*.js` |
| `visitors/*.dart` | `less/visitors/*.js` |
| `functions/*.dart` | `less/functions/*.js`, `less-node/image-size.js` |
| `data/colors.dart`, `data/unit_conversions.dart` | `less/data/*.js` |
| `source_map_output.dart` | `less/source-map-output.js`, `less/source-map-builder.js` |
| `source_map_generator.dart` | the part of the `source-map` package that Less uses |
| `data/mime_types.dart` | the types of the `mime` package, for `data-uri()` (generated; MIT) |
| `data/image_size.dart` | the formats of `image-size()` (after `probe-image-size`; MIT) |
| `js.dart` | what JavaScript does and Dart does not: the formatting of numbers (`String(n)`, `toFixed`), `parseFloat`, `escape`, regular expression flags |

The classes and methods have the names and the order they have upstream, so that
its changes can be diffed and re-applied. Two things differ in form:

* The parser scans code units where less.js tries a regular expression at each
  position. It accepts the same text, and moves the furthest position (which
  error messages are made of) at the same points.
* Everything is synchronous: the caller gives the files (`LessFiles`).

## Scope

All of the language, with the options `math`, `strictUnits`, `rewriteUrls`,
`rootpath`, `paths`, `compress`, `urlArgs`, `globalVars`, `modifyVars` and source
maps. It is verified byte for byte with the suite of less.js 4.9.1
(`test/third_party/less/`): the CSS, the source maps, the errors and the warnings
of its cases. 251 pass; the 31 that cannot are skipped in the test with their
reason, which is one of those below.

Not ported (each place is marked `TODO(less)`):

* **Plugins** (`@plugin`, and those of the JavaScript API: visitors, pre- and
  post-processors, file managers). They are JavaScript modules, which Dart cannot
  run. `@plugin` is an error that says so. Functions written in Dart can be
  registered (`functions/function_registry.dart`). 27 cases of the suite use them,
  `bootstrap-less-port` (Bootstrap 4) among them.
* **Inline JavaScript** (`` `...` ``), for the same reason. As upstream it is an
  error unless `javascriptEnabled` is set (the Angular CLI does not set it), and
  then it is an error that says it is not supported. 3 cases.
* **Imports of `http:` URLs** (`less-node/url-file-manager.js`), which need an
  asynchronous compiler and the network in a build: the import is an error (`Could
  not find a file-manager for ...`). 1 case.
* The command line, the browser version, and the summary of the deprecations at
  the end of a compilation.

Differences of behavior:

* Runaway recursion of mixins is reported at the mixin call. Upstream reports the
  error of the JavaScript engine there, whose message (`Maximum call stack size
  exceeded`) is kept.
* An error inside a mixin keeps its message; upstream loses it when it is a
  JavaScript error.

## Update

1. Port the diff of `packages/less/lib/` between the two versions.
2. Bring the new cases of `packages/test-data/` to
   `test/third_party/less/fixtures/test_data.json`: a JSON object of the files by
   path (`files`, and `binaryFiles` in base64), with the license notice.
3. Add the options of new directories of `tests-config/` to the table in
   `test/third_party/less/less_test.dart` (those of its `styles.config.cjs`).
