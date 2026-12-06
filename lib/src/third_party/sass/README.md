# Dart Sass (ported)

Origin: [Dart Sass](https://github.com/sass/dart-sass) version **1.108.2**
(`package:sass` on pub.dev, the version used by the Angular 22 CLI), by Google
Inc., under the MIT license in [LICENSE](LICENSE). The ngx_next-facing API is
[`lib/src/sass/sass.dart`](../../sass/sass.dart); this directory is the port.

## Layout

`sass.dart` and `src/` are the upstream `lib/sass.dart` and `lib/src/`, file
for file (same names, same relative imports). `package:` imports of Sass's
dependencies point to the sibling ports in `lib/src/third_party/`
(`source_span`, `string_scanner`, `path`, `term_glyph`, `collection`,
`charcode`, `stack_trace`, `source_maps`, `pub_semver`, `meta`).

## What was dropped

* `src/js/`, `src/js.dart`, `src/io/js.dart`, `src/util/cross_platform/js.dart`,
  `src/importer/js_to_dart/`, `src/logger/js_to_dart.dart`,
  `src/importer/node_package.dart` and the Node Sass-compatible importer
  implementation (`src/importer/legacy_node/implementation.dart`): the JS and
  Node.js builds. Only the VM stub `NodeImporter` is kept, which the evaluator
  never uses unless one is passed.
* `src/embedded/` (the embedded protocol host), `src/executable/` (the CLI,
  `--watch`, the REPL), `src/stylesheet_graph.dart`,
  `src/util/multi_dir_watcher.dart`, `watchDir()` in `src/io/vm.dart`.
* `src/io/interface.dart` and `src/util/cross_platform/interface.dart`: the
  conditional imports now point to the VM implementations directly.
* Unused helpers: `src/logger/tracking.dart`, `src/util/fuzzy_equality.dart`,
  `src/visitor/{ast_search,find_dependencies,recursive_ast,recursive_selector}.dart`.

Everything that affects compilation is kept: all parsers, the AST, the
evaluator and environment (sync **and** async), the module system, `@extend`,
all built-in modules, deprecations and loggers, the serializer (expanded and
compressed), source maps, importers, the import cache.

## What was changed

* **Dart 3.6 syntax.** Dart Sass 1.108.2 requires Dart 3.13; ngx_next supports
  Dart 3.6.2. The sources were mechanically downgraded with a resolved-AST
  codemod (not shipped), without behavior changes:
  * primary constructors (`class C(final int x) { this : ...; }`) became
    regular fields plus a constructor; non-`late` field initializers that
    referenced primary-constructor parameters moved into the initializer
    list;
  * the new constructor syntax (`new()`, `new name()`, `factory()`) became
    `ClassName(...)` / `ClassName.name(...)` / `factory ClassName(...)`;
  * private named parameters (`{this._x}`) became a public named parameter
    plus an initializer (`{bool x} : _x = x`), keeping the public name;
  * dot shorthands (`.foo`, `.new(...)`) got their type name;
  * null-aware collection elements (`?x`) became
    `if (x case final nullAwareValue?) nullAwareValue`;
  * `List.unmodifiableOf` / `Map.unmodifiableOf` (Dart 3.13) became
    `List<E>.unmodifiable` / `Map<K, V>.unmodifiable`, which they redirect to.
  The code was then formatted with `dart format` (tall style, as upstream).
* `package:package_config` is not used: `packageConfig: PackageConfig?`
  parameters became `packageResolver: PackageUriResolver?`
  (`Uri? Function(Uri packageUrl)`, see `src/importer/package.dart`), and
  `PackageImporter` takes such a function.
* `package:cli_pkg/js.dart` is replaced by `src/util/js_platform.dart`
  (`isJS`, `isNode`, `isBrowser` are constant `false`).
* `dartSassVersion` (in `src/io.dart`) is the constant `1.108.2` instead of
  being read from the package's `pubspec.yaml`.
* A few files got file-level `// ignore_for_file:` comments for lints that the
  upstream analysis options disable (`deprecated_member_use_from_same_package`).

## Sync and async code paths

Upstream generates the synchronous files from the asynchronous ones with
`tool/grind/synchronize.dart` (which depends on `package:analyzer`, so it is
not ported). Both versions are ported as shipped in the 1.108.2 archive:

| async (source of truth upstream) | sync (generated upstream) |
| --- | --- |
| `src/async_compile.dart` | `src/compile.dart` |
| `src/async_environment.dart` | `src/environment.dart` |
| `src/async_import_cache.dart` | `src/import_cache.dart` |
| `src/visitor/async_evaluate.dart` | `src/visitor/evaluate.dart` |

(`src/callable/async_built_in.dart` / `src/callable/built_in.dart` and
`src/importer/async.dart` / `src/importer.dart` are hand-written parallels
upstream; keep them in sync too.)

**When changing one of these files, apply the same change to its
counterpart.** Upstream marks the generated files with a checksum comment
(`// Checksum: ...`); those comments are kept verbatim and refer to the
upstream async sources, not to the downgraded ones.

## Updating

To move to a newer Dart Sass, re-run the downgrade on the new release (or
diff the upstream release against 1.108.2 and port the diff by hand), then
run `dart run tool/sass_spec.dart <sass-spec checkout>` and the tests in
`test/sass/`.
