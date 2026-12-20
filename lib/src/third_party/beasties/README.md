# Beasties critical CSS (ported)

Origin: [Beasties](https://github.com/danielroe/beasties) version **0.5.7**
(the version `@angular/ssr` 22 uses), by Google and Daniel Roe, under the
Apache 2.0 license in [LICENSE](LICENSE), with the parts it needs of
[PostCSS](https://github.com/postcss/postcss) 8.5 and
[postcss-safe-parser](https://github.com/postcss/postcss-safe-parser) 7.1 (MIT,
[LICENSE-postcss](LICENSE-postcss)) and of
[css-what](https://github.com/fb55/css-what) 8.1 (BSD 2-clause,
[LICENSE-css-what](LICENSE-css-what)). The ngx_next-facing API is `CriticalCss`
(`lib/src/platform/server/critical_css.dart`).

## Layout

| Dart | Source |
|---|---|
| `css_tree.dart` | PostCSS `tokenize.js`, `parser.js`, `list.js`, `stringifier.js`; postcss-safe-parser; Beasties `serializeStylesheet` |
| `css_what.dart` | css-what `parse.js` |
| `fonts.dart`, `selectors.dart` | Beasties `src/fonts.ts`, `src/selectors.ts` |
| `compiler.dart` | Beasties `src/compiler.ts`, with what it uses of `src/css.ts`, `src/directives.ts`, `src/urls.ts` |
| `runtime.dart` | Beasties `src/runtime.ts` |

## Scope

This is the pair that renders on a server: `beasties/compiler` reads a
stylesheet once and `beasties/runtime` scans each rendered page, without a DOM.
Not ported: the DOM pipeline (`src/index.ts`), the compact encoding of the
plans (the stylesheets are compiled when the server starts),
`data-beasties-container`, `extract` and the `swap-high`, `swap-low`, `js`,
`js-lazy` and default preload strategies.

## Differences

Verified against the original on Bootstrap 5, the Angular Material prebuilt
themes and generated stylesheets and pages. The differences are defects of the
original:

* the last semicolon of a block is dropped also when the `}` follows it
  (Beasties writes `acolor:red;}` for `a{color:red;}`);
* the value of a custom property goes up to its semicolon (`--x: {a: b}` became
  `--x:{;a:b}`);
* a quoted URL can have spaces around it (`url( "a.png" )` became
  `url(css/"a.png")`);
* what would end the `<style>` is escaped in selectors and at-rules too, and
  then a declaration with `</style>` need not be left out;
* the `<link>`s are the ones the scan finds: not those in comments or scripts,
  where the critical CSS could end up, nor the fallbacks in `<noscript>`;
* the page is not lowercased as a whole, which changes the length of some
  characters (`İ`) and then every position after them.
