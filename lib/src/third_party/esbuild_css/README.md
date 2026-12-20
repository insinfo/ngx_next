# esbuild CSS minifier (ported)

Origin: [esbuild](https://github.com/evanw/esbuild) version **0.28.2** (the
version used by the Angular 22 CLI to minify stylesheets), by Evan Wallace,
under the MIT license in [LICENSE](LICENSE). The ngx_next-facing API is
[`minify.dart`](minify.dart) (`bundleCss`, `minifyCss`, `sourceMapJson`); the compiler uses
it through `lib/src/compiler/styles/stylesheet_compiler.dart` (see
`StyleOptions.minify` and `StyleOptions.sourceMap`).

## Layout

| Dart | esbuild Go source |
|---|---|
| `lexer.dart` | `internal/css_lexer/css_lexer.go` |
| `ast.dart` | `internal/css_ast/css_ast.go` |
| `decl_table.dart` | `internal/css_ast/css_decl_table.go` (generated) |
| `parser.dart` | `internal/css_parser/css_parser.go` |
| `parser_selector.dart`, `parser_media.dart` | `css_parser_selector.go`, `css_parser_media.go` |
| `decls*.dart`, `color_spaces.dart` | `css_decls*.go`, `css_color_spaces.go` |
| `reduce_calc.dart` | `css_reduce_calc.go` |
| `printer.dart` | `internal/css_printer/css_printer.go` |
| `source_map.dart` | `internal/sourcemap/sourcemap.go` (`ChunkBuilder`, VLQ), `internal/js_parser/sourcemap_parser.go` |
| `bundle.dart` | the CSS parts of `internal/linker/linker.go` (`findImportedFilesInCSSOrder`, `wrapRulesWithConditions`, `generateChunkCSS`: `@charset`/`@import` hoisting, file comments, legal comments, chunk source map offsets) and `internal/bundler/bundler.go` (`extractSourceMapFromComment`, through a callback) |
| `data_url.dart` | `internal/helpers/dataurl.go` |
| `minify.dart` | the entry points of one stylesheet (`minifyCss`, `sourceMapJson`) |
| `go_fmt.dart`, `go_math.dart` | Go's `%.Nf` (ties to even) and `math.Cbrt` |

The control flow follows the Go sources function by function so upstream
changes can be diffed and re-applied. Go value semantics are kept by making
`Token` and `Rule` immutable (copies instead of in-place mutation); source
offsets are UTF-16 code units instead of UTF-8 bytes.

## Scope

The port covers what `esbuild --bundle` does to a CSS entry point, with or
without `--minify`, with every CSS feature supported (esbuild's `esnext`
target). The caller resolves and loads the files (`CssFile.resolveImport`,
`CssFile.rewriteUrl`). It is verified byte for byte against esbuild 0.28.2 on
Bootstrap 5, the Angular Material and CDK prebuilt stylesheets, esbuild's own
`css_parser_test.go` expectations, and random graphs of `@import`s with
conditions, layers, cycles and duplicates (CSS and source maps;
`bundle_goldens.json` has a sample).

One difference is deliberate: the conditions an `@import` puts around the
rules of a file have no source mappings. esbuild maps media queries to the
offsets they have in the importing file as if they were ones of the imported
file (and crashes when those are past its end).

Not ported (each place is marked `TODO(styles)`):

* lowering for older browsers (nesting, color functions, gradient
  interpolation, `inset`, media ranges, ...) and vendor prefixing — Angular
  derives an esbuild target from browserslist; ngx_next minifies as `esnext`;
* CSS modules (`:local`, `:global`, `composes`), which Angular does not use;
* `@import`s of `data:` URLs, and the `lineLimit`/metafile options.
